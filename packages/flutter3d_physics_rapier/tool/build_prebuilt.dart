/// Builds the Rapier library for release, one file per target, and prints
/// the table `tool/hook/rapier_build.dart` checks downloads against.
///
/// ```sh
/// dart run tool/build_prebuilt.dart <out dir> [triple ...]
/// ```
///
/// With no triple, every target this machine can link: the Apple ones on a
/// Mac, Android's where `ANDROID_NDK_HOME` names an NDK, and the host's
/// own elsewhere. Each lands in the out dir as `<triple>-<file>`, the name
/// the release carries and the hook fetches; the printed map is pasted over
/// `rapierPrebuilt`, and the files are uploaded to the release
/// `rapierRelease` names. A triple that fails says why and the rest go on.
library;

import 'dart:io';

import 'package:crypto/crypto.dart';

const List<String> _apple = <String>[
  'aarch64-apple-darwin',
  'x86_64-apple-darwin',
  'aarch64-apple-ios',
  'aarch64-apple-ios-sim',
  'x86_64-apple-ios',
];

const List<String> _android = <String>[
  'aarch64-linux-android',
  'armv7-linux-androideabi',
  'x86_64-linux-android',
];

/// The API level the Android libraries are linked for: Flutter's minimum.
const int _androidApi = 21;

String _fileName(String triple) => triple.contains('apple')
    ? 'libf3d_rapier.dylib'
    : triple.contains('windows')
    ? 'f3d_rapier.dll'
    : 'libf3d_rapier.so';

Future<void> main(List<String> args) async {
  if (args.isEmpty) {
    stderr.writeln(
      'usage: dart run tool/build_prebuilt.dart <out> [triple ...]',
    );
    exitCode = 64;
    return;
  }
  final out = Directory(args.first)..createSync(recursive: true);
  final ndk = Platform.environment['ANDROID_NDK_HOME'];
  final triples = args.length > 1
      ? args.skip(1).toList()
      : <String>[
          if (Platform.isMacOS) ..._apple,
          if (ndk != null) ..._android,
          if (Platform.isLinux) 'x86_64-unknown-linux-gnu',
          if (Platform.isWindows) 'x86_64-pc-windows-msvc',
        ];
  final manifest = File.fromUri(
    Platform.script.resolve('../native/Cargo.toml'),
  ).path;
  final table = <String, String>{};
  for (final triple in triples) {
    final environment = <String, String>{
      if (triple.contains('android') && ndk != null)
        'CARGO_TARGET_${triple.toUpperCase().replaceAll('-', '_')}_LINKER':
            _ndkClang(ndk, triple),
    };
    final result = await Process.run('cargo', <String>[
      'rustc',
      '--release',
      '--locked',
      '--lib',
      '--target',
      triple,
      '--manifest-path',
      manifest,
      '--target-dir',
      '${out.path}/cargo',
      if (triple.contains('apple')) ...<String>[
        '--',
        '-C',
        'link-arg=-Wl,-install_name,@rpath/libf3d_rapier.dylib',
        '-C',
        'link-arg=-Wl,-headerpad_max_install_names',
      ],
    ], environment: environment);
    if (result.exitCode != 0) {
      stderr.writeln('$triple: cargo failed\n${result.stderr}');
      continue;
    }
    final name = _fileName(triple);
    final built = File('${out.path}/cargo/$triple/release/$name');
    final shipped = built.copySync('${out.path}/$triple-$name');
    table[triple] = sha256.convert(shipped.readAsBytesSync()).toString();
    stderr.writeln('$triple: ${shipped.lengthSync()} bytes');
  }
  stdout.writeln(
    'const Map<String, String> rapierPrebuilt = <String, String>{',
  );
  for (final MapEntry(:key, :value) in table.entries) {
    stdout.writeln("  '$key':\n      '$value',");
  }
  stdout.writeln('};');
}

String _ndkClang(String ndk, String triple) {
  final host = Platform.isMacOS
      ? 'darwin-x86_64'
      : Platform.isWindows
      ? 'windows-x86_64'
      : 'linux-x86_64';
  final clang = triple == 'armv7-linux-androideabi'
      ? 'armv7a-linux-androideabi'
      : triple;
  return '$ndk/toolchains/llvm/prebuilt/$host/bin/$clang$_androidApi-clang';
}
