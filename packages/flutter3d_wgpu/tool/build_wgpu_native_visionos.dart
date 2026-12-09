/// Builds wgpu-native for visionOS from the pinned release's source, with
/// the multiview edits and the visionOS ones (`hook/wgpu_native_visionos.dart`),
/// for the device and the simulator — since 1.0.0-rc.4, experimental.
///
///     dart run tool/build_wgpu_native_visionos.dart <directory> [target...]
///
/// lays each target out under
/// `<directory>/wgpu-native-visionos/<release>/<target>/` as the release
/// lays out its own (`lib/libwgpu_native.a`,
/// `include/webgpu/`), and prints that path. The targets are
/// `visionos-aarch64-simulator` and `visionos-aarch64`, both when none is
/// named. Needs cargo with the target's standard library (`rustup target
/// add aarch64-apple-visionos-sim`), Xcode's visionOS SDKs for bindgen, and
/// the network once, for the source and for the release's `webgpu.h`.
library;

import 'dart:io';

import 'hook/wgpu_native.dart';
import 'hook/wgpu_native_multiview.dart';
import 'hook/wgpu_native_visionos.dart';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/build_wgpu_native_visionos.dart <directory> '
      '[visionos-aarch64-simulator] [visionos-aarch64]',
    );
    exitCode = 64;
    return;
  }
  final shared = Directory(args.first).absolute.uri;
  final targets = args.length > 1
      ? args.sublist(1)
      : const <String>['visionos-aarch64-simulator', 'visionos-aarch64'];
  // The one header the source archive leaves out: the same in every
  // release, taken from the macOS one.
  final release = await fetchWgpuNative(
    'macos-aarch64',
    shared,
    stderr.writeln,
  );
  if (release == null) {
    exitCode = 1;
    return;
  }
  final cargo = findCargo();
  for (final target in targets) {
    final triple = wgpuNativeTriple(target);
    if (triple == null || !triple.contains('visionos')) {
      stderr.writeln('$target is not a visionOS target');
      exitCode = 64;
      return;
    }
    final built = await buildWgpuNativeMultiview(
      target: target,
      release: release,
      shared: shared,
      cargo: cargo,
      environment: wgpuNativeVisionOsEnvironment(triple),
      say: stderr.writeln,
      name: 'wgpu-native-visionos',
      edits: const <String? Function(Directory)>[
        applyWgpuMultiviewEdits,
        applyWgpuVisionOsEdits,
      ],
    );
    if (built == null) {
      exitCode = 1;
      return;
    }
    stdout.writeln(built.path);
  }
}
