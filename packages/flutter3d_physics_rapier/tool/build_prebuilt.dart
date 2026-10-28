/// Builds the Rapier library for release, one file per target, and prints
/// the table `tool/hook/rapier_build.dart` checks downloads against.
///
/// ```sh
/// dart run tool/build_prebuilt.dart <out dir> [triple ...]
/// dart run tool/build_prebuilt.dart --table <SHA256SUMS> [<SHA256SUMS> ...]
/// ```
///
/// With no triple, every target this machine can link: the Apple ones on a
/// Mac, Android's where `ANDROID_NDK_HOME` names an NDK, and the host's
/// own elsewhere. Each lands in the out dir as `<triple>-<file>`, the name
/// the release carries and the hook fetches, with a line for it in the out
/// dir's `SHA256SUMS`; the printed map is pasted over `rapierPrebuilt`, and
/// the files are uploaded to the release `rapierRelease` names. A triple
/// that fails says why and the rest go on.
///
/// `--table` prints the map from `SHA256SUMS` files instead, built on
/// several machines (`.github/workflows/rapier_prebuilt.yml` builds the
/// targets a Mac cannot link), so the table is one paste whoever built what.
///
/// The build machine's paths are mapped away (`--remap-path-prefix`): the
/// cargo registry, the toolchain, the checkout and the out dir are written
/// into a shipped file's panic messages as `/cargo`, `/rustup`,
/// `/f3d_rapier` and `/target`, so a release says nothing about where it
/// was built.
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
  if (args.isEmpty || (args.first == '--table' && args.length == 1)) {
    stderr
      ..writeln('usage: dart run tool/build_prebuilt.dart <out> [triple ...]')
      ..writeln(
        '       dart run tool/build_prebuilt.dart --table <SHA256SUMS> ...',
      );
    exitCode = 64;
    return;
  }
  if (args.first == '--table') {
    final table = <String, String>{
      for (final path in args.skip(1)) ..._readSums(File(path)),
    };
    _printTable(table);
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
  final native = Directory.fromUri(Platform.script.resolve('../native/'));
  final manifest = '${native.path}Cargo.toml';
  final remap = _remapFlags(out.absolute.path, native.absolute.path);
  final table = <String, String>{};
  for (final triple in triples) {
    final environment = <String, String>{
      // Encoded, so a path with a space in it stays one argument. With
      // `--target` given, cargo hands these to the library and its
      // dependencies and not to the host's build scripts or proc macros.
      'CARGO_ENCODED_RUSTFLAGS': remap.join('\x1f'),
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
  final sums = File('${out.path}/SHA256SUMS');
  final all = <String, String>{
    if (sums.existsSync()) ..._readSums(sums),
    ...table,
  };
  sums.writeAsStringSync(
    all.entries.map((e) => '${e.value}  ${e.key}-${_fileName(e.key)}\n').join(),
  );
  _printTable(table);
}

/// `<sha256>  <triple>-<file>` lines, as `shasum -a 256` writes them, read
/// back into a triple's checksum.
Map<String, String> _readSums(File file) => <String, String>{
  for (final line in file.readAsLinesSync())
    if (RegExp(
          r'^([0-9a-f]{64})\s+\*?(\S+?)-(lib)?f3d_rapier\.(dylib|so|dll)$',
        ).firstMatch(line.trim())
        case final match?)
      match.group(2)!: match.group(1)!,
};

void _printTable(Map<String, String> table) {
  final sorted = table.keys.toList()..sort();
  stdout.writeln(
    'const Map<String, String> rapierPrebuilt = <String, String>{',
  );
  for (final key in sorted) {
    stdout.writeln("  '$key':\n      '${table[key]}',");
  }
  stdout.writeln('};');
}

/// The flags that write the build machine's paths as fixed names.
List<String> _remapFlags(String out, String native) {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE'] ?? '';
  final cargoHome = env['CARGO_HOME'] ?? '$home/.cargo';
  final rustupHome = env['RUSTUP_HOME'] ?? '$home/.rustup';
  String trimmed(String path) => path.endsWith('/') || path.endsWith(r'\')
      ? path.substring(0, path.length - 1)
      : path;
  return <String>[
    '--remap-path-prefix=${trimmed(cargoHome)}=/cargo',
    '--remap-path-prefix=${trimmed(rustupHome)}=/rustup',
    '--remap-path-prefix=${trimmed(native)}=/f3d_rapier',
    '--remap-path-prefix=${trimmed(out)}=/target',
  ];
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
