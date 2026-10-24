/// The lab's screen on a device that draws nothing: the experiment read
/// from its document, the loop on the profile the document names, nothing
/// swinging until the clock is moved, and a step of the scenario set up
/// from the card.
///
///     flutter test test/pendulum_lab_screen_test.dart
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_education/flutter3d_education.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_lab_pendulum/main.dart';
import 'package:flutter3d_lab_pendulum/src/pendulum_lab_controls.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: there is no backend to present a fake's frame.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Future<void> _open(WidgetTester tester, {bool reducedMotion = false}) async {
  tester.view.physicalSize = const Size(1400, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reducedMotion),
          child: PendulumLabScreen(
            device: DeviceSettings(
              device: FakeBackend(),
              presenter: _noPresenter,
            ),
            experiment: ExperimentDocument.parse(
              File(PendulumLabScreen.experimentAsset).readAsStringSync(),
            ),
          ),
        ),
      ),
    ),
  );
  for (var i = 0; i < 50 && find.text('Step').evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

double _angle(WidgetTester tester) {
  final shown = tester.widget<Text>(find.textContaining('Angle: ')).data!;
  return double.parse(shown.split(' ')[1]);
}

void main() {
  testWidgets('paused, the lab runs on the document\'s profile and moves only '
      'when Step hands the clock a step', (tester) async {
    await _open(tester, reducedMotion: true);
    expect(find.text('Profile: accurate'), findsOneWidget);
    // Paused from the start (reduced motion), and the clock not moved.
    expect(find.text('Angle: —'), findsOneWidget);

    await tester.tap(find.text('Step'));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    final angle = _angle(tester);
    // Let go at the document's 0.1 rad, one step back towards the vertical.
    expect(angle, inExclusiveRange(0.099, 0.1));

    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 16));
    expect(_angle(tester), angle, reason: 'no time handed, no swing');
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('running, the speed slider hands the clock a tenth of the '
      'display\'s time', (tester) async {
    await _open(tester);
    expect(find.byTooltip('Pause the swing'), findsOneWidget);
    final semantics = tester.ensureSemantics();
    await tester.pump();
    final slider = find.semantics.byLabel('Time speed');
    expect(
      tester.getSemantics(find.bySemanticsLabel('Time speed')).value,
      '1×',
    );
    for (var i = 0; i < 3; i++) {
      tester.semantics.decrease(slider);
      await tester.pump();
    }
    expect(
      tester.getSemantics(find.bySemanticsLabel('Time speed')).value,
      '0.1×',
    );
    semantics.dispose();

    await tester.tap(find.text('Set up'));
    for (var i = 0; i < 61; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    // A second of display time at a tenth: a tenth of a second of swing,
    // 0.1·cos(ω·0.1) ≈ 0.095 rad, where a full second would have carried the
    // bob nearly to the other side (about -0.1 rad).
    expect(_angle(tester), inExclusiveRange(0.094, 0.0975));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the length is bounded by the document and the card walks its '
      'scenario', (tester) async {
    await _open(tester, reducedMotion: true);
    final controls = tester.widget<PendulumLabControls>(
      find.byType(PendulumLabControls),
    );
    expect(controls.minLength, 0.2);
    expect(controls.maxLength, 2.0);
    expect(controls.length.value, 1.0);

    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.textContaining('Expected period: 2.0077 s'), findsOneWidget);
    expect(find.text('Measured: not yet'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pump();
    expect(find.text('Step 2 of 2'), findsOneWidget);
    await tester.tap(find.text('Set up'));
    await tester.pump();
    expect(controls.length.value, 0.25);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
