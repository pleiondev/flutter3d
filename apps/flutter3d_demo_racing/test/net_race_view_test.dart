/// The race with a friend, drawn, with a name tag and a damage bar over
/// every opponent.
///
///     flutter test test/net_race_view_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show DeviceSettings, FramePresenter, ViewSettings;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_racing/src/net_race_view.dart';
import 'package:flutter3d_demo_racing/src/staging.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

Staged _staged(int cars) {
  final document = TrackDocument.fromJson(
    jsonDecode(File('assets/tracks/ring.json').readAsStringSync())
        as Map<String, Object?>,
  );
  final world = CollisionWorld();
  document.level?.addTo(world);
  return stage(document, world, cars: cars, laps: 1);
}

// A variable, so the presenter's parameter types come from `FramePresenter`.
// ignore: prefer_function_declarations_over_variables
final FramePresenter _noPresenter = (
  device,
  frame, {
  fit = BoxFit.contain,
  quality = FilterQuality.low,
}) => const SizedBox.expand();

void main() {
  test(
    'every car but this machine\'s is tagged, with its place and health',
    () {
      final race = _staged(3);
      race.cars[2].damage = 0.25;
      final tags = opponentTags(race.sim, 1);
      expect(tags.map((t) => t.car), <int>[0, 2]);
      expect(tags.last.health, 0.75);
      expect(tags.first.place, race.race.positionOf(0));
      expect(tags.first.label, 'Car 1 · P${race.race.positionOf(0)}');
    },
  );

  testWidgets('the opponents wear their tags over the drawn race', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(96, 54);
    tester.view.devicePixelRatio = 0.12;
    addTearDown(tester.view.reset);
    final race = _staged(2);
    final before = jsonEncode(race.sim.save().toJson());

    await tester.pumpWidget(
      MaterialApp(
        home: NetRaceView(
          simulation: race.sim,
          local: 0,
          device: DeviceSettings(
            device: CpuDevice(
              width: 96,
              height: 54,
              shaders: CpuShaderLibrary(builtinCpuShaders()),
            ),
            presenter: _noPresenter,
          ),
          view: const ViewSettings(warmUp: false),
        ),
      ),
    );
    // The tags are drawn over the picture, where Flutter widgets are: the
    // 3D widgets they are children of are built into the scene, not here.
    final tag = find.textContaining('Car 2 · P');
    for (var i = 0; i < 100 && tag.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    // One opponent, one tag and one bar; none over this machine's own car.
    // Mutation: the tags never built — a view of the race with nobody named.
    expect(tag, findsOneWidget);
    expect(find.textContaining('Car 1 · P'), findsNothing);
    expect(find.bySemanticsLabel('Car 2 damage'), findsOneWidget);
    // Drawing the race wrote nothing into it.
    expect(jsonEncode(race.sim.save().toJson()), before);
    await tester.pumpWidget(const SizedBox());
  });
}
