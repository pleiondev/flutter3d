/// The dive's sample recording: `site/assets/samples/reef.f3drun`, and the
/// same bytes at `test/tapes/dive.f3drun`, which `test/replay_test.dart`
/// replays. One recording in two places, from one script, so the two cannot
/// come from different runs.
///
/// A `flutter test`-shaped generator: the dive is opened in its application
/// on the software rasteriser, as the test opens it.
///
///     flutter test tool/record_sample.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/sample.dart';

void main() {
  testWidgets('records site/assets/samples/reef.f3drun and the replay '
      "test's tape", (WidgetTester tester) async {
    final (:run, :loop) = await openDive(tester);
    final demo = recordDive(run, loop);
    final json = jsonEncode(demo.toJson());
    for (final path in <String>[
      '../../site/assets/samples/reef.f3drun',
      diveTape,
    ]) {
      final file = File(path)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(json);
      // ignore: avoid_print
      print('wrote ${file.path} (${file.lengthSync()} bytes)');
    }
    await tester.pumpWidget(const SizedBox());
  });
}
