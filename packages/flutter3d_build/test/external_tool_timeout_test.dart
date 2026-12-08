// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// An external program that hangs is stopped, not waited on for ever: the
/// converter runs FBX2glTF, Blender and usdcat with a time limit and kills
/// what outlives it.
///
///     dart test test/external_tool_timeout_test.dart
@TestOn('mac-os || linux')
library;

import 'dart:io';

import 'package:flutter3d_build/cli.dart' show ToolFailedException;
import 'package:flutter3d_build/src/convert/external.dart' show runExternalTool;
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('f3d_tool_'));
  tearDown(() => dir.deleteSync(recursive: true));

  String script(String name, String body) {
    final file = File('${dir.path}/$name')
      ..writeAsStringSync('#!/bin/sh\n$body\n');
    Process.runSync('chmod', <String>['+x', file.path]);
    return file.path;
  }

  test('a program that hangs is killed and named, in its time', () async {
    // Mutation: run it with Process.runSync again, and this test waits the
    // whole minute of the script's sleep and then fails on the clock.
    final hangs = script('hangs', 'sleep 60');
    final watch = Stopwatch()..start();
    await expectLater(
      runExternalTool(
        hangs,
        const <String>[],
        'Hangs',
        timeout: const Duration(milliseconds: 500),
      ),
      throwsA(
        isA<ToolFailedException>().having(
          (ToolFailedException e) => e.message,
          'message',
          allOf(contains('Hangs'), contains('stopped')),
        ),
      ),
    );
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });

  test('a program that fails says its code and its error', () async {
    final fails = script('fails', 'echo broken >&2; exit 3');
    await expectLater(
      runExternalTool(fails, const <String>[], 'Fails'),
      throwsA(
        isA<ToolFailedException>().having(
          (ToolFailedException e) => e.message,
          'message',
          allOf(contains('exited with 3'), contains('broken')),
        ),
      ),
    );
  });

  test('a program that finishes in time is quiet', () async {
    await runExternalTool(script('ok', 'echo done'), const <String>[], 'Ok');
  });
}
