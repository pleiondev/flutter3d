/// Turns glTF's own `cameras` and the `KHR_lights_punctual` extension's
/// `lights` into [ModelCamera]/[ModelLight] — `fmt-28`'s own row.
///
/// **A part of `gltf_loader.dart`**, for the same reason every other phase
/// is: it reads the private JSON helpers (`_mapList`, `_asInt`, ...)
/// declared at the bottom of that file.
part of 'gltf_loader.dart';

extension _GltfLightsAndCameras on GltfLoader {
  /// `extensions.KHR_lights_punctual.lights` — a document-level array, the
  /// extension's own placement, distinct from `node.extensions
  /// .KHR_lights_punctual.light`, which only names which of these a node
  /// points at.
  List<ModelLight> _decodeLights(
    Map<String, Object?> json,
    List<String> warnings,
  ) {
    final extensions = json['extensions'];
    if (extensions is! Map) return const <ModelLight>[];
    final block = extensions['KHR_lights_punctual'];
    if (block is! Map) return const <ModelLight>[];
    final entries = _mapList(block['lights']);

    return <ModelLight>[
      for (var i = 0; i < entries.length; i++)
        _lightFrom(entries[i], i, warnings),
    ];
  }

  /// `extensions.EXT_lights_image_based.lights`, each a prefiltered cube
  /// named by image indices, and the one the default scene names.
  ///
  /// **A light that cannot be read is kept as one with no levels** rather
  /// than dropped, since a scene names its light by index: a malformed
  /// entry dropped here would move the scene onto the next one. Its warning
  /// says why, and building an environment from it is refused by name.
  (List<ModelImageLight>, int?) _decodeImageLights(
    Map<String, Object?> json,
    int imageCount,
    List<String> warnings,
  ) {
    final extensions = json['extensions'];
    final block = extensions is Map
        ? extensions['EXT_lights_image_based']
        : null;
    if (block is! Map) return (const <ModelImageLight>[], null);
    final entries = _mapList(block['lights']);
    final lights = <ModelImageLight>[
      for (var i = 0; i < entries.length; i++)
        _imageLightFrom(entries[i], i, imageCount, warnings),
    ];

    final scenes = _mapList(json['scenes']);
    final sceneIndex = _asInt(json['scene']) ?? 0;
    int? named;
    if (sceneIndex >= 0 && sceneIndex < scenes.length) {
      final sceneExtensions = scenes[sceneIndex]['extensions'];
      final sceneBlock = sceneExtensions is Map
          ? sceneExtensions['EXT_lights_image_based']
          : null;
      final index = sceneBlock is Map ? _asInt(sceneBlock['light']) : null;
      if (index != null) {
        if (index >= 0 && index < lights.length) {
          named = index;
        } else {
          warnings.add(
            'scenes[$sceneIndex] names image-based light $index, which '
            'does not exist; the scene is lit without it.',
          );
        }
      }
    }
    return (lights, named);
  }

  ModelImageLight _imageLightFrom(
    Map<String, Object?> light,
    int index,
    int imageCount,
    List<String> warnings,
  ) {
    final name = light['name'];
    final size = _asInt(light['specularImageSize']) ?? 0;
    final levels = <List<int>>[];
    final rawLevels = light['specularImages'];
    if (rawLevels is List) {
      for (final rawLevel in rawLevels) {
        final faces = rawLevel is List
            ? <int?>[for (final face in rawLevel) _asInt(face)]
            : const <int?>[];
        if (faces.length != 6 ||
            faces.any((f) => f == null || f < 0 || f >= imageCount)) {
          warnings.add(
            'EXT_lights_image_based lights[$index] has a level that is not '
            'six image indices; its levels stop before it.',
          );
          break;
        }
        levels.add(<int>[for (final face in faces) face!]);
      }
    }
    if (levels.isEmpty || size < 1) {
      warnings.add(
        'EXT_lights_image_based lights[$index] has no usable specular '
        'images; it lights nothing.',
      );
    }
    final rotation = light['rotation'];
    final quaternion =
        rotation is List &&
            rotation.length == 4 &&
            rotation.every((v) => v is num)
        ? (Quaternion(
            (rotation[0] as num).toDouble(),
            (rotation[1] as num).toDouble(),
            (rotation[2] as num).toDouble(),
            (rotation[3] as num).toDouble(),
          )..normalize())
        : null;
    final coefficients = light['irradianceCoefficients'];
    return ModelImageLight(
      name: name is String ? name : null,
      specularImages: levels.isEmpty || size < 1 ? const <List<int>>[] : levels,
      specularImageSize: size,
      rotation: quaternion,
      intensity: _asDouble(light['intensity']) ?? 1.0,
      irradianceCoefficients: coefficients is List
          ? <List<double>>[
              for (final c in coefficients)
                if (c is List && c.length == 3 && c.every((v) => v is num))
                  <double>[for (final v in c) (v as num).toDouble()],
            ]
          : const <List<double>>[],
    );
  }

