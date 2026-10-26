/// The conformance checks, run against Impeller.
///
///     flutter run -d macos -t lib/conformance_main.dart
///
/// The WebGL backend runs the same list under `flutter test --platform chrome`.
/// This one cannot: Flutter GPU needs Impeller enabled, which a headless test
/// does not provide. Same checks, two harnesses — which is why they are a list
/// of functions and not a file of `test()` calls.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter3d_conformance/flutter3d_conformance.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter3d_impeller/flutter3d_impeller.dart';
// The spike reads what only the backend knows; its own business since 1.0.
// ignore: implementation_imports
import 'package:flutter3d_impeller/src/gpu_loaded_shaders.dart'
    show impellerSectionOf, runningSdk;

void main() => runApp(const _ConformanceApp());

class _ConformanceApp extends StatefulWidget {
  const _ConformanceApp();

  @override
  State<_ConformanceApp> createState() => _ConformanceAppState();
}

class _ConformanceAppState extends State<_ConformanceApp> {
  String _report = 'running…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    final log = StringBuffer();
    var failed = 0;
    var declined = 0;
    // The engine's own compiled bundle, as the section a packed bundle would
    // carry: the asset is the F3SB container the build hook writes, so its
    // `impellerc` section is read out of it (the one the device loaded by
    // asset path) and stamped with the SDK this process runs on.
    Future<OwnShaderSection?> ownShaders() async => OwnShaderSection(
      id: ShaderBundle.impellerSection,
      bytes: impellerSectionOf(
        ShaderBundle.decode(
          await rootBundle.load(GpuRenderBackend.defaultBundleAsset),
        ),
        running: runningSdk,
      ),
      sdk: runningSdk,
    );
    final checks = conformanceChecksWith(ownShaders);
    // **Checks left out by the run**, `--dart-define=skip=<name>|<name>`:
    // for a device where one check takes the whole process down, so the
    // rest of the list is still read. Each is reported as a SKIP with that
    // reason, never as a pass, and counts with the declined.
    const skipped = String.fromEnvironment('skip');
    final leftOut = skipped.isEmpty
        ? const <String>{}
        : skipped.split('|').toSet();
    for (final check in checks) {
      if (leftOut.contains(check.name)) {
        declined++;
        log
          ..writeln('SKIP  ${check.name}')
          ..writeln('        left out of this run with --dart-define=skip');
        continue;
      }
      // **Named before it runs, on a line of its own.** A driver that aborts
      // the process — an Android GLES blit Impeller cannot encode is a
      // `FATAL` in the engine, not an exception — takes the report below with
      // it, and the last `RUN` line is then the one thing that says which
      // check it was.
      // ignore: avoid_print
      print('RUN   ${check.name}');
      // A device each, as the test wrapper does: a backend that leaves state
      // behind should fail on its own account rather than on the previous
      // check's.
      try {
        // The size is the conformance checks' own; Impeller sizes each
        // target as it is drawn.
        await check.run(await GpuRenderBackend.open(width: 64, height: 64));
        log.writeln('PASS  ${check.name}');
      } on ConformanceDeclinedException catch (reason) {
        // **Never PASS.** A check the backend was not in a position to answer
        // used to `return`, and this loop wrote a green line for it — so a
        // reader of this log was told the backend satisfies something it never
        // ran. The reason says which backend declined and what it answered,
        // because whoever reads this on a phone is not whoever wrote the check.
        declined++;
        log.writeln('SKIP  ${check.name}');
        log.writeln('        $reason');
      } catch (error) {
        failed++;
        log.writeln('FAIL  ${check.name}');
        log.writeln('        $error');
      }
    }
    log.writeln(
      '=== ${checks.length - failed - declined} passed, '
      '$failed failed, '
      '$declined declined ===',
    );
    // **A line at a time.** On Android a print is one logcat message, and
    // logcat cuts a message at about four kilobytes: the report printed whole
    // lost everything after its twentieth line, the verdict among it, and the
    // run read as one that never reported.
    for (final line in log.toString().trimRight().split('\n')) {
      // ignore: avoid_print
      print(line);
    }
    // Guarded: every check above awaited, and the page may be gone by now. The
    // print and the exit code below still run either way — they are the point
    // of this harness, the widget is only a courtesy.
    if (mounted) setState(() => _report = log.toString());

    // **And then leave, with a verdict a script can read.**
    //
    // Without this the app sat there being green at a person, which meant the
    // only way this backend's conformance was ever checked was somebody
    // remembering to look. It went unrun long enough for a check added *with*
    // a fix to have never been executed on the backend the fix was for.
    //
    // The same arrangement `tool/golden.sh` uses, for the same reason: Flutter
    // GPU needs Impeller, a headless `flutter test` does not enable it, so the
    // harness is an application and the exit code is how it reports. Held back
    // by `--dart-define=stay=true` when a person does want to read the list.
    //
    // **A decline does not move the code**, because the backend answered
    // honestly that it cannot be asked this — it is not a failure and it is not
    // a pass. It is in the log above, named and explained, which is where
    // somebody deciding what a green run actually covered has to look.
    if (const bool.fromEnvironment('stay')) return;
    // A frame first, so the report is on screen if anybody is watching, and so
    // the process does not exit from inside a post-frame callback.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    exit(failed == 0 ? 0 : 1);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      backgroundColor: const Color(0xFF111111),
      body: SingleChildScrollView(
        child: Text(
          _report,
          style: const TextStyle(
            color: Color(0xFFDDDDDD),
            fontFamily: 'monospace',
            fontSize: 13,
          ),
        ),
      ),
    ),
  );
}
