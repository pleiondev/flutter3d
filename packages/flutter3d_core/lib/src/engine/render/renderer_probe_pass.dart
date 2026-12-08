// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Reflection probes: the scene captured into a cube from a point, and the
/// cube convolved into a roughness chain on the device.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
/// The capture draws every mesh through `_encodeNode`, which is the whole
/// argument for it living here: a probe's picture is the world's picture, with
/// the same materials, lights and shadows, seen from somewhere else.
///
/// Two cubes per probe and not one. The capture holds the six views at their
/// base level; the filtered cube holds the chain the lit shaders read, mirror
/// at the top and irradiance at the bottom. Filtering from one texture into
/// another level of *itself* is a read and a write of the same image in one
/// pass, which one backend forbids outright and another orders wrongly, so the
/// convolution reads the capture and writes the chain, six faces a level.
part of 'renderer.dart';

/// What the renderer holds for one probe between frames.
final class _ProbeState {
  _ProbeState({
    required this.capture,
    required this.filtered,
    required this.faceSize,
    required this.levels,
  });

  /// The six views, base level only. Sampled by the prefilter and nothing else.
  final TextureHandle capture;

  /// The chain the lit shaders sample: [levels] levels below the base.
  final TextureHandle filtered;

  final int faceSize;
  final int levels;

  /// Whether all six faces have been drawn at least once. A cube with faces
  /// nobody has drawn holds whatever the allocation held, and a probe that
  /// rolls one face a frame has to start from a whole one.
  bool whole = false;

  /// The face the rolling refresh draws next.
  int nextFace = 0;

  /// The probe generation the kept faces were drawn at, so `invalidate()`
  /// redraws them once and only once.
  int generation = -1;

  /// Bumped each time [filtered] is filtered again, so a blend made from it
  /// knows to mix again.
  int revision = 0;

  /// The blends this probe leads — `F1`: this probe mixed with another at a
  /// share, each a cube of its own, kept while some mesh stands where they
  /// apply. See `_blendProbes`.
  final Map<_ProbeBlendKey, _ProbeBlend> blends =
      <_ProbeBlendKey, _ProbeBlend>{};
}

/// Two boxed probes and the second's share in eighths: one blended cube.
///
/// Eighths, because a share that followed every mesh's exact place would
/// be a cube per mesh; the second's share never passes a half, since it is
/// the probe with less weight, so a pair makes at most four.
final class _ProbeBlendKey {
  const _ProbeBlendKey(this.first, this.second, this.eighths);

  final ReflectionProbeNode first;
  final ReflectionProbeNode second;
  final int eighths;

  /// The second probe's share, nought to a half.
  double get share => eighths / 8.0;

  @override
  bool operator ==(Object other) =>
      other is _ProbeBlendKey &&
      identical(other.first, first) &&
      identical(other.second, second) &&
      other.eighths == eighths;

  @override
  int get hashCode =>
      Object.hash(identityHashCode(first), identityHashCode(second), eighths);
}

/// One blended cube and what it was mixed from.
final class _ProbeBlend {
  _ProbeBlend(this.texture);

  /// The mix, as many levels as both chains.
  final TextureHandle texture;

  /// The two chains' [_ProbeState.revision]s it was mixed at; minus one
  /// before the first mix.
  int firstRevision = -1;
  int secondRevision = -1;

  /// How many blend passes in a row nothing asked for it; retired past a
  /// few, so a mesh that walked through a doorway does not leave a cube
  /// behind for every eighth it crossed.
  int idle = 0;
}

/// One probe as a draw chooses between them: where it is, how far it reaches,
/// and what to bind.
final class _ProbeBinding {
  const _ProbeBinding({
    required this.position,
    required this.radius,
    required this.intensity,
    required this.texture,
    required this.levels,
    this.node,
    this.boxCenter,
    this.boxHalf,
    this.boxTurn = 0.0,
  });

