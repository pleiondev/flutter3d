// Compiles the window's C surface in `csrc/` into the code asset
// `lib/src/window_bindings.dart` binds, with GLFW linked in.
//
// GLFW is the pinned release `tool/hook/glfw.dart` fetches. With the C
// compiler the target already uses: Xcode's clang on macOS. Where there is
// no GLFW for the target, or no network to fetch it, the hook says so and
// builds nothing: `runWindowed` then refuses with the reason.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

import '../tool/hook/glfw.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final target = glfwTarget(code);
    if (target == null) {
      logger.info('no GLFW for ${code.targetOS}: no window');
      return;
    }
    final glfw = await fetchGlfw(
      target,
      input.outputDirectoryShared,
      logger.warning,
    );
    if (glfw == null) return;
    await CBuilder.library(
      name: 'f3d_window',
      assetName: 'src/window_bindings.dart',
      sources: const <String>['csrc/f3d_window.c'],
      includes: <String>['csrc', '${glfw.path}/include'],
      std: 'c11',
      libraries: const <String>['glfw3'],
      libraryDirectories: <String>['${glfw.path}/lib'],
      frameworks: glfwSystemFrameworks(code.targetOS),
      // `objc_msgSend`, which backs the window's view with a Metal layer.
      flags: code.targetOS == OS.macOS
          ? const <String>['-lobjc']
          : const <String>[],
    ).run(input: input, output: output, logger: logger);
  });
}

/// The builder's own messages, which a hook can only print.
final Logger logger = Logger('')
  // ignore: avoid_print
  ..onRecord.listen((record) => print(record.message));
