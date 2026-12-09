// Compiles the sidecar's C surface in `csrc/` (compute, drawing since
// 1.0.0-rc.3, and a window's surface since 1.0.0-rc.4) into the code asset
// `lib/src/wgpu_bindings.dart` binds, with wgpu-native linked in.
//
// wgpu-native is the pinned release `tool/hook/wgpu_native.dart` fetches,
// the one `flutter3d_physics_native` links into its GPU passes too, from a
// copy of the same file under its own `tool/hook/`. With the
// C compiler the target already uses: Xcode's clang on Apple platforms, the
// NDK's on Android, MSVC or clang on Windows, the system's on Linux. Where
// there is no wgpu-native for the target, or no network to fetch it, the
// hook says so and builds nothing: the sidecar then refuses to open, and a
// frame places its compute steps on the CPU.
//
// With the user define `multiview: true` (since 1.0.0-rc.3) it links
// wgpu-native built from the same release's source instead, which can be
// told the views a pass draws; see `tool/hook/wgpu_native_multiview.dart`.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

import '../tool/hook/wgpu_native.dart';
import '../tool/hook/wgpu_native_multiview.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final target = wgpuNativeTarget(code);
    if (target == null) {
      logger.info('no wgpu-native for ${code.targetOS}: no compute sidecar');
      return;
    }
    final wgpu = await fetchWgpuNative(
      target,
      input.outputDirectoryShared,
      logger.warning,
    );
    if (wgpu == null) return;
    // Multiview, where the application asks for it: the release's source
    // built with the views a pass draws said (`wgpu_native_multiview.dart`),
    // and the release itself wherever that build cannot run.
    final multiview = input.userDefines['multiview'] == true
        ? await buildWgpuNativeMultiview(
            target: target,
            release: wgpu,
            shared: input.outputDirectoryShared,
            cargo: findCargo(),
            environment: wgpuNativeCargoEnvironment(code),
            say: logger.warning,
          )
        : null;
    final linked = multiview ?? wgpu;
    await CBuilder.library(
      name: 'f3d_wgpu',
      assetName: 'src/wgpu_bindings.dart',
      sources: const <String>[
        'csrc/f3d_wgpu.c',
        'csrc/f3d_wgpu_draw.c',
        'csrc/f3d_wgpu_external.c',
        'csrc/f3d_wgpu_surface.c',
      ],
      includes: <String>['csrc', '${linked.path}/include'],
      defines: <String, String?>{
        if (multiview != null) 'F3D_WGPU_MULTIVIEW': '1',
      },
      std: 'c11',
      libraries: const <String>['wgpu_native'],
      libraryDirectories: <String>['${linked.path}/lib'],
      flags: wgpuNativeSystemLibraries(code.targetOS),
    ).run(input: input, output: output, logger: logger);
  });
}

/// The builder's own messages, which a hook can only print.
final Logger logger = Logger('')
  // ignore: avoid_print
  ..onRecord.listen((record) => print(record.message));
