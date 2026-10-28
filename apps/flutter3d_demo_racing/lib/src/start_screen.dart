/// The screen over the start line: a video feed of the race, written frame
/// by frame into a [VideoTexture] that a board beside the grid wears.
///
/// **The feed is the race's own.** There is no film shipped with the game;
/// what the screen plays is composed from the race as it stands — the five
/// lights through the countdown, then the leader's colours with a bar for
/// how far round the lap they are, then a chequered flag — at a video's
/// rate rather than the display's, as a frame a camera streams would
/// arrive. The frames are what a decoder or a camera plugin would hand the
/// texture, RGBA in host memory, so the board is drawn the way a real feed
/// is: one texture, overwritten in place.
///
/// [StartLineFeed] composes the frames and is tested without a device;
/// [StartLineScreen] is the board and the texture.
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart' show VideoFrame, VideoTexture;
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';

/// The frames the start-line screen plays, composed from the race.
final class StartLineFeed {
  /// A feed of [width] × [height] pixels.
  StartLineFeed({this.width = 96, this.height = 48})
    : pixels = Uint8List(width * height * 4);

  /// The frame's width, in pixels.
  final int width;

  /// The frame's height, in pixels.
  final int height;

  /// The last frame composed, RGBA, a row after a row.
  final Uint8List pixels;

  /// How many lights the countdown has.
  static const int lights = 5;

  /// Composes the frame [race] shows now, the cars painted [paints] (each
  /// car's colour, linear, by its index), into [pixels], and answers it.
  Uint8List compose(RaceState race, List<LinearColor> paints) {
    _fill(0, 0, width, height, 12, 12, 16);
    if (race.phase == RacePhase.countdown) {
      _lights(race);
    } else if (race.phase == RacePhase.finished) {
      _chequered();
    } else {
      _leader(race, paints);
    }
    return pixels;
  }

  /// How many of the five lights are lit [countdown] seconds before the
  /// start of a countdown [total] seconds long: one more each fifth of it,
  /// all five in its last fifth.
  static int litFor(double countdown, double total) {
    if (total <= 0.0) return lights;
    final gone = (total - countdown) / total;
    return (gone * lights).floor().clamp(0, lights - 1) + 1;
  }

  void _lights(RaceState race) {
    final lit = litFor(race.countdown, race.countdownSeconds);
    final cell = width ~/ lights;
    final r = height ~/ 4;
    for (var i = 0; i < lights; i++) {
      final x = i * cell + (cell - 2 * r) ~/ 2;
      final y = height ~/ 2 - r;
      if (i < lit) {
        _fill(x, y, 2 * r, 2 * r, 235, 30, 24);
      } else {
        _fill(x, y, 2 * r, 2 * r, 48, 14, 14);
      }
    }
  }

  void _leader(RaceState race, List<LinearColor> paints) {
    var leader = 0;
    for (var i = 0; i < race.progress.length; i++) {
      if (race.positionOf(i) == 1) leader = i;
    }
    final paint = leader < paints.length
        ? paints[leader].toSrgb()
        : const SrgbColor(1.0, 1.0, 1.0, 1.0);
    final band = height * 2 ~/ 3;
    _fill(
      0,
      0,
      width,
      band,
      (paint.r * 255).round().clamp(0, 255),
      (paint.g * 255).round().clamp(0, 255),
      (paint.b * 255).round().clamp(0, 255),
    );
    final length = race.track.length;
    final share = length <= 0.0
        ? 0.0
        : (race.progress[leader].s / length).clamp(0.0, 1.0);
    final bar = (share * width).round();
    _fill(0, band + 4, bar, height - band - 8, 240, 236, 226);
  }

  void _chequered() {
    const square = 8;
    for (var y = 0; y < height; y += square) {
      for (var x = 0; x < width; x += square) {
        final white = ((x ~/ square) + (y ~/ square)).isEven;
        final v = white ? 240 : 16;
        _fill(x, y, square, square, v, v, v);
      }
    }
  }

  void _fill(int x0, int y0, int w, int h, int r, int g, int b) {
    final x1 = (x0 + w).clamp(0, width);
    final y1 = (y0 + h).clamp(0, height);
    for (var y = y0.clamp(0, height); y < y1; y++) {
      for (var x = x0.clamp(0, width); x < x1; x++) {
        final i = (y * width + x) * 4;
        pixels
          ..[i] = r
          ..[i + 1] = g
          ..[i + 2] = b
          ..[i + 3] = 255;
      }
    }
  }
}

/// The board over the start line, wearing the feed.
final class StartLineScreen {
  StartLineScreen._(this.feed, this.texture, this.node);

  /// The board beside the grid of [track] on [device], in [scene], its
  /// frames converted through [renderer] where the device can.
  factory StartLineScreen.add(
    Scene scene,
    TrackSpline track, {
    required GraphicsDevice device,
    Renderer? renderer,
  }) {
    final feed = StartLineFeed();
    final texture = VideoTexture(
      device,
      width: feed.width,
      height: feed.height,
      renderer: renderer,
    );
    final frame = TrackFrame();
    final s = track.center.wrap(track.grid.s + 12.0);
    track.frameAt(s, frame);
    // Over the outside of the road a little past the grid, facing the cars
    // as they line up: the sign's own placement, closer in and higher.
    final at = frame.position + frame.right * (track.widthAt(s) * 0.5 + 3.0);
    final yaw = Portable.atan2(frame.right.x, frame.right.z);
    final node =
        MeshNode(
            DeviceMesh.upload(
              device,
              const PlaneShape(width: 8.0, depth: 4.0).build(),
            ),
            RenderMaterial(
              name: 'start screen',
              baseColor: LinearColor.white,
              albedo: texture.texture,
              emissiveTexture: texture.texture,
              emissiveStrength: 0.8 * RenderMaterial.defaultEmissiveStrength,
              roughness: 0.4,
              doubleSided: true,
              lighting: LightingModel.pbr,
            ),
            name: 'start screen',
          )
          ..setPosition(at.x, at.y + 6.0, at.z)
          ..setRotationYawPitchRoll(
            yaw + 3.141592653589793,
            1.5707963267948966,
            0.0,
          );
    scene.add(node);
    return StartLineScreen._(feed, texture, node);
  }

  /// The frames.
  final StartLineFeed feed;

  /// What the board samples.
  final VideoTexture texture;

  /// The board.
  final MeshNode node;

  /// How often a frame is written, in seconds: a video's fifteen a second.
  static const double frameSeconds = 1.0 / 15.0;

  double _since = frameSeconds;

  /// Advances the feed by [dt] seconds and writes a frame of [race] when one
  /// is due; a write still going to the device drops this one, as a stream
  /// does.
  void frame(double dt, RaceState race, List<LinearColor> paints) {
    _since += dt;
    if (_since < frameSeconds) return;
    _since = 0.0;
    final pixels = feed.compose(race, paints);
    unawaited(
      texture.write(
        VideoFrame.rgba(pixels, width: feed.width, height: feed.height),
      ),
    );
  }

  /// Takes the board down and gives the texture back.
  void dispose() {
    node.parent?.remove(node);
    texture.dispose();
  }
}
