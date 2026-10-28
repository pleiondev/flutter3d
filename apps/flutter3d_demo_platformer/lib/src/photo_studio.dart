/// Photo mode's studio: the runner alone over a backdrop, or cut out over
/// nothing, grounded by its own shadow.
///
/// B in photo mode turns through three shots ([StudioShot]):
///
/// * **scene** — the level as it stands, as photo mode always took it;
/// * **studio** — the level put away, the runner on a shadow catcher (a
///   floor that shows only the shadow falling on it, `LightingModel.
///   shadowCatcher`) under a key light of the studio's own, over a painted
///   backdrop (`SkySettings.backdrop`);
/// * **cut-out** — the same without the backdrop, saved with its alpha kept
///   (`PhotoAlpha.keep`) over a transparent clear: a still of the runner and
///   its shadow to lay over anything.
///
/// **The level is hidden, not taken apart.** Staging remembers which of the
/// scene's top nodes were showing and hides them; leaving shows exactly
/// those again. The run is paused under photo mode and none of this is the
/// run's.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show SharedMeshes;

/// Which picture photo mode takes.
enum StudioShot {
  /// The level, as it stands.
  scene,

  /// The runner alone, on its shadow, over the backdrop.
  studio,

  /// The runner and its shadow over nothing, alpha kept.
  cutout;

  /// What the photo bar calls it.
  String get label => switch (this) {
    scene => 'scene',
    studio => 'studio',
    cutout => 'cut-out',
  };
}

/// The studio's set: what it hides, and what it puts up in its place.
final class PhotoStudio {
  /// The shot photo mode takes now.
  StudioShot shot = StudioShot.scene;

  Scene? _staged;
  final List<SceneNode> _hidden = <SceneNode>[];
  SceneNode? _set;
  TextureHandle? _backdrop;

  /// Whether the level is put away now.
  bool get isStaged => _staged != null;

  /// The shot after [shot], round to the first.
  StudioShot get nextShot =>
      StudioShot.values[(shot.index + 1) % StudioShot.values.length];

  /// Turns to the next shot, putting the level away or back for it: the
  /// runner standing at [feet] in [scene], with [keep] (its node, its
  /// scarf) left showing.
  void turn({
    required GraphicsDevice device,
    required Scene scene,
    required Vector3 feet,
    required Iterable<SceneNode> keep,
  }) {
    shot = nextShot;
    if (shot == StudioShot.scene) {
      unstage();
    } else if (!isStaged) {
      stage(device: device, scene: scene, feet: feet, keep: keep);
    }
  }

  /// Hides every top node of [scene] that is showing and not in [keep], and
  /// puts the catcher and the key light up round [feet].
  void stage({
    required GraphicsDevice device,
    required Scene scene,
    required Vector3 feet,
    required Iterable<SceneNode> keep,
  }) {
    unstage();
    final kept = keep.toSet();
    for (final node in scene.root.children) {
      if (node.isVisible && !kept.contains(node)) {
        node.isVisible = false;
        _hidden.add(node);
      }
    }
    final catcher =
        MeshNode(
            SharedMeshes(
              device,
            ).shape('studio floor', () => PlaneShape(width: 8.0, depth: 8.0)),
            RenderMaterial(
              name: 'studio floor',
              lighting: LightingModel.shadowCatcher,
              baseColor: const LinearColor(0.0, 0.0, 0.0, 0.75),
            )..alphaMode = MaterialAlphaMode.blend,
            name: 'studio floor',
          )
          ..castsShadow = false
          ..setPosition(0.0, 0.002, 0.0);
    final key = LightNode(
      intensity: 3.0 * LightNode.legacyUnit,
      castsShadow: true,
      name: 'studio key',
    )..setLocalForward(Vector3(0.45, -0.8, -0.4).normalized());
    _set = scene.add(
      SceneNode(name: 'studio')
        ..setPositionFrom(feet)
        ..add(catcher)
        ..add(key),
    );
    _staged = scene;
  }

  /// Shows again what [stage] hid, and takes the set down.
  void unstage() {
    for (final node in _hidden) {
      node.isVisible = true;
    }
    _hidden.clear();
    _set?.removeFromParent();
    _set = null;
    _staged = null;
  }

  /// The sky a frame draws under the shot: the level's for the scene, the
  /// backdrop in the studio, none for a cut-out.
  SkySettings sky(SkySettings level, GraphicsDevice device) => switch (shot) {
    StudioShot.scene => level,
    StudioShot.studio => SkySettings(
      enabled: true,
      backdrop: _backdrop ??= _paint(device),
    ),
    StudioShot.cutout => const SkySettings(),
  };

  /// The fog a frame draws under the shot: none in the studio.
  FogSettings fog(FogSettings level) =>
      shot == StudioShot.scene ? level : const FogSettings();

  /// What a photo keeps of the frame's alpha.
  PhotoAlpha get alpha =>
      shot == StudioShot.cutout ? PhotoAlpha.keep : PhotoAlpha.opaque;

  /// What a photo clears to: transparent for a cut-out, [view]'s otherwise.
  LinearColor clearColor(LinearColor view) =>
      shot == StudioShot.cutout ? const LinearColor(0.0, 0.0, 0.0, 0.0) : view;

  /// The backdrop: a soft fall from a pale blue-grey at the top to a warm
  /// grey at the floor, 4 by 64 texels.
  static TextureHandle _paint(GraphicsDevice device) {
    const w = 4, h = 64;
    final pixels = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      final t = y / (h - 1);
      final r = (196 + (150 - 196) * t).round();
      final g = (206 + (144 - 206) * t).round();
      final b = (220 + (138 - 220) * t).round();
      for (var x = 0; x < w; x++) {
        final at = (y * w + x) * 4;
        pixels
          ..[at] = r
          ..[at + 1] = g
          ..[at + 2] = b
          ..[at + 3] = 255;
      }
    }
    return device.createTextureFromPixels(
      width: w,
      height: h,
      format: TextureFormat.r8g8b8a8UNormInt,
      pixels: ByteData.sublistView(pixels),
    );
  }
}
