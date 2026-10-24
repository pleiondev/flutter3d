// Compiles the OpenXR shim in `csrc/` into the code asset
// `lib/src/native/openxr_bindings.dart` binds, and ships the Khronos loader
// beside it where the platform has none of its own.
//
// The shim opens the loader and Vulkan at run time, so it links against
// neither and needs only their headers: the OpenXR SDK's (and its loader,
// for Android and Windows) and the Vulkan headers, from the pinned releases
// `tool/hook/openxr_sdk.dart` fetches; Android's NDK has its own Vulkan
// headers. Linux uses the system's loader (`libopenxr_loader.so.1`, as
// SteamVR and Monado install it). iOS has no OpenXR, and there the hook
// builds nothing. Where a fetch fails the hook says so and builds nothing:
// the session then refuses to open, and the rest of the app runs.
import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:logging/logging.dart';
import 'package:native_toolchain_c/native_toolchain_c.dart';

import '../tool/hook/openxr_sdk.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;
    final code = input.config.code;
    final os = code.targetOS;
    if (os == OS.iOS) {
      logger.info('no OpenXR on iOS: no shim');
      return;
    }
    final shared = input.outputDirectoryShared;
    final openxr = await fetchOpenXr(os, shared, logger.warning);
    if (openxr == null) return;
    final includes = <String>['csrc', openXrInclude(openxr, os)];
    if (os != OS.android) {
      final vulkan = await fetchVulkanHeaders(shared, logger.warning);
      if (vulkan == null) return;
      includes.add(vulkan.path);
    }
    await CBuilder.library(
      name: 'f3d_openxr',
      assetName: 'src/native/openxr_bindings.dart',
      sources: const <String>['csrc/f3d_openxr.c'],
      includes: includes,
      std: 'c11',
      // Android's libc carries the threads; it has no libpthread.
      flags: switch (os) {
        OS.linux => const <String>['-ldl', '-lpthread'],
        OS.android => const <String>['-ldl'],
        _ => const <String>[],
      },
    ).run(input: input, output: output, logger: logger);
    final loader = openXrLoader(openxr, code);
    if (loader != null) {
      output.assets.code.add(
        CodeAsset(
          package: input.packageName,
          name: 'src/native/openxr_loader',
          linkMode: DynamicLoadingBundled(),
          file: loader.uri,
        ),
      );
    }
  });
}

/// The builder's own messages, which a hook can only print.
final Logger logger = Logger('')
  // ignore: avoid_print
  ..onRecord.listen((record) => print(record.message));
