/// Where the build hook gets the Rapier library for the target it builds
/// for: the release's prebuilt binary, else cargo, else nowhere.
///
/// **Prebuilt first.** [rapierPrebuilt] names the pinned release's binary
/// for each target and its sha256, written by `tool/build_prebuilt.dart`
/// from the files CI built; one that matches is the library, fetched once
/// into the hook's shared output. A target the table does not name, no
/// network or a checksum that does not match falls through to cargo: a
/// checkout with a Rust toolchain builds `native/` itself, with the lock
/// file's versions, so a contributor needs nothing fetched. With neither,
/// [rapierLibrary] says why and answers null, and the hook builds nothing:
/// `RapierPhysics.isAvailable` is then false and a game stays on another
/// backend, which is what an application without Rust should get rather
/// than a failed build.
library;

import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

/// The release the prebuilt binaries come from.
const String rapierRelease = 'flutter3d_physics_rapier-v1.0.0-rc.3';

/// Each target's prebuilt binary's sha256, keyed by its Rust triple. Empty
/// until the release is cut: until then every build goes to cargo.
const Map<String, String> rapierPrebuilt = <String, String>{};

/// The Rust triple of [config]'s target, or null for one Rapier is not
/// built for.
String? rapierTriple(CodeConfig config) {
  final arch = config.targetArchitecture;
  switch (config.targetOS) {
    case OS.macOS:
      if (arch == Architecture.arm64) return 'aarch64-apple-darwin';
      return arch == Architecture.x64 ? 'x86_64-apple-darwin' : null;
    case OS.iOS:
      final simulator = config.iOS.targetSdk == IOSSdk.iPhoneSimulator;
      if (!simulator) {
        return arch == Architecture.arm64 ? 'aarch64-apple-ios' : null;
      }
      return arch == Architecture.arm64
          ? 'aarch64-apple-ios-sim'
          : 'x86_64-apple-ios';
    case OS.android:
      if (arch == Architecture.arm64) return 'aarch64-linux-android';
      if (arch == Architecture.arm) return 'armv7-linux-androideabi';
      if (arch == Architecture.x64) return 'x86_64-linux-android';
      return arch == Architecture.ia32 ? 'i686-linux-android' : null;
    case OS.linux:
      if (arch == Architecture.arm64) return 'aarch64-unknown-linux-gnu';
      return arch == Architecture.x64 ? 'x86_64-unknown-linux-gnu' : null;
    case OS.windows:
      if (arch == Architecture.arm64) return 'aarch64-pc-windows-msvc';
      return arch == Architecture.x64 ? 'x86_64-pc-windows-msvc' : null;
    default:
      return null;
  }
}

/// The library's file name on [os].
String rapierFileName(OS os) => switch (os) {
  OS.macOS || OS.iOS => 'libf3d_rapier.dylib',
  OS.windows => 'f3d_rapier.dll',
  _ => 'libf3d_rapier.so',
};

/// The files cargo builds the library from, for the hook's dependencies.
List<Uri> rapierSources(Uri packageRoot) => <Uri>[
  packageRoot.resolve('native/Cargo.toml'),
  packageRoot.resolve('native/Cargo.lock'),
  packageRoot.resolve('native/src/lib.rs'),
];

/// The library for [config]'s target, from the release or from cargo; null,
/// after saying why through [say], when there is none.
Future<Uri?> rapierLibrary(
  CodeConfig config, {
  required Uri packageRoot,
  required Uri shared,
  required void Function(String) say,
}) async {
  final triple = rapierTriple(config);
  if (triple == null) {
    say('no Rapier for ${config.targetOS} ${config.targetArchitecture}');
    return null;
  }
  return await _prebuilt(config, triple, shared, say) ??
      await _cargo(config, triple, packageRoot, shared, say);
}

