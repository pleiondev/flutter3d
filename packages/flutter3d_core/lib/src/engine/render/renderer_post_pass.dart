/// Everything drawn after the scene: bloom, ambient occlusion, reflections and
/// the composite that puts them together.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why these
/// are extensions on `Renderer` rather than files of their own.
///
/// They come out together because they share what they are: fullscreen passes
/// over a target somebody else filled, each one a pipeline, a uniform block and
/// three vertices. What separates them is which texture they read.
part of 'renderer.dart';

extension _PostPasses on Renderer {
  PipelineHandle _postPipeline(
    PipelineHandle? cached,
    ShaderHandle fragment,
    void Function(PipelineHandle) store,
  ) {
    if (cached != null) return cached;
    final pipeline = device.createPipelineFrom(
      PipelineDescriptor(vertex: _fullscreenVertexShader, fragment: fragment),
    );
    store(pipeline);
    return pipeline;
  }

  /// Builds the bloom chain into [top], the texture the graph allocated for
  /// `FrameResourceIds.bloom`.
  ///
  /// Everything below the top is scratch that no other pass will ever name, so
  /// it comes from [FrameResources.transient] rather than from the pool
  /// directly. That is not tidiness: the upsample command buffers that read
  /// those levels are still in flight when this method returns, and handing
  /// them straight back let the pool lend one out while the GPU was reading it.
  void _renderBloom({
    required FrameResources resources,
    required TextureHandle scene,
    required TextureHandle top,
    required BloomSettings settings,
  }) {
    // `gfx-31n`: the chain is a count of halvings, so its reach is a number
    // of pixels rather than a fraction of the frame. Scaled against the
    // height the count was chosen at, the glow covers the same share of the
    // picture at any resolution. Zero leaves it alone, which is what keeps
    // every frame recorded before this where it was.
    final levels = bloomLevelsFor(
      settings,
      frameHeight: scene.height,
    ).clamp(1, 8);
    final chain = <TextureHandle>[];

    var sourceWidth = scene.width;
    var sourceHeight = scene.height;
    TextureHandle source = scene;

    developer.Timeline.startSync('Bloom.downsample');
    for (var level = 0; level < levels; level++) {
      final spec = RenderTargetDescriptor(
        width: math.max(1, sourceWidth ~/ 2),
        height: math.max(1, sourceHeight ~/ 2),
        format: hdrFormat,
      );
      // Once a level is a single pixel there is nothing left to halve, and
      // continuing would just re-blur one texel.
      if (level > 0 &&
          spec.width == sourceWidth &&
          spec.height == sourceHeight) {
        break;
      }

      final target = level == 0 ? top : resources.transient(spec);
      _bloomParams[0] = 1.0 / sourceWidth;
      _bloomParams[1] = 1.0 / sourceHeight;
      _bloomParams[2] = level == 0 ? settings.threshold : 0.0;
      _bloomParams[3] = level == 0 ? settings.knee : 0.0;
      // `A1`: the first step's `tint` is its two switches — the per-pixel
      // threshold and the highlight's roll-off — and the downsample steps
      // declare no `tint`. Written every level so the step up, which
      // writes its own, never reads a stale one.
      _bloomTint[0] = settings.fireflySuppression ? 1.0 : 0.0;
      _bloomTint[1] = math.max(settings.highlight, 0.0);
      _bloomTint[2] = 0.0;
      _bloomTint[3] = 0.0;

      final isFirst = level == 0;
      drawFullscreen(
        FullscreenDraw(
          target: target,
          fragment: isFirst ? _bloomThresholdShader : _bloomDownsampleShader,
          textures: <String, TextureHandle>{_kPostSourceSlot: source},
          uniforms: <String, Map<String, Float32List>>{
            _bloomInfo.name: _bloomInfo.members,
          },
        ),
      );

      chain.add(target);
      source = target;
      sourceWidth = spec.width;
      sourceHeight = spec.height;
    }
    developer.Timeline.finishSync();

    // Back up the chain, each level's blur added into the one above it. The
    // widest level supplies the broad glow and the narrowest the tight core.
    developer.Timeline.startSync('Bloom.upsample');
    for (var level = chain.length - 1; level > 0; level--) {
      final from = chain[level];
      final into = chain[level - 1];

      _bloomParams[0] = 1.0 / from.width;
      _bloomParams[1] = 1.0 / from.height;
      _bloomParams[2] = settings.filterRadius;
      _bloomParams[3] = 0.0;

      // What this step multiplies the level it carries up by. On the way up a
      // level already holds every level below it, so a factor applied here
      // reaches all of them: the step carries only the *ratio* between this
      // level's weight and the one above, and the product down the chain is
      // each level's own weight, applied once.
      //
      // `gfx-30n`'s warmth: the wider the level, the warmer — level zero
      // exactly neutral, the widest carrying the whole [BloomSettings.halation]
      // — and [BloomSettings.scatter] to the power of the level for its
      // weight. Both at their defaults make every factor one, which is the
      // bloom this has always drawn.
      //
      // Halation stops at 2.5, where the blue weight is an eighth: at 1/0.35
      // it reaches zero, the ratio divides by it and the pyramid fills with
      // NaN, and past that the sign alternates from level to level. A
      // negative scatter would alternate the same way.
      // A level's red and blue weights: red rises by half the halation,
      // blue falls by 0.35 of it.
      double halation(int k) {
        final t = chain.length > 1 ? k / (chain.length - 1) : 0.0;
        return settings.halation.clamp(0.0, 2.5) * t;
      }

      final scatter = math.max(settings.scatter, 0.0);
      final here = halation(level);
      final above = halation(level - 1);
      _bloomTint[0] = (1.0 + here * 0.5) / (1.0 + above * 0.5) * scatter;
      _bloomTint[1] = scatter;
      _bloomTint[2] = (1.0 - here * 0.35) / (1.0 - above * 0.35) * scatter;
      _bloomTint[3] = 1.0;

      _drawFullscreenAdditive(target: into, source: from);
      _frameCounters?.drawCalls++;
    }
    developer.Timeline.finishSync();
  }