  ModelLight _lightFrom(
    Map<String, Object?> light,
    int index,
    List<String> warnings,
  ) {
    final typeName = light['type'];
    final type = switch (typeName) {
      'directional' => LightType.directional,
      'point' => LightType.point,
      'spot' => LightType.spot,
      _ => () {
        warnings.add(
          'lights[$index] has ${typeName == null ? 'no' : 'an unknown'} '
          'type${typeName is String ? ' "$typeName"' : ''}; treated as '
          'directional.',
        );
        return LightType.directional;
      }(),
    };

    final spot = light['spot'];
    final spotMap = spot is Map ? spot.cast<String, Object?>() : null;
    final name = light['name'];

    return ModelLight(
      type: type,
      name: name is String ? name : null,
      color: switch (_vec3(light['color'])) {
        final Vector3 c => LinearColor(c.x, c.y, c.z),
        null => LinearColor.white,
      },
      intensity: _asDouble(light['intensity']) ?? 1.0,
      range: _asDouble(light['range']),
      innerConeAngle: _asDouble(spotMap?['innerConeAngle']) ?? 0.0,
      outerConeAngle: _asDouble(spotMap?['outerConeAngle']),
    );
  }

  /// glTF's own `cameras` array, core rather than an extension.
  ///
  /// **Never drops an entry.** A node's own `camera` is an index into this
  /// list, so a malformed camera dropped here would shift every index past
  /// it onto the wrong camera rather than onto none — the same reason
  /// `_decodeMaterials` never drops a material. A camera this cannot make
  /// sense of becomes a default perspective one instead, named by the
  /// warning that explains why.
  List<ModelCamera> _decodeCameras(
    Map<String, Object?> json,
    List<String> warnings,
  ) {
    final entries = _mapList(json['cameras']);
    return <ModelCamera>[
      for (var i = 0; i < entries.length; i++)
        switch (_cameraFrom(entries[i], i, warnings)) {
          final camera => ModelCamera(
            projection: camera.projection,
            name: camera.name,
            extensionData: _extensionDataOf(entries[i]),
          ),
        },
    ];
  }

  static const ModelPerspectiveCamera _fallbackProjection =
      ModelPerspectiveCamera(fieldOfView: 0.8, znear: 0.1);

  ModelCamera _cameraFrom(
    Map<String, Object?> camera,
    int index,
    List<String> warnings,
  ) {
    final name = camera['name'];
    final type = camera['type'];

    if (type == 'perspective') {
      final perspective = camera['perspective'];
      final p = perspective is Map ? perspective.cast<String, Object?>() : null;
      final fieldOfView = _asDouble(p?['yfov']);
      final znear = _asDouble(p?['znear']);
      if (p == null || fieldOfView == null || znear == null) {
        warnings.add(
          'cameras[$index] is a perspective camera missing "perspective", '
          '"yfov" or "znear"; a default 45-degree camera was used instead.',
        );
        return ModelCamera(
          name: name is String ? name : null,
          projection: _fallbackProjection,
        );
      }
      return ModelCamera(
        name: name is String ? name : null,
        projection: ModelPerspectiveCamera(
          fieldOfView: fieldOfView,
          aspectRatio: _asDouble(p['aspectRatio']),
          znear: znear,
          zfar: _asDouble(p['zfar']),
        ),
      );
    }

    if (type == 'orthographic') {
      final orthographic = camera['orthographic'];
      final o = orthographic is Map
          ? orthographic.cast<String, Object?>()
          : null;
      final xmag = _asDouble(o?['xmag']);
      final ymag = _asDouble(o?['ymag']);
      final znear = _asDouble(o?['znear']);
      final zfar = _asDouble(o?['zfar']);
      if (o == null ||
          xmag == null ||
          ymag == null ||
          znear == null ||
          zfar == null) {
        warnings.add(
          'cameras[$index] is an orthographic camera missing '
          '"orthographic", "xmag", "ymag", "znear" or "zfar"; a default '
          '45-degree perspective camera was used instead.',
        );
        return ModelCamera(
          name: name is String ? name : null,
          projection: _fallbackProjection,
        );
      }
      return ModelCamera(
        name: name is String ? name : null,
        projection: ModelOrthographicCamera(
          xmag: xmag,
          ymag: ymag,
          znear: znear,
          zfar: zfar,
        ),
      );
    }

    warnings.add(
      'cameras[$index] has ${type == null ? 'no' : 'an unknown'} '
      'type${type is String ? ' "$type"' : ''}; a default 45-degree '
      'perspective camera was used instead.',
    );
    return ModelCamera(
      name: name is String ? name : null,
      projection: _fallbackProjection,
    );
  }
}
