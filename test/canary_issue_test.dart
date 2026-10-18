/// `tool/canary_issue.sh`: the beta canary's result, in; one issue opened,
/// commented on or closed, out, through a `gh` that writes down what it was
/// asked instead of asking GitHub.
///
///     dart test test/canary_issue_test.dart
library;

import 'dart:io';

import 'package:test/test.dart';

/// Runs the script for [result] with the issue [open] (or none), and returns
/// the `gh` calls after the lookup, one line each.
Future<List<String>> _canary(String result, {String open = ''}) async {
  final dir = Directory.systemTemp.createTempSync('canary_issue');
  addTearDown(() => dir.deleteSync(recursive: true));
  final log = File('${dir.path}/calls');
  final gh = File('${dir.path}/gh')
    ..writeAsStringSync('''#!/usr/bin/env bash
echo "\$*" >> "${log.path}"
if [ "\$1 \$2" = "issue list" ]; then echo "$open"; fi
''');
  Process.runSync('chmod', <String>['+x', gh.path]);
  final run = await Process.run(
    'bash',
    <String>['tool/canary_issue.sh', result, '3.49.0-0.1.pre'],
    environment: <String, String>{'GH': gh.path, 'RUN_URL': 'https://run/1'},
  );
  expect(run.exitCode, 0, reason: '${run.stdout}${run.stderr}');
  final calls = log.readAsLinesSync();
  expect(calls.first, startsWith('issue list --state open'));
  return calls.skip(1).toList();
}

void main() {
  test('red with nothing open opens one issue', () async {
    // The body runs over several lines of the log; one call all the same.
    final calls = await _canary('failure');
    expect(calls.where((line) => line.startsWith('issue ')), hasLength(1));
    expect(calls.first, startsWith('issue create --title The Flutter beta'));
    expect(calls.join('\n'), contains('3.49.0-0.1.pre'));
    expect(calls.join('\n'), contains('https://run/1'));
  });

  test('red with one open comments on it instead of opening another', () async {
    // Mutation: drop the lookup's result and every red week opens a new
    // issue; this sees a `create`.
    final calls = await _canary('failure', open: '42');
    expect(calls, hasLength(1));
    expect(calls.single, startsWith('issue comment 42 --body Still red'));
  });

  test(
    'green closes the open issue, and with none open does nothing',
    () async {
      final closed = await _canary('success', open: '42');
      expect(closed.single, startsWith('issue close 42 --comment Green again'));
      expect(await _canary('success'), isEmpty);
    },
  );

  test('a cancelled run changes nothing, open issue or not', () async {
    expect(await _canary('cancelled', open: '42'), isEmpty);
    expect(await _canary('cancelled'), isEmpty);
  });
}
