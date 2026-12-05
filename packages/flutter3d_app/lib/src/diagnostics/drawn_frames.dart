/// The frame each renderer draws through a `Flutter3dView`, so
/// `ext.flutter3d.render.parity` can draw it again without the game saying
/// what it is, and the view's own registration of the render extensions.
///
/// **The engine's, not exported.** The view notes its frame when it opens,
/// and `registerRenderExtensions` reads it for a renderer whose game named
/// no `parityFrame` of its own. Keyed by the renderer through an
/// [Expando], so a disposed view's renderer takes its entry with it.
library;

import 'package:flutter3d/flutter3d.dart' show Renderer, Scene;

import 'parity_probe.dart' show ParityFrame;
import 'render_extensions.dart' show registerRenderExtensions;

final Expando<ParityFrame? Function()> _drawn =
    Expando<ParityFrame? Function()>('the frame a renderer draws');

/// Notes that [renderer] draws what [frame] answers: its scene, views, size
/// and settings at the moment of asking, or null before the first layout.
void noteDrawnFrame(Renderer renderer, ParityFrame? Function() frame) {
  _drawn[renderer] = frame;
}

/// What [renderer] draws, as the view drawing through it last noted; null
/// for a renderer no view draws through, or one not laid out yet.
ParityFrame? drawnFrameOf(Renderer? renderer) =>
    renderer == null ? null : _drawn[renderer]?.call();

bool _gameRegistered = false;
bool _viewRegistering = false;

/// Whether the game called `registerRenderExtensions` itself, after which
/// a view opening leaves the extensions pointed where the game put them.
bool get gameRegisteredRenderExtensions => _gameRegistered;

/// Called by `registerRenderExtensions` on every call: one that is not a
/// view's is the game's.
void noteRenderRegistration() {
  if (!_viewRegistering) _gameRegistered = true;
}

/// Points `ext.flutter3d.render.*` and `scene.*` at a view's [renderer] and
/// [scene], unless the game has registered its own; the newest view wins
/// otherwise, as a second call of `registerRenderExtensions` does.
void registerViewRenderExtensions(
  Renderer? Function() renderer,
  Scene? Function() scene,
) {
  if (_gameRegistered) return;
  _viewRegistering = true;
  try {
    registerRenderExtensions(renderer, scene: scene);
  } finally {
    _viewRegistering = false;
  }
}