Future<Uri?> _prebuilt(
  CodeConfig config,
  String triple,
  Uri shared,
  void Function(String) say,
) async {
  final expected = rapierPrebuilt[triple];
  if (expected == null) return null;
  final name = rapierFileName(config.targetOS);
  final file = File.fromUri(
    shared.resolve('rapier/$rapierRelease/$triple/$name'),
  );
  if (file.existsSync() &&
      sha256.convert(file.readAsBytesSync()).toString() == expected) {
    return file.uri;
  }
  final url = Uri.parse(
    'https://github.com/pleiondev/flutter3d/releases/download/'
    '$rapierRelease/$triple-$name',
  );
  try {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != 200) {
        say('fetching $url: HTTP ${response.statusCode}');
        return null;
      }
      final bytes = await response.fold<List<int>>(
        <int>[],
        (all, part) => all..addAll(part),
      );
      final actual = sha256.convert(bytes).toString();
      if (actual != expected) {
        say('$url has sha256 $actual, not $expected');
        return null;
      }
      file
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);
      return file.uri;
    } finally {
      client.close();
    }
  } on IOException catch (e) {
    say('fetching $url: $e');
    return null;
  }
}

/// Cargo on the path, or where rustup puts it.
String? _findCargo() {
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  final name = Platform.isWindows ? 'cargo.exe' : 'cargo';
  final path = Platform.environment['PATH'] ?? '';
  for (final dir in path.split(Platform.isWindows ? ';' : ':')) {
    if (dir.isEmpty) continue;
    if (File('$dir${Platform.pathSeparator}$name').existsSync()) {
      return '$dir${Platform.pathSeparator}$name';
    }
  }
  if (home == null) return null;
  final rustup = File('$home/.cargo/bin/$name');
  return rustup.existsSync() ? rustup.path : null;
}

Future<Uri?> _cargo(
  CodeConfig config,
  String triple,
  Uri packageRoot,
  Uri shared,
  void Function(String) say,
) async {
  final cargo = _findCargo();
  if (cargo == null) {
    say('no prebuilt Rapier for $triple and no cargo to build one: no Rapier');
    return null;
  }
  final targetDir = shared.resolve('rapier/cargo/').toFilePath();
  // No deployment target from the config: set in the environment it reached
  // the host's proc macros too, and one built for an older macOS than
  // rustc's own was a crate it could not load. Rust's own minimums (macOS
  // 11 on arm64, 10.12 on x86-64, iOS 10) are below Flutter's.
  final environment = _linker(config, triple);
  final result = await Process.run(cargo, <String>[
    // `rustc` rather than `build`, so the flags after `--` reach the library
    // alone. Given as RUSTFLAGS they reached the proc macros too when the
    // target is the host, and one linked under the library's name was a
    // crate rustc could not find.
    'rustc',
    '--release',
    '--locked',
    '--lib',
    '--target',
    triple,
    '--manifest-path',
    packageRoot.resolve('native/Cargo.toml').toFilePath(),
    '--target-dir',
    targetDir,
    // The name the loader finds it by inside an app's bundle, and room in
    // the header for the bundler to write its own (`install_name_tool`).
    if (config.targetOS == OS.macOS || config.targetOS == OS.iOS) ...<String>[
      '--',
      '-C',
      'link-arg=-Wl,-install_name,@rpath/libf3d_rapier.dylib',
      '-C',
      'link-arg=-Wl,-headerpad_max_install_names',
    ],
  ], environment: environment);
  if (result.exitCode != 0) {
    say(
      'cargo could not build Rapier for $triple (is the target installed? '
      '`rustup target add $triple`): no Rapier\n${result.stderr}',
    );
    return null;
  }
  final built = File(
    '$targetDir$triple/release/${rapierFileName(config.targetOS)}',
  );
  if (!built.existsSync()) {
    say('cargo built no ${built.path}: no Rapier');
    return null;
  }
  return built.uri;
}

/// The linker cargo needs for an Android target: the NDK's clang for the
/// API level the app targets, beside the C compiler the hook was given.
Map<String, String> _linker(CodeConfig config, String triple) {
  if (config.targetOS != OS.android) return const <String, String>{};
  final compiler = config.cCompiler?.compiler;
  if (compiler == null) return const <String, String>{};
  final api = config.android.targetNdkApi;
  final clangTriple = triple == 'armv7-linux-androideabi'
      ? 'armv7a-linux-androideabi'
      : triple;
  final dir = File.fromUri(compiler).parent.path;
  final suffix = Platform.isWindows ? '.cmd' : '';
  final linker = '$dir${Platform.pathSeparator}$clangTriple$api-clang$suffix';
  final key =
      'CARGO_TARGET_${triple.toUpperCase().replaceAll('-', '_')}_LINKER';
  return <String, String>{key: linker};
}
