// The targets the physics core is built for, and the flags each one gets.
//
// **A table, so a target is a line somebody can read.** The hook used to
// build for whatever it was asked with flags chosen inline, which was right
// for every target and said nothing about which targets anyone had thought
// of. Here is every target Flutter ships an engine for, each with the triple
// its compiler names it by; `test/hook_targets_test.dart` holds the table to
// that list, and `tool/hook_matrix.dart` builds every line this machine has
// a compiler for — the CI's `hook-matrix` jobs run it on each runner.
import 'package:code_assets/code_assets.dart';

/// One target the core is built for: an operating system, an architecture,
/// for iOS the SDK, and the triple its compiler calls it.
final class CoreTarget {
  /// The target [os] on [architecture] ([iosSdk] on iOS), named [triple].
  const CoreTarget(this.os, this.architecture, this.triple, {this.iosSdk});

  /// The operating system.
  final OS os;

  /// The architecture.
  final Architecture architecture;

  /// The device or the simulator, on iOS; null elsewhere.
  final IOSSdk? iosSdk;

  /// The target triple, as the compiler for it names it.
  final String triple;

  /// The flags the core's deterministic build passes for this target.
  List<String> get flags => coreFlags(os, architecture);

  @override
  String toString() => triple;
}

/// Every target Flutter ships an engine for.
const List<CoreTarget> flutterTargets = <CoreTarget>[
  CoreTarget(OS.android, Architecture.arm, 'armv7a-linux-androideabi'),
  CoreTarget(OS.android, Architecture.arm64, 'aarch64-linux-android'),
  CoreTarget(OS.android, Architecture.x64, 'x86_64-linux-android'),
  CoreTarget(
    OS.iOS,
    Architecture.arm64,
    'arm64-apple-ios',
    iosSdk: IOSSdk.iPhoneOS,
  ),
  CoreTarget(
    OS.iOS,
    Architecture.arm64,
    'arm64-apple-ios-simulator',
    iosSdk: IOSSdk.iPhoneSimulator,
  ),
  CoreTarget(
    OS.iOS,
    Architecture.x64,
    'x86_64-apple-ios-simulator',
    iosSdk: IOSSdk.iPhoneSimulator,
  ),
  CoreTarget(OS.macOS, Architecture.arm64, 'arm64-apple-macos'),
  CoreTarget(OS.macOS, Architecture.x64, 'x86_64-apple-macos'),
  CoreTarget(OS.linux, Architecture.x64, 'x86_64-linux-gnu'),
  CoreTarget(OS.linux, Architecture.arm64, 'aarch64-linux-gnu'),
  CoreTarget(OS.windows, Architecture.x64, 'x86_64-pc-windows-msvc'),
  CoreTarget(OS.windows, Architecture.arm64, 'aarch64-pc-windows-msvc'),
];

/// The line of [flutterTargets] for [os] on [architecture] ([iosSdk] on
/// iOS), or null for a target nobody listed.
CoreTarget? coreTargetFor(OS os, Architecture architecture, {IOSSdk? iosSdk}) {
  for (final target in flutterTargets) {
    if (target.os == os &&
        target.architecture == architecture &&
        (os != OS.iOS || target.iosSdk == iosSdk)) {
      return target;
    }
  }
  return null;
}

/// The flags of the core's deterministic build for [os] on [architecture]:
/// no fused multiply-add contraction and no fast math, so the same inputs
/// step to the same bits on every target.
List<String> coreFlags(OS os, Architecture architecture) => os == OS.windows
    // MSVC contracts nothing without /fp:fast; /fp:precise says so.
    ? const <String>['/fp:precise']
    : <String>[
        '-ffp-contract=off',
        '-fno-fast-math',
        // The pool's threads: in libc everywhere but older glibc.
        if (os == OS.linux) '-pthread',
        // 32-bit x86 rounds as everywhere else only in SSE2, not on the x87
        // it uses by default; f3d_internal.h refuses it.
        if (architecture == Architecture.ia32) ...<String>[
          '-msse2',
          '-mfpmath=sse',
        ],
      ];
