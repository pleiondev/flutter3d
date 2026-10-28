/// Weighted blended transparency — `R8`: the transparent half of every view,
/// drawn into two targets of its own in any order and laid over the scene by
/// one full-screen resolve.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **Only when `RenderSettings.transparency` asks.** With the default,
/// [TransparencyMode.sorted], none of this runs: the scene pass draws its
/// transparent half back to front as it always has, and `FogInfo.forward.w`
/// stays nought, which is the value that leaves every stage's output as it
/// was.
///
/// Asked, the scene pass draws the opaque half and the sky, the x-ray stage
/// after them, and stores its depth; it keeps each view's transparent draws
/// rather than drawing them. Then, in passes of their own:
///
/// 1. **The layers.** Every transparent draw adds its weighted colour into
///    the accumulation target and multiplies the revealage target by what it
///    lets through, tested against the stored depth and writing none. One
///    pass with both targets attached where the device can blend them
///    differently (`supportsIndependentBlend`); two passes otherwise, one per
///    target, the list drawn in each.
/// 2. **The resolve and what follows it.** The scene target loaded, the
///    weighted average laid over it with the premultiplied source-over, and
///    the contributors drawn after, against the same depth — so a particle in
///    front of a pane stays in front of it, as it does sorted.
///
/// The x-ray silhouettes stay in the scene pass, under the glass rather than
/// over it: their stencil marks are the scene pass's, and a silhouette seen
/// through a window is behind that window.
part of 'renderer.dart';

/// How a transparent draw blends into the weighted blended targets: the
/// accumulation's equation on attachment zero, and the revealage's on
/// attachment one where both are attached. See `Renderer._encodeNode`.
final class _OrderIndependentBlend {
  const _OrderIndependentBlend({required this.first, this.second});

  /// The blend on attachment zero, the accumulation.
  final BlendState first;

  /// The blend on attachment one, the revealage, or null when it is not
  /// attached.
  final BlendState? second;
}

/// One view's share of the transparent half, kept by the scene pass for the
/// passes after it. Everything [_TransparencyPasses._restoreView] needs to put
/// the renderer back where it stood when the view was drawn.
///
/// [transmissive] is the opaque half's glass, kept only on a frame the scene
/// splits around a copy of itself — `M3`, `renderer_transmission_pass.dart` —
/// and empty on every other.
///
/// [rect] is the viewport the view drew through and [target] its rectangle
/// of the target, the scissor. They differ only for a window of a larger
/// frame (`CameraViewSettings.window`), whose viewport is the frame's.
final class _DeferredTransparency {
  const _DeferredTransparency({
    required this.view,
    required this.rect,
    required this.target,
    required this.viewProjection,
    required this.wireframe,
    required this.clustered,
    required this.eye,
    required this.forward,
    required this.transparent,
    required this.transmissive,
  });

  final CameraView view;
  final ScreenRect rect;
  final ScreenRect target;
  final vm.Matrix4 viewProjection;
  final bool wireframe;
  final bool clustered;
  final vm.Vector3 eye;
  final vm.Vector3 forward;
  final List<MeshNode> transparent;
  final List<MeshNode> transmissive;
}

/// The weighted blended targets a frame's transparent layers are drawn into.
final class _WeightedBlendedTargets {
  const _WeightedBlendedTargets({
    required this.accumulation,
    required this.revealage,
    required this.depth,
  });

  /// Where the layers' weighted colours are summed.
  final TextureHandle accumulation;

  /// Where the product of one minus every layer's alpha is kept.
  final TextureHandle revealage;

  /// The scene's depth, one-sample, the layers are tested against.
  final TextureHandle depth;
}

extension _TransparencyPasses on Renderer {
  /// What the accumulation target is blended with: both terms added in every
  /// channel, alpha included. The resolve divides the summed colour by the
  /// summed weighted alpha, so the alpha has to add up here — which
  /// [BlendState.additive], keeping the destination's alpha, no longer does.
  static const BlendState _accumulationBlend = BlendState(
    sourceColorFactor: BlendFactor.one,
    destinationColorFactor: BlendFactor.one,
    sourceAlphaFactor: BlendFactor.one,
    destinationAlphaFactor: BlendFactor.one,
  );

