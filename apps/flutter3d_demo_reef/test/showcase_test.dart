/// The reef as a lighting showcase: the murk in the water, the soft coral
/// drawn apart with light through it, and the caustics' step reading its
/// own last frame.
///
///     flutter test test/showcase_test.dart
library;

import 'dart:math' as math;

import 'package:flutter/material.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show Flutter3dEngine, Flutter3dView;
import 'package:flutter3d_app/software.dart' show materialLanguageCompiler;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_demo_reef/main.dart';
import 'package:flutter3d_demo_reef/src/reef_life.dart';
import 'package:flutter3d_demo_reef/src/showcase.dart';
import 'package:flutter3d_demo_reef/src/terrain.dart';
import 'package:flutter3d_demo_reef/src/wreck.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameEffect, GameQuality, QualityPreset;
import 'package:flutter_test/flutter_test.dart';

/// The hull as the game draws her, read from the file it ships.
Future<HullRoom> _hull() async {
  final document = await decodeModel(
    const ModelLoadRequest(source: FileAssetSource('assets/models/wreck.glb')),
  );
  return HullRoom(<(MeshData, Matrix4)>[
    for (final surface in document.surfaces) (surface.mesh, surface.transform),
  ]);
}

int _vertices(List<MeshData> parts) =>
    parts.fold(0, (n, p) => n + p.vertices.length ~/ p.layout.floatsPerVertex);

/// The dive opened with [showcase] and played for a few frames: its engine.
Future<Flutter3dEngine> _dive(
  WidgetTester tester,
  ReefShowcase showcase,
) async {
  tester.view.physicalSize = const Size(96, 54);
  tester.view.devicePixelRatio = 0.12;
  addTearDown(tester.view.reset);
  Flutter3dEngine? engine;
  await tester.pumpWidget(
    ReefApp(
      device: CpuDevice(
        width: 96,
        height: 54,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
        materialCompiler: materialLanguageCompiler,
      ),
      showcase: showcase,
      onEngine: (e) => engine = e,
    ),
  );
  expect(find.byType(Flutter3dView), findsOneWidget);
  bool laid() => find
      .byWidgetPredicate(
        (w) => w is Text && (w.data ?? '').startsWith('Depth '),
      )
      .evaluate()
      .isNotEmpty;
  for (var round = 0; round < 300 && !laid(); round++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(
    laid(),
    isTrue,
    reason:
        'the reef was never laid; on screen: '
        '${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data)}',
  );
  for (var frame = 0; frame < 3; frame++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  return engine!;
}

void main() {
  test('the soft growth drawn apart is the growth there was', () async {
    // Mutation: grow the soft colonies from draws of their own — the reef
    // round them moves, and the totals part.
    final hull = await _hull();
    final whole = growReef(hull, math.Random(7));
    final soft = <MeshData>[];
    final hard = growReef(hull, math.Random(7), soft: soft);
    expect(soft, isNotEmpty);
    expect(_vertices(hard) + _vertices(soft), _vertices(whole));
    expect(_vertices(hard), lessThan(_vertices(whole)));
  });

  test('the murk stands in the water, over the sand and in the hold', () {
    // Mutation: a volume set at the surface's height — its top stands out
    // of the sea, where the march would fog the sky.
    final murk = murkVolumes();
    expect(murk.map((v) => v.name), <String>['silt', 'hold']);
    for (final v in murk) {
      final at = v.readPosition();
      final top = at.y + v.readScale().y * 0.5;
      expect(top, lessThan(-flatDepth), reason: v.name);
      expect(at.x, inInclusiveRange(0.0, reefSize));
      expect(at.z, inInclusiveRange(0.0, reefSize));
    }
  });

  test('the looks are what the quality preset allows', () {
    // Mutation: build the looks from the platform again, ignoring the preset,
    // and a desktop at Low still draws the murk.
    List<bool> at(QualityPreset preset) {
      final looks = ReefShowcase.forQuality(GameQuality(preset: preset));
      return <bool>[looks.murk, looks.softCoral, looks.caustics];
    }

    expect(at(QualityPreset.high), <bool>[true, true, true]);
    expect(at(QualityPreset.medium), <bool>[false, false, false]);
    expect(at(QualityPreset.low), <bool>[false, false, false]);
  });

  test('each look is a row of its own, the murk given up first', () {
    // Mutation: leave the reef on the standard table, and a warm device
    // gives up a shockwave the reef never draws before its murk.
    expect(ReefShowcase.qualityTable.effects, <GameEffect>[
      GameEffect.fogVolumes,
      ReefShowcase.causticsEffect,
      ReefShowcase.softCoralEffect,
    ]);
    final quality = GameQuality(table: ReefShowcase.qualityTable)
      ..adaptive.recordFrame(12000, thermalPressure: 0.0)
      ..adaptive.recordFrame(12000, thermalPressure: 1.0);
    expect(quality.effectsShed, <GameEffect>[GameEffect.fogVolumes]);
    expect(quality.allows(ReefShowcase.causticsEffect), isTrue);
  });

  test('a phone draws none of it, everything else all of it', () {
    expect(ReefShowcase.defaultFor(phone: true).any, isFalse);
    final desktop = ReefShowcase.defaultFor(phone: false);
    expect(
      <bool>[desktop.murk, desktop.softCoral, desktop.caustics],
      <bool>[true, true, true],
    );
  });

  testWidgets('the dive opens with the murk, the soft coral and the caustics', (
    WidgetTester tester,
  ) async {
    final engine = await _dive(tester, const ReefShowcase());
    final scene = engine.scene;
    final names = <String?>{
      for (final v in scene.fogVolumes) v.name,
      for (final m in scene.meshes) m.name,
    };
    // Mutation: leave the showcase out of `_lay` — none of them is there.
    expect(names, containsAll(<String>['silt', 'hold', 'soft coral']));
    // Mutation: register the stage without `history` — it samples a
    // texture nothing binds and is refused.
    await engine.runtimeShaders.settled;
    expect(
      engine.runtimeShaders.statuses,
      containsPair(causticsStepName, null),
    );
    await tester.pumpWidget(const SizedBox());
  });
}
