/// `.refchain/ci.yml`: the rules the forge reads it by that a broken file
/// would only show as a pipeline that never starts.
///
///     dart test test/refchain_ci_yml_test.dart
///
/// **A file the forge cannot read starts nothing, and says so nowhere a
/// developer looks.** A job inside a pipeline stage that carries `required`
/// or `when` is refused ("a stage job is a plain ci job; when and required
/// belong to the stage"), and with it the whole definition: from the rc.2
/// tag on, no pipeline ran on main, 1.0.0 or the integration branch, and
/// `git refchain ci lint` was the only place that said why. The lint needs
/// the forge's helper and a key; this needs neither.
library;

import 'dart:io';

import 'package:test/test.dart';

/// The jobs a stage defines for itself, each with the keys it sets: a stage
/// job's name sits eight spaces in under `pipeline:`, its keys ten.
Map<String, List<String>> _stageJobKeys(String source) {
  final lines = source.split('\n');
  final start = lines.indexWhere((line) => line.startsWith('pipeline:'));
  final jobs = <String, List<String>>{};
  String? job;
  for (final line in lines.skip(start + 1)) {
    if (line.isNotEmpty && !line.startsWith(' ')) break;
    final name = RegExp(r'^ {8}([\w.-]+):').firstMatch(line);
    final key = RegExp(r'^ {10}([\w-]+):').firstMatch(line);
    if (name != null) {
      job = name.group(1);
      jobs[job!] = <String>[];
    } else if (key != null && job != null) {
      jobs[job]!.add(key.group(1)!);
    } else if (RegExp(r'^ {0,6}\S').hasMatch(line)) {
      job = null;
    }
  }
  return jobs;
}

void main() {
  final source = File('.refchain/ci.yml').readAsStringSync();

  test('the reader finds the stage jobs and their keys', () {
    // A reader that found nothing would pass the rule below for ever.
    final jobs = _stageJobKeys(source);
    expect(jobs, contains('gpu'));
    expect(jobs['gpu'], containsAll(<String>['os', 'steps']));
  });

  test('no stage job carries required or when', () {
    // Mutation: put `required: false` back under `check`'s benchmarks job —
    // fails here, as the forge refuses the file.
    final offending = <String>[
      for (final MapEntry(:key, :value) in _stageJobKeys(source).entries)
        for (final setting in value)
          if (setting == 'required' || setting == 'when') '$key.$setting',
    ];
    expect(offending, isEmpty);
  });
}
