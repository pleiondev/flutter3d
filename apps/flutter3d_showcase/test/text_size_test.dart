/// The showcase at twice the reader's text size: the home page, the tree
/// and a page's chrome lay out without running off their edges.
///
///     flutter test test/text_size_test.dart
@Tags(['skip_very_good_optimization'])
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/shell/app.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/page_harness.dart';

void main() {
  testWidgets('at twice the text size the home page and a page fit', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ShowcaseApp(holder: DeviceHolder(open: () async => cpuDevice())),
    );
    await tester.pump();
    expect(tester.takeException(), isNull, reason: 'the home page');

    await tester.tap(find.textContaining('PBR metal and rough').first);
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.takeException(), isNull, reason: 'a page');
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
