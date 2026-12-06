/// Volumetric fog: a half-resolution march through the air and a depth-aware
/// pass that lays it over the scene — `S4`.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why. The
/// shaders are `post/volumetric_fog.frag` and
/// `post/volumetric_fog_upsample.frag`, which say what each step is for.
part of 'renderer.dart';

extension _FogPass on Renderer {
  /// Marches the air in front of [scene] at half its size and returns the
  /// scene seen through it.
  ///
  /// [shadow] is the directional map when the sun casts one, and null
  /// otherwise: the march then treats every point as lit by [radiance], which
  /// is nought when there is no directional light at all. The cells are the
  /// ones the scene pass left in [_fogCells], read only when it left any.
  ///
  /// [pointShadow] and [pointShadowStatic] are the cube atlas the lit draws
  /// read, null when the frame has none: a clustered light that owns a row of
  /// it is shadowed in the air as it is on the walls, one tap a step. White
  /// stands in for a missing one, which reads as nothing in the way.
  ///
  /// Reuses the shadow pass's matrices and splits, for the reason
  /// `_encodeLightShafts` does: a second derivation is a second thing to
  /// disagree with the map.
  TextureHandle _encodeVolumetricFog({
    required TextureHandle scene,
    required TextureHandle surface,
    required TextureHandle? shadow,
    required TextureHandle? pointShadow,
    required TextureHandle? pointShadowStatic,
    required TextureHandle? ao,
    required TextureHandle? contactShadow,
    required RenderSettings renderSettings,
    required VolumetricFogSettings settings,
    required CameraView view,
    required FrameResources resources,
    required int width,
    required int height,
    required vm.Vector3? toLight,
    required vm.Vector3? radiance,
    required List<FogVolumeNode> volumes,
  }) {
    developer.Timeline.startSync('Renderer.volumetricFog');
    // Half the scene's size, rounded up so an odd edge keeps its last
    // column. The format is the scene's: the in-scatter is HDR light.
    final half = resources.transient(
      RenderTargetDescriptor(
        width: math.max(1, (scene.width + 1) ~/ 2),
        height: math.max(1, (scene.height + 1) ~/ 2),
        format: scene.format,
      ),
    );
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );

    final aspect = height == 0 ? 1.0 : width / height;
    // Origin-adjusted and not depth-range adjusted, as the shafts' is.
    final viewProjection = toFramebufferOrigin(
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    );
    final inverse = vm.Matrix4.copy(viewProjection)..invert();
    final info = _volumeFogInfo;
    info.inverseViewProjection.setAll(0, inverse.storage);

    final eye = vm.Vector3.zero();
    view.camera.readViewOrigin(eye);
    info.camera
      ..[0] = eye.x
      ..[1] = eye.y
      ..[2] = eye.z
      ..[3] = math.max(settings.distance, 0.0);
    final forward = vm.Vector3.zero();
    view.camera.readForward(forward);
    info.forward
      ..[0] = forward.x
      ..[1] = forward.y
      ..[2] = forward.z
      ..[3] = settings.steps.clamp(0, 64).toDouble();

    final air = settings.color ?? LinearColor.white;
    final albedo = vm.Vector3(air.r, air.g, air.b);
    final sun = toLight ?? vm.Vector3(0.0, 1.0, 0.0);
    final sunLight = toLight == null || radiance == null
        ? vm.Vector3.zero()
        : radiance;
    info.sun
      ..[0] = sun.x
      ..[1] = sun.y
      ..[2] = sun.z
      ..[3] = settings.anisotropy.clamp(-0.95, 0.95);
    info.sunRadiance
      ..[0] = sunLight.x * albedo.x
      ..[1] = sunLight.y * albedo.y
      ..[2] = sunLight.z * albedo.z
      ..[3] = 0.0;

    // The cascades only with a map to read; a count of nought makes every
    // point lit, which is the unshadowed sun a caster-less scene has.
    info.shadowMatrix.setAll(0, _shadowMatrix.storage);
    info.shadowMatrixFar.setAll(0, _shadowMatrixFar.storage);
    info.shadowMatrixFarthest.setAll(0, _shadowMatrixFarthest.storage);
    info.cascades
      ..[0] = _shadowCascades[0]
      ..[1] = _shadowCascades[1]
      ..[2] = shadow == null ? 0.0 : _shadowCascades[2]
      ..[3] = 0.0;
    info.bias.setAll(0, _shadowCascadeBias);
    // `A2.8`: how the map stores its depth, in the lane the copy above
    // filled with a lit draw's see-through flag the fog never read.
    info.bias[3] = _shadowStorage;

