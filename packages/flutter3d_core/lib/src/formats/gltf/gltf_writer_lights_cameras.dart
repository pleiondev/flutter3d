/// Turns `document.lights`/`document.cameras` into glTF's
/// `extensions.KHR_lights_punctual.lights` and core `cameras` arrays —
/// `fmt-28`'s own row, the write side of `gltf_loader_lights_cameras.dart`.
///
/// **A part of `gltf_writer.dart`**, for the same reason as every other
/// phase: `writeGlb()` reads the two lists this returns straight into its own
/// top-level `json` map.
part of 'gltf_writer.dart';

extension _GltfWriterLightsCameras on GltfWriter {
  /// `extensions.KHR_lights_punctual.lights`, the document-level array a
  /// node's own `extensions.KHR_lights_punctual.light` indexes into. Empty
  /// when [ModelDocument.lights] is, so `writeGlb()` omits the whole
  /// extension block rather than writing an empty one.
  List<Map<String, Object?>> _writeLights() {
    if (document.lights.isNotEmpty) {
      _extensionsUsed.add('KHR_lights_punctual');
    }
    return <Map<String, Object?>>[
      for (final light in document.lights) _lightJson(light),
    ];
  }

  Map<String, Object?> _lightJson(ModelLight light) => <String, Object?>{
    if (light.name != null) 'name': light.name,
    // The extension's words, spelled out: a rename of a value must not
    // change what the file says.
    'type': switch (light.type.base) {
      LightType.directional => 'directional',
      LightType.point => 'point',
      LightType.spot => 'spot',
      _ => throw ArgumentError.value(
        light.type,
        'light.type',
        'not a type KHR_lights_punctual can hold: it has no area light',
      ),
    },
    // Written whenever it differs from white, rather than always: white is
    // the spec's own default, so a file this writer produces stays as small
    // as one written by an authoring tool that also omits the default.
    if (light.color.r != 1.0 || light.color.g != 1.0 || light.color.b != 1.0)
      'color': <double>[light.color.r, light.color.g, light.color.b],
    if (light.intensity != 1.0) 'intensity': light.intensity,
    if (light.range != null) 'range': light.range,
    if (light.type == LightType.spot)
      'spot': <String, Object?>{
        if (light.innerConeAngle != 0.0) 'innerConeAngle': light.innerConeAngle,
        // math.pi / 4 is the spec default; written back exactly when the
        // decoded value came from an explicit key, same reasoning as color.
        if (light.outerConeAngle != math.pi / 4)
          'outerConeAngle': light.outerConeAngle,
      },
  };

  /// `extensions.EXT_lights_image_based.lights`, the write side of
  /// `_decodeImageLights`: each light's levels as the indices of the
  /// document's images, which [_writeImages] writes in the document's own
  /// order, so an index read is the index written.
  ///
  /// **A light with no levels is written as it is** rather than dropped:
  /// a scene names its light by index, and dropping one would move the
  /// scene onto the next. The reader warns about it again on the way back.
  List<Map<String, Object?>> _writeImageLights() {
    if (document.imageLights.isNotEmpty) {
      _extensionsUsed.add('EXT_lights_image_based');
    }
    return <Map<String, Object?>>[
      for (final light in document.imageLights) _imageLightJson(light),
    ];
  }

  Map<String, Object?> _imageLightJson(ModelImageLight light) {
    final q = light.rotation;
    final unturned = q.x == 0.0 && q.y == 0.0 && q.z == 0.0 && q.w == 1.0;
    return <String, Object?>{
      if (light.name != null) 'name': light.name,
      // Identity and one are the extension's defaults, left out as the
      // punctual lights leave out theirs.
      if (!unturned) 'rotation': <double>[q.x, q.y, q.z, q.w],
      if (light.intensity != 1.0) 'intensity': light.intensity,
      if (light.irradianceCoefficients.isNotEmpty)
        'irradianceCoefficients': <Object?>[
          for (final c in light.irradianceCoefficients) <double>[...c],
        ],
      'specularImageSize': light.specularImageSize,
      'specularImages': <Object?>[
        for (final level in light.specularImages) <int>[...level],
      ],
    };
  }

  /// glTF's own `cameras`, core rather than an extension.
  List<Map<String, Object?>> _writeCameras() => <Map<String, Object?>>[
    for (final camera in document.cameras) _cameraJson(camera),
  ];

  Map<String, Object?> _cameraJson(ModelCamera camera) =>
      switch (camera.projection) {
        final ModelPerspectiveCamera p => <String, Object?>{
          if (camera.name != null) 'name': camera.name,
          'type': 'perspective',
          'perspective': <String, Object?>{
            'yfov': p.fieldOfView,
            if (p.aspectRatio != null) 'aspectRatio': p.aspectRatio,
            'znear': p.znear,
            if (p.zfar != null) 'zfar': p.zfar,
          },
        },
        final ModelOrthographicCamera o => <String, Object?>{
          if (camera.name != null) 'name': camera.name,
          'type': 'orthographic',
          'orthographic': <String, Object?>{
            'xmag': o.xmag,
            'ymag': o.ymag,
            'znear': o.znear,
            'zfar': o.zfar,
          },
        },
        _ => throw UnsupportedError(
          'glTF has no camera type for ${camera.projection}',
        ),
      };
}