  /// The binding of [node], with its box read off it in scene space where
  /// it has one.
  factory _ProbeBinding.of(
    ReflectionProbeNode node, {
    required TextureHandle texture,
    required int levels,
  }) {
    final position = node.readScenePosition();
    final box = node.box;
    if (box == null) {
      return _ProbeBinding(
        position: position,
        radius: node.radius,
        intensity: node.intensity,
        texture: texture,
        levels: levels,
        node: node,
      );
    }
    final turn = node.boxTurn;
    final c = math.cos(turn);
    final s = math.sin(turn);
    return _ProbeBinding(
      position: position,
      radius: node.radius,
      intensity: node.intensity,
      texture: texture,
      levels: levels,
      node: node,
      boxCenter: vm.Vector3(
        position.x + c * box.center.x + s * box.center.z,
        position.y + box.center.y,
        position.z - s * box.center.x + c * box.center.z,
      ),
      boxHalf: box.size * 0.5,
      boxTurn: turn,
    );
  }

  final vm.Vector3 position;

  /// The probe this binds, or null for one made up of others.
  final ReflectionProbeNode? node;

  /// The box's centre in scene space, or null for a probe without a box.
  final vm.Vector3? boxCenter;

  /// Half the box's size along its own axes, in metres; null with
  /// [boxCenter].
  final vm.Vector3? boxHalf;

  /// The box's turn about +Y, in radians.
  final double boxTurn;

  /// In metres.
  final double radius;

  /// What the draw's ambient strength becomes while this probe is bound —
  /// see `ReflectionProbeNode.intensity`.
  /// A unitless ratio.
  final double intensity;
  final TextureHandle texture;
  final int levels;
}

/// The probes a scene draw may reflect, as the frame answered for them.
///
/// The counterpart of [SceneShadows]: built by the node that declared the
/// reads, out of the frame's resources, and handed down to the mesh encoder so
/// which probe a draw gets is a decision made at the call site. A capture pass
/// hands [none] down — a probe drawn into another probe would sample a cube
/// that may not have been filled yet, and the first iteration does not chase
/// its own tail.
final class _SceneProbes {
  const _SceneProbes(
    this.bindings, [
    this.blended = const <_ProbeBlendKey, _ProbeBinding>{},
  ]);

  static const _SceneProbes none = _SceneProbes(<_ProbeBinding>[]);

  final List<_ProbeBinding> bindings;

  /// The blended cubes this frame made, by pair and share — `F1`. A mesh
  /// whose blend is missing here (the device has no `ProbeBlend` stage, or
  /// the two chains differ in shape) takes the first probe alone.
  final Map<_ProbeBlendKey, _ProbeBinding> blended;

  /// The boxed probes that hold [at]: the one with the most weight there,
  /// the smaller box between two that both hold it fully; and, where that
  /// one is inside its blend band and another box holds [at] too, the next
  /// with the key of their blend. Null when no box holds [at].
  (_ProbeBinding, _ProbeBlendKey?)? boxedAt(vm.Vector3 at) {
    _ProbeBinding? first;
    _ProbeBinding? second;
    var firstWeight = 0.0;
    var secondWeight = 0.0;
    var firstVolume = double.infinity;
    var secondVolume = double.infinity;
    for (final probe in bindings) {
      final node = probe.node;
      final box = node?.box;
      if (node == null || box == null) continue;
      final weight = node.boxWeightAt(at)!;
      if (weight <= 0.0) continue;
      final volume = box.volume;
      if (weight > firstWeight ||
          (weight == firstWeight && volume < firstVolume)) {
        second = first;
        secondWeight = firstWeight;
        secondVolume = firstVolume;
        first = probe;
        firstWeight = weight;
        firstVolume = volume;
      } else if (weight > secondWeight ||
          (weight == secondWeight && volume < secondVolume)) {
        second = probe;
        secondWeight = weight;
        secondVolume = volume;
      }
    }
    if (first == null) return null;
    if (firstWeight >= 1.0 || second == null) return (first, null);
    final eighths = (secondWeight / (firstWeight + secondWeight) * 8.0).round();
    if (eighths <= 0) return (first, null);
    return (first, _ProbeBlendKey(first.node!, second.node!, eighths));
  }

