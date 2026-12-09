/// The C core's own tests, built and run with the sanitisers — P9.
///
///     dart test test/c_unit_test.dart
///
/// `csrc/tests/*.c` hold the core's unit tests in C, so a test can reach
/// what the API does not show: an arena slot's generation, the allocator.
/// This builds each with every warning an error and the address and
/// undefined-behaviour sanitisers on, runs it, and fails on a failed check or
/// on anything a sanitiser reports — a use after free or an overflow in the
/// arena is caught here, not in a game.
///
/// On Windows with MSVC, the compiler the hook builds the core with there,
/// run from a developer prompt so that `cl` is on the path: no sanitisers,
/// but the same checks and the same digests, and the pool on Win32 threads.
/// There each test still compiles the core with its own file; with cc the
/// core is compiled once per set of flags and kept (`c_build.dart`).
@TestOn('mac-os || linux || windows')
library;

import 'dart:ffi' show Abi;
import 'dart:io';

import 'package:test/test.dart';

import '../hook/build.dart' show coreSources;
import 'c_build.dart';

/// Builds [source] with the core and [defines], runs it, and returns what
/// it printed, having failed the test on a build error, a failed check or
/// a sanitiser's report.
Future<String> _buildAndRun(String source, List<String> defines) async {
  final scratch = Directory.systemTemp.createTempSync('f3d_ctest');
  addTearDown(() => scratch.deleteSync(recursive: true));
  final binary = Platform.isWindows
      ? '${scratch.path}\\test.exe'
      : '${scratch.path}/test';
  final built = Platform.isWindows
      ? _buildWithMsvc(source, defines, scratch.path, binary)
      : await _buildWithCc(source, defines, binary);
  expect(built.exitCode, 0, reason: '${built.stdout}${built.stderr}');
  final ran = Process.runSync(binary, const <String>[]);
  expect(ran.exitCode, 0, reason: '${ran.stdout}${ran.stderr}');
  expect('${ran.stdout}', contains('checks passed'));
  return '${ran.stdout}';
}

ProcessResult _buildWithMsvc(
  String source,
  List<String> defines,
  String scratch,
  String binary,
) => Process.runSync('cl', <String>[
  '/nologo',
  '/std:c11',
  '/O1',
  '/W3',
  // What the hook builds the core with: MSVC contracts nothing without
  // /fp:fast.
  '/fp:precise',
  // M_PI, which MSVC's math.h hides without it.
  '/D_USE_MATH_DEFINES',
  '/D_CRT_SECURE_NO_WARNINGS',
  ...defines,
  '/Icsrc/include',
  '/Icsrc/src',
  ...coreSources,
  source,
  '/Fo$scratch\\',
  '/Fe$binary',
]);

/// With cc the core is compiled once per precision and kept
/// (`c_build.dart`), and each test compiles only its own file and links:
/// the same flags for both, so the core is checked exactly as before.
Future<ProcessResult> _buildWithCc(
  String source,
  List<String> defines,
  String binary,
) => buildAgainstCore(
  'cc',
  <String>[
    '-std=c11',
    // The sanitisers see as much at -O1, and the heaps of debris and
    // cloth step in seconds instead of minutes.
    '-O1',
    '-Wall',
    '-Wextra',
    '-Werror',
    '-pedantic',
    '-ffp-contract=off',
    '-fsanitize=address,undefined',
    '-fno-sanitize-recover=all',
    // glibc's nonnull memcpy and memset on every libc, so a null pointer
    // with nought bytes fails here on a Mac as it does on Linux.
    '-include',
    'csrc/tests/nonnull.h',
    '-g',
    ...defines,
    // The pool's threads: in libc everywhere but older glibc.
    if (Platform.isLinux) '-pthread',
  ],
  <String>[source],
  binary,
  // The tests' own sqrt and pow: in libSystem on Apple's, not in glibc's
  // libc.
);

