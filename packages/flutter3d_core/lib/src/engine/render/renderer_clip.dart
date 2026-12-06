/// Binding the section cuts — `RenderSettings.clipping` — to the stages that
/// read them: the lit stages through FragInfo's clip members, the depth
/// pre-draw and the pick pass through a `ClipInfo` block of their own.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **In FragInfo for a lit stage**, appended after everything else: a block
/// of its own was one uniform buffer more than WebGPU promises a pipeline
/// once the mesh vertex stage's two are counted. Written into the block on
/// every draw, so the members are this draw's whatever the last one left.
///
/// **Bound on every draw of a stage that keeps it, cut or not.** A block
/// stays bound from one draw to the next, so a node kept whole after a cut
/// one would be cut by the planes the last draw left there; and a declared
/// block left unbound reads whatever the driver had. So a node that is not
/// cut gets the block that cuts nothing, which costs a bind and nothing else.
///
/// A stage that does not keep the block is handed nothing: binding a block a
/// compiled stage dropped is a native failure. Which stages keep it is the
/// device's answer (`ShaderHandle.kept` and `ShaderHandle.layouts`), so a
/// backend whose shaders were built without the cut draws the whole model,
/// and [drawsClipping] says so.
part of 'renderer.dart';

const String _kClipInfoBlock = 'ClipInfo';

/// The first of FragInfo's clip members, which a lit stage that cuts keeps.
const String _kClipParamsMember = 'clip_params';

extension _RendererClip on Renderer {
  /// Binds the cut for [node] to [stage], if [stage] keeps the `ClipInfo`
  /// block.
  void _bindClip(
    PassEncoder encoder,
    ShaderHandle stage,
    MeshNode node,
    RenderSettings settings,
  ) {
    if (!_keepsBlock(stage, _kClipInfoBlock, declared: false)) return;
    encoder.bindUniformBlock(
      stage,
      _kClipInfoBlock,
      _clipFor(node, settings).members,
    );
  }

  /// Writes the cut for [node] into FragInfo's clip members, before the
  /// block is bound.
  void _writeClip(MeshNode node, RenderSettings settings) {
    final block = _clipFor(node, settings);
    _fragInfo.clipParams.setAll(0, block.params);
    _fragInfo.clipPlanes.setAll(0, block.planes);
    _fragInfo.clipBox.setAll(0, block.box);
  }

  /// The cut [node] is drawn with: [settings]' own, written when the cut or
  /// the scene's origin moved, or the one that cuts nothing.
  ClipUniforms _clipFor(MeshNode node, RenderSettings settings) {
    final clipping = settings.clipping;
    if (!clipping.enabled || !node.clippable) return _clipNone;
    final origin = node.scene?.origin ?? WorldPosition.origin;
    if (!identical(_clipWritten, clipping) || _clipOrigin != origin) {
      _clipCut.write(clipping, origin);
      _clipWritten = clipping;
      _clipOrigin = origin;
    }
    return _clipCut;
  }

  /// Draws the caps of [settings]' cut (`ClippingSettings.caps`) over the
  /// opaque half just drawn: each capped node of the render list's [opaque]
  /// entries again, its back faces only, in the caps' flat colour, cut as
  /// the node was, and tested `lessEqual` against the depth the half left —
  /// so a back face shows only where the cut took the front faces before it
  /// away. Nothing is drawn, not one state set, while the caps are off or
  /// nothing is cut.
  void _encodeSectionCaps({
    required PassEncoder encoder,
    required List<int> opaque,
    required Scene scene,
    required RenderSettings settings,
    required vm.Matrix4 Function(MeshNode node) viewProjectionOf,
    required SceneShadows shadows,
    required _SceneProbes probes,
    required LightBuffer lights,
    required Float32List shadowSlots,
    required FramePassState state,
  }) {
    final clipping = settings.clipping;
    final caps = clipping.caps;
    if (caps == null || !clipping.enabled) return;
    _sectionCap.baseColor = caps.color;
    final override = _DrawOverride(
      material: _sectionCap,
      blend: null,
      fogged: true,
    );
    for (final index in opaque) {
      final node = _renderList.itemAt(index).requireNode;
      if (!_capsNode(node, caps) ||
          _wholeInFront(node, _clipFor(node, settings))) {
        continue;
      }
      _encodeNode(
        encoder: encoder,
        node: node,
        scene: scene,
        settings: settings,
        viewProjection: viewProjectionOf(node),
        shadows: shadows,
        probes: probes,
        lights: lights,
        shadowSlots: shadowSlots,
        state: state,
        override: override,
        cullMode: CullMode.frontFace,
      );
    }
  }
}

/// Whether [caps] cap [node]: cut, single-sided, opaque and on a capped
/// layer.
bool _capsNode(MeshNode node, SectionCaps caps) =>
    node.clippable &&
    (node.layerMask & caps.layerMask) != 0 &&
    !node.material.doubleSided &&
    node.material.alphaMode != MaterialAlphaMode.blend &&
    node.tint.a >= 1.0;

/// [Renderer.drawsClipping]'s question, asked of a lit stage: whether its
/// FragInfo carries the cut. Where the device has no layouts to ask, a
/// stage that keeps FragInfo is taken to be the engine's, whose FragInfo
/// always does.
bool _stageKeepsClip(ShaderHandle? stage) {
  final frag = stage?.layouts?[_kFragInfoBlock];
  if (frag != null) return frag.containsKey(_kClipParamsMember);
  return stage?.kept?.blocks.contains(_kFragInfoBlock) ?? false;
}

/// Whether all of [node]'s bounds are on the kept side of every plane of
/// [cut], so no cut opens it and its caps need no draw. Only for planes, and
/// only for a node whose triangles are where its bounds say: under a box, and
/// for a skinned, a morphing or an instanced node, the caps are drawn and
/// left to the depth test.
bool _wholeInFront(MeshNode node, ClipUniforms cut) {
  if (cut.params[1] != 0.0 ||
      node.skeleton != null ||
      node.morph != null ||
      node is InstancedMeshNode) {
    return false;
  }
  final bounds = node.sceneBounds;
  final min = bounds.min, max = bounds.max;
  final cx = (min.x + max.x) * 0.5, ex = (max.x - min.x) * 0.5;
  final cy = (min.y + max.y) * 0.5, ey = (max.y - min.y) * 0.5;
  final cz = (min.z + max.z) * 0.5, ez = (max.z - min.z) * 0.5;
  final planes = cut.planes;
  final count = cut.params[0].toInt();
  for (var i = 0; i < count; i++) {
    final nx = planes[i * 4], ny = planes[i * 4 + 1], nz = planes[i * 4 + 2];
    // The nearest corner's distance: the centre's, less the box's reach
    // towards the plane.
    final nearest =
        nx * cx +
        ny * cy +
        nz * cz +
        planes[i * 4 + 3] -
        (nx.abs() * ex + ny.abs() * ey + nz.abs() * ez);
    if (nearest < 0.0) return false;
  }
  return true;
}