  /// The probe a draw centred at [at] reads, or null for the scene's
  /// environment.
  ///
  /// **A box that holds [at] first** (`F1`): the boxed probe with the most
  /// weight there, the smaller box between two that both hold it fully, so
  /// an alcove wins over the hall it opens off. Otherwise the nearest probe
  /// with no box whose radius reaches [at]: one probe per object, chosen
  /// where the object is, which is what a car and a mirror ball both want.
  _ProbeBinding? nearest(vm.Vector3 at) {
    if (boxedAt(at) case (final first, final key)) {
      return key == null ? first : blended[key] ?? first;
    }

    _ProbeBinding? best;
    var bestDistance = double.infinity;
    for (final probe in bindings) {
      if (probe.boxCenter != null) continue;
      final distance = probe.position.distanceToSquared(at);
      if (probe.radius > 0.0 && distance > probe.radius * probe.radius) {
        continue;
      }
      if (distance < bestDistance) {
        bestDistance = distance;
        best = probe;
      }
    }
    return best;
  }
}

extension _ProbePasses on Renderer {
  /// The state for [probe], allocated the first time it is seen.
  ///
  /// **Allocated once and never re-shaped.** `ReflectionProbeNode.faceSize`
  /// and `.levels` are final and this map is keyed by the node, so a state's
  /// shape cannot go out of date with the probe it belongs to; a probe that
  /// wants a different face size is a different probe. A branch here that
  /// compared the two and released a pair of cubes on a mismatch would be
  /// unreachable, and an unreachable branch that frees textures is worse than
  /// no branch at all — no test can reach it and nothing keeps it honest.
  /// Cubes go back through [_retireProbesNotIn], when the probe leaves.
  _ProbeState _probeStateFor(ReflectionProbeNode probe) =>
      _probeStates[probe] ??= _newProbeState(probe);

  /// [probes] with the blended cubes [scene]'s meshes ask for this frame —
  /// `F1`'s blend volumes.
  ///
  /// Each visible mesh standing in two boxes' bands asks for its pair at
  /// its share in eighths; a cube per pair and share is kept on the leading
  /// probe's state, mixed again only when either chain was filtered since,
  /// and retired once nothing has asked for it for a few frames. Run before
  /// the scene's pass begins, since mixing is passes of its own.
  ///
  /// Without the `ProbeBlend` stage, or for two chains of different shapes,
  /// no cube is made and those meshes take the leading probe alone.
  _SceneProbes _blendProbes(_SceneProbes probes, Scene scene) {
    final boxed = probes.bindings.where((p) => p.boxCenter != null).length;
    final shader = shaders['ProbeBlend'];
    final blended = <_ProbeBlendKey, _ProbeBinding>{};
    if (boxed >= 2 && shader != null) {
      for (final node in scene.meshes) {
        if (!node.isVisibleInHierarchy) continue;
        if (probes.boxedAt(node.sceneBoundsCenter) case (
          final first,
          final _ProbeBlendKey key,
        ) when !blended.containsKey(key)) {
          final second = probes.bindings.firstWhere(
            (p) => identical(p.node, key.second),
          );
          final binding = _mixedBinding(key, first, second, shader);
          if (binding != null) blended[key] = binding;
        }
      }
    }
    for (final state in _probeStates.values) {
      state.blends.removeWhere((key, blend) {
        if (blended.containsKey(key)) {
          blend.idle = 0;
          return false;
        }
        if (++blend.idle <= _kProbeBlendIdleFrames) return false;
        _destroyAfterFrame(blend.texture);
        return true;
      });
    }
    return blended.isEmpty ? probes : _SceneProbes(probes.bindings, blended);
  }