  /// What the revealage target is blended with: the destination times one
  /// minus the source, which the stage writes as the layer's alpha in every
  /// channel. Cleared to one, it ends as the product of one minus every
  /// layer's alpha — how much of the scene still shows.
  static const BlendState _revealageBlend = BlendState(
    sourceColorFactor: BlendFactor.zero,
    destinationColorFactor: BlendFactor.oneMinusSourceColor,
    sourceAlphaFactor: BlendFactor.zero,
    destinationAlphaFactor: BlendFactor.oneMinusSourceAlpha,
  );

  /// The resolve: premultiplied source-over, no depth.
  static const PassState _resolveState = PassState(
    primitiveType: PrimitiveType.triangle,
    cullMode: CullMode.none,
    blend: BlendState.alphaBlend,
    depthWrite: false,
    depthCompare: CompareFunction.always,
  );

  /// The accumulation, the revealage and the depth the scene pass stores for
  /// the passes after it, made the first time a frame asks.
  ///
  /// The depth is one-sample, which is why the scene pass does not
  /// multisample while these are in use: every target of a pass must agree
  /// on its sample count, and the layers' targets are read by the resolve,
  /// so they are one-sample themselves.
  _WeightedBlendedTargets _weightedBlendedTargets() {
    TextureHandle make(TextureFormat format) => device.createTexture(
      RenderTargetDescriptor(
        width: _targetWidth,
        height: _targetHeight,
        format: format,
        storageMode: StorageMode.devicePrivate,
      ),
    );
    final accumulation = _wboitAccumulation ??= make(hdrFormat);
    final revealage = _wboitRevealage ??= make(hdrFormat);
    return _WeightedBlendedTargets(
      accumulation: accumulation,
      revealage: revealage,
      depth: _storedSceneDepth(),
    );
  }

  /// A one-sample depth that outlives the scene pass, made the first time a
  /// frame asks: for the transparent layers here, and for the transparent
  /// pass after a copy of the scene — `M3`. The scene's own depth is tile
  /// memory and holds nothing once its pass ends.
  TextureHandle _storedSceneDepth() => _wboitDepth ??= device.createTexture(
    RenderTargetDescriptor(
      width: _targetWidth,
      height: _targetHeight,
      format: device.defaultDepthStencilFormat,
      storageMode: StorageMode.devicePrivate,
    ),
  );

  /// Puts back what the scene pass had set for [deferred]'s view when it drew
  /// it: the camera the lit stages read, and the light clusters, rebuilt only
  /// when another view has been cut since. And, while a copy of the scene is
  /// lent, where this view sits in it — `M3`.
  void _restoreView(
    _DeferredTransparency deferred, {
    required bool rebuildClusters,
  }) {
    _cameraData[0] = deferred.eye.x;
    _cameraData[1] = deferred.eye.y;
    _cameraData[2] = deferred.eye.z;
    _forwardData[0] = deferred.forward.x;
    _forwardData[1] = deferred.forward.y;
    _forwardData[2] = deferred.forward.z;
    _fogInfo.projection[0] =
        deferred.view.camera.projection is OrthographicProjection ? 1.0 : 0.0;
    _clustersActive = deferred.clustered;
    _aimSceneColor(deferred);
    if (deferred.clustered && rebuildClusters) {
      final projection = deferred.view.camera.projection;
      _lightClusters.build(
        _frameLights,
        deferred.viewProjection,
        near: projection.near,
        far: _DepthConvention._finiteFar(projection),
      );
      _lightListEpoch++;
    }
  }

