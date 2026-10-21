/// Reads what makes a `.f3d` a whole asset: lights, cameras and the nodes
/// that carry them, each material's lighting model, material language
/// programs, prefab documents, files carried whole, and what each material
/// is made of.
///
/// **A part of `f3d_loader.dart`, not a file of its own**, for the reason
/// the other parts give. Every section here is optional: a file without one
/// reads as having none, which is every file written before 1.0.0-rc.1.
part of 'f3d_loader.dart';

extension _F3dBundle on F3dDocument {
  List<ModelLight> _readLights() {
    final table = _table(F3dSection.lights, F3dRecord.light);
    return <ModelLight>[
      for (var i = 0; i < table.count; i++)
        () {
          final o = _recordOffset(F3dSection.lights, i, F3dRecord.light);
          double f(int at) => _view.getFloat32(o + at, Endian.little);
          final hasRange = _view.getUint32(o + 40, Endian.little) & 1 != 0;
          return ModelLight(
            type: switch (_view.getUint32(o, Endian.little)) {
              0 => LightType.directional,
              2 => LightType.spot,
              3 => LightType.area,
              // A type a later writer added reads as the plainest light.
              _ => LightType.point,
            },
            color: LinearColor(f(4), f(8), f(12)),
            intensity: f(16),
            range: hasRange ? f(20) : null,
            innerConeAngle: f(24),
            outerConeAngle: f(28),
            name: _string(
              _view.getUint32(o + 32, Endian.little),
              _view.getUint32(o + 36, Endian.little),
            ),
          );
        }(),
    ];
  }

  List<ModelCamera> _readCameras() {
    final table = _table(F3dSection.cameras, F3dRecord.camera);
    return <ModelCamera>[
      for (var i = 0; i < table.count; i++)
        () {
          final o = _recordOffset(F3dSection.cameras, i, F3dRecord.camera);
          double f(int at) => _view.getFloat32(o + at, Endian.little);
          final flags = _view.getUint32(o + 20, Endian.little);
          return ModelCamera(
            projection: _view.getUint32(o, Endian.little) == 1
                ? ModelOrthographicCamera(
                    xmag: f(4),
                    ymag: f(8),
                    znear: f(12),
                    zfar: f(16),
                  )
                : ModelPerspectiveCamera(
                    fieldOfView: f(4),
                    aspectRatio: flags & 1 != 0 ? f(8) : null,
                    znear: f(12),
                    zfar: flags & 2 != 0 ? f(16) : null,
                  ),
            name: _string(
              _view.getUint32(o + 24, Endian.little),
              _view.getUint32(o + 28, Endian.little),
            ),
          );
        }(),
    ];
  }

  /// Section 31, by node index: the light and the camera each node carries.
  Map<int, _NodeAttachment> _readNodeAttachments() {
    final table = _table(F3dSection.nodeAttachments, F3dRecord.nodeAttachment);
    return <int, _NodeAttachment>{
      for (var i = 0; i < table.count; i++)
        if (_recordOffset(
              F3dSection.nodeAttachments,
              i,
              F3dRecord.nodeAttachment,
            )
            case final o)
          _view.getUint32(o, Endian.little): _NodeAttachment(
            switch (_view.getInt32(o + 4, Endian.little)) {
              final int light when light >= 0 => light,
              _ => null,
            },
            switch (_view.getInt32(o + 8, Endian.little)) {
              final int camera when camera >= 0 => camera,
              _ => null,
            },
          ),
    };
  }

  /// Section 32's JSON, decoded, by material index.
  Map<int, Object?> _materialLightingWords() {
    final table = _table(
      F3dSection.materialLighting,
      F3dRecord.materialLighting,
    );
    final words = <int, Object?>{};
    for (var i = 0; i < table.count; i++) {
      final o = _recordOffset(
        F3dSection.materialLighting,
        i,
        F3dRecord.materialLighting,
      );
      final json = _string(
        _view.getUint32(o + 4, Endian.little),
        _view.getUint32(o + 8, Endian.little),
      );
      try {
        words[_view.getUint32(o, Endian.little)] = json == null
            ? null
            : jsonDecode(json);
      } on FormatException catch (error, stack) {
        Error.throwWithStackTrace(
          F3dFormatException('A lighting model is not JSON: $error'),
          stack,
        );
      }
    }
    return words;
  }