  /// The binding of [key]'s blend of [first] and [second], its cube mixed
  /// again where either chain changed since; null when the two chains
  /// differ in face size or levels and cannot be mixed level for level.
  _ProbeBinding? _mixedBinding(
    _ProbeBlendKey key,
    _ProbeBinding first,
    _ProbeBinding second,
    ShaderHandle shader,
  ) {
    final a = _probeStates[key.first];
    final b = _probeStates[key.second];
    if (a == null ||
        b == null ||
        a.faceSize != b.faceSize ||
        a.levels != b.levels) {
      return null;
    }
    final blend = a.blends[key] ??= _ProbeBlend(
      device.createCubeRenderTarget(
        size: a.faceSize,
        format: hdrFormat,
        mipLevels: a.levels + 1,
      ),
    );
    if (blend.firstRevision != a.revision ||
        blend.secondRevision != b.revision) {
      _mixProbes(blend.texture, first.texture, second.texture, a, key.share);
      blend
        ..firstRevision = a.revision
        ..secondRevision = b.revision;
    }
    final share = key.share;
    vm.Vector3 mix(vm.Vector3 x, vm.Vector3 y) => x + (y - x) * share;
    return _ProbeBinding(
      position: mix(first.position, second.position),
      radius: 0.0,
      intensity: first.intensity + (second.intensity - first.intensity) * share,
      texture: blend.texture,
      levels: a.levels,
      boxCenter: mix(first.boxCenter!, second.boxCenter!),
      boxHalf: mix(first.boxHalf!, second.boxHalf!),
      // A turn is not mixed: two rooms side by side are turned alike, and
      // half of two different turns is neither room's.
      boxTurn: first.boxTurn,
    );
  }