    info.medium
      ..[0] = math.max(settings.density, 0.0)
      ..[1] = settings.heightFalloff
      ..[2] = settings.baseHeight
      ..[3] = 0.0;
    // The flag the march reads the cells by: set only when the scene pass
    // left some, so a view without `L6` never samples the stand-in.
    final cells = _fogCells;
    info.albedo
      ..[0] = albedo.x
      ..[1] = albedo.y
      ..[2] = albedo.z
      ..[3] = cells == null ? 0.0 : 1.0;
    final glow = settings.ambient ?? LinearColor.black;
    final ambient = vm.Vector3(glow.r, glow.g, glow.b);
    info.ambient
      ..[0] = ambient.x * albedo.x
      ..[1] = ambient.y * albedo.y
      ..[2] = ambient.z * albedo.z
      ..[3] = 0.0;

    // `L6`'s cells as the scene pass cut them, and where in the texture it
    // wrote them. Left as they are when there are none: the albedo's flag keeps
    // the shader from reading them.
    info.clusterViewProjection.setAll(0, _lightClusters.viewProjection.storage);
    info.clusterGrid
      ..[0] = LightClusters.tilesX.toDouble()
      ..[1] = LightClusters.tilesY.toDouble()
      ..[2] = LightClusters.slices.toDouble()
      ..[3] = 0.0;
    info.clusterDepth
      ..[0] = _lightClusters.near
      ..[1] = _lightClusters.sliceScale
      ..[2] = _clusterHeaderRow.toDouble()
      ..[3] = _clusterEntryRow.toDouble();
    // The atlas's frame-wide numbers; the slot table is left as the last draw
    // packed it, because the march reads each light's row from its list row.
    _writePointShadowParams(renderSettings);
    info.list
      ..[0] = 0.25
      ..[1] = cells == null ? 0.0 : 1.0 / math.max(_fogCellRows, 1)
      ..[2] = 0.0
      ..[3] = 0.0;

    // `F15`: the volumes, and the sun and ambient without the air's albedo
    // for the light a volume tints with its own. The count rides in the
    // sun's spare lane; nought leaves the march as it was.
    info.sunLight
      ..[0] = sunLight.x
      ..[1] = sunLight.y
      ..[2] = sunLight.z
      ..[3] = _writeFogVolumes(info, volumes).toDouble();
    info.ambientLight
      ..[0] = ambient.x
      ..[1] = ambient.y
      ..[2] = ambient.z
      ..[3] = 0.0;

