/// Binding the section cuts — `RenderSettings.clipping` — to the stages that
/// keep the `ClipInfo` block.
///
/// A `part` of `renderer.dart` — see `renderer_shadow_pass.dart` for why.
///
/// **Bound on every draw of a stage that keeps it, cut or not.** A block
/// stays bound from one draw to the next, so a node kept whole after a cut
/// one would be cut by the planes the last draw left there; and a declared
/// block left unbound reads whatever the driver had. So a node that is not
/// cut gets the block that cuts nothing, which costs a bind and nothing else.
///
/// A stage that does not keep the block is handed nothing: binding a block a
/// compiled stage dropped is a native failure. Which stages keep it is the
/// device's answer (`ShaderHandle.kept`), so a backend whose shaders were
/// built without the cut draws the whole model, and [drawsClipping] says so.
part of 'renderer.dart';

const String _kClipInfoBlock = 'ClipInfo';

extension _RendererClip on Renderer {
  /// Binds the cut for [node] to [stage], if [stage] keeps the block.
  void _bindClip(
    PassEncoder encoder,
    ShaderHandle stage,
    MeshNode node,
    RenderSettings settings,
  ) {
    if (!_keepsBlock(stage, _kClipInfoBlock, declared: false)) return;
    final clipping = settings.clipping;
    final cut = clipping.enabled && node.clippable;
    final ClipUniforms block;
    if (cut) {
      final origin = node.scene?.origin ?? WorldPosition.origin;
      if (!identical(_clipWritten, clipping) || _clipOrigin != origin) {
        _clipCut.write(clipping, origin);
        _clipWritten = clipping;
        _clipOrigin = origin;
      }
      block = _clipCut;
    } else {
      block = _clipNone;
    }
    encoder.bindUniformBlock(stage, _kClipInfoBlock, block.members);
  }
}

/// [Renderer.drawsClipping]'s question, asked of one stage.
bool _stageKeepsClip(ShaderHandle? stage) =>
    stage?.kept?.blocks.contains(_kClipInfoBlock) ?? false;
