// A tool, not a fixed step: nothing it computes is part of a run a
// replay repeats.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

/// Runs the build hook for every line of `tool/hook/targets.dart` this machine has
/// a compiler for, and says which built, which failed and which it could not
/// try.
///
///     dart run tool/hook_matrix.dart            # skips what has no compiler
///     dart run tool/hook_matrix.dart --strict   # CI: a skip is a failure
///
/// **What a host can build.** A Mac builds macOS and iOS with Xcode's clang
/// and Android with the NDK; Linux builds its own architecture, the other
/// one with a cross compiler on the PATH (`aarch64-linux-gnu-gcc`,
/// `x86_64-linux-gnu-gcc`), and Android with the NDK; Windows builds Windows
/// with MSVC, arm64 where its tools are installed. Android needs an NDK under
/// `$ANDROID_NDK_HOME` or `$ANDROID_HOME/ndk`. A line this host cannot try is
/// a skip, named with the reason; `--strict` makes it a failure, which is
/// how a CI runner that should have the compiler says it does not.
///
/// Each build is the hook's own `main`, run through `testCodeBuildHook` in a
/// temporary directory (under `$TMPDIR`), and holds that the core came out
/// as a dynamic library for that target. `test/hook_targets_test.dart` holds
/// that the table has every target Flutter ships; this holds that each one
/// compiles.
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';

import '../hook/build.dart' as hook;
import 'hook/targets.dart';

Future<void> main(List<String> args) async {
  final strict = args.contains('--strict');
  final unknown = args.where((a) => a != '--strict').toList();
  if (unknown.isNotEmpty) {
    stderr.writeln('unknown arguments: ${unknown.join(' ')}');
    exitCode = 2;
    return;
  }
  // The hook builds sources relative to the package.
  Directory.current = File.fromUri(Platform.script).parent.parent.path;

  final rows = <String>[];
  var failed = 0;
  var skipped = 0;
  for (final target in flutterTargets) {
    final why = _cannotTry(target);
    if (why != null) {
      skipped++;
      rows.add('SKIP  ${target.triple.padRight(28)} $why');
      continue;
    }
    final watch = Stopwatch()..start();
    try {
      var built = <String>[];
      await testCodeBuildHook(
        mainMethod: hook.main,
        targetOS: target.os,
        targetArchitecture: target.architecture,
        targetIOSSdk: target.iosSdk ?? IOSSdk.iPhoneOS,
        check: (input, output) {
          built = <String>[
            for (final asset in output.assets.code)
              if (asset.id.endsWith('calls_native.g.dart'))
                asset.file?.pathSegments.last ?? '(no file)',
          ];
        },
      );
      if (built.isEmpty) {
        failed++;
        rows.add('FAIL  ${target.triple.padRight(28)} no core asset came out');
      } else {
        rows.add(
          'PASS  ${target.triple.padRight(28)} ${built.single} '
          'in ${watch.elapsed.inSeconds}s',
        );
      }
    } on Object catch (error) {
      failed++;
      final first = '$error'.split('\n').first;
      rows.add('FAIL  ${target.triple.padRight(28)} $first');
    }
  }
  rows.forEach(stdout.writeln);
  final passed = flutterTargets.length - failed - skipped;
  stdout.writeln(
    '=== $passed built, $failed failed, $skipped skipped '
    'of ${flutterTargets.length} targets ===',
  );
  if (failed > 0 || (strict && skipped > 0)) exitCode = 1;
}

/// Why this host cannot try [target], or null when it can.
String? _cannotTry(CoreTarget target) {
  final host = OS.current;
  final arch = Architecture.current;
  switch (target.os) {
    case OS.android:
      return _ndk() == null
          ? 'no Android NDK (ANDROID_NDK_HOME, ANDROID_HOME/ndk)'
          : null;
    case OS.iOS || OS.macOS:
      return host == OS.macOS ? null : 'Apple targets build on a Mac';
    case OS.linux:
      if (host != OS.linux) return 'Linux targets build on Linux';
      if (target.architecture == arch) return null;
      final cross = target.architecture == Architecture.arm64
          ? 'aarch64-linux-gnu-gcc'
          : 'x86_64-linux-gnu-gcc';
      return _onPath(cross) ? null : 'no $cross on the PATH';
    case OS.windows:
      return host == OS.windows ? null : 'Windows targets build on Windows';
  }
  return 'no rule for ${target.os}';
}

/// The NDK native_toolchain_c would find, or null.
String? _ndk() {
  final env = Platform.environment;
  final direct = env['ANDROID_NDK_HOME'] ?? env['ANDROID_NDK_ROOT'];
  if (direct != null && Directory(direct).existsSync()) return direct;
  final home =
      env['ANDROID_HOME'] ??
      env['ANDROID_SDK_ROOT'] ??
      (Platform.isMacOS
          ? '${env['HOME']}/Library/Android/sdk'
          : '${env['HOME']}/Android/Sdk');
  final ndk = Directory('$home/ndk');
  if (!ndk.existsSync()) return null;
  final versions = ndk.listSync().whereType<Directory>().toList();
  return versions.isEmpty ? null : versions.last.path;
}

bool _onPath(String tool) =>
    Process.runSync(Platform.isWindows ? 'where' : 'which', <String>[
      tool,
    ]).exitCode ==
    0;