void main() {
  final tests = Directory('csrc/tests')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.c'))
      .toList();

  test('there are C tests to run', () => expect(tests, isNotEmpty));

  // Each in both precisions: the doubles build is one a simulation can
  // choose, so it is held to the same tests rather than only compiled.
  for (final source in tests) {
    for (final precision in const <String>['f32', 'f64']) {
      final name = '${source.uri.pathSegments.last} ($precision)';
      // Within the minute every test has: the core is compiled once per
      // precision and kept, so a test is its own file's build, a link and
      // the run. The longest, the shallow water's in f64 under the
      // sanitisers, ran in 24 s on an M-series Mac, mostly the run.
      test(
        name,
        () => _buildAndRun(source.path, <String>[
          if (precision == 'f64') '-DF3D_REAL_DOUBLE',
        ]),
      );
    }
  }

  // The core as clang builds it for x86-64 Linux, every warning an error,
  // in both precisions: four doubles are an AVX register, and clang warns
  // about passing one without AVX (`-Wpsabi`) only for that target, so an
  // arm64 Mac building for itself never sees it. On a Mac the SDK's headers
  // stand in for glibc's; the object is compiled, never linked.
  test(
    'the core builds warning-free with clang for x86-64',
    () async {
      final sdk = Platform.isMacOS
          ? '${(await Process.run('xcrun', const <String>['--show-sdk-path'])).stdout}'
                .trim()
          : null;
      final builds = <Future<_Build>>[
        for (final precision in const <String>['f32', 'f64'])
          for (final source in coreSources)
            Process.run('clang', <String>[
              '-target',
              'x86_64-linux-gnu',
              if (sdk != null) ...<String>['-isystem', '$sdk/usr/include'],
              '-std=c11',
              '-O1',
              '-Wall',
              '-Wextra',
              '-Werror',
              '-pedantic',
              '-ffp-contract=off',
              if (precision == 'f64') '-DF3D_REAL_DOUBLE',
              '-Icsrc/include',
              '-Icsrc/src',
              '-c',
              source,
              '-o',
              '/dev/null',
            ]).then((r) => _Build('$source ($precision)', r)),
      ];
      final failed = <String>[
        for (final _Build(:name, :built) in await Future.wait(builds))
          if (built.exitCode != 0) '$name:\n${built.stdout}${built.stderr}',
      ];
      expect(failed, isEmpty, reason: failed.join('\n'));
    },
    skip: switch (Abi.current()) {
      _ when Platform.isWindows => 'MSVC builds the core here',
      Abi.linuxArm64 => 'no x86-64 glibc headers on an arm64 Linux',
      _ => false,
    },
  );

  test(
    'the fast mode lands on the same bits on vectors as without',
    () async {
      // The fast mode solves a colour's contacts in lanes of a vector where
      // the compiler has them, and a lane at a time where it does not
      // (MSVC); every lane must do what one contact alone does.
      Future<String> hash(List<String> defines) async =>
          RegExp(r'fast snapshot ([0-9a-f]{16})')
              .firstMatch(
                await _buildAndRun('csrc/tests/test_fast.c', defines),
              )!
              .group(1)!;
      // Side by side: the core without vectors is a build of its own, and
      // each run is the whole fast scene under the sanitisers.
      final [scalar, vector] = await Future.wait(<Future<String>>[
        hash(const <String>['-DF3D_NO_SIMD']),
        hash(const <String>[]),
      ]);
      expect(scalar, vector);
    },
    // The core compiled once more, without vectors, and the fast scene
    // run twice under the address and undefined-behaviour sanitisers:
    // 18 s on an M3 Pro; in an x86-64 Linux container the scalar core
    // took 43 s to compile and its run 54 s, the vector run 25 s; and the
    // Linux runner, which takes this whole suite in 23 minutes where the
    // container takes 12, passed three minutes under a `fast` run's load.
    timeout: const Timeout(Duration(minutes: 10)),
  );
}

/// A source compiled at a precision, and how the compiler answered.
final class _Build {
  const _Build(this.name, this.built);

  final String name;
  final ProcessResult built;
}