  /// Writes every face of every level of [target] as [first] and [second]
  /// mixed at [share] of the second, through the `ProbeBlend` stage.
  void _mixProbes(
    TextureHandle target,
    TextureHandle first,
    TextureHandle second,
    _ProbeState shape,
    double share,
  ) {
    final shader = shaders['ProbeBlend']!;
    final pipeline = _probeBlendPipeline ??= device.createPipelineFrom(
      PipelineDescriptor(vertex: _fullscreenVertexShader, fragment: shader),
    );
    final info = _probeBlendInfo;
    for (var level = 0; level <= shape.levels; level++) {
      final side = math.max(1, shape.faceSize >> level);
      final rect = ScreenRect(width: side, height: side);
      info.params
        ..[1] = level.toDouble()
        ..[2] = share
        ..[3] = 0.0;
      for (var face = 0; face < 6; face++) {
        info.params[0] = face.toDouble();
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            label: _passLabel,
            colors: <ColorTarget>[
              ColorTarget(
                texture: target,
                face: face,
                mipLevel: level,
                loadAction: LoadAction.dontCare,
              ),
            ],
          ),
        );
        pass.setState(
          Renderer._kFullscreenState.copyWith(
            viewport: PassViewport.ofRect(rect),
            scissor: rect,
          ),
        );
        pass.bindPipeline(pipeline);
        pass.bindVertexBuffer(_fullscreenTriangle, 3);
        pass.bindIndexBuffer(_identityIndices(3), IndexType.int16, 3);
        pass.bindTexture(
          shader,
          'first_texture',
          first,
          sampler: Renderer._clampSampler,
        );
        pass.bindTexture(
          shader,
          'second_texture',
          second,
          sampler: Renderer._clampSampler,
        );
        pass.bindBlock(shader, info);
        pass.draw();
        pass.submit();
      }
    }
  }

  /// Writes [probe]'s box into `FragInfo`'s three probe members — `F1`:
  /// the capture point and the flag, the box's centre and turn, its half
  /// size. A draw with no probe, or a probe with no box, writes the flag
  /// nought and the stage reads the cube by direction alone.
  void _writeProbeBox(_ProbeBinding? probe) {
    final position = _fragInfo.probePosition;
    final center = probe?.boxCenter;
    final half = probe?.boxHalf;
    if (probe == null || center == null || half == null) {
      position[3] = 0.0;
      return;
    }
    position
      ..[0] = probe.position.x
      ..[1] = probe.position.y
      ..[2] = probe.position.z
      ..[3] = 1.0;
    _fragInfo.probeBoxCenter
      ..[0] = center.x
      ..[1] = center.y
      ..[2] = center.z
      ..[3] = probe.boxTurn;
    _fragInfo.probeBoxHalf
      ..[0] = half.x
      ..[1] = half.y
      ..[2] = half.z
      ..[3] = 0.0;
  }

  /// Two cubes for a probe seen for the first time: the six views and the
  /// chain filtered out of them.
  ///
  /// Levels are clamped to what every backend allocates for `faceSize` — the
  /// chain flutter_gpu will hold stops one short of one-by-one, and a shader
  /// told the chain is longer than the texture reads past its last level.
  _ProbeState _newProbeState(ReflectionProbeNode probe) {
    final levels = math.min(
      probe.levels,
      math.max(1, probe.faceSize.bitLength - 2),
    );
    final capture = device.createCubeRenderTarget(
      size: probe.faceSize,
      format: hdrFormat,
    );
    final filtered = device.createCubeRenderTarget(
      size: probe.faceSize,
      format: hdrFormat,
      mipLevels: levels + 1,
    );
    return _ProbeState(
      capture: capture,
      filtered: filtered,
      faceSize: probe.faceSize,
      levels: levels,
    );
  }

  /// Grants this frame's one whole-cube capture, or refuses it.
  ///
  /// **A level puts a probe in every room, and they are all first seen on the
  /// same frame.** The crypt has four and the vaults five; six views of the
  /// whole level each — drawn before the visibility culler is allowed to hide
  /// anything, because `LoadedLevel.cull` waits for the probes — is twenty-four
  /// or thirty encodes of everything plus a hundred and fifty filter passes,
  /// all inside the frame the level appears on. That is a stall a player reads
  /// as the level hanging, and it lands on the load, which is exactly where a
  /// game can least afford one.
  ///
  /// So a whole cube is rationed to one probe a frame and the rest wait their
  /// turn: a level's probes stand after as many frames as it has rooms with
  /// one, and what that costs is those extra frames drawn without culling,
  /// which is the cheap side of the trade. A rolling probe's single face is
  /// **not** rationed — it is one view, it is due every frame, and a car whose
  /// turn came round every fifth frame would reflect a track half a second
  /// old.
  ///
  /// **Except while [Renderer.warmUp] draws.** Rationed, the captures land on
  /// the first frames of play instead, each paying a whole cube and drawn
  /// without culling: the pacing run measured the crypt's three waiting
  /// probes as its first three frames, each over a hundred milliseconds. A
  /// loading screen is the one place nobody is waiting on a frame, so every
  /// probe captures there.
  bool _claimWholeProbeCapture() {
    if (_warmingUp) return true;
    if (_wholeProbeCaptured) return false;
    _wholeProbeCaptured = true;
    return true;
  }

  /// Lets go of every probe that is no longer in [scene].
  ///
  /// A probe removed from a scene is two cubes nobody will sample again, and
  /// on the backend where dropping a handle frees nothing they would sit in
  /// the driver until the renderer went.
  void _retireProbesNotIn(Scene scene) {
    if (_probeStates.isEmpty) return;
    final live = scene.probes.toSet();
    _probeStates.removeWhere((probe, state) {
      if (live.contains(probe)) return false;
      _destroyAfterFrame(state.capture);
      _destroyAfterFrame(state.filtered);
      for (final blend in state.blends.values) {
        _destroyAfterFrame(blend.texture);
      }
      return true;
    });
    // A blend another probe leads with a probe that left is a mix of a cube
    // nobody draws into any more.
    for (final state in _probeStates.values) {
      state.blends.removeWhere((key, blend) {
        if (live.contains(key.second)) return false;
        _destroyAfterFrame(blend.texture);
        return true;
      });
    }
  }

  /// Draws [scene] from [probe]'s position into [face] of its capture cube.
  ///
  /// Every mesh the world would draw, minus the probe's own exclusions, with
  /// the frame's lights and shadows and the sky behind them. Opaque first and
  /// blended last, the order the scene pass keeps, and no contributors: a
  /// particle system reflected in a car door is a thing to want later.
  void _captureProbeFace({
    required FrameResources resources,
    required Scene scene,
    required ReflectionProbeNode probe,
    required _ProbeState state,
    required int face,
    required RenderSettings settings,
    required SceneShadows shadows,
    required FramePassState passState,
    required LinearColor clearColor,
  }) => _captureCubeFace(
    resources: resources,
    scene: scene,
    position: probe.readScenePosition(_probePosition),
    near: probe.near,
    far: probe.far,
    excluded: probe.excluded,
    color: state.capture,
    size: state.faceSize,
    face: face,
    settings: settings,
    shadows: shadows,
    passState: passState,
    clearColor: clearColor,
  );

  /// Draws [scene] from [position] into [face] of the cube [color], [size]
  /// texels a side — and, when [surface] is given, the surface buffer into
  /// the same face of that cube as the second attachment: the normal and the
  /// depth along the face's axis, which the irradiance field's update reads
  /// distances from (`L4`).
  void _captureCubeFace({
    required FrameResources resources,
    required Scene scene,
    required vm.Vector3 position,
    required double near,
    required double far,
    required Set<SceneNode> excluded,
    required TextureHandle color,
    TextureHandle? surface,
    required int size,
    required int face,
    required RenderSettings settings,
    required SceneShadows shadows,
    required FramePassState passState,
    required LinearColor clearColor,
  }) {
    final depth = resources.transient(
      RenderTargetDescriptor(
        width: size,
        height: size,
        format: device.defaultDepthStencilFormat,
        storageMode: StorageMode.deviceTransient,
      ),
    );

    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        label: _passLabel,
        colors: <ColorTarget>[
          ColorTarget(
            texture: color,
            face: face,
            clearValue: ClearColor.fromLinear(clearColor),
          ),
          if (surface != null)
            ColorTarget(
              texture: surface,
              face: face,
              clearValue: ClearColor.transparentBlack,
            ),
        ],
        depth: DepthTarget(texture: depth),
      ),
    );
    // A cube face is square, so its rows are its size.
    _targetOrigin[0] = device.framebufferOrigin == FramebufferOrigin.bottomLeft
        ? size.toDouble()
        : 0.0;
    // A probe captures light for the materials to reflect; a debug view
    // baked into it would outlive the frame that asked for one.
    _suppressDebugViews();

    final rect = ScreenRect(width: size, height: size);
    _drawingView(rect);
    pass.setState(
      Renderer._kSceneViewState.copyWith(
        viewport: PassViewport.ofRect(rect),
        scissor: rect,
        polygonMode: PolygonMode.fill,
      ),
    );
    // A fresh pass has nothing bound, whatever the tracker remembers from the
    // pass before it; and the scene pass after this one trusts the tracker
    // too, so it is reset on both sides.
    passState
      ..depthCompare = CompareFunction.less
      ..invalidatePipeline();

    final origin = device.framebufferOrigin;
    final viewProjection = probeFaceViewProjection(
      face,
      position,
      near: near,
      far: far,
      origin: origin,
      depthRange: device.depthRange,
    );
    // Whether that view reverses the winding — a mirror on one origin, a half
    // turn on the other. See `probeFaceIsMirrored`.
    final mirrored = probeFaceIsMirrored(origin);
    _cameraData[0] = position.x;
    _cameraData[1] = position.y;
    _cameraData[2] = position.z;
    // Out of the matrix: a probe face is a view that belongs to no node, and
    // its axis changes with the face.
    viewAxisOf(viewProjection, _forward);
    _forwardData[0] = _forward.x;
    _forwardData[1] = _forward.y;
    _forwardData[2] = _forward.z;
    // A probe's faces are perspective, whatever the camera that asked is.
    _fogInfo.projection[0] = 0.0;

    void encodeHalf({required bool blended}) {
      for (final node in scene.meshes) {
        if (!node.isVisibleInHierarchy || !node.shadowCasting.drawsColor) {
          continue;
        }
        if (node.drawsTransparent != blended) continue;
        if (excluded.contains(node)) continue;
        final mesh = node.mesh;
        if (mesh is! DrawableGeometry || mesh.indexCount == 0) continue;
        _encodeNode(
          encoder: pass,
          node: node,
          scene: scene,
          settings: settings,
          viewProjection: viewProjection,
          shadows: shadows,
          lights: _frameLights,
          shadowSlots: _shadowSlots,
          state: passState,
          mirrored: mirrored,
        );
      }
    }

    encodeHalf(blended: false);
    _encodeSky(
      pass: pass,
      settings: settings,
      viewProjection: viewProjection,
      state: passState,
      scene: scene,
    );
    encodeHalf(blended: true);

    pass.submit();
    passState.invalidatePipeline();
  }

  /// Convolves [state]'s capture into every level of its filtered cube.
  ///
  /// Six faces times the levels plus the base, each a full-screen pass into
  /// one face of one level: the base is a one-tap copy and every level below
  /// it a lobe that widens with the roughness `level / levels` — the ramp the
  /// lit shaders' `roughness * levels` assumes, and the one
  /// `EnvironmentMap.prefilter` builds on the host.
  void _prefilterProbe(_ProbeState state) {
    state.revision++;
    final shader = shaders['ProbePrefilter'];
    if (shader == null) {
      throw StateError(
        'the scene holds a ReflectionProbeNode but the bundle has no '
        '"ProbePrefilter" entry. Rebuild the backend\'s shader bundle — for '
        'the web backend that means re-running tool/generate_shaders.dart.',
      );
    }
    final pipeline = _probePrefilterPipeline ??= device.createPipelineFrom(
      PipelineDescriptor(vertex: _fullscreenVertexShader, fragment: shader),
    );

    for (var level = 0; level <= state.levels; level++) {
      final side = math.max(1, state.faceSize >> level);
      final rect = ScreenRect(width: side, height: side);
      _probeParams[1] = level / state.levels;
      _probeParams[2] = 0.0;
      _probeParams[3] = level == 0 ? 1.0 : _kProbeTaps.toDouble();
      for (var face = 0; face < 6; face++) {
        _probeParams[0] = face.toDouble();
        final pass = device.beginRenderPass(
          RenderPassDescriptor(
            label: _passLabel,
            colors: <ColorTarget>[
              ColorTarget(
                texture: state.filtered,
                face: face,
                mipLevel: level,
                loadAction: LoadAction.dontCare,
              ),
            ],
          ),
        );
        pass.setState(
          Renderer._kFullscreenState.copyWith(
            viewport: PassViewport.ofRect(rect),
            scissor: rect,
          ),
        );
        pass.bindPipeline(pipeline);
        pass.bindVertexBuffer(_fullscreenTriangle, 3);
        pass.bindIndexBuffer(_identityIndices(3), IndexType.int16, 3);
        pass.bindTexture(
          shader,
          'capture_texture',
          state.capture,
          sampler: Renderer._clampSampler,
        );
        pass.bindBlock(shader, _probeInfo);
        pass.draw();
        pass.submit();
      }
    }
  }

  /// Taps per texel below the mirror level.
  ///
  /// Sixty-four is what the host-side prefilter takes, and the two agree on
  /// the number so a level built either way is the same lobe sampled the same
  /// way. At a face of sixty-four the whole chain is thirty small passes.
  static const int _kProbeTaps = 64;

  /// Blend passes a blended cube may go unasked before it is let go: a few,
  /// so a frame of several views, each asking for its own meshes, does not
  /// make and drop the same cube in turn.
  static const int _kProbeBlendIdleFrames = 4;
}