  /// Opens [pass] on [deferred]'s viewport, as the scene pass opens a view.
  void _beginView(
    PassEncoder pass,
    _DeferredTransparency deferred,
    FramePassState state,
  ) {
    _drawingView(deferred.rect);
    pass.setState(
      Renderer._kSceneViewState.copyWith(
        viewport: PassViewport.ofRect(deferred.rect),
        // The view's rectangle of the target: a window of a larger frame
        // keeps the frame's own viewport, which reaches past it — see the
        // scene pass.
        scissor: deferred.target,
        polygonMode: deferred.wireframe ? PolygonMode.line : PolygonMode.fill,
      ),
    );
    state
      ..depthCompare = CompareFunction.less
      ..invalidatePipeline();
  }

  /// Draws [views]' transparent halves into the weighted blended targets,
  /// resolves them over the scene target, and draws [contributors] after —
  /// the passes the module comment lists, in its order.
  ///
  /// [sceneDepth] is the surface buffer where the scene pass attached it.
  /// Nothing here attaches it, and the layers write their revealage where it
  /// would be, so what it holds is the opaque half's depth — what a
  /// contributor that reads it wants.
  void _encodeWeightedBlended({
    required Scene scene,
    required List<_DeferredTransparency> views,
    required RenderSettings settings,
    required int width,
    required int height,
    required SceneShadows shadows,
    required _SceneProbes probes,
    required FramePassState passState,
    required List<PassContributor> contributors,
    TextureHandle? sceneDepth,
  }) {
    final targets = _weightedBlendedTargets();
    final independent = device.features.has(DeviceFeature.independentBlend);
    final multiView = views.length > 1;

    // The layers. `forward.w` names what the stages write: both shares at
    // once (3), or the accumulation's (1) and then the revealage's (2).
    void drawLayers({
      required List<ColorTarget> colors,
      required double mode,
      required _OrderIndependentBlend blend,
    }) {
      final pass = _turnDepth(
        device.beginRenderPass(
          RenderPassDescriptor(
            label: _passLabel,
            colors: colors,
            depth: DepthTarget(
              texture: targets.depth,
              loadAction: LoadAction.load,
              storeAction: StoreAction.store,
            ),
          ),
        ),
        reversed: _depthReversed,
      );
      _forwardData[3] = mode;
      // The opaque half's depth, unattached here, for a layer whose material
      // reads the scene behind it — version 2 of the material language.
      _sceneDepthRead = sceneDepth;
      for (final deferred in views) {
        if (deferred.transparent.isEmpty) continue;
        _restoreView(deferred, rebuildClusters: multiView);
        _beginView(pass, deferred, passState);
        for (final node in deferred.transparent) {
          _encodeNode(
            encoder: pass,
            node: node,
            scene: scene,
            settings: settings,
            viewProjection: deferred.viewProjection,
            shadows: shadows,
            probes: probes,
            lights: _frameLights,
            shadowSlots: _shadowSlots,
            state: passState,
            orderIndependent: blend,
          );
        }
      }
      _sceneDepthRead = null;
      pass.submit();
    }

    final accumulation = ColorTarget(
      texture: targets.accumulation,
      clearValue: ClearColor.transparentBlack,
    );
    final revealage = ColorTarget(
      texture: targets.revealage,
      clearValue: ClearColor(1.0, 1.0, 1.0, 1.0),
    );
    if (independent) {
      drawLayers(
        colors: <ColorTarget>[accumulation, revealage],
        mode: 3.0,
        blend: const _OrderIndependentBlend(
          first: _accumulationBlend,
          second: _revealageBlend,
        ),
      );
    } else {
      drawLayers(
        colors: <ColorTarget>[accumulation],
        mode: 1.0,
        blend: const _OrderIndependentBlend(first: _accumulationBlend),
      );
      drawLayers(
        colors: <ColorTarget>[revealage],
        mode: 2.0,
        blend: const _OrderIndependentBlend(first: _revealageBlend),
      );
    }
    // Nought again before anything else binds the block: the view model,
    // a probe's capture and the next frame all draw sorted.
    _forwardData[3] = 0.0;

    // The resolve, over the whole target at once — each view's layers are
    // already inside its own viewport — and then the contributors, view by
    // view, as the scene pass would have drawn them.
    final hdr = _hdrColor!;
    final pass = _turnDepth(
      device.beginRenderPass(
        RenderPassDescriptor(
          label: _passLabel,
          colors: <ColorTarget>[
            ColorTarget(texture: hdr, loadAction: LoadAction.load),
          ],
          depth: DepthTarget(
            texture: targets.depth,
            loadAction: LoadAction.load,
          ),
        ),
      ),
      reversed: _depthReversed,
    );
    pass
      ..setState(
        _resolveState.copyWith(
          viewport: PassViewport.of(hdr),
          scissor: ScreenRect.of(hdr),
        ),
      )
      ..bindPipeline(
        _postPipeline(
          _wboitResolvePipeline,
          _wboitResolveShader,
          (p) => _wboitResolvePipeline = p,
        ),
      )
      ..bindVertexBuffer(_fullscreenTriangle, 3)
      ..bindIndexBuffer(_identityIndices(3), IndexType.int16, 3)
      ..bindTexture(
        _wboitResolveShader,
        'accumulation_texture',
        targets.accumulation,
        sampler: SamplerDescriptor.nearestClamp,
      )
      ..bindTexture(
        _wboitResolveShader,
        'revealage_texture',
        targets.revealage,
        sampler: SamplerDescriptor.nearestClamp,
      )
      ..draw();
    _frameCounters?.drawCalls++;
    passState.invalidatePipeline();

    if (contributors.isNotEmpty) {
      for (final deferred in views) {
        _restoreView(deferred, rebuildClusters: multiView);
        _beginView(pass, deferred, passState);
        _encodeContributors(
          pass: pass,
          deferred: deferred,
          contributors: contributors,
          settings: settings,
          width: width,
          height: height,
          passState: passState,
          sceneDepth: sceneDepth,
        );
      }
    }
    _clustersActive = false;
    pass.submit();
  }

