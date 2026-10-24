/// Display-referred surfaces — `A3`: a material whose colour reaches the
/// screen past the exposure, the tone curve and the grade
/// (`RenderMaterial.displayReferred`).
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **Only on a frame that holds one.** Every other frame asks the scene once,
/// finds none, and draws exactly as it did before: the same passes, the same
/// multisampling, the same bytes.
///
/// Such a frame draws them in two steps:
///
/// 1. **The layer**, after the scene pass: each view's display-referred
///    draws, kept out of the scene target, into a target of their own
///    cleared to nothing, tested against the depth the scene pass stored —
///    so what stands in front of a label hides it — and writing depth as
///    they would have, so the transparent half after them is hidden behind
///    an opaque one. Opaque first, then blended, in the render list's order.
/// 2. **The overlay**, in the composite's own pass, after the picture is
///    finished: the layer drawn through the composite's display-value path —
///    the sRGB encode and nothing else — and laid over the picture
///    premultiplied over.
///
/// **Why a layer and not a mark in the scene target.** The scene target's
/// alpha is coverage, which a cut-out still keeps (`PhotoAlpha.keep`), and
/// the composite has no other channel to read a per-pixel choice from. A
/// layer keeps the scene target what it was, adds nothing to the bloom or
/// the exposure meter, and needs no stage of its own: the surfaces draw with
/// their own pipelines into a target of the scene target's format, and the
/// overlay with the composite's.
///
/// **What it costs to know.** The layer lies over everything the scene
/// drew, so the scene's glass in front of a label does not cover it; the
/// lens's bend and dispersion are the scene's alone; and the frame stores
/// its depth for the layer, which a multisampled pair cannot, so it draws
/// one sample a pixel and `FrameResult.antiAliasing` says why.
part of 'renderer.dart';

extension _DisplayPasses on Renderer {
  /// Whether [node] is drawn past the tone curve.
  static bool _isDisplayReferred(MeshNode node) =>
      node.material.displayReferred;

  /// Whether this frame has a display-referred draw for any of [views] —
  /// the question that decides whether the scene pass stores its depth.
  ///
  /// Asked before the scene pass opens, so of the scene rather than of the
  /// render lists, as `_TransmissionPasses._holdsTransmission` is. A label
  /// the frustum then culls still costs the frame its multisampling; the
  /// picture is the same either way. The flag is read first, so a frame
  /// with none pays one field read a mesh.
  static bool _holdsDisplayReferred(Scene scene, List<CameraView> views) {
    final mask = views.fold<int>(0, (all, view) => all | view.layerMask);
    return scene.meshes.any(
      (node) =>
          node.material.displayReferred &&
          node.isVisibleInHierarchy &&
          node.shadowCasting.drawsColor &&
          (node.layerMask & mask) != 0,
    );
  }

  /// Draws each of [views]' kept display-referred surfaces into [target],
  /// cleared to transparent black, against the depth the scene pass stored,
  /// and keeps the depth for the passes after it. Returns [target].
  TextureHandle _encodeDisplayLayer({
    required TextureHandle target,
    required Scene scene,
    required List<_DeferredTransparency> views,
    required RenderSettings settings,
    required SceneShadows shadows,
    required _SceneProbes probes,
    required FramePassState passState,
  }) {
    final pass = _turnDepth(
      device.beginRenderPass(
        RenderPassDescriptor(
          label: _passLabel,
          colors: <ColorTarget>[
            ColorTarget(
              texture: target,
              clearValue: ClearColor.transparentBlack,
            ),
          ],
          // Stored again: a split frame's transparent half and the weighted
          // layers load it after this pass, and a label they stand behind
          // must hide them where it is opaque.
          depth: DepthTarget(
            texture: _storedSceneDepth(),
            loadAction: LoadAction.load,
            storeAction: StoreAction.store,
          ),
        ),
      ),
      reversed: _depthReversed,
    );
    final multiView = views.length > 1;
    for (final deferred in views) {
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
        );
      }
    }
    _clustersActive = false;
    pass.submit();
    return target;
  }

  /// Lays [layer] over the picture [pass] has just composited, through the
  /// composite's display-value path: `lens.y` at three says both sides of
  /// the wipe hold display values, so the stage reads the layer as it stands
  /// and encodes it, with no exposure, curve, glow or grade on it. Blended
  /// premultiplied over, as the layer was drawn. Returns the draws it made.
  int _encodeDisplayOverlay(PassEncoder pass, TextureHandle layer) {
    final lens = _compositeInfo.lens;
    final sides = lens[1];
    final shadowView = lens[3];
    lens
      ..[1] = 3.0
      ..[3] = 0.0;
    pass
      ..bindTexture(
        _compositeShader,
        _kSceneTextureSlot,
        layer,
        sampler: Renderer._clampSampler,
      )
      ..setBlend(BlendState.alphaBlend)
      ..bindBlock(_compositeShader, _compositeInfo)
      ..draw()
      // Off again for the overlay lines, which set what they need and trust
      // the rest to be the pass's.
      ..setBlend(null);
    lens
      ..[1] = sides
      ..[3] = shadowView;
    return 1;
  }
}