  /// Section 32, by material index. A model this build does not know reads
  /// as none — the material's base parameters — and says so in [warnings]'s
  /// place: the record is skipped rather than refused. A plugin's model
  /// never gets here unknown: [F3dDocument.parse] refused the file.
  Map<int, LightingModel> _readMaterialLighting() => <int, LightingModel>{
    for (final MapEntry(:key, :value) in _materialLightingWords().entries)
      if (readLightingJson(value, <String>[], models: _lightingModels)
          case final LightingModel model)
        key: model,
  };

  /// A names-to-text section (programs, prefabs) in file order.
  Map<String, String> _readNamedTexts(int kind) {
    final table = _table(kind, F3dRecord.namedText);
    return <String, String>{
      for (var i = 0; i < table.count; i++)
        if (_recordOffset(kind, i, F3dRecord.namedText) case final o)
          _string(
                    _view.getUint32(o, Endian.little),
                    _view.getUint32(o + 4, Endian.little),
                  ) ??
                  '':
              _string(
                _view.getUint32(o + 8, Endian.little),
                _view.getUint32(o + 12, Endian.little),
              ) ??
              '',
    };
  }

  Map<String, Map<String, Object?>> _readPrefabs() =>
      <String, Map<String, Object?>>{
        for (final MapEntry(:key, :value) in _readNamedTexts(
          F3dSection.prefabs,
        ).entries)
          key: switch (_decodeJson(value, 'prefab "$key"')) {
            final Map<String, Object?> document => document,
            _ => throw F3dFormatException(
              'Prefab "$key" is not a JSON object.',
            ),
          },
      };

  Object? _decodeJson(String text, String what) {
    try {
      return jsonDecode(text);
    } on FormatException catch (error, stack) {
      Error.throwWithStackTrace(
        F3dFormatException('$what is not JSON: ${error.message}'),
        stack,
      );
    }
  }

  Map<String, Map<String, Object?>> _readPhysicalMaterials() =>
      <String, Map<String, Object?>>{
        for (final MapEntry(:key, :value) in _readNamedTexts(
          F3dSection.physicalMaterials,
        ).entries)
          key: switch (_decodeJson(value, 'physical material "$key"')) {
            final Map<String, Object?> document => document,
            _ => throw F3dFormatException(
              'Physical material "$key" is not a JSON object.',
            ),
          },
      };

  /// Section 39, by material index: which light the occlusion darkens. A
  /// material without a record, every material of a file without the
  /// section, and a code this build lacks all read as `both`.
  Map<int, OcclusionAffects> _readMaterialOcclusion() {
    final table = _table(
      F3dSection.materialOcclusion,
      F3dRecord.materialOcclusion,
    );
    return <int, OcclusionAffects>{
      for (var i = 0; i < table.count; i++)
        if (_recordOffset(
              F3dSection.materialOcclusion,
              i,
              F3dRecord.materialOcclusion,
            )
            case final o)
          _view.getUint32(o, Endian.little): ?occlusionAffectsOf(
            _view.getUint32(o + 4, Endian.little),
          ),
    };
  }

  /// Section 37, by material index: the physical material's id and the
  /// program version, each null when the record says nothing of it.
  Map<int, _MaterialReference> _readMaterialReferences() {
    final table = _table(
      F3dSection.materialReferences,
      F3dRecord.materialReference,
    );
    return <int, _MaterialReference>{
      for (var i = 0; i < table.count; i++)
        if (_recordOffset(
              F3dSection.materialReferences,
              i,
              F3dRecord.materialReference,
            )
            case final o)
          _view.getUint32(o, Endian.little): _MaterialReference(
            _string(
              _view.getUint32(o + 4, Endian.little),
              _view.getUint32(o + 8, Endian.little),
            ),
            switch (_view.getUint32(o + 12, Endian.little)) {
              0 => null,
              final version => version,
            },
          ),
    };
  }

  Map<String, Uint8List> _readFiles() {
    final table = _table(F3dSection.files, F3dRecord.file);
    return <String, Uint8List>{
      for (var i = 0; i < table.count; i++)
        if (_recordOffset(F3dSection.files, i, F3dRecord.file) case final o)
          _string(
                _view.getUint32(o, Endian.little),
                _view.getUint32(o + 4, Endian.little),
              ) ??
              '': Uint8List.view(
            _bytes.buffer,
            _blobOffset(
              _view.getUint32(o + 8, Endian.little),
              _view.getUint32(o + 12, Endian.little),
            ),
            _view.getUint32(o + 12, Endian.little),
          ),
    };
  }
}
