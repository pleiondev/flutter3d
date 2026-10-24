/// `tool/ci.sh --part`: the parts the refchain host runs as jobs of their own
/// are, together, every step of the script once.
///
///     dart test test/ci_parts_test.dart
///
/// **A split is a place for a step to fall through.** The whole of
/// `tool/ci.sh --no-benchmarks` ran past the forge's six hours, so
/// `.refchain/ci.yml` runs it in parts, a job each. A step whose part no job
/// names would be run by nobody and reported by nobody, and a part two jobs
/// name would be paid for twice. Both are read here from the script's own
/// `--dry-run`, which names every step and its part, so a package, an
/// application or a service added to a loop is counted the day it lands.
library;

import 'dart:io';

import 'package:test/test.dart';

/// Each step of a dry run as `part<TAB>name`.
Future<List<String>> _dryRun(List<String> arguments) async {
  final result = await Process.run('bash', <String>[
    'tool/ci.sh',
    '--dry-run',
    '--no-benchmarks',
    ...arguments,
  ]);
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  final steps = <String>[];
  String? name;
  for (final line in (result.stdout as String).split('\n')) {
    if (line.startsWith('── ')) {
      name = line.substring('── '.length);
    } else if (name != null) {
      final part = RegExp(r'^   \[([a-z-]+)\] ').firstMatch(line);
      if (part != null) steps.add('${part.group(1)}\t$name');
      name = null;
    }
  }
  return steps;
}

/// The parts `tool/ci.sh` knows, from its own list.
List<String> _knownParts() {
  final source = File('tool/ci.sh').readAsStringSync();
  final list = RegExp(
    r'^KNOWN_PARTS="([^"]*)"',
    multiLine: true,
  ).firstMatch(source)!.group(1)!;
  return list.split(' ');
}

/// Every part a `full` job of `.refchain/ci.yml` asks for, once per asking.
List<String> _partsTheJobsRun() => <String>[
  for (final match in RegExp(
    r'tool/refchain_ci\.sh full ([a-z,-]+)',
  ).allMatches(File('.refchain/ci.yml').readAsStringSync()))
    ...match.group(1)!.split(','),
];

void main() {
  test('every part but the benchmarks is run by exactly one job', () {
    // The benchmarks are the `benchmarks` job's, which names its steps
    // with --only, and outside --no-benchmarks altogether.
    // Mutation: drop `full-corpus-site` from ci.yml, or name `packages`
    // in two jobs — fails here.
    final wanted = _knownParts().where((part) => part != 'benchmarks').toList()
      ..sort();
    expect(_partsTheJobsRun()..sort(), wanted);
  });

  test('the parts are every step of the whole once, setup aside', () async {
    final parts = _knownParts().where((part) => part != 'benchmarks');
    final runs = await Future.wait(<Future<List<String>>>[
      _dryRun(const <String>[]),
      for (final part in parts) _dryRun(<String>['--part', part]),
    ]);
    final whole = runs.first;
    final setup = whole.where((step) => step.startsWith('setup\t')).toList();
    expect(setup, isNotEmpty, reason: 'the setup steps run with every part');

    final inParts = <String>[];
    for (final (index, part) in parts.indexed) {
      final run = runs[index + 1];
      // Mutation: let `--part` run a step of another part — fails here.
      for (final step in run) {
        expect(
          step.startsWith('$part\t') || step.startsWith('setup\t'),
          isTrue,
          reason: '--part $part ran $step',
        );
      }
      expect(
        run.where((step) => step.startsWith('setup\t')).toList(),
        setup,
        reason: '--part $part should run every setup step',
      );
      final own = run.where((step) => !step.startsWith('setup\t')).toList();
      // A job that runs only the setup is a job whose steps went elsewhere.
      expect(own, isNotEmpty, reason: '--part $part has no step of its own');
      inParts.addAll(own);
    }
    // Mutation: leave a step out of every part, or put one in two — fails.
    expect(
      inParts..sort(),
      whole.where((step) => !step.startsWith('setup\t')).toList()..sort(),
    );
  });

  test('a part the script does not know is refused', () async {
    final result = await Process.run('bash', <String>[
      'tool/ci.sh',
      '--dry-run',
      '--part',
      'nonsense',
    ]);
    expect(result.exitCode, 2);
    expect(result.stderr, contains('unknown part: nonsense'));
  });
}
