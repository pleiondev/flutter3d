/// The pages that draw their own body beside or under something of their
/// own draw it through `Flutter3dView`, on the device the visit lends them;
/// `scene-surface` alone shows the lower layer it is about. The labels the
/// pages paint themselves are at the reader's text size.
///
///     flutter test test/pages/custom_body_test.dart
library;

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo_stage.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/registry/registry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

Future<void> _visit(
  WidgetTester tester,
  String id, {
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = const Size(800, 450);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final declined = ValueNotifier<List<String>>(const <String>[]);
  addTearDown(declined.dispose);
  await tester.pumpWidget(
    DeviceScope(
      holder: DeviceHolder(open: () async => cpuDevice()),
      child: MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: DemoStage(build: kDemos[id]!, declined: declined),
        ),
      ),
    ),
  );
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  for (final id in <String>['fmat-files', 'screen-bounds']) {
    testWidgets('$id draws its body through a Flutter3dView', (tester) async {
      await _visit(tester, id);
      expect(find.byType(Flutter3dView), findsOneWidget);
      expect(find.byType(DidNotStart), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  /// The tallest line of text [painter] (by its class's name) paints.
  double tallestLabel(WidgetTester tester, String painter) {
    var tallest = 0.0;
    final paint = find.byWidgetPredicate(
      (widget) =>
          widget is CustomPaint &&
          widget.painter.runtimeType.toString() == painter,
    );
    expect(
      tester.renderObject(paint),
      paints..everything((method, arguments) {
        if (method == #drawParagraph) {
          tallest = math.max(tallest, (arguments[0] as ui.Paragraph).height);
        }
        return true;
      }),
    );
    return tallest;
  }

  for (final (id, painter) in <(String, String)>[
    ('audio-rolloff', '_CurvePainter'),
    ('screen-bounds', '_RingPainter'),
  ]) {
    testWidgets('$id paints its labels at the reader\'s text size', (
      tester,
    ) async {
      await _visit(tester, id);
      final normal = tallestLabel(tester, painter);
      await tester.pumpWidget(const SizedBox.shrink());
      await _visit(tester, id, textScale: 2.0);
      final doubled = tallestLabel(tester, painter);
      expect(normal, greaterThan(0.0));
      expect(doubled, closeTo(2.0 * normal, 0.25 * normal));
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
