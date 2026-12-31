/// `tool/nightly.sh`: a night is the local run and the forge's pipeline
/// together, written to a ledger the badge counts.
///
///     dart test test/nightly_script_test.dart
///
/// The night itself is hours of `tool/ci.sh` and a GPU; what is held here is
/// the bookkeeping around it, with a script standing in for the forge: which
/// verdicts make a green night, that a night still waiting on the forge is
/// not counted, that a night nobody finished is red, and that the run
/// refuses to reset a worktree that is not its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// 2026-10-27T12:00:00Z.
const int _now = 1793102400;

String _at(int hoursAgo) => DateTime.fromMillisecondsSinceEpoch(
  (_now - hoursAgo * 3600) * 1000,
  isUtc: true,
).toIso8601String().replaceFirst(RegExp(r'\.\d+Z$'), 'Z');

Map<String, Object?> _night(
  int hoursAgo, {
  required String status,
  String conclusion = '',
  String? here,
  int? forge,
}) => {
  'status': status,
  'conclusion': conclusion,
  'createdAt': _at(hoursAgo),
  'updatedAt': _at(hoursAgo),
  'branch': 'R3',
  'commit': 'c0ffee',
  'local': here,
  'forge': forge == null ? null : {'number': forge, 'status': 'running'},
};

/// A state directory holding [nights], and a forge that answers each
/// pipeline number with the status in [forge].
Future<Directory> _state(
  List<Map<String, Object?>> nights,
  Map<int, String> forge,
) async {
  final dir = await Directory.systemTemp.createTemp('nightly_test');
  addTearDown(() => dir.delete(recursive: true));
  File('${dir.path}/nights.json').writeAsStringSync(jsonEncode(nights));
  final stub = File('${dir.path}/forge')
    ..writeAsStringSync(
      '#!/usr/bin/env bash\n'
      '# pipeline view N --remote R --json\n'
      'case "\$3" in\n'
      '${forge.entries.map((e) => '  ${e.key}) echo \'{"status":"${e.value}"}\' ;;\n').join()}'
      '  *) exit 1 ;;\n'
      'esac\n',
    );
  await Process.run('chmod', <String>['+x', stub.path]);
  return dir;
}

Future<ProcessResult> _nightly(Directory state, List<String> args) =>
    Process.run(
      'bash',
      <String>['tool/nightly.sh', ...args],
      environment: <String, String>{
        'NIGHTLY_STATE': state.path,
        'NIGHTLY_FORGE': '${state.path}/forge',
        'NIGHTLY_NOW': '$_now',
      },
    );

Future<(List<Object?>, Map<String, Object?>)> _settle(Directory state) async {
  final result = await _nightly(state, const <String>['settle']);
  expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  return (
    jsonDecode(File('${state.path}/nights.json').readAsStringSync())
        as List<Object?>,
    jsonDecode(File('${state.path}/nightly.json').readAsStringSync())
        as Map<String, Object?>,
  );
}

void main() {
  test('green here and green on the forge is a green night', () async {
    final state = await _state(
      [_night(9, status: 'in_progress', here: 'success', forge: 41)],
      {41: 'success'},
    );
    final (nights, badge) = await _settle(state);
    final night = nights.single! as Map<String, Object?>;
    expect(night['status'], 'completed');
    expect(night['conclusion'], 'success');
    expect((night['forge']! as Map<String, Object?>)['status'], 'success');
    expect(badge['message'], 'passing, 1 of 7 nights for 1.0.0');
  });

  test('either half red is a red night', () async {
    // Mutation: conclude from the forge alone, or from the local run alone,
    // and one of these two nights turns green.
    final state = await _state(
      [
        _night(9, status: 'in_progress', here: 'success', forge: 42),
        _night(33, status: 'in_progress', here: 'failure', forge: 41),
      ],
      {41: 'success', 42: 'failure'},
    );
    final (nights, badge) = await _settle(state);
    expect(
      [for (final n in nights.cast<Map<String, Object?>>()) n['conclusion']],
      ['failure', 'failure'],
    );
    expect(badge['message'], 'failing');
  });

  test('a night the forge is still running is not yet a night', () async {
    final state = await _state(
      [
        _night(3, status: 'in_progress', here: 'success', forge: 43),
        _night(27, status: 'completed', conclusion: 'success', here: 'success'),
      ],
      {43: 'running'},
    );
    final (nights, badge) = await _settle(state);
    expect((nights.first! as Map<String, Object?>)['status'], 'in_progress');
    expect(badge['message'], 'passing, 1 of 7 nights for 1.0.0');
  });

  test('a night whose local half never finished is red', () async {
    // A reboot in the middle of ci.sh leaves the night running for ever;
    // left so, the badge would count past it.
    final state = await _state([
      _night(21, status: 'in_progress'),
      _night(45, status: 'completed', conclusion: 'success', here: 'success'),
    ], const {});
    final (nights, badge) = await _settle(state);
    final night = nights.first! as Map<String, Object?>;
    expect(night['conclusion'], 'failure');
    expect(night['local'], 'unfinished');
    expect(badge['message'], 'failing');
  });

  test('run resets only the worktree it was given', () async {
    // It checks out the branch with --force and cleans: in a worktree
    // somebody works in, that is their work gone.
    final state = await _state(const [], const {});
    final result = await _nightly(state, const <String>[
      'run',
      '--branch',
      'HEAD',
    ]);
    expect(result.exitCode, 2);
    expect(result.stderr, contains('NIGHTLY_WORKTREE'));
  });

  test('run forgets the hook kernels and rebuilds the bundles first', () {
    // The first night lost every suite to a hooks_runner kernel from another
    // SDK ("Invalid SDK hash"), and structure to a bundle older than its
    // sources: `git clean` keeps ignored files. Running the reset itself
    // needs a worktree of its own, so this holds the order in the script:
    // the cache goes and the bundles are built before the night is handed
    // over. Mutation: drop either, or move it after the `exec`, and this
    // fails.
    final script = File('tool/nightly.sh').readAsStringSync();
    final body = script.substring(script.indexOf('run() {'));
    final handover = body.indexOf('exec env NIGHTLY_LOCKED=1');
    for (final step in const <String>[
      "-name hooks_runner -path '*/.dart_tool/*'",
      'dart run bin/build_shader_bundle.dart',
      './tool/build_shaders.sh',
    ]) {
      final at = body.indexOf(step);
      expect(at, isNonNegative, reason: 'run() does not $step');
      expect(at, lessThan(handover), reason: '$step comes after the night');
      expect(at, greaterThan(body.indexOf('git clean')));
    }
  });
}
