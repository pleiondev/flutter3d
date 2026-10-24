/// The experiment card and the clock under the lab, for a student who uses
/// a screen reader, a keyboard or a larger text size: every control named
/// and large enough to tap, its text at AA contrast, and nothing running
/// off at twice the text size.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter3d_education/flutter3d_education.dart';
import 'package:flutter3d_lab_pendulum/src/experiment_card.dart';
import 'package:flutter3d_lab_pendulum/src/lab_clock_controls.dart';
import 'package:flutter3d_lab_pendulum/src/lab_theme.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _cards({double textScale = 1.0}) {
  final experiment = ExperimentDocument.parse(
    File('assets/pendulum.f3d.experiment').readAsStringSync(),
  );
  return MaterialApp(
    home: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          backgroundColor: LabTheme.background,
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Wrap(
              spacing: 16,
              runSpacing: 16,
              children: <Widget>[
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: ExperimentCard(
                    experiment: experiment,
                    step: ValueNotifier<int>(0),
                    published: null,
                    onSetUp: (_) {},
                  ),
                ),
                LabClockControls(
                  speed: ValueNotifier<double>(1.0),
                  running: ValueNotifier<bool>(false),
                  onStep: () {},
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('every control is labelled, large enough to tap, and its text '
      'has the contrast AA asks for', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_cards());
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    semantics.dispose();
  });

  testWidgets('the step names itself as a heading', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_cards());
    final title = tester.getSemantics(
      find.text('Let the bob go from 0.1 rad on a metre of string'),
    );
    expect(title.flagsCollection.isHeader, isTrue);
    semantics.dispose();
  });

  testWidgets('at twice the text size nothing runs off', (tester) async {
    tester.view.physicalSize = const Size(800, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_cards(textScale: 2.0));
    expect(tester.takeException(), isNull);
  });
}