  /// Hands [contributors] [pass], open on [deferred]'s view, as the scene
  /// pass would have.
  ///
  /// [sceneDepth] goes to the ones that asked for it, and only to them: a
  /// contributor that did not ask has made no promise about what it does
  /// with one. See [PassContributor.readsSceneDepth].
  void _encodeContributors({
    required PassEncoder pass,
    required _DeferredTransparency deferred,
    required List<PassContributor> contributors,
    required RenderSettings settings,
    required int width,
    required int height,
    required FramePassState passState,
    TextureHandle? sceneDepth,
  }) {
    final temporal =
        settings.antiAlias.temporal.enabled &&
        device.limits.maxColorAttachments > 1;
    _contributorLights.begin(_frameLights, settings);
    // Quarantined when it throws, as in the scene pass.
    final asking = renderSteps._store.contributors;
    for (final plugin in contributors) {
      // `A5.22`: an overlay draws on its side of the wipe — see the scene
      // pass, which does the same.
      final narrowed =
          asking.isOverlay(plugin) &&
          settings.debugView.overlays != DebugWipeSide.both;
      if (narrowed) {
        pass.setScissor(
          _overlayScissor(settings.debugView, deferred.target, width),
        );
      }
      final reads = asking.readsSceneDepth(plugin);
      asking.ask(
        plugin,
        'encode',
        () => plugin.encode(
          ContributorFrame(
            encoder: pass,
            device: device,
            services: this,
            settings: settings,
            width: width,
            height: height,
            view: deferred.view,
            views: _frameViews,
            viewIndex: _frameViewIndex(deferred.view),
            viewProjection: deferred.viewProjection,
            frameIndex: _frameIndex,
            timeSeconds: _seconds,
            temporal: temporal,
            lights: _contributorLights,
            sceneDepth: reads ? sceneDepth : null,
            reversedDepth: _depthReversed,
          )..state = passState,
        ),
      );
      if (narrowed) pass.setScissor(deferred.target);
    }
    _contributorLights.end();
  }
}
