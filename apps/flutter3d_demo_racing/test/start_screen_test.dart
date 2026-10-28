/// The screen over the start line: the race's own feed, composed and
/// written into a video texture.
///
///     flutter test test/start_screen_test.dart
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_racing/src/looks.dart';
import 'package:flutter3d_demo_racing/src/start_screen.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter_test/flutter_test.dart';

TrackDocument _ring() => TrackDocument.fromJson(
  jsonDecode(File('assets/tracks/ring.json').readAsStringSync())
      as Map<String, Object?>,
);

/// The pixel at [x], [y] of [feed]'s last frame, RGB.
List<int> _at(StartLineFeed feed, Uint8List pixels, int x, int y) {
  final i = (y * feed.width + x) * 4;
  return <int>[pixels[i], pixels[i + 1], pixels[i + 2]];
}

void main() {
  final track = _ring().track;
  final paints = <LinearColor>[
    for (var i = 0; i < 2; i++) RaceLooks.carPaint(i),
  ];

  test('the lights come on one a fifth of the countdown, all five last', () {
    expect(StartLineFeed.litFor(3.0, 3.0), 1);
    expect(StartLineFeed.litFor(1.9, 3.0), 2);
    expect(StartLineFeed.litFor(0.1, 3.0), 5);
    expect(StartLineFeed.litFor(0.0, 3.0), 5);
  });

  test('the countdown shows red lights, lit and unlit', () {
    final race = RaceState(mode: RaceMode.race, track: track, racers: 2);
    expect(race.phase, RacePhase.countdown);
    final feed = StartLineFeed();
    final pixels = feed.compose(race, paints);
    final cell = feed.width ~/ StartLineFeed.lights;
    final lit = _at(feed, pixels, cell ~/ 2, feed.height ~/ 2);
    final dark = _at(feed, pixels, cell * 4 + cell ~/ 2, feed.height ~/ 2);
    expect(lit[0], greaterThan(200));
    expect(dark[0], lessThan(80));
  });

  test('once running, the leader\'s colours and how far round', () {
    final race = RaceState(mode: RaceMode.race, track: track, racers: 2)
      ..phase = RacePhase.running;
    race.progress[1].s = track.length * 0.5;
    final feed = StartLineFeed();
    final pixels = feed.compose(race, paints);
    final band = _at(feed, pixels, 4, 4);
    final leader = paints[1].toSrgb();
    // Mutation: the player's colours whoever leads.
    expect(band[2], closeTo(leader.b * 255, 1.5));
    expect(band[0], closeTo(leader.r * 255, 1.5));
    // Half way round: the bar reaches the middle and no further.
    final barY = feed.height - 6;
    expect(_at(feed, pixels, feed.width ~/ 2 - 2, barY)[0], greaterThan(200));
    expect(_at(feed, pixels, feed.width - 2, barY)[0], lessThan(40));
  });

  test('a finished race shows the chequered flag', () {
    final race = RaceState(mode: RaceMode.race, track: track, racers: 1)
      ..phase = RacePhase.finished;
    final feed = StartLineFeed();
    final pixels = feed.compose(race, paints);
    expect(_at(feed, pixels, 1, 1)[0], 240);
    expect(_at(feed, pixels, 9, 1)[0], 16);
  });

  test(
    'the board writes the feed into its video texture, at a video\'s rate',
    () async {
      final device = CpuDevice(
        width: 32,
        height: 16,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      final scene = Scene();
      final screen = StartLineScreen.add(scene, track, device: device);
      expect(scene.root.findByName('start screen'), isNotNull);
      expect(screen.node.material.albedo, same(screen.texture.texture));
      final race = RaceState(mode: RaceMode.race, track: track, racers: 2);
      // Sixty display frames of a second: fifteen of the feed's, give or take
      // the ones dropped while a write was still going.
      for (var i = 0; i < 60; i++) {
        screen.frame(1.0 / 60.0, race, paints);
        await Future<void>.delayed(Duration.zero);
      }
      expect(screen.texture.framesWritten, inInclusiveRange(1, 16));
      screen.dispose();
      expect(scene.root.findByName('start screen'), isNull);
    },
  );
}