    drawFullscreen(
      FullscreenDraw(
        target: half,
        fragment: _volumetricFogShader,
        textures: <String, TextureHandle>{
          'surface_texture': surface,
          'shadow_texture': shadow ?? fallbackBlack,
          'light_list_texture': cells ?? fallbackBlack,
          'blue_noise_texture': _blueNoise,
          'point_shadow_texture': pointShadow ?? fallbackAlbedo,
          'point_shadow_static_texture': pointShadowStatic ?? fallbackAlbedo,
        },
        uniforms: <String, Map<String, Float32List>>{
          info.name: info.members,
          _noiseInfo.name: _noiseInfo.members,
          _pointShadow.name: _pointShadow.members,
        },
        // Nearest on everything that holds numbers rather than colour: a
        // filtered depth at a silhouette stops the march at a depth nothing
        // stands at, and a filtered light row is a light nobody placed.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
          'light_list_texture': SamplerDescriptor.nearestClamp,
          'point_shadow_texture': Renderer._clampSampler,
          'point_shadow_static_texture': Renderer._clampSampler,
        },
      ),
    );

    // The occlusion and the contact shadow, on the surface and before the
    // air: the composite's terms, stand-ins and strengths, moved here so the
    // in-scatter is not darkened by the crease behind it. The composite is
    // told, and leaves them out.
    final occlusion = _occlusionOf(ao, renderSettings);
    final contact = _contactOf(contactShadow, renderSettings);
    _fogUpsampleInfo.size
      ..[0] = half.width.toDouble()
      ..[1] = half.height.toDouble()
      ..[2] = 1.0 / math.max(occlusion?.width ?? 1, 1)
      ..[3] = 1.0 / math.max(occlusion?.height ?? 1, 1);
    _fogUpsampleInfo.occlusion
      ..[0] = occlusion == null ? 0.0 : renderSettings.ambientOcclusion.strength
      ..[1] = contact == null
          ? 0.0
          : renderSettings.contactShadows.strength.clamp(0.0, 1.0)
      ..[2] =
          occlusion != null &&
              renderSettings.ambientOcclusion.method ==
                  AmbientOcclusionMethod.ssil
          ? 1.0
          : 0.0
      ..[3] = 0.0;
    _occlusionBeforeFog = true;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _volumetricFogUpsampleShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'fog_texture': half,
          'surface_texture': surface,
          'ao_texture': occlusion ?? fallbackAlbedo,
          'contact_shadow_texture': contact ?? fallbackAlbedo,
        },
        uniforms: <String, Map<String, Float32List>>{
          _fogUpsampleInfo.name: _fogUpsampleInfo.members,
        },
        // The fog texels are weighed by hand, four of them at their centres,
        // so each is read as it is; a filtered read would blend across the
        // very edge the weights are there to respect.
        samplers: const <String, SamplerDescriptor>{
          'fog_texture': SamplerDescriptor.nearestClamp,
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
    return target;
  }

  /// Writes the first [FogVolumeNode.maxDrawn] of [volumes] that draw into
  /// [info]'s volume rows and returns how many it wrote.
  ///
  /// Each as the march reads it: the inverse of its scene matrix, scaled so
  /// the node's unit cube is the shader's cube from minus one to one, as
  /// three rows; its albedo and σ; its shape and edge. A volume whose matrix
  /// cannot be inverted (scaled to nothing) is skipped, as one with no
  /// density is. Those that would have drawn past the first
  /// [FogVolumeNode.maxDrawn] are reported as [ResourceOverflow.fogVolumes].
  int _writeFogVolumes(VolumeFogInfoBlock info, List<FogVolumeNode> volumes) {
    final toLocal = vm.Matrix4.zero();
    var written = 0;
    var left = 0;
    for (final volume in volumes) {
      if (!Renderer._drawsFogVolume(volume)) continue;
      if (written == FogVolumeNode.maxDrawn) {
        left++;
        continue;
      }
      // Scene to the node's local space, then doubled: its cube from minus
      // a half to a half becomes the shader's from minus one to one.
      if (toLocal.copyInverse(volume.sceneMatrix) == 0.0) continue;
      final m = toLocal.storage;
      for (var row = 0; row < 3; row++) {
        final at = (written * 3 + row) * 4;
        info.volumeRows
          ..[at] = 2.0 * m[row]
          ..[at + 1] = 2.0 * m[4 + row]
          ..[at + 2] = 2.0 * m[8 + row]
          ..[at + 3] = 2.0 * m[12 + row];
      }
      final color = volume.color;
      info.volumeMedium
        ..[written * 4] = color.r
        ..[written * 4 + 1] = color.g
        ..[written * 4 + 2] = color.b
        ..[written * 4 + 3] = volume.density;
      info.volumeShape
        ..[written * 4] = volume.shape.code.toDouble()
        ..[written * 4 + 1] = volume.edge.clamp(0.0, 1.0)
        ..[written * 4 + 2] = 0.0
        ..[written * 4 + 3] = 0.0;
      written++;
    }
    if (left > 0) {
      reportOverflow(
        ResourceOverflow(
          resource: ResourceOverflow.fogVolumes,
          capacity: FogVolumeNode.maxDrawn,
          dropped: left,
        ),
      );
    }
    return written;
  }

  /// Lays [fog]'s colour over the sky's pixels of [scene] by its
  /// `FogSettings.skyBlend` — `post/fog_sky.frag` — and returns the result,
  /// or null where the bundle predates the stage.
  TextureHandle? _encodeFogSky({
    required TextureHandle scene,
    required TextureHandle surface,
    required FogSettings fog,
    required CameraView view,
    required FrameResources resources,
    required int width,
    required int height,
  }) {
    final fragment = shaders['FogSky'];
    if (fragment == null) return null;
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );
    final aspect = height == 0 ? 1.0 : width / height;
    // Origin-adjusted, as every pass that turns a pixel into a ray takes it.
    final inverse = toFramebufferOrigin(
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    )..invert();
    _fogSkyMatrix.setAll(0, inverse.storage);
    final colour = fog.resolvedColor;
    _fogSkyColour
      ..[0] = colour.r
      ..[1] = colour.g
      ..[2] = colour.b
      ..[3] = fog.skyBlend.clamp(0.0, 1.0);
    // The sun the lit surfaces are lit by, towards which the fog scatters
    // forwards; straight up with none, which a strength of nought ignores.
    final toSun =
        Renderer._toLightIn(
          _frameLights,
          Renderer._directionalIndexIn(_frameLights),
        ) ??
        vm.Vector3(0.0, 1.0, 0.0);
    _fogSkySun
      ..[0] = toSun.x
      ..[1] = toSun.y
      ..[2] = toSun.z
      ..[3] = math.max(fog.sunInScatter, 0.0);
    _fogSkyLook[0] = fog.skyColorInfluence.clamp(0.0, 1.0);
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: fragment,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'surface_texture': surface,
        },
        uniforms: <String, Map<String, Float32List>>{
          'FogSkyInfo': <String, Float32List>{
            'inverse_view_projection': _fogSkyMatrix,
            'fog': _fogSkyColour,
            'sun': _fogSkySun,
            'look': _fogSkyLook,
          },
        },
        // Nearest on the surface buffer, as every reader of it takes: a
        // filtered depth at a silhouette is neither sky nor surface.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    return target;
  }

}
