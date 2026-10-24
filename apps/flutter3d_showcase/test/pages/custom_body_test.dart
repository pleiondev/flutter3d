/// The pages that draw their own body beside or under something of their
/// own draw it through `Flutter3dView`, on the device the visit lends them;
/// `scene-surface` alone shows the lower layer it is about.
///
///     flutter test test/pages/custom_body_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo_stage.dart';
import 'package:flutter3d_showcase/src/demo/device_holder.dart';
import 'package:flutter3d_showcase/src/registry/registry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/page_harness.dart';

Future<void> _visit(WidgetTester tester, String id) async {
  tester.view.physicalSize = const Size(800, 450);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final declined = ValueNotifier<List<String>>(const <String>[]);
  addTearDown(declined.dispose);
  await tester.pumpWidget(
    DeviceScope(
      holder: DeviceHolder(open: () async => cpuDevice()),
      child: MaterialApp(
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
}
