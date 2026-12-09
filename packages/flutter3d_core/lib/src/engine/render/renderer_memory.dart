/// The account behind `Renderer.memoryReport` — `A5.24`.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **Walked, not tracked.** Nothing counts allocations as they happen: the
/// device is an interface four backends and an application's own may
/// implement, and a counter on it would be a member every one of them
/// owes. So the report asks what the renderer holds now — its targets, its
/// pool, its caches — and what the scene it is given draws: the meshes on
/// its nodes and the textures on their materials. A texture is counted
/// once, under the first category that finds it. What the backend caches
/// for itself it says through `DeviceCaches`, an extension it may publish
/// rather than a member every backend owes; a device without one adds no
/// line.
part of 'renderer.dart';

extension _MemoryAccount on Renderer {
  MemoryReport _buildMemoryReport(Scene? scene) {
    final seen = Set<Object>.identity();
    final entries = <MemoryEntry>[];

    void texture(MemoryCategory category, String label, TextureHandle? t) {
      if (t == null || !seen.add(t)) return;
      entries.add(
        MemoryEntry(
          category: category,
          label: label,
          count: 1,
          bytes: t.estimatedBytes,
        ),
      );
    }

    // Textures: what the scene's materials sample, the environment, and the
    // engine's own stand-ins.
    final meshes = <DrawableGeometry, String>{};
    if (scene != null) {
      texture(MemoryCategory.textures, 'environment', scene.environment);
      scene.root.traverse((SceneNode node) {
        if (node is! MeshNode) return;
        final material = node.material;
        final owner = material.name ?? node.name ?? 'unnamed material';
        texture(MemoryCategory.textures, '$owner.albedo', material.albedo);
        texture(MemoryCategory.textures, '$owner.normal', material.normal);
        texture(
          MemoryCategory.textures,
          '$owner.metallicRoughness',
          material.metallicRoughness,
        );
        texture(
          MemoryCategory.textures,
          '$owner.occlusion',
          material.occlusion,
        );
        texture(
          MemoryCategory.textures,
          '$owner.emissive',
          material.emissiveTexture,
        );
        texture(MemoryCategory.textures, '$owner.lightmap', material.lightmap);
        texture(MemoryCategory.textures, '$owner.coat', material.coatMap);
        texture(MemoryCategory.textures, '$owner.sheen', material.sheenMap);
        texture(
          MemoryCategory.textures,
          '$owner.coatNormal',
          material.coatNormalMap,
        );
        texture(
          MemoryCategory.textures,
          '$owner.anisotropy',
          material.anisotropyMap,
        );
        texture(
          MemoryCategory.textures,
          '$owner.specular',
          material.specularMap,
        );
        for (final MapEntry(:key, :value) in material.extraTextures.entries) {
          texture(MemoryCategory.textures, '$owner.$key', value);
        }
        if (node.mesh case final DrawableGeometry geometry) {
          meshes.putIfAbsent(geometry, () => node.name ?? 'unnamed mesh');
        }
      });
    }
    texture(MemoryCategory.textures, 'fallback albedo', _fallbackAlbedo);
    texture(MemoryCategory.textures, 'fallback normal', _fallbackNormal);
    texture(MemoryCategory.textures, 'fallback black', _fallbackBlack);
    texture(
      MemoryCategory.textures,
      'fallback environment',
      _fallbackEnvironment,
    );

    // Buffers: the CPU copies a mesh keeps beside its upload, for picking and
    // physics — the one buffer the renderer can see that is not a mesh's own
    // on the device.
    for (final MapEntry(key: geometry, value: label) in meshes.entries) {
      if (geometry case DeviceMesh(:final MeshData source)) {
        entries.add(
          MemoryEntry(
            category: MemoryCategory.buffers,
            label: '$label (kept on the CPU)',
            count: 1,
            bytes:
                source.vertexBytes.lengthInBytes + source.indices.lengthInBytes,
          ),
        );
      }
    }

    // Render targets: the renderer's own, then the pool's.
    const target = MemoryCategory.renderTargets;
    texture(target, 'hdrColor', _hdrColor);
    texture(target, 'hdrMsaa', _hdrMsaa);
    texture(target, 'reflectionColor', _reflectionColor);
    texture(target, 'surfaceColor', _surfaceColor);
    texture(target, 'albedoColor', _albedoColor);
    texture(target, 'surfaceMsaa', _surfaceMsaa);
    texture(target, 'depthStencil', _depthStencil);
    texture(target, 'depthStencilSingle', _depthStencilSingle);
    texture(target, 'multiviewColor', _multiviewColor);
    texture(target, 'multiviewDepth', _multiviewDepth);
    texture(target, 'multiviewColorMsaa', _multiviewColorMsaa);
    texture(target, 'wboitAccumulation', _wboitAccumulation);
    texture(target, 'wboitRevealage', _wboitRevealage);
    texture(target, 'wboitDepth', _wboitDepth);
    texture(target, 'shadow atlas', _shadowMap);
    texture(target, 'shadow atlas, static', _shadowMapStatic);
    texture(target, 'shadow atlas, static spare', _shadowMapStaticSpare);
    texture(target, 'shadow depth', _shadowDepth);
    texture(target, 'shadow moments', _shadowMoments);
    texture(target, 'shadow moments scratch', _shadowMomentsScratch);
    texture(target, 'point shadow cube', _cubeShadow);
    texture(target, 'point shadow cube, static', _cubeShadowStatic);
    texture(target, 'point shadow depth', _cubeShadowDepth);
    texture(target, 'irradiance atlas', _irradianceAtlas);
    texture(target, 'light list', _lightListTexture);
    texture(target, 'fog cells', _fogCells);
    for (var i = 0; i < _ldrFrames.length; i++) {
      texture(target, 'ldr frame $i', _ldrFrames[i]);
    }
    for (var i = 0; i < _history.length; i++) {
      texture(target, 'history $i', _history[i]);
    }
    for (final MapEntry(:key, :value) in _effectHistories.entries) {
      for (var i = 0; i < value.textures.length; i++) {
        texture(target, '${key.name} history $i', value.textures[i]);
      }
    }
    for (final MapEntry(:key, :value) in _probeStates.entries) {
      texture(target, 'probe ${key.name ?? 'unnamed'} capture', value.capture);
      texture(
        target,
        'probe ${key.name ?? 'unnamed'} filtered',
        value.filtered,
      );
      for (final MapEntry(key: pair, value: blend) in value.blends.entries) {
        texture(
          target,
          'probe ${key.name ?? 'unnamed'} blend '
          '${pair.second.name ?? 'unnamed'} ${pair.eighths}/8',
          blend.texture,
        );
      }
    }
    for (final MapEntry(:key, :value) in _planarStates.entries) {
      for (var i = 0; i < value.textures.length; i++) {
        texture(
          target,
          'reflector ${key.name ?? 'unnamed'} $i',
          value.textures[i],
        );
      }
    }
    entries
      ..add(
        MemoryEntry(
          category: target,
          label: 'transient pool, lent',
          count: targetPool.lentCount,
          bytes: targetPool.lentBytes,
        ),
      )
      ..add(
        MemoryEntry(
          category: target,
          label: 'transient pool, free',
          count: targetPool.pooledCount,
          bytes: targetPool.pooledBytes,
        ),
      );

    // Meshes: each upload once, however many nodes draw it.
    for (final MapEntry(key: geometry, value: label) in meshes.entries) {
      entries.add(
        MemoryEntry(
          category: MemoryCategory.meshes,
          label: label,
          count: 1,
          bytes:
              geometry.vertices.lengthInBytes + geometry.indices.lengthInBytes,
        ),
      );
    }

    // Shaders: counted.
    entries.addAll(<MemoryEntry>[
      MemoryEntry(
        category: MemoryCategory.shaders,
        label: 'fragment stages',
        count: _fragmentShaders.length,
      ),
      MemoryEntry(
        category: MemoryCategory.shaders,
        label: 'material vertex stages',
        count: _materialVertexShaders.length,
      ),
    ]);

    // Caches: what the renderer keeps to reuse, then what the device says it
    // keeps. Counted; weighed where the backend knows.
    const cache = MemoryCategory.caches;
    entries.addAll(<MemoryEntry>[
      MemoryEntry(
        category: cache,
        label: 'pipelines',
        count:
            _pipelineCache.length +
            _predrawPipelines.length +
            _fullscreenPipelines.length +
            (_debugLinePipeline == null ? 0 : 1),
      ),
      MemoryEntry(
        category: cache,
        label: 'anisotropic sampler variants',
        count: _anisotropicSamplers.length,
      ),
      if (_irradianceGpu case final gpu?)
        MemoryEntry(
          category: cache,
          label: 'irradiance field pipelines',
          count: gpu.atlas.pipelineCount,
        ),
      for (final line
          in device.extension<DeviceCaches>()?.lines ??
              const <DeviceCacheLine>[])
        MemoryEntry(
          category: cache,
          label: '${device.backendName} ${line.label}',
          count: line.count,
          bytes: line.bytes,
        ),
    ]);

    // What the bounded caches let go: counters, beside the lines, since none
    // of them is held any more.
    return MemoryReport(
      entries,
      counters: <String, int>{
        'anisotropicSamplersReleased': _samplersReleased,
        'captureImagesOverBudget': _captureImagesOverBudget,
      },
    );
  }
}
