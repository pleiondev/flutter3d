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
}

/// [Renderer.drawsClipping]'s question, asked of a lit stage: whether its
/// FragInfo carries the cut. Where the device has no layouts to ask, a
/// stage that keeps FragInfo is taken to be the engine's, whose FragInfo
/// always does.
bool _stageKeepsClip(ShaderHandle? stage) {
  final frag = stage?.layouts?[_kFragInfoBlock];
  if (frag != null) return frag.containsKey(_kClipParamsMember);
  return stage?.kept?.blocks.contains(_kFragInfoBlock) ?? false;
}
