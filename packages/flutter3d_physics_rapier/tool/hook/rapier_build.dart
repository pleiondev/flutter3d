/// Where the build hook gets the Rapier library for the target it builds
/// for: the release's prebuilt binary, else cargo, else nowhere.
///
/// **Prebuilt first.** [rapierPrebuilt] names the pinned release's binary
/// for each target and its sha256, written by `tool/build_prebuilt.dart`
/// from the files a Mac and CI built; one that matches is the library,
/// fetched once into the hook's shared output. A target the table does not
/// name, no network or a checksum that does not match falls through to
/// cargo, and the hook's output says which and why
/// ([rapierPrebuiltLibrary]): a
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

/// Where [rapierRelease]'s files are downloaded from, each as
/// `<triple>-<file>`.
final Uri rapierReleaseBase = Uri.parse(
  'https://github.com/pleiondev/flutter3d/releases/download/$rapierRelease/',
);

/// Each target's prebuilt binary's sha256, keyed by its Rust triple, as
/// `dart run tool/build_prebuilt.dart` prints it. The Apple ones and
/// Android's arm64, armv7 and x86-64 are built on a Mac (Android's with the
/// NDK, linked for API 21); the Linux and Windows ones, Android's i686 and
/// the Intel iOS simulator by `.github/workflows/rapier_prebuilt.yml`,
/// whose summary prints their lines, `--table` over every `SHA256SUMS`, to
/// be pasted beside these. A target missing here builds with cargo.
const Map<String, String> rapierPrebuilt = <String, String>{
  'aarch64-apple-darwin':
      'e22c76dfb12d0cffd75e4be26fc58e199e2a4f8912becdb61bba5b7958caf456',
  'aarch64-apple-ios':
      '5dce52cd00b03e7a64833fec3e96ec8e060ea6fc91a6deb4ed20a43c4a1c39d9',
  'aarch64-apple-ios-sim':
      '053518e36be59b3b195515c739ca044378f81cd8b7b4c64d11c1ee871db4bf2e',
  'aarch64-linux-android':
      '1276820d0c2c50fa3cb59102e8404505c3f02efe5f211990585e89ae87e80b43',
  'armv7-linux-androideabi':
      'fac05eb5f99d2dabbbb431966d76df34d45a274a9221d1642f407e57800ffa57',
  'x86_64-apple-darwin':
      '3a2da98349d66f3354a50abf125519b150931edc16c3475860246ac84e0d0fb7',
  'x86_64-linux-android':
      '151d6727b65694448fac7d4cc95df9cc4a2181c15ecc75c84f1e5735238f916a',
};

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
  return await rapierPrebuiltLibrary(
        triple,
        rapierFileName(config.targetOS),
        shared,
        say: say,
      ) ??
      await _cargo(config, triple, packageRoot, shared, say);
}

/// [triple]'s binary from [table]'s release, checked against its sha256:
/// the copy already in [shared] when it matches, else fetched from
/// [releaseBase] into it. Null when none matches, after saying through
/// [say] why and that cargo builds Rapier instead, which is what the hook
/// does next.
///
/// **Said, not silent.** A target the table leaves out, a download that
/// fails or one whose checksum differs used to fall through to cargo
/// without a word, so a build that took a minute of Rust where the release
/// had a file looked like the normal path. Each now names the target, the
/// release and the reason.
Future<Uri?> rapierPrebuiltLibrary(
  String triple,
  String fileName,
  Uri shared, {
  required void Function(String) say,
  Map<String, String> table = rapierPrebuilt,
  Uri? releaseBase,
}) async {
  void fallBack(String why) => say(
    'no prebuilt Rapier for $triple from $rapierRelease ($why): building '
    'it with cargo',
  );
  final expected = table[triple];
  if (expected == null) {
    fallBack('the release has none for this target');
    return null;
  }
  final file = File.fromUri(
    shared.resolve('rapier/$rapierRelease/$triple/$fileName'),
  );
  if (file.existsSync() &&
      sha256.convert(file.readAsBytesSync()).toString() == expected) {
    return file.uri;
  }
  final url = (releaseBase ?? rapierReleaseBase).resolve('$triple-$fileName');
  try {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != 200) {
        await response.drain<void>();
        fallBack('$url answered HTTP ${response.statusCode}');
        return null;
      }
      final bytes = await response.fold<List<int>>(
        <int>[],
        (all, part) => all..addAll(part),
      );
      final actual = sha256.convert(bytes).toString();
      if (actual != expected) {
        fallBack('$url has sha256 $actual, not $expected');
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
    fallBack('fetching $url: $e');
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
    say(
      'no cargo to build Rapier for $triple: install a Rust toolchain '
      '(https://rustup.rs) to have it; this build goes without Rapier, and '
      'RapierPhysics.isAvailable is false',
    );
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