  /// The upsample step, which differs from every other post pass by blending
  /// rather than replacing.
  void _drawFullscreenAdditive({
    required TextureHandle target,
    required TextureHandle source,
  }) {
    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        label: _passLabel,
        colors: <ColorTarget>[
          ColorTarget(
            texture: target,
            // Load, not clear: the point is to add to what the downsample left.
            loadAction: LoadAction.load,
          ),
        ],
      ),
    );

    pass.setState(
      Renderer._kFullscreenAdditiveState.copyWith(
        viewport: PassViewport.of(target),
        scissor: ScreenRect.of(target),
      ),
    );

    pass.bindPipeline(
      _postPipeline(
        _bloomUpsamplePipeline,
        _bloomUpsampleShader,
        (p) => _bloomUpsamplePipeline = p,
      ),
    );
    pass.bindVertexBuffer(_fullscreenTriangle, 3);
    pass.bindIndexBuffer(_identityIndices(3), IndexType.int16, 3);
    pass.bindTexture(
      _bloomUpsampleShader,
      _kPostSourceSlot,
      source,
      sampler: Renderer._clampSampler,
    );
    pass.bindBlock(_bloomUpsampleShader, _bloomInfo);
    pass.draw();
    pass.submit();
  }

  /// Smooths the edges of [source] into [target] — `gfx-04n`.
  ///
  /// One full-screen draw through [drawFullscreen], which counts it, so the
  /// profiler's own breakdown shows what the pass costs without anything here
  /// keeping a number.
  void _encodeFxaa({
    required TextureHandle target,
    required TextureHandle source,
    required AntiAliasSettings settings,
    double upscaleSharpen = 0.0,
  }) {
    _fxaaParams[0] = 1.0 / math.max(source.width, 1);
    _fxaaParams[1] = 1.0 / math.max(source.height, 1);
    // `R2`: with only the sharpening asked for, no pixel is contrasted
    // enough to be smoothed, and every one takes the sharpen path.
    _fxaaParams[2] = settings.enabled
        ? settings.contrastThreshold.clamp(0.0, 1.0)
        : 1e9;
    _fxaaParams[3] = settings.blend.clamp(0.0, 1.0);
    // `gfx-29n`. Zero exactly when nobody asked: the shader returns the
    // centre untouched at zero rather than running a kernel that rounds to
    // nothing, and 130 goldens depend on that being the same bytes.
    //
    // After a temporal resolve the robust kernel, at the resolve's own
    // strength — `R2`: what softens a resolved picture is the history, and
    // the kernel that follows one should not ring past what it averaged.
    final temporal = settings.temporal;
    // `R5`: after a spatial upscale the same robust kernel, at its strength.
    final upscaled = upscaleSharpen > 0.0;
    final robust = (temporal.enabled && temporal.sharpen > 0.0) || upscaled;
    _fxaaSharpen[0] =
        (upscaled
                ? upscaleSharpen
                : robust
                ? temporal.sharpen
                : settings.sharpen)
            .clamp(0.0, 1.0);
    _fxaaSharpen[1] = robust ? 1.0 : 0.0;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _fxaaShader,
        textures: <String, TextureHandle>{_kPostSourceSlot: source},
        uniforms: <String, Map<String, Float32List>>{
          _fxaaInfo.name: _fxaaInfo.members,
        },
      ),
    );
  }

  /// Whether this device's bundle has SMAA's three stages — `P1`. A bundle
  /// built before them falls back to FXAA rather than drawing nothing.
  bool get _hasSmaa =>
      shaders['SmaaEdges'] != null &&
      shaders['SmaaWeights'] != null &&
      shaders['SmaaBlend'] != null;

  /// Smooths the edges of [source] into [target] with SMAA 1x — `P1`.
  ///
  /// Three full-screen draws: the edges into a scratch target, the shares
  /// along them into another, and the blend into [target]. The two
  /// intermediates are read texel for texel and bound unfiltered; the
  /// picture and the area table are filtered, which is how the blend moves
  /// a pixel a fraction of a texel and how the table interpolates between
  /// the square roots of two distances.
  ///
  /// The thresholds and the reach are [settings]', whose default is SMAA's
  /// ultra preset: a luma step of a tenth, a step half the largest beside
  /// it, and thirty-two pixels of search.
  void _encodeSmaa({
    required TextureHandle target,
    required TextureHandle source,
    required FrameResources resources,
    SmaaSettings settings = const SmaaSettings(),
  }) {
    TextureHandle scratch() => resources.transient(
      RenderTargetDescriptor(
        width: source.width,
        height: source.height,
        format: TextureFormat.r8g8b8a8UNormInt,
      ),
    );
    _smaaInfo.params
      ..[0] = 1.0 / math.max(source.width, 1)
      ..[1] = 1.0 / math.max(source.height, 1)
      ..[2] = settings.threshold.clamp(0.0, 1.0)
      ..[3] = math.max(settings.localContrast, 1.0);
    _smaaInfo.search[0] = settings.searchSteps.clamp(1, 64).toDouble();
    _smaaInfo.search[1] = settings.diagonalSteps.clamp(0, 16).toDouble();
    // One minus the reference's hundredths: nought, the lane's default, is no
    // rounding, so a block nobody wrote leaves every picture as it was.
    _smaaInfo.search[2] =
        1.0 - settings.cornerRounding.clamp(0.0, 100.0) / 100.0;
    final uniforms = <String, Map<String, Float32List>>{
      _smaaInfo.name: _smaaInfo.members,
    };
    final edges = scratch();
    final weights = scratch();
    drawFullscreen(
      FullscreenDraw(
        target: edges,
        fragment: shaders['SmaaEdges']!,
        textures: <String, TextureHandle>{_kPostSourceSlot: source},
        uniforms: uniforms,
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    drawFullscreen(
      FullscreenDraw(
        target: weights,
        fragment: shaders['SmaaWeights']!,
        textures: <String, TextureHandle>{
          'edges_texture': edges,
          'area_texture': EngineTables.of(device).smaaArea,
        },
        uniforms: uniforms,
        sampler: SamplerDescriptor.nearestClamp,
        samplers: const <String, SamplerDescriptor>{
          'area_texture': SamplerDescriptor.linearClamp,
        },
      ),
    );
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: shaders['SmaaBlend']!,
        textures: <String, TextureHandle>{
          _kPostSourceSlot: source,
          'blend_texture': weights,
        },
        uniforms: uniforms,
        samplers: const <String, SamplerDescriptor>{
          'blend_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
  }

  /// The ghosts and the halo [settings] asks for, drawn from [glow] and
  /// added to it in [target] — `P2`. One full-screen draw.
  void _encodeLensFlare({
    required TextureHandle target,
    required TextureHandle glow,
    required LensFlareSettings settings,
    required double aspect,
  }) {
    _lensFlareInfo.params
      ..[0] = math.max(settings.intensity, 0.0)
      ..[1] = settings.ghosts.clamp(0, 8).toDouble()
      ..[2] = settings.ghostSpacing
      ..[3] = settings.haloRadius;
    _lensFlareInfo.more
      ..[0] = settings.fringe
      ..[1] = math.max(settings.halo, 0.0)
      ..[2] = aspect
      ..[3] = 0.0;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: shaders['LensFlare']!,
        textures: <String, TextureHandle>{'bloom_texture': glow},
        uniforms: <String, Map<String, Float32List>>{
          _lensFlareInfo.name: _lensFlareInfo.members,
        },
      ),
    );
  }

  /// `R7`: the three exposures' weights from [scene] at [target]'s size,
  /// blurred across and down, the second blur writing the exposure in stops
  /// into [target].
  ///
  /// [exposure] is the frame's own, the composite's `params.x`: the weights
  /// judge the scene as the camera exposed it, or the local stops would
  /// compound with the global ones.
  void _encodeLocalExposure({
    required TextureHandle target,
    required TextureHandle scene,
    required LocalExposureSettings options,
    required FrameResources resources,
    required double exposure,
  }) {
    TextureHandle scratch() => resources.transient(
      RenderTargetDescriptor(
        width: target.width,
        height: target.height,
        format: target.format,
      ),
    );
    final weights = scratch();
    final across = scratch();
    _localExposureInfo.stops
      ..[0] = math.max(options.shadowStops, 0.0)
      ..[1] = math.max(options.highlightStops, 0.0)
      ..[2] = 1.0 / math.max(scene.width, 1)
      ..[3] = 1.0 / math.max(scene.height, 1);
    _localExposureInfo.camera[0] = math.max(exposure, 0.0);
    drawFullscreen(
      FullscreenDraw(
        target: weights,
        fragment: shaders['LocalExposure']!,
        textures: <String, TextureHandle>{'scene_texture': scene},
        uniforms: <String, Map<String, Float32List>>{
          _localExposureInfo.name: _localExposureInfo.members,
        },
      ),
    );
    void blur(TextureHandle from, TextureHandle to, {required bool down}) {
      _localExposureBlurInfo.step
        ..[0] = down ? 0.0 : 1.0 / math.max(target.width, 1)
        ..[1] = down ? 1.0 / math.max(target.height, 1) : 0.0
        ..[2] = down ? 1.0 : 0.0
        ..[3] = 0.0;
      _localExposureBlurInfo.stops
        ..[0] = math.max(options.shadowStops, 0.0)
        ..[1] = math.max(options.highlightStops, 0.0)
        ..[2] = 0.0
        ..[3] = 0.0;
      drawFullscreen(
        FullscreenDraw(
          target: to,
          fragment: shaders['LocalExposureBlur']!,
          textures: <String, TextureHandle>{'weight_texture': from},
          uniforms: <String, Map<String, Float32List>>{
            _localExposureBlurInfo.name: _localExposureBlurInfo.members,
          },
        ),
      );
    }

    blur(weights, across, down: false);
    blur(across, target, down: true);
  }

  /// Which of sixty-one patterns the grain takes this frame, one to
  /// sixty-one, or nought when [LookSettings.animatedGrain] is off: the
  /// shaders offset the pixel they hash by it, and nought is the pixel
  /// itself, the static grain every recorded frame holds.
  double _grainFrame(LookSettings look) =>
      look.animatedGrain ? (_frameIndex % 61 + 1).toDouble() : 0.0;

  /// `R5`: [source], the composited picture at the scene's size, into
  /// [target] at the output's, by the edge-adaptive filter in `easu.frag`,
  /// with the [grain] the composite left out.
  void _encodeEasu({
    required TextureHandle target,
    required TextureHandle source,
    required double grain,
  }) {
    _easuInfo.source
      ..[0] = source.width.toDouble()
      ..[1] = source.height.toDouble()
      ..[2] = 1.0 / math.max(source.width, 1)
      ..[3] = 1.0 / math.max(source.height, 1);
    _easuInfo.params
      ..[0] = grain
      // The composite that drew [source] this frame chose the grain's
      // pattern; the grain it left out moves with it.
      ..[1] = _compositeOutputEncode[3]
      ..[2] = 0.0
      ..[3] = 0.0;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: shaders['Easu']!,
        textures: <String, TextureHandle>{'source_texture': source},
        uniforms: <String, Map<String, Float32List>>{
          _easuInfo.name: _easuInfo.members,
        },
        // Nearest: the filter picks its own twelve texels and weighs them.
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
  }

  /// `gfx-32n`: smooths the occlusion buffer without crossing a silhouette.
  ///
  /// Draws into a transient of the same shape and hands it back under the
  /// same name, the way `_encodeReflections` does: a texture cannot be
  /// sampled and written in one pass, so a blur over a buffer needs a second
  /// one to land in, and the graph's versioning is what lets both be called
  /// `ao`.
  void _encodeSsaoBlur({
    required TextureHandle source,
    required TextureHandle surface,
    required AmbientOcclusionSettings options,
    required FrameResources resources,
  }) {
    developer.Timeline.startSync('Renderer.ssaoBlur');
    final target = resources.transient(
      RenderTargetDescriptor(
        width: source.width,
        height: source.height,
        format: source.format,
      ),
    );

    _ssaoBlurParams[0] = 1.0 / math.max(source.width, 1);
    _ssaoBlurParams[1] = 1.0 / math.max(source.height, 1);
    _ssaoBlurParams[2] = options.blurTaps.clamp(0, 8).toDouble();
    _ssaoBlurParams[3] = math.max(options.blurDepthFalloff, 1e-4);

    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _ssaoBlurShader,
        textures: <String, TextureHandle>{
          'ao_texture': source,
          'surface_texture': surface,
        },
        uniforms: <String, Map<String, Float32List>>{
          _ssaoBlurInfo.name: _ssaoBlurInfo.members,
        },
        // Nearest on the surface buffer, as the occlusion pass itself reads
        // it: this pass is at half resolution, so a filtered tap lands on the
        // corner of four full-resolution pixels and averages depths across a
        // silhouette — exactly the edge the depth weight is there to respect.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();

    // The pass wrote a *different* texture from the one it read, so the
    // version it produced has to be told which texture that is — the same
    // hand-off `_ReflectionsNode` makes for the lit colour.
    resources.provide(FrameResourceIds.ao, target);
  }

  /// The contact shadow averaged over one 4 x 4 window of its dither, weighted
  /// by depth — see `post/contact_shadow_resolve.frag`.
  ///
  /// Into a transient of the same shape, handed back under the same name, for
  /// [_encodeSsaoBlur]'s reason: a buffer cannot be sampled and written in one
  /// pass.
  void _encodeContactShadowResolve({
    required TextureHandle source,
    required TextureHandle surface,
    required FrameResources resources,
  }) {
    developer.Timeline.startSync('Renderer.contactShadowResolve');
    final target = resources.transient(
      RenderTargetDescriptor(
        width: source.width,
        height: source.height,
        format: source.format,
      ),
    );

    _contactShadowResolveInfo.params
      ..[0] = 1.0 / math.max(source.width, 1)
      ..[1] = 1.0 / math.max(source.height, 1)
      // Relative, as the occlusion blur's default: a difference of a fiftieth
      // of the centre's depth drops a tap to 1/e, so a floor carries its
      // neighbours and an object a hand's width in front of it does not.
      ..[2] = 0.02
      ..[3] = 0.0;

    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _contactShadowResolveShader,
        textures: <String, TextureHandle>{
          'contact_shadow_texture': source,
          'surface_texture': surface,
        },
        uniforms: <String, Map<String, Float32List>>{
          _contactShadowResolveInfo.name: _contactShadowResolveInfo.members,
        },
        // Nearest on both: each tap has to be one pixel's march, one phase of
        // the pattern, and a filtered one would mix two phases and two depths.
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    developer.Timeline.finishSync();

    resources.provide(FrameResourceIds.contactShadow, target);
  }

  /// The contact shadow's own march — `gfx-76n`.
  ///
  /// Everything about the reconstruction is `_encodeSsao`'s below, and for its
  /// reasons: the matrix comes from the surface buffer's own shape, carries the
  /// framebuffer origin and is *not* depth-range adjusted, and the camera's
  /// position and forward axis come with it because the buffer holds metres
  /// along that axis rather than a window depth.
  ///
  /// What differs is one direction instead of a hemisphere, and the target's
  /// size: full resolution rather than the occlusion's half, because the seam
  /// at a join is exactly the detail a half-resolution pass loses.
  void _encodeContactShadow({
    required TextureHandle target,
    required TextureHandle surface,
    required ContactShadowSettings options,
    required CameraView view,
    required vm.Vector3 toLight,
  }) {
    developer.Timeline.startSync('Renderer.contactShadow');

    final aspect = surface.height == 0 ? 1.0 : surface.width / surface.height;
    final viewProjection = toFramebufferOrigin(
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    );
    final inverse = vm.Matrix4.copy(viewProjection)..invert();

    view.camera.readViewOrigin(_ssaoCamera);
    _contactCamera[0] = _ssaoCamera.x;
    _contactCamera[1] = _ssaoCamera.y;
    _contactCamera[2] = _ssaoCamera.z;
    view.camera.readForward(_ssaoForward);
    _contactForward[0] = _ssaoForward.x;
    _contactForward[1] = _ssaoForward.y;
    _contactForward[2] = _ssaoForward.z;

    _contactLight[0] = toLight.x;
    _contactLight[1] = toLight.y;
    _contactLight[2] = toLight.z;

    _contactParams[0] = math.max(options.length, 1e-4);
    // `R3`: half the steps while a resolve runs, each frame's offset from the
    // blue noise and a history to carry the rest.
    _contactParams[1] =
        (_temporalEffects ? math.max(4, options.steps ~/ 2) : options.steps)
            .clamp(1, 16)
            .toDouble();
    _contactParams[2] = math.max(options.thickness, 1e-4);
    // The strength is the composite's, for the reason the occlusion's is: "off"
    // has to be a multiplier of exactly one, and that is a property of one
    // `mix` rather than of arithmetic in two places.
    _contactParams[3] = options.bias;

    _contactShadowInfo.inverseViewProjection.setAll(0, inverse.storage);
    _contactShadowInfo.viewProjection.setAll(0, viewProjection.storage);
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _contactShadowShader,
        textures: <String, TextureHandle>{
          'surface_texture': surface,
          'blue_noise_texture': _blueNoise,
        },
        uniforms: <String, Map<String, Float32List>>{
          _contactShadowInfo.name: _contactShadowInfo.members,
          _noiseInfo.name: _noiseInfo.members,
        },
        // Unfiltered, for `_encodeSsao`'s measured reason below: a filtered tap
        // across a silhouette averages a foreground depth with the cleared
        // background and lands at a depth where nothing stands. Here that reads
        // as an occluder in front of the ray, so every silhouette in the frame
        // would grow its own thin dark outline.
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    developer.Timeline.finishSync();
  }

  /// Writes how far each pixel moved because the camera did — `R1`.
  ///
  /// The reconstruction `_encodeContactShadow` does, carried one step
  /// further through last frame's matrix from [frameHistory]. A camera with
  /// no past — the first frame, a view that just appeared — is given its own
  /// matrix as its past, which is a velocity of zero: the resolve has nothing
  /// to reproject yet either way.
  void _encodeCameraVelocity({
    required TextureHandle target,
    required TextureHandle surface,
    required CameraView view,
  }) {
    developer.Timeline.startSync('Renderer.cameraVelocity');

    final aspect = surface.height == 0 ? 1.0 : surface.width / surface.height;
    final current = _finiteViewProjection(view.camera, aspect);
    final previous = frameHistory.viewProjection(view) ?? current;
    final origin = device.framebufferOrigin;
    final inverse = vm.Matrix4.copy(toFramebufferOrigin(current, origin))
      ..invert();

    view.camera.readViewOrigin(_ssaoCamera);
    view.camera.readForward(_ssaoForward);
    _cameraVelocityInfo.inverseViewProjection.setAll(0, inverse.storage);
    _cameraVelocityInfo.previousViewProjection.setAll(
      0,
      toFramebufferOrigin(previous, origin).storage,
    );
    _cameraVelocityInfo.camera
      ..[0] = _ssaoCamera.x
      ..[1] = _ssaoCamera.y
      ..[2] = _ssaoCamera.z;
    _cameraVelocityInfo.forward
      ..[0] = _ssaoForward.x
      ..[1] = _ssaoForward.y
      ..[2] = _ssaoForward.z;

    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _cameraVelocityShader,
        textures: <String, TextureHandle>{'surface_texture': surface},
        uniforms: <String, Map<String, Float32List>>{
          _cameraVelocityInfo.name: _cameraVelocityInfo.members,
        },
        // Unfiltered, for the contact shadow's reason: a filtered depth
        // across a silhouette is a depth where nothing stands, and its motion
        // is the motion of nothing.
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    developer.Timeline.finishSync();
  }

  /// Draws ambient occlusion into [target] from the surface buffer.
  ///
  /// A node that *produces* a resource, the way bloom does, rather than one
  /// that reads the scene and rewrites it, the way reflections does. Two
  /// reasons, and the second is the one that decided it: a full-size HDR target
  /// per frame is a real cost for a signal that is low-frequency by nature, and
  /// multiplying the scene here would put the occlusion *before* bloom, so a
  /// glowing crack in a corner would stop glowing. The composite applies it
  /// after the glow is taken.
  void _encodeSsao({
    required TextureHandle target,
    required TextureHandle surface,
    required AmbientOcclusionSettings options,
    required CameraView view,
    TextureHandle? scene,
    TextureHandle? albedo,
    List<TextureHandle>? depthMips,
  }) {
    developer.Timeline.startSync('Renderer.ssao');

    // Taken from the surface buffer rather than from the frame, and that is the
    // coupling worth having: the matrix inverted here has to be the one the
    // depths in that buffer were written with, so the shape it assumes should
    // come from the buffer itself. A frame that resized between the scene pass
    // and this one would otherwise reconstruct every point somewhere else.
    final aspect = surface.height == 0 ? 1.0 : surface.width / surface.height;
    // Origin-adjusted, like the matrix the shadow lookup is given and for the
    // same reason: the pass turns clip space into a texture coordinate, and
    // which end of the texture row zero is at is a property of the backend
    // rather than of the shader. Without it the taps landed at the pixel
    // mirrored about the middle of the frame on every backend but the browser.
    final viewProjection = toFramebufferOrigin(
      // **Not depth-range adjusted, and that is the whole of a bug this pass
      // carried on one backend.** `_viewProjection` applies `toDepthRange`,
      // which maps clip depth to `[-1, 1]` where the device wants it. What the
      // shader inverts this matrix for is a *direction*: the ray through a
      // pixel, taken by unprojecting its far corner. Under the other convention
      // `z = 1` is not the far plane, and the reconstructed ray pointed
      // somewhere else — behind the camera, for most of the frame. The camera's
      // own matrix is in the engine's `[0, 1]`, which is what the shader
      // assumes.
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    );
    final inverse = vm.Matrix4.copy(viewProjection)..invert();
    // The other half of the reconstruction: the buffer holds how far along the
    // view axis the surface is, in metres, so the pass needs to know where that
    // axis starts and which way it points. See `WorldAtDepth`.
    view.camera.readViewOrigin(_ssaoCamera);
    _ssaoCameraData[0] = _ssaoCamera.x;
    _ssaoCameraData[1] = _ssaoCamera.y;
    _ssaoCameraData[2] = _ssaoCamera.z;
    // 1.0.0-rc.3: whether the bent normal's specular occlusion joins the
    // multiplier. The indirect method keeps its light in rgb and leaves it.
    _ssaoCameraData[3] =
        options.specularOcclusion &&
            options.method != AmbientOcclusionMethod.ssil
        ? 1.0
        : 0.0;
    view.camera.readForward(_ssaoForward);
    _ssaoForwardData[0] = _ssaoForward.x;
    _ssaoForwardData[1] = _ssaoForward.y;
    _ssaoForwardData[2] = _ssaoForward.z;
    // 1.0.0-rc.3: whether the horizon method's far taps read the chain.
    _ssaoForwardData[3] = depthMips == null ? 0.0 : 1.0;

    _ssaoParams[0] = options.radius;
    // `R3`: half the taps while a resolve runs, with a new rotation each
    // frame and a history to carry the rest.
    _ssaoParams[1] =
        (_temporalEffects ? math.max(4, options.samples ~/ 2) : options.samples)
            .toDouble();
    // `L5`: whether the albedo buffer is the one bound, or a stand-in.
    _ssaoParams[2] = albedo == null ? 0.0 : 1.0;
    _ssaoParams[3] = options.bias;
    _ssaoScreen[0] = 1.0 / math.max(target.width, 1);
    _ssaoScreen[1] = 1.0 / math.max(target.height, 1);
    // `L5`: which method, read by the stage.
    _ssaoScreen[2] = options.method.code;
    _ssaoScreen[3] = math.max(options.thickness, 1e-3);

    _ssaoInfo.inverseViewProjection.setAll(0, inverse.storage);
    _ssaoInfo.viewProjection.setAll(0, viewProjection.storage);
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _ssaoShader,
        textures: <String, TextureHandle>{
          'surface_texture': surface,
          'blue_noise_texture': _blueNoise,
          // Read only by the indirect method; the other two get the
          // cheapest textures that satisfy the samplers.
          'scene_texture': scene ?? fallbackAlbedo,
          'albedo_texture': albedo ?? fallbackAlbedo,
          // 1.0.0-rc.3: the depth chain, or the buffer itself standing in.
          'depth_mip1_texture': depthMips?[0] ?? surface,
          'depth_mip2_texture': depthMips?[1] ?? surface,
          'depth_mip3_texture': depthMips?[2] ?? surface,
        },
        uniforms: <String, Map<String, Float32List>>{
          _ssaoInfo.name: _ssaoInfo.members,
          _noiseInfo.name: _noiseInfo.members,
        },
        // **Unfiltered**, unlike every other full-screen read in this renderer,
        // and measured rather than assumed: with linear filtering an isolated
        // convex slab against an empty background darkened by six levels at its
        // edges, which `ssao_test.dart` catches. A filtered tap at a silhouette
        // averages a foreground depth with the cleared background, and the result
        // is a depth at which nothing stands — nearer than the surface, so it
        // counts as an occluder.
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    developer.Timeline.finishSync();
  }

  /// The occlusion's depth chain — 1.0.0-rc.3,
  /// `AmbientOcclusionSettings.depthMips`: [surface]'s depth halved three
  /// times, each texel the nearest drawn depth under it, each level a
  /// transient of the buffer's own format. Null where the bundle predates
  /// the stage, and the horizon method then reads the full buffer.
  List<TextureHandle>? _encodeAoDepthMips({
    required TextureHandle surface,
    required FrameResources resources,
  }) {
    final fragment = shaders['AoDepthMip'];
    if (fragment == null) return null;
    final levels = <TextureHandle>[];
    var source = surface;
    for (var level = 1; level <= 3; level++) {
      final target = resources.transient(
        RenderTargetDescriptor(
          width: math.max(1, surface.width >> level),
          height: math.max(1, surface.height >> level),
          format: surface.format,
        ),
      );
      final params = Float32List(4)
        ..[0] = 1.0 / math.max(source.width, 1)
        ..[1] = 1.0 / math.max(source.height, 1);
      drawFullscreen(
        FullscreenDraw(
          target: target,
          fragment: fragment,
          textures: <String, TextureHandle>{'source_texture': source},
          uniforms: <String, Map<String, Float32List>>{
            'AoDepthInfo': <String, Float32List>{'params': params},
          },
          // Depths are compared, never blended: each tap is one texel.
          sampler: SamplerDescriptor.nearestClamp,
        ),
      );
      levels.add(target);
      source = target;
    }
    return levels;
  }

  /// `gfx-33n`: adds volumetric shafts into the lit colour.
  ///
  /// Reuses the shadow pass's own matrices and splits rather than recomputing
  /// them — they describe the map this is about to sample, so a second
  /// derivation is a second thing to disagree with the map.
  TextureHandle _encodeLightShafts({
    required TextureHandle scene,
    required TextureHandle surface,
    required TextureHandle shadow,
    required LightShaftSettings settings,
    required CameraView view,
    required FrameResources resources,
    required int width,
    required int height,
    required vm.Vector3 toLight,
    required vm.Vector3 radiance,
  }) {
    developer.Timeline.startSync('Renderer.lightShafts');
    // A transient of the scene's own shape: a pass cannot sample and write
    // one texture, and nothing outside this frame wants the intermediate.
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );

    final aspect = height == 0 ? 1.0 : width / height;
    // Origin-adjusted and not depth-range adjusted, for the reason
    // `_encodeReflections` writes out at length: the shader inverts this to
    // find the ray through a pixel, and the other convention puts the far
    // corner somewhere else.
    final viewProjection = toFramebufferOrigin(
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    );
    final inverse = vm.Matrix4.copy(viewProjection)..invert();

    view.camera.readViewOrigin(_shaftCameraVec);
    _shaftCamera[0] = _shaftCameraVec.x;
    _shaftCamera[1] = _shaftCameraVec.y;
    _shaftCamera[2] = _shaftCameraVec.z;
    _shaftCamera[3] = math.max(settings.distance, 0.0);

    view.camera.readForward(_shaftForwardVec);
    _shaftForward[0] = _shaftForwardVec.x;
    _shaftForward[1] = _shaftForwardVec.y;
    _shaftForward[2] = _shaftForwardVec.z;
    _shaftForward[3] = settings.steps.clamp(0, 64).toDouble();

    // What a lit point in the air sends towards the eye before the phase and
    // the path: the sun's own colour and intensity, tinted by the air's
    // albedo. The density rides in w.
    final color = settings.color;
    _shaftScatter[0] = (color?.r ?? 1.0) * radiance.x;
    _shaftScatter[1] = (color?.g ?? 1.0) * radiance.y;
    _shaftScatter[2] = (color?.b ?? 1.0) * radiance.z;
    _shaftScatter[3] = math.max(settings.strength, 0.0);

    // Which way the sun is, for the phase, and how forward it scatters.
    _shaftSun[0] = toLight.x;
    _shaftSun[1] = toLight.y;
    _shaftSun[2] = toLight.z;
    _shaftSun[3] = settings.anisotropy.clamp(-0.95, 0.95);

    _shaftCascades[0] = _shadowCascades[0];
    _shaftCascades[1] = _shadowCascades[1];
    _shaftCascades[2] = _shadowCascades[2];
    // The same bias the surface lookup uses, cascade by cascade. A point in
    // the air has no surface to lift off, so this is the only guard against a
    // shaft shadowing itself along the map's own quantisation.

    _shaftInfo.inverseViewProjection.setAll(0, inverse.storage);
    _shaftInfo.shadowMatrix.setAll(0, _shadowMatrix.storage);
    _shaftInfo.shadowMatrixFar.setAll(0, _shadowMatrixFar.storage);
    _shaftInfo.shadowMatrixFarthest.setAll(0, _shadowMatrixFarthest.storage);
    _shaftInfo.bias.setAll(0, _shadowCascadeBias);
    // `A2.8`: how the map stores its depth, as the fog is told.
    _shaftInfo.bias[3] = _shadowStorage;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _lightShaftsShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'surface_texture': surface,
          'shadow_texture': shadow,
          'blue_noise_texture': _blueNoise,
        },
        uniforms: <String, Map<String, Float32List>>{
          _shaftInfo.name: _shaftInfo.members,
          _noiseInfo.name: _noiseInfo.members,
        },
        // Nearest on the surface buffer, as every other reader of it takes: a
        // filtered depth at a silhouette against the sky averages with the
        // cleared zero, halves, and stops the march early along the edge.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
    return target;
  }

  /// `gfx-34n`: defocuses the lit colour through a thin lens.
  ///
  /// Four draws: the largest circle along each tile's rows (`DofTileMax`),
  /// then along its columns and over its neighbourhood — the motion blur's
  /// `VelocityTileMax` and `VelocityNeighborMax`, reading the circle as a
  /// motion along x — and the gather, which reaches as far as that
  /// neighbourhood's largest circle so a blurred foreground spreads over a
  /// sharp background beside it. The tile is as wide as the largest circle,
  /// so one tile either side is as far as any disc can reach.
  ///
  /// **Everything about scale is taken from the scene texture rather than
  /// from the frame**, which is what keeps `gfx-35n`'s resolution lever
  /// honest. Half the width is half the texels per metre and half the radius
  /// in texels, so the blur covers the same share of the picture: the lever
  /// spends less on the same photograph rather than taking a different one,
  /// and `gfx-36n` pulling it while the camera holds still does not change
  /// what is in focus.
  TextureHandle _encodeDepthOfField({
    required TextureHandle scene,
    required TextureHandle surface,
    required DepthOfFieldSettings settings,
    required CameraView view,
    required FrameResources resources,
    required int width,
    required int height,
  }) {
    developer.Timeline.startSync('Renderer.depthOfField');
    // A transient of the scene's own shape, for the reason the shafts take
    // one: a pass cannot sample and write a single texture, and nothing
    // outside this frame wants the intermediate.
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );

    // The lens that took this view's picture: the focal length and the width
    // of sensor its angle spans, agreed with the projection so the circle is
    // drawn at the scale the scene was. The view's own share of the texture,
    // for a camera that sees only part of the frame.
    final rect = Renderer._viewportPixels(
      view.viewportFraction,
      scene.width,
      scene.height,
    );
    final lens = settings.lensFor(
      verticalFieldOfView: view.camera.projection.verticalFieldOfView,
      aspect: rect.width / rect.height,
    );

    _dofLens[0] = math.max(settings.focusDistance, 1e-3);
    _dofLens[1] = math.max(lens.focalLength, 1e-4);
    _dofLens[2] = math.max(settings.aperture, 1e-3);
    _dofLens[3] = settings.samples.clamp(0, 64).toDouble();

    _dofParams[0] = scene.width == 0 ? 0.0 : 1.0 / scene.width;
    _dofParams[1] = scene.height == 0 ? 0.0 : 1.0 / scene.height;
    _dofParams[2] = math.max(settings.maxRadius, 0.0);
    // Texels per metre across the sensor. The scene texture's width rather
    // than the frame's, so that under `renderScale` the lens keeps blurring
    // the same fraction of the picture: the resolution lever is there to
    // spend less on the same photograph, not to take a different one.
    _dofParams[3] = rect.width / math.max(lens.sensorWidth, 1e-4);

    // The iris. Below three blades is the round aperture, which the shader
    // reads as nought; above sixteen a polygon is a circle to the pixel.
    final blades = settings.blades;
    _dofInfo.shape
      ..[0] = blades < 3 ? 0.0 : math.min(blades, 16).toDouble()
      ..[1] = settings.bladeRotation
      ..[2] = settings.bladeCurvature.clamp(0.0, 1.0);

    final tiles = _encodeCircleTiles(
      surface: surface,
      width: scene.width,
      height: scene.height,
      resources: resources,
    );

    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _depthOfFieldShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'surface_texture': surface,
          'coc_tile_texture': tiles,
        },
        uniforms: <String, Map<String, Float32List>>{
          _dofInfo.name: _dofInfo.members,
        },
        // Nearest on the depth: a filtered tap at a silhouette against the
        // sky mixes the object's depth with the sky's zero into a nearer
        // point that belongs to neither, and the gather then counts it as a
        // blurred foreground — a halo of the sharp object spread into the sky.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
          // A tile's circle is a bound, not a colour: a filtered read between
          // two tiles is a bound neither had.
          'coc_tile_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
    return target;
  }

  /// The largest circle of confusion within a tile of each tile, one texel
  /// a tile — `gfx-34n`, for [_encodeDepthOfField], whose lens and bound
  /// (`_dofInfo`) it reads. Scratch from [FrameResources.transient].
  TextureHandle _encodeCircleTiles({
    required TextureHandle surface,
    required int width,
    required int height,
    required FrameResources resources,
  }) {
    final radius = _dofParams[2];
    final tile = math.max(1, math.min(radius.ceil(), 64));
    final tilesAcross = (width + tile - 1) ~/ tile;
    final tilesDown = (height + tile - 1) ~/ tile;
    // Half floats: a circle is up to 64 texels, which a byte cannot hold.
    final format = device.hdrColorFormat;
    TextureHandle scratch(int across, int down) => resources.transient(
      RenderTargetDescriptor(width: across, height: down, format: format),
    );

    final alongRows = scratch(tilesAcross, height);
    for (var i = 0; i < 4; i++) {
      _dofTileInfo.lens[i] = _dofLens[i];
      _dofTileInfo.params[i] = _dofParams[i];
    }
    // One texel of the scene, the grid the tiles are counted in and the
    // gather samples on, rather than of the surface buffer: a surface of
    // another size would leave part of the frame outside every tile.
    _dofTileInfo.source
      ..[0] = 1.0 / math.max(width, 1)
      ..[1] = 1.0 / math.max(height, 1)
      ..[2] = tile.toDouble();
    _dofTileInfo.target
      ..[0] = tilesAcross.toDouble()
      ..[1] = height.toDouble();
    drawFullscreen(
      FullscreenDraw(
        target: alongRows,
        fragment: shaders['DofTileMax']!,
        textures: <String, TextureHandle>{'surface_texture': surface},
        uniforms: <String, Map<String, Float32List>>{
          _dofTileInfo.name: _dofTileInfo.members,
        },
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );

    // The columns: the circle in red is a motion along x whose length is
    // the circle, scaled by one and bounded by the largest circle.
    final circles = scratch(tilesAcross, tilesDown);
    _tileMaxInfo.source
      ..[0] = 1.0 / tilesAcross
      ..[1] = 1.0 / height
      ..[2] = 0.0
      ..[3] = 1.0;
    _tileMaxInfo.params
      ..[0] = 1.0
      ..[1] = 1.0
      ..[2] = radius
      ..[3] = tile.toDouble();
    _tileMaxInfo.target
      ..[0] = tilesAcross.toDouble()
      ..[1] = tilesDown.toDouble();
    drawFullscreen(
      FullscreenDraw(
        target: circles,
        fragment: _velocityTileMaxShader,
        textures: <String, TextureHandle>{'velocity_texture': alongRows},
        uniforms: <String, Map<String, Float32List>>{
          _tileMaxInfo.name: _tileMaxInfo.members,
        },
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );

    final neighbors = scratch(tilesAcross, tilesDown);
    _neighborMaxInfo.texel
      ..[0] = 1.0 / tilesAcross
      ..[1] = 1.0 / tilesDown;
    drawFullscreen(
      FullscreenDraw(
        target: neighbors,
        fragment: _velocityNeighborMaxShader,
        textures: <String, TextureHandle>{'tile_texture': circles},
        uniforms: <String, Map<String, Float32List>>{
          _neighborMaxInfo.name: _neighborMaxInfo.members,
        },
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );
    return neighbors;
  }

  /// `R6`: blurs the lit colour along the velocity buffer.
  ///
  /// Four draws: the longest motion in each tile's rows, then in its columns
  /// — `VelocityTileMax` twice, the step between taps telling it which —
  /// then the longest in each tile's neighbourhood, and the gather that
  /// walks it. Everything but the last is a tile per texel and the whole
  /// chain is scratch nobody outside this frame names, so all of it comes
  /// from [FrameResources.transient].
  ///
  /// The tile is as wide as the longest streak, which is what makes one tile
  /// either side enough for the neighbourhood: nothing further away can
  /// reach a pixel.
  TextureHandle _encodeMotionBlur({
    required TextureHandle scene,
    required TextureHandle velocity,
    required TextureHandle surface,
    required MotionBlurSettings settings,
    required FrameResources resources,
  }) {
    developer.Timeline.startSync('Renderer.motionBlur');
    final radius = settings.maxRadius.clamp(0.0, 64.0);
    final tile = math.max(1, radius.ceil());
    final width = velocity.width;
    final height = velocity.height;
    final tilesAcross = (width + tile - 1) ~/ tile;
    final tilesDown = (height + tile - 1) ~/ tile;

    // Half the exposed part of a frame's motion, in pixels: the velocity is
    // a whole frame's worth in UV units, and the streak reaches half of the
    // exposure either side of the pixel.
    final shutter = settings.shutterFraction.clamp(0.0, 1.0);
    final scaleX = 0.5 * shutter * width;
    final scaleY = 0.5 * shutter * height;

    TextureHandle tileMax({
      required TextureHandle source,
      required int across,
      required int down,
      required bool rows,
      required double sx,
      required double sy,
    }) {
      final target = resources.transient(
        RenderTargetDescriptor(
          width: across,
          height: down,
          format: velocity.format,
        ),
      );
      _tileMaxInfo.source
        ..[0] = 1.0 / source.width
        ..[1] = 1.0 / source.height
        ..[2] = rows ? 1.0 : 0.0
        ..[3] = rows ? 0.0 : 1.0;
      _tileMaxInfo.params
        ..[0] = sx
        ..[1] = sy
        ..[2] = radius
        ..[3] = tile.toDouble();
      _tileMaxInfo.target
        ..[0] = across.toDouble()
        ..[1] = down.toDouble();
      drawFullscreen(
        FullscreenDraw(
          target: target,
          fragment: _velocityTileMaxShader,
          textures: <String, TextureHandle>{'velocity_texture': source},
          uniforms: <String, Map<String, Float32List>>{
            _tileMaxInfo.name: _tileMaxInfo.members,
          },
          // A motion is a value, not a colour: a filtered read between two
          // texels is a motion neither pixel had.
          sampler: SamplerDescriptor.nearestClamp,
        ),
      );
      return target;
    }

    // The first pass scales into pixels; the second reads pixels already.
    final alongRows = tileMax(
      source: velocity,
      across: tilesAcross,
      down: height,
      rows: true,
      sx: scaleX,
      sy: scaleY,
    );
    final tiles = tileMax(
      source: alongRows,
      across: tilesAcross,
      down: tilesDown,
      rows: false,
      sx: 1.0,
      sy: 1.0,
    );

    final neighbors = resources.transient(
      RenderTargetDescriptor(
        width: tilesAcross,
        height: tilesDown,
        format: velocity.format,
      ),
    );
    _neighborMaxInfo.texel
      ..[0] = 1.0 / tilesAcross
      ..[1] = 1.0 / tilesDown;
    drawFullscreen(
      FullscreenDraw(
        target: neighbors,
        fragment: _velocityNeighborMaxShader,
        textures: <String, TextureHandle>{'tile_texture': tiles},
        uniforms: <String, Map<String, Float32List>>{
          _neighborMaxInfo.name: _neighborMaxInfo.members,
        },
        sampler: SamplerDescriptor.nearestClamp,
      ),
    );

    // A transient of the scene's own shape, for the lens's reason: a pass
    // cannot sample and write a single texture.
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );
    _motionBlurInfo.scene
      ..[0] = 1.0 / scene.width
      ..[1] = 1.0 / scene.height
      ..[2] = scene.width.toDouble()
      ..[3] = scene.height.toDouble();
    _motionBlurInfo.params
      ..[0] = scaleX
      ..[1] = scaleY
      ..[2] = radius
      // Fifteen, the reconstruction's own count: enough that the steps
      // between samples are grain under the noise rather than copies.
      ..[3] = 15.0;
    _motionBlurInfo.tiles
      ..[0] = tilesAcross.toDouble()
      ..[1] = tilesDown.toDouble()
      ..[2] = tile.toDouble()
      // Five centimetres: two depths closer than that are one surface for
      // the question of which is in front, so a surface at a grazing angle
      // does not hide itself from its own streak.
      ..[3] = 0.05;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _motionBlurShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'velocity_texture': velocity,
          'surface_texture': surface,
          'neighbor_texture': neighbors,
          'blue_noise_texture': _blueNoise,
        },
        uniforms: <String, Map<String, Float32List>>{
          _motionBlurInfo.name: _motionBlurInfo.members,
          _noiseInfo.name: _noiseInfo.members,
        },
        // Nearest on everything. The three buffers hold motions and depths,
        // which a filtered read would invent; the scene is only ever read at
        // texel centres, where nearest is the texel itself and a filtered
        // read is that texel plus whatever rounding put the centre a hair
        // off — enough, after the tone map, to move a still frame by a level.
        samplers: const <String, SamplerDescriptor>{
          'scene_texture': SamplerDescriptor.nearestClamp,
          'velocity_texture': SamplerDescriptor.nearestClamp,
          'surface_texture': SamplerDescriptor.nearestClamp,
          'neighbor_texture': SamplerDescriptor.nearestClamp,
          'blue_noise_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
    return target;
  }

  /// `gfx-43n`/`44n`/`45n`: shades the picture from the surface buffer.
  ///
  /// [surface] is nullable and a null is not an error: the buffer is an
  /// *optional* read, so a frame that could not produce one — a device with a
  /// single colour attachment, per `gfx-50n` — gets the lit picture back
  /// untouched rather than a mode that silently did nothing.
  TextureHandle _encodeViewportShade({
    required TextureHandle scene,
    required TextureHandle? surface,
    required ViewportShadingSettings settings,
    required CameraView view,
    required FrameResources resources,
  }) {
    if (surface == null) return scene;
    developer.Timeline.startSync('Renderer.viewportShade');
    final target = resources.transient(
      RenderTargetDescriptor(
        width: scene.width,
        height: scene.height,
        format: scene.format,
      ),
    );

    _shadeParams[0] = settings.mode.code;
    _shadeParams[1] = settings.amount.clamp(0.0, 1.0);
    // Two meanings per slot, by mode, which is what keeps this to one block —
    // see the shader, where the same comment is the contract.
    _shadeParams[2] = switch (settings.mode) {
      ViewportShading.clay => settings.ambient.clamp(0.0, 1.0),
      ViewportShading.outline => math.max(settings.depthEdge, 1e-4),
      ViewportShading.curvature => math.max(settings.curvatureGain, 0.0),
      _ => 0.0,
    };
    _shadeParams[3] = switch (settings.mode) {
      ViewportShading.outline => settings.normalEdge.clamp(0.0, 2.0),
      ViewportShading.curvature => settings.cavity.clamp(0.0, 1.0),
      _ => 0.0,
    };

    _shadeScreen[0] = scene.width == 0 ? 0.0 : 1.0 / scene.width;
    _shadeScreen[1] = scene.height == 0 ? 0.0 : 1.0 / scene.height;
    _shadeScreen[2] = math.max(settings.outlineWidth, 1.0);

    // Over the camera's shoulder unless the caller said otherwise: a studio
    // light behind the viewer is the one arrangement where every surface a
    // modeller can see is lit, which is what clay is for.
    final aim = settings.lightDirection;
    if (aim == null) {
      view.camera.readForward(_shadeLightVec);
      _shadeLight[0] = -_shadeLightVec.x;
      _shadeLight[1] = -_shadeLightVec.y;
      _shadeLight[2] = -_shadeLightVec.z;
    } else {
      _shadeLight[0] = aim.x;
      _shadeLight[1] = aim.y;
      _shadeLight[2] = aim.z;
    }

    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: _viewportShadeShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'surface_texture': surface,
        },
        uniforms: <String, Map<String, Float32List>>{
          _shadeInfo.name: _shadeInfo.members,
        },
        // **Nearest on the surface buffer, for the reason the occlusion pass
        // gives at length**: a filtered tap at a silhouette averages a
        // foreground normal with the cleared background and decodes to a
        // direction belonging to neither, which an outline would draw as a
        // second edge just inside the first.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
    return target;
  }

  /// Adds screen-space reflections, returning the texture the rest of the
  /// chain should treat as the scene.
  ///
  /// Its own target rather than in place: the pass samples the scene while it
  /// writes, and a texture cannot be both. Returns [scene] untouched when the
  /// effect is off, so the chain downstream never branches.
  ///
  /// [sceneGraph] is here for its environment: a hit takes the place
  /// of the environment's reflection the lit pass already added, so the pass
  /// needs the cube that reflection was read from — see the end of
  /// `reflections.frag`.
  ///
  /// Under a `ReflectionSettings.resolutionScale` below one it is two draws:
  /// the march at the smaller size into a transient of [resources], writing
  /// only the change, and the change added at the picture's size. A scene
  /// target that cannot hold a negative number keeps the single draw, since
  /// the change takes the environment's share away.
  TextureHandle _encodeReflections({
    required TextureHandle scene,
    required Scene sceneGraph,
    required RenderSettings settings,
    required CameraView view,
    required int width,
    required int height,
    required FrameResources resources,
  }) {
    final surface = _surfaceColor;
    if (!settings.reflections.enabled || surface == null) return scene;
    developer.Timeline.startSync('Renderer.reflections');

    final target = _reflectionColor!;
    final aspect = height == 0 ? 1.0 : width / height;
    // Origin-adjusted, for the reason written on `_encodeSsao`'s: the march
    // reads the surface buffer at a coordinate it derives from clip space, and
    // that derivation depends on where the backend puts row zero. Marching
    // against a vertically mirrored buffer is what made this effect look like
    // it did not work.
    final viewProjection = toFramebufferOrigin(
      // **Not depth-range adjusted, and that is the whole of a bug this pass
      // carried on one backend.** `_viewProjection` applies `toDepthRange`,
      // which maps clip depth to `[-1, 1]` where the device wants it, and the
      // shader inverts this matrix to find the ray through a pixel — taken by
      // unprojecting the pixel's far corner, which under the other convention
      // is not the far corner at all. See `_encodeSsao`, which reconstructs the
      // same way.
      _finiteViewProjection(view.camera, aspect),
      device.framebufferOrigin,
    );
    final inverse = vm.Matrix4.copy(viewProjection)..invert();
    view.camera.readViewOrigin(_reflectionCamera);

    final options = settings.reflections;
    _reflectionParams[0] = options.steps.toDouble();
    _reflectionParams[1] = options.stride;
    _reflectionParams[2] = options.thickness;
    _reflectionParams[3] = options.intensity;
    _reflectionScreen[0] = 1.0 / width;
    _reflectionScreen[1] = 1.0 / height;
    // Glossy past 0.25 only when asked: nought keeps the sharp window.
    _reflectionScreen[2] = math.max(options.glossyRoughness, 0.0);
    _reflectionScreen[3] = options.resolvedDebugView.code.toDouble();

    _reflectionCameraData[0] = _reflectionCamera.x;
    _reflectionCameraData[1] = _reflectionCamera.y;
    _reflectionCameraData[2] = _reflectionCamera.z;
    // The fade with depth, in the two spare lanes; no fade unless its end is
    // beyond its start.
    _reflectionCameraData[3] = options.fadeStart;
    // With the position, the axis the buffer measures its depths along; see
    // `WorldAt`.
    view.camera.readForward(_reflectionForward);
    _reflectionForwardData[0] = _reflectionForward.x;
    _reflectionForwardData[1] = _reflectionForward.y;
    _reflectionForwardData[2] = _reflectionForward.z;
    _reflectionForwardData[3] = options.fadeEnd;

    // The cube the lit pass reflected, and the strength it read it at — the
    // same choice `_encodeNode` makes for a draw with no probe. **No levels
    // while the scene has probes**: a probe is chosen per object, this pass
    // sees pixels, and taking the sky's reflection out of a room its probe
    // lit would put a hole where the room's own reflection was. There the
    // hit is added as it always was. Bound either way, as the lit stage's
    // cube is, and left out only on a device with no cubes at all.
    final environment = sceneGraph.environment ?? _environmentFallback(device);
    final replaces =
        sceneGraph.environment != null &&
        environment != null &&
        sceneGraph.probes.isEmpty;
    _reflectionInfo.environment
      ..[0] = replaces ? sceneGraph.environmentLevels.toDouble() : 0.0
      // Turned and dimmed as the lit pass read it, so what is taken away
      // is what was added.
      ..[1] =
          luxToEngine(sceneGraph.ambientIntensity) *
          (replaces ? sceneGraph.environmentIntensity : 1.0)
      ..[2] = replaces ? sceneGraph.environmentRotation : 0.0;

    _reflectionInfo.viewProjection.setAll(0, viewProjection.storage);
    _reflectionInfo.inverseViewProjection.setAll(0, inverse.storage);

    final scale = options.resolvedResolutionScale;
    final split = scale < 1.0 && _holdsNegative(target.format);
    final change = split
        ? resources.transient(
            RenderTargetDescriptor(
              width: math.max(1, (target.width * scale).round()),
              height: math.max(1, (target.height * scale).round()),
              format: target.format,
            ),
          )
        : null;
    // `environment.w`: the draw's part — whole, or the smaller draw's
    // change and then its application; see `kWhole` in the stage.
    _reflectionInfo.environment[3] = split
        ? _reflectionDelta
        : _reflectionWhole;
    drawFullscreen(
      FullscreenDraw(
        target: change ?? target,
        fragment: _reflectionShader,
        textures: <String, TextureHandle>{
          'scene_texture': scene,
          'surface_texture': surface,
          'blue_noise_texture': _blueNoise,
          'environment_texture': ?environment,
        },
        uniforms: <String, Map<String, Float32List>>{
          _reflectionInfo.name: _reflectionInfo.members,
          _noiseInfo.name: _noiseInfo.members,
        },
        // Nearest on the surface buffer, as every other reader of it takes:
        // a filtered tap at a silhouette averages the object's depth with the
        // background behind it and reports a surface where there is none,
        // which the march then "hits".
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
          'environment_texture': Renderer._environmentSampler,
        },
      ),
    );
    if (change != null) {
      // The change, filtered up, in the surface slot: the apply draw reads
      // nothing else of the stage's, and a slot of its own would be a
      // binding on four backends for one draw. Every sampler the stage
      // declares is still bound.
      _reflectionInfo.environment[3] = _reflectionApply;
      drawFullscreen(
        FullscreenDraw(
          target: target,
          fragment: _reflectionShader,
          textures: <String, TextureHandle>{
            'scene_texture': scene,
            'surface_texture': change,
            'blue_noise_texture': _blueNoise,
            'environment_texture': ?environment,
          },
          uniforms: <String, Map<String, Float32List>>{
            _reflectionInfo.name: _reflectionInfo.members,
            _noiseInfo.name: _noiseInfo.members,
          },
          samplers: const <String, SamplerDescriptor>{
            'surface_texture': SamplerDescriptor.linearClamp,
            'environment_texture': Renderer._environmentSampler,
          },
        ),
      );
    }
    developer.Timeline.finishSync();
    return target;
  }

  /// Whether a target of [format] holds the negative change a split
  /// reflection pass writes: a float one does, eight bits do not.
  static bool _holdsNegative(TextureFormat format) =>
      format == TextureFormat.r16g16b16a16Float ||
      format == TextureFormat.r32g32b32a32Float;

  /// Writes the scene's log luminance into [target], the small texture the
  /// exposure meter reads back.
  void _encodeLuminance({
    required TextureHandle target,
    required TextureHandle scene,
  }) {
    developer.Timeline.startSync('Renderer.luminance');
    final shader = shaders['Luminance'];
    if (shader == null) {
      throw StateError(
        'The bundle has no "Luminance" fragment shader, which auto exposure '
        'meters with. Rebuild it with tool/build_shaders.sh.',
      );
    }
    // One texel of the *target*, which is the footprint each of its texels
    // averages over — see luminance.frag — and the two ends of the encoding
    // the meter decodes with.
    _luminanceParams[0] = 1.0 / math.max(target.width, 1);
    _luminanceParams[1] = 1.0 / math.max(target.height, 1);
    _luminanceParams[2] = ExposureMeter.floorStops;
    _luminanceParams[3] = 1.0 / ExposureMeter.rangeStops;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: shader,
        textures: <String, TextureHandle>{_kSceneTextureSlot: scene},
        uniforms: <String, Map<String, Float32List>>{
          _luminanceInfo.name: _luminanceInfo.members,
        },
      ),
    );
    developer.Timeline.finishSync();
  }

  /// Asks for the luminance target's bytes and hands them to the adapter when
  /// they arrive. Returns at once; the answer is a frame or two away.
  ///
  /// Not while the last ask is still unanswered — see [_meterInFlight]. The
  /// pass that wrote the target has run either way; what is skipped is the
  /// copy and the download behind it, and the frame is metered again the
  /// frame after the answer lands.
  /// [views] is what each per-view adapter meters its own rectangle of —
  /// `gfx-22n`. Empty, or per-view metering switched off, and there is one
  /// adapter reading the whole histogram, as there always was.
  void _meterExposure(
    TextureHandle target,
    AutoExposureSettings settings, {
    List<CameraView> views = const <CameraView>[],
  }) {
    final adapter = _autoExposure;
    if (adapter == null || _meterInFlight) return;
    _meterInFlight = true;
    // **`Future.sync`, and it is what makes the sentence above true.** A
    // refusal is synchronous by contract — `readbackRegionOf` throws an
    // `ArgumentError` before any future exists, which is exactly what the
    // conformance check tests for — and the backends throw on their own
    // account too: WebGL2 refuses a fence when the context has been lost,
    // flutter_gpu throws rather than returning false when a copy or a submit
    // is refused. Called bare, every one of those would leave the handler
    // below untouched and come out of this node, so a lost context would
    // take the whole frame down. Wrapped, the throw is the future's failure,
    // where it is counted — and `whenComplete` clears the flag, without which
    // the meter would never ask the device again.
    Future<ByteData>.sync(() => device.readback(target))
        .then(
          (ByteData bytes) {
            // The frame's own exposure first: it is what a single-view frame
            // uses, what `FrameResult.exposure` reports, and where a view
            // joining later starts from.
            adapter.meter(bytes, settings);
            if (!settings.perView) return;
            // Then each view's own rectangle of the same bytes. One readback,
            // several histograms — see `ExposureMeter._histogram`, which is
            // why this costs no extra pass and no extra download.
            for (var i = 0; i < _viewExposure.length && i < views.length; i++) {
              final rect = views[i].viewportFraction;
              _viewExposure[i].meter(
                bytes,
                settings,
                within: MeterRect(
                  x: rect.x,
                  y: rect.y,
                  width: rect.width,
                  height: rect.height,
                ),
              );
            }
          },
          // A refused copy leaves the exposure where it was, which is the
          // right picture for a frame, and is counted rather than swallowed
          // so a meter that has stopped hearing back is visible as a number.
          onError: (Object _, StackTrace _) {
            _meterFailures++;
          },
        )
        .whenComplete(() => _meterInFlight = false);
  }

  /// Reduces [surface] into [target], the small grid the occlusion readback
  /// takes — `C3`, `depth_pyramid.frag`.
  void _encodeDepthPyramid({
    required TextureHandle target,
    required TextureHandle surface,
    required double far,
  }) {
    developer.Timeline.startSync('Renderer.depthPyramid');
    final shader = shaders['DepthPyramid'];
    if (shader == null) {
      throw StateError(
        'The bundle has no "DepthPyramid" fragment shader, which hi-Z '
        'occlusion reads the depth back through. Rebuild it with '
        'tool/build_shaders.sh.',
      );
    }
    final block = _depthPyramidInfo.block;
    block[0] = 1.0 / math.max(target.width, 1);
    block[1] = 1.0 / math.max(target.height, 1);
    block[2] = surface.width / math.max(target.width, 1);
    block[3] = surface.height / math.max(target.height, 1);
    _depthPyramidInfo.range[0] = far > 0.0 ? 1.0 / far : 0.0;
    drawFullscreen(
      FullscreenDraw(
        target: target,
        fragment: shader,
        textures: <String, TextureHandle>{'surface_texture': surface},
        uniforms: <String, Map<String, Float32List>>{
          _depthPyramidInfo.name: _depthPyramidInfo.members,
        },
        // Nearest: a depth filtered across a silhouette is the depth of
        // neither surface, and the reduction wants the ones that are there.
        samplers: const <String, SamplerDescriptor>{
          'surface_texture': SamplerDescriptor.nearestClamp,
        },
      ),
    );
    developer.Timeline.finishSync();
  }

  /// Asks for the depth pyramid's bytes and hands them to [_hiZ] with the
  /// view they were seen through. Returns at once; the reading lands a frame
  /// or two later, and until then the occlusion test answers "visible".
  ///
  /// One ask at a time, and a refused copy costs nothing but the reading —
  /// the same shape as [_meterExposure], for its reasons.
  void _readDepthPyramid(
    TextureHandle target, {
    required CameraNode camera,
    required double aspect,
  }) {
    final hiZ = _hiZ;
    if ((hiZ == null && _sceneDepths.isEmpty) || _pyramidInFlight) return;
    _pyramidInFlight = true;
    final epoch = _hiZEpoch;
    final readings = <SceneDepthReading>[..._sceneDepths];
    final depthEpoch = _sceneDepthEpoch;
    final viewProjection = _finiteViewProjection(camera, aspect);
    final eye = camera.readViewOrigin();
    final forward = camera.readForward();
    final far = _DepthConvention._finiteFar(camera.projection);
    Future<ByteData>.sync(() => device.readback(target))
        .then((ByteData bytes) {
          // The scene-depth readings asked when this was, unless the
          // origin moved while it was in the air: its places are elsewhere.
          if (depthEpoch == _sceneDepthEpoch) {
            for (final reading in readings) {
              acceptSceneDepth(
                reading,
                bytes,
                viewProjection: viewProjection,
                eye: eye,
                forward: forward,
                far: far,
                camera: camera,
              );
            }
          }
          // Thrown away while it was in the air: a frame since has run
          // without hi-Z, and the scene this saw is not one to trust.
          if (hiZ == null || epoch != _hiZEpoch) return;
          hiZ.accept(
            bytes,
            viewProjection: viewProjection,
            eye: eye,
            forward: forward,
            far: far,
            camera: camera,
          );
        }, onError: (Object _, StackTrace _) {})
        .whenComplete(() => _pyramidInFlight = false);
  }

  /// The occlusion buffer when the setting asks for it, and null otherwise:
  /// what the composite multiplies in, or the fog pass before it.
  TextureHandle? _occlusionOf(TextureHandle? ao, RenderSettings settings) =>
      ao != null && settings.ambientOcclusion.enabled ? ao : null;

  /// The contact shadow on the same terms — `gfx-76n`.
  TextureHandle? _contactOf(
    TextureHandle? contactShadow,
    RenderSettings settings,
  ) => contactShadow != null && settings.contactShadows.enabled
      ? contactShadow
      : null;

  /// The final pass: bloom in, tone map, sRGB, then the debug overlay on top.
  ///
  /// One pass for both because the overlay has to land on the finished image
  /// but must not be a separate render target — and because keeping the pass
  /// open is free, while a second one would reload the attachment.
  ///
  /// Returns the number of overlay line segments drawn, and how many draws
  /// the composite itself made — one, or one per view when `gfx-22n`'s
  /// per-view exposure is on. Counted rather than assumed: the node used to
  /// add a hardcoded one, which was true for as long as there was one draw
  /// and silently wrong the moment there were two.
  _CompositeCounts _encodeComposite({
    required TextureHandle target,
    required TextureHandle scene,
    required TextureHandle? bloom,
    required TextureHandle? ao,
    required TextureHandle? contactShadow,
    TextureHandle? localExposure,
    required TextureHandle? surface,
    required TextureHandle? shadowView,
    TextureHandle? velocity,
    required Scene sceneGraph,
    required List<CameraView> views,
    required RenderSettings settings,
    required int width,
    required int height,
  }) {
    final pass = device.beginRenderPass(
      RenderPassDescriptor(
        label: _passLabel,
        colors: <ColorTarget>[
          ColorTarget(texture: target, loadAction: LoadAction.dontCare),
        ],
      ),
    );

    final full = ScreenRect(width: width, height: height);
    pass.setState(
      Renderer._kFullscreenState.copyWith(
        viewport: PassViewport.ofRect(full),
        scissor: full,
      ),
    );

    // `gfx-22n`. One draw covering everything, unless each view is exposing
    // itself — then one draw per view, scissored to its own rectangle, so the
    // exposure in the uniform is the one that view metered. With per-view
    // metering off, or with a single view, this is the one full-frame draw it
    // has always been and the bytes are the bytes 130 goldens hold.
    final perView =
        settings.autoExposure.enabled &&
        settings.autoExposure.perView &&
        views.length > 1;

    final mix = CompositeMix(
      showSurfaceBuffer: settings.showSurfaceBuffer,
      showPointShadowDebug: settings.showPointShadowDebug,
      showShadowMap: settings.showShadowMap || settings.showStaticShadowMap,
      hasShadowView: shadowView != null,
      hasGlow: bloom != null,
      exposure: _exposureFor(settings),
      bloomIntensity: settings.bloom.intensity,
      tonemap: settings.tonemap,
      curve: settings.tonemapCurve,
      showVelocity: settings.showVelocity,
      hasVelocity: velocity != null,
    );
    _compositeParams[0] = mix.exposure;
    _compositeParams[1] = mix.bloomIntensity;
    // `L2`: a display transform in place of the curve, when one is set or
    // the curve is the table the engine ships — and never for a raw view,
    // which the mix has already told to leave the colour alone.
    // `R9`: the extended output is exposed but not curved.
    final display = mix.tonemap == 0.0 || _extendedOutput
        ? null
        : settings.look.displayTransform ??
              (settings.tonemapCurve == TonemapCurve.aces2
                  ? DisplayTransform(
                      texture: EngineTables.of(device).aces2Display,
                      size: EngineTables.aces2DisplaySize,
                    )
                  : null);
    _compositeParams[2] = _extendedOutput
        ? 0.0
        : display != null
        ? 6.0
        : mix.tonemap;
    _compositeContact[1] = display?.size.toDouble() ?? 0.0;

    pass.bindPipeline(
      _postPipeline(
        _compositePipeline,
        _compositeShader,
        (p) => _compositePipeline = p,
      ),
    );
    pass.bindVertexBuffer(_fullscreenTriangle, 3);
    pass.bindIndexBuffer(_identityIndices(3), IndexType.int16, 3);
    pass.bindTexture(_compositeShader, _kSceneTextureSlot, switch (mix.view) {
      // Non-null by construction: [CompositeMix] only picks these when it was
      // told the texture exists.
      CompositeView.shadowMap => shadowView!,
      CompositeView.surfaceBuffer => surface ?? scene,
      CompositeView.scene => scene,
      CompositeView.velocity => velocity!,
    }, sampler: Renderer._clampSampler);
    // With bloom culled there is still a sampler to satisfy, and the scene
    // itself is the cheapest texture to hand it — [CompositeMix] set the
    // intensity to zero for exactly this case, so its contribution is
    // multiplied out. The two knobs come from one object because nothing in the
    // shader would notice them disagreeing.
    pass.bindTexture(
      _compositeShader,
      _kBloomTextureSlot,
      mix.usesGlow ? bloom! : scene,
      sampler: Renderer._clampSampler,
    );
    // The same shape as the glow above, with the opposite neutral: unoccluded
    // is white, and `fallbackAlbedo` is a 1×1 opaque white that already exists
    // for exactly this kind of "a sampler must have something in it". The
    // strength is zeroed alongside it, so the stand-in is multiplied out rather
    // than relied upon — either alone would do, and having both means a
    // mismatch between them cannot darken anything.
    //
    // `S4`: none of it when the fog laid it on the surface already. Read and
    // cleared here, so a frame whose fog did not run starts from false.
    final applied = _occlusionBeforeFog;
    _occlusionBeforeFog = false;
    final occlusion = applied ? null : _occlusionOf(ao, settings);
    _compositeParams[3] = occlusion == null
        ? 0.0
        : settings.ambientOcclusion.strength;
    // `L5`: the buffer's rgb is light only when the indirect method drew it;
    // otherwise it is the occlusion again, or the white stand-in.
    _compositeContact[2] =
        occlusion != null &&
            settings.ambientOcclusion.method == AmbientOcclusionMethod.ssil
        ? 1.0
        : 0.0;
    _compositeAoTexel[0] = 1.0 / math.max(occlusion?.width ?? 1, 1);
    _compositeAoTexel[1] = 1.0 / math.max(occlusion?.height ?? 1, 1);
    pass.bindTexture(
      _compositeShader,
      _kAoTextureSlot,
      occlusion ?? fallbackAlbedo,
      sampler: Renderer._clampSampler,
    );
    // `gfx-76n`, the same pairing once more: unoccluded is white, the 1×1 white
    // stands in when the node was culled, and the strength is zeroed beside it
    // so the stand-in is multiplied out rather than trusted. Its own strength
    // and not the occlusion's — a scene may want a seam at a join without
    // wanting ambient occlusion, and folding the two would make one of those
    // settings silently govern the other.
    final contact = applied ? null : _contactOf(contactShadow, settings);
    _compositeContact[0] = contact == null
        ? 0.0
        : settings.contactShadows.strength.clamp(0.0, 1.0);
    // `R7`: the stops, or a black stand-in at a strength of nought.
    _compositeContact[3] = localExposure == null
        ? 0.0
        : settings.localExposure.strength.clamp(0.0, 1.0);
    // `P2`: the lens's bend, nought off exactly.
    _compositeInfo.lens[0] = settings.look.distortion;
    // `P6`, `A5.22`: the sides of the wipe where the scene holds display
    // values, which the composite passes through its encode alone.
    final debug = settings.debugView;
    _compositeInfo.lens[1] = _debugCompositeSides(debug);
    _compositeInfo.lens[2] = debug.split.clamp(0.0, 1.0);
    // A shadow map in the scene slot is shown as its red channel in grey:
    // its other channels hold whatever its format leaves there, which is not
    // the same on every device. See `lens.w` in `composite.frag`.
    _compositeInfo.lens[3] = mix.view == CompositeView.shadowMap ? 1.0 : 0.0;
    pass.bindTexture(
      _compositeShader,
      'local_exposure_texture',
      localExposure ?? fallbackBlack,
      sampler: Renderer._clampSampler,
    );
    pass.bindTexture(
      _compositeShader,
      _kContactShadowTextureSlot,
      contact ?? fallbackAlbedo,
      sampler: Renderer._clampSampler,
    );

    // The colour table, or nothing — `gfx-18n`. The same pairing as the two
    // samplers above: a texture is always bound because a declared sampler
    // with nothing in it is a native crash on Metal, and the strength is
    // zeroed alongside it so the stand-in is never read. Its size comes off
    // the texture rather than from a field: a strip is N² by N, so the height
    // *is* N, and a table whose two dimensions disagree about that is a table
    // the engine should not be guessing about.
    final look = settings.look;
    // `R9`: a table is authored for the SDR range.
    final lut = look.gradesThroughLut && !_extendedOutput ? look.lut : null;
    _compositeAoTexel[2] = lut == null ? 0.0 : look.lutStrength.clamp(0.0, 1.0);
    _compositeAoTexel[3] = (lut?.height ?? 2).toDouble();
    pass.bindTexture(
      _compositeShader,
      _kLutTextureSlot,
      lut ?? fallbackAlbedo,
      sampler: Renderer._clampSampler,
    );
    // `L2`, the same pairing: the table when the curve reads one, the
    // stand-in otherwise, never unbound.
    pass.bindTexture(
      _compositeShader,
      'display_texture',
      display?.texture ?? fallbackAlbedo,
      sampler: Renderer._clampSampler,
    );

    // Neutral is (1, 1, 0, 0) and (0, …, 0, aspect), which the shader relies on
    // being exact: every golden in the repository goes through this block, and a
    // default that only nearly cancels moves all of them by a bit each.
    _compositeLook[0] = look.contrast;
    _compositeLook[1] = look.saturation;
    _compositeLook[2] = look.temperature;
    _compositeLook[3] = math.max(look.chromaticAberration, 0.0);
    _compositeLookMore[0] = look.vignette.clamp(0.0, 1.0);
    _compositeLookMore[1] = look.vignetteRoundness.clamp(0.0, 1.0);
    // `R5`: an upscaled frame takes its grain after the upscale instead.
    _compositeLookMore[2] = _upscales(settings)
        ? 0.0
        : math.max(look.grain, 0.0);
    // The vignette is computed in UV space, which is square while the frame is
    // not — without this the falloff is an ellipse on screen.
    _compositeLookMore[3] = height <= 0 ? 1.0 : width / height;

    // `gfx-24n`. Zero exactly, and every golden depends on it: the shader
    // skips the whole branch at zero rather than adding a noise that rounds
    // to nothing, because "rounds to nothing" is a claim about the target's
    // bit depth and not about the arithmetic.
    // `R9`: a float target does not band.
    _compositeOutputEncode[0] = _extendedOutput
        ? 0.0
        : math.max(look.dither, 0.0);
    _compositeOutputEncode[1] = look.whiteBalance.clamp(-1.0, 1.0);
    _compositeOutputEncode[2] = look.tint.clamp(-1.0, 1.0);
    // The grain's frame, one to sixty-one, or nought for grain that stays.
    _compositeOutputEncode[3] = _grainFrame(look);

    // `gfx-27n`. Written every frame rather than only when set, because the
    // buffers are reused across frames and a grade left in one would apply to
    // the next scene that did not ask for it.
    final lift = look.lift;
    _compositeLift[0] = lift?.r ?? 0.0;
    _compositeLift[1] = lift?.g ?? 0.0;
    _compositeLift[2] = lift?.b ?? 0.0;
    final gamma = look.gamma;
    // Guarded away from zero: the shader raises to one over this, and an
    // exponent of infinity is a black frame rather than a loud failure.
    _compositeGamma[0] = math.max(gamma?.r ?? 1.0, 1e-3);
    _compositeGamma[1] = math.max(gamma?.g ?? 1.0, 1e-3);
    _compositeGamma[2] = math.max(gamma?.b ?? 1.0, 1e-3);
    final gain = look.gain;
    _compositeGain[0] = gain?.r ?? 1.0;
    _compositeGain[1] = gain?.g ?? 1.0;
    _compositeGain[2] = gain?.b ?? 1.0;

    // The whole block, every member at once, because a bind replaces the
    // block rather than patching it: rebinding with `params` alone would
    // leave a per-view frame with no look, no grade and an occlusion texel of
    // zero.
    pass.bindBlock(_compositeShader, _compositeInfo);
    _bindFragCoord(pass, _compositeShader, target);
    var draws = 1;
    if (!perView) {
      pass.draw();
    } else {
      draws = views.length;
      for (var i = 0; i < views.length; i++) {
        final rect = Renderer._viewportPixels(
          views[i].viewportFraction,
          width,
          height,
        );
        // The scissor as well as the viewport: the covering triangle is
        // oversized on purpose, so a viewport alone would leave each draw
        // painting the whole attachment with that view's exposure and the
        // last one would win.
        pass
          ..setViewport(PassViewport.ofRect(rect))
          ..setScissor(rect);
        _compositeParams[0] = _exposureForView(settings, i);
        pass
          ..bindBlock(_compositeShader, _compositeInfo)
          ..draw();
      }
      // Back to the whole frame, because the overlay loop below sets its own
      // viewport and trusts the scissor to be the pass's.
      pass
        ..setViewport(PassViewport.ofRect(full))
        ..setScissor(full);
    }

    // `A3`: the display-referred layer over the finished picture, when the
    // picture is the scene's — a debug buffer in its place shows no labels.
    // Read and cleared here, as the fog's flag is.
    final layer = _displayLayer;
    _displayLayer = null;
    if (layer != null && mix.view == CompositeView.scene) {
      draws += _encodeDisplayOverlay(pass, layer);
    }

    if (!settings.debug.anyEnabled &&
        settings.highlighted.isEmpty &&
        settings.highlightedInstances.isEmpty &&
        _debugLines.isEmpty) {
      pass.submit();
      return _CompositeCounts(lines: 0, draws: draws);
    }

    // `A5.22`: the overlay follows the wipe — on one side of it when the
    // debug view says so, the whole frame otherwise.
    if (settings.debugView.overlays != DebugWipeSide.both) {
      pass.setScissor(_overlayScissor(settings.debugView, full, width));
    }
    var lines = 0;
    for (final view in views) {
      final rect = Renderer._viewportPixels(
        view.viewportFraction,
        width,
        height,
      );
      final vw = rect.width;
      final vh = rect.height;
      // The viewport alone, inside a scissor that already covers the whole
      // frame: the overlay is clipped by the pass, not by the view.
      pass.setViewport(PassViewport.ofRect(rect));

      if (_encodeDebugLines(
        encoder: pass,
        scene: sceneGraph,
        view: view,
        viewProjection: _viewProjection(view.camera, vw / vh),
        aspect: vw / vh,
        settings: settings,
      )) {
        lines += debugDraw.lineCount;
      }
    }
    pass.submit();
    return _CompositeCounts(lines: lines, draws: draws);
  }
}

/// What [_encodeComposite] drew: overlay line segments and the composite's
/// own draws.
final class _CompositeCounts {
  const _CompositeCounts({required this.lines, required this.draws});

  final int lines;
  final int draws;
}

/// `ReflectionInfo.environment.w` for the single draw at the picture's size
/// — `kWhole` in `reflections.frag`.
const double _reflectionWhole = 0.0;

/// `environment.w` for the smaller draw that writes only the change the
/// reflection makes — `kDelta`.
const double _reflectionDelta = 1.0;

/// `environment.w` for the draw that adds that change to the picture —
/// `kApply`.
const double _reflectionApply = 2.0;
