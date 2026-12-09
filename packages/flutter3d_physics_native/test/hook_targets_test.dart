/// The build hook's table of targets covers every target Flutter ships an
/// engine for, and gives each the deterministic flags.
///
///     dart test test/hook_targets_test.dart
///
/// The list below is written out here rather than read from the table, so
/// a line dropped from `tool/hook/targets.dart` is a failure naming it.
/// `tool/hook_matrix.dart` builds each line a machine has a compiler for;
/// this holds that the lines are there to build.
library;

import 'package:code_assets/code_assets.dart';
import 'package:test/test.dart';

import '../tool/hook/targets.dart';

/// Every target Flutter ships an engine for: Android arm, arm64 and x64;
/// iOS on a device and in both simulators; macOS, Linux and Windows on
/// both of theirs.
const List<(OS, Architecture, IOSSdk?)> _flutterShips =
    <(OS, Architecture, IOSSdk?)>[
      (OS.android, Architecture.arm, null),
      (OS.android, Architecture.arm64, null),
      (OS.android, Architecture.x64, null),
      (OS.iOS, Architecture.arm64, IOSSdk.iPhoneOS),
      (OS.iOS, Architecture.arm64, IOSSdk.iPhoneSimulator),
      (OS.iOS, Architecture.x64, IOSSdk.iPhoneSimulator),
      (OS.macOS, Architecture.arm64, null),
      (OS.macOS, Architecture.x64, null),
      (OS.linux, Architecture.x64, null),
      (OS.linux, Architecture.arm64, null),
      (OS.windows, Architecture.x64, null),
    ];

void main() {
  test('every target Flutter ships is a line of the table', () {
    // Mutation: drop the x86-64 simulator from the table and this names it.
    final missing = <String>[
      for (final (os, architecture, sdk) in _flutterShips)
        if (coreTargetFor(os, architecture, iosSdk: sdk) == null)
          '$os $architecture${sdk == null ? '' : ' $sdk'}',
    ];
    expect(missing, isEmpty, reason: 'tool/hook/targets.dart lacks these');
  });

  test('each line names its own triple, once', () {
    final triples = flutterTargets.map((t) => t.triple).toList();
    expect(triples.toSet(), hasLength(triples.length));
    for (final target in flutterTargets) {
      final arch = switch (target.architecture) {
        Architecture.arm => 'armv7a-',
        Architecture.arm64 => target.os.isApple ? 'arm64-' : 'aarch64-',
        Architecture.x64 => 'x86_64-',
        _ => '?',
      };
      expect(target.triple, startsWith(arch), reason: '$target');
      final system = switch (target.os) {
        OS.android => 'android',
        OS.iOS => 'apple-ios',
        OS.macOS => 'apple-macos',
        OS.linux => 'linux-gnu',
        OS.windows => 'windows-msvc',
        _ => '?',
      };
      expect(target.triple, contains(system), reason: '$target');
      expect(
        target.triple.endsWith('-simulator'),
        target.iosSdk == IOSSdk.iPhoneSimulator,
        reason: '$target',
      );
    }
  });

  test('every line builds the core without contraction or fast math', () {
    for (final target in flutterTargets) {
      expect(
        target.flags,
        target.os == OS.windows
            ? contains('/fp:precise')
            : containsAll(<String>['-ffp-contract=off', '-fno-fast-math']),
        reason: '$target',
      );
      expect(
        target.flags.contains('-pthread'),
        target.os == OS.linux,
        reason: '$target',
      );
    }
    // And a target nobody listed gets the same flags from the same place.
    expect(coreFlags(OS.linux, Architecture.ia32), <String>[
      '-ffp-contract=off',
      '-fno-fast-math',
      '-pthread',
      '-msse2',
      '-mfpmath=sse',
    ]);
    expect(coreTargetFor(OS.linux, Architecture.riscv64), isNull);
  });
}

extension on OS {
  bool get isApple => this == OS.iOS || this == OS.macOS;
}
