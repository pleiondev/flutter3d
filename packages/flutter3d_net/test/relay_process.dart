/// `bin/relay.dart` as a real second process, for the tests that hold the
/// relay to its wire — this package's, and every package and app in the
/// repository whose tests meet over the relay. They import this file by its
/// path, as `../../flutter3d_net/test/relay_process.dart` from a package
/// beside this one; it reaches nothing but `dart:` libraries, so it needs
/// no dependency on `flutter3d_net` to be imported.
///
/// **Compiled once, then started from the kernel.** Each test used to start
/// `dart run bin/relay.dart`, which resolves the workspace, runs its build
/// hooks and compiles the relay before it can print a port. On a warm Mac
/// that is a second or two; on a cold sandboxed Linux runner, with two test
/// files doing it at once, the first test waited out its fifteen seconds and
/// failed on "never printed the port" while the relay was still compiling.
/// [compileRelay] builds the kernel once per test file, in its `setUpAll`,
/// and [startRelay] starts the VM on it, which prints the port in well under
/// a second.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Where the kernel goes, under the running package's `.dart_tool/`, which
/// is not committed.
const String _kernelDirectory = '.dart_tool/flutter3d_net';

/// The relay's source, from the root of the repository.
const String _relaySource = 'packages/flutter3d_net/bin/relay.dart';

String? _kernel;

/// `bin/relay.dart`, found by walking up from the directory the tests run
/// in — this package, a package beside it or an app under `apps/` — to the
/// repository that holds it.
String _relay() {
  for (var dir = Directory.current.absolute; ; dir = dir.parent) {
    final relay = File('${dir.path}/$_relaySource');
    if (relay.existsSync()) return relay.path;
    if (dir.parent.path == dir.path) {
      throw StateError(
        'no $_relaySource above ${Directory.current.path}: the relay tests '
        'run inside the flutter3d repository',
      );
    }
  }
}

/// The Dart VM: the one running this test under `dart test`, and the `dart`
/// on the path under `flutter test`, whose executable is the Flutter tester.
String get _dart {
  final running = Platform.resolvedExecutable;
  final name = running.split(Platform.pathSeparator).last;
  return name == 'dart' || name == 'dart.exe' ? running : 'dart';
}

/// Compiles `bin/relay.dart` to a kernel for [startRelay]. Written beside
/// its final name and renamed into place, so two test files compiling at
/// once each start a whole file.
Future<void> compileRelay() async {
  final dir = Directory(_kernelDirectory)..createSync(recursive: true);
  final scratch = dir.createTempSync('relay.');
  try {
    final partial = '${scratch.path}/relay.dill';
    final compiled = await Process.run(_dart, <String>[
      'compile',
      'kernel',
      _relay(),
      '-o',
      partial,
    ]);
    if (compiled.exitCode != 0) {
      throw StateError(
        'bin/relay.dart did not compile:\n${compiled.stdout}${compiled.stderr}',
      );
    }
    final kernel = '${dir.path}/relay.dill';
    File(partial).renameSync(kernel);
    _kernel = File(kernel).absolute.path;
  } finally {
    scratch.deleteSync(recursive: true);
  }
}

/// The relay on a port the system chose, started from [compileRelay]'s
/// kernel, and the port it printed. Fails with what the relay wrote to
/// stderr if it exits first or says nothing for [patience].
Future<({Process process, int port})> startRelay({
  Duration patience = const Duration(seconds: 20),
}) async {
  final kernel = _kernel;
  if (kernel == null) {
    throw StateError('compileRelay() did not run: call it in setUpAll');
  }
  final process = await Process.start(_dart, <String>[kernel, '0']);
  final port = Completer<int>();
  final said = StringBuffer();
  process.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen(
    (String line) {
      final match = RegExp(
        r'flutter3d_net relay listening on (\d+)',
      ).firstMatch(line);
      if (match != null && !port.isCompleted) {
        port.complete(int.parse(match.group(1)!));
      }
    },
  );
  // Read whether or not anybody looks: a full stderr pipe would stop it.
  process.stderr.transform(utf8.decoder).listen(said.write);
  unawaited(
    process.exitCode.then((int code) {
      if (!port.isCompleted) {
        port.completeError(
          StateError('the relay exited ($code) before printing a port:\n$said'),
          StackTrace.current,
        );
      }
    }),
  );
  return (
    process: process,
    port: await port.future.timeout(
      patience,
      onTimeout: () {
        process.kill();
        throw StateError(
          'the relay never printed the port it bound to in $patience:\n$said',
        );
      },
    ),
  );
}
