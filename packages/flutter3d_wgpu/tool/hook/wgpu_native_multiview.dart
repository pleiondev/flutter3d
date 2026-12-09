/// wgpu-native with multiview: the pinned release's source, built by cargo
/// with two lines of it changed, for a build that asks for multiview —
/// since 1.0.0-rc.3.
///
/// **Why a build of its own.** wgpu can draw several views in one pass on
/// Vulkan, Metal and Direct3D 12, and wgpu-native asks the adapter for it
/// (`WGPUNativeFeature_Multiview`), but its C API has no field to say which
/// views a pass or a pipeline draws: `wgpuCommandEncoderBeginRenderPass`
/// and `wgpuDeviceCreateRenderPipeline` hand wgpu-core `multiview_mask:
/// None` (`src/lib.rs`, v29.0.1.1 and its trunk alike). [wgpuMultiviewEdits]
/// add one chained struct, `WGPUMultiviewF3D`, under an `sType` outside
/// wgpu-native's own range, and read its view mask in those two places;
/// nothing else changes, and a descriptor that chains nothing builds as it
/// did. `csrc/` chains it only when compiled with `F3D_WGPU_MULTIVIEW`,
/// which the hook defines only over this build.
///
/// **Asked for, never assumed.** A first build compiles wgpu-native and its
/// dependencies, minutes on a laptop, and needs cargo, the target's Rust
/// standard library and libclang (wgpu-native's build script runs bindgen).
/// So the hook builds it only for an application whose pubspec says
///
/// ```yaml
/// hooks:
///   user_defines:
///     flutter3d_wgpu:
///       multiview: true
/// ```
///
/// and otherwise links the release as it always has. Where the build cannot
/// run — no cargo, no target, no libclang, no network for the source —
/// [buildWgpuNativeMultiview] says why and answers null, and the hook links
/// the release: the device then draws a stereo frame a view at a time.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

import 'wgpu_native.dart';

/// The source archive of [wgpuNativeVersion], and its sha256.
const String wgpuNativeSourceSha256 =
    '6008651e1d10022d4ded15b69405b4ba88577be5d623938ba98ad241b2cbf818';

/// The `sType` of `WGPUMultiviewF3D`: past wgpu-native's own 0x0003xxxx
/// extras, in the block it leaves free above them.
const int wgpuMultiviewSType = 0x0003F000;

/// The changes to the source, each an exact text of a file and what takes
/// its place. A text that is not there exactly once fails the build, so a
/// bump of the release that moved one is told, never half applied.
const List<({String file, String from, String to})>
wgpuMultiviewEdits = <({String file, String from, String to})>[
  (
    file: 'ffi/wgpu.h',
    from:
        '    WGPUSType_SamplerDescriptorExtras = 0x0003000B,\n'
        '    WGPUNativeSType_Force32 = 0x7FFFFFFF\n'
        '} WGPUNativeSType;\n',
    to:
        '    WGPUSType_SamplerDescriptorExtras = 0x0003000B,\n'
        '    /** flutter3d: Identifies @ref WGPUMultiviewF3D. */\n'
        '    WGPUSType_MultiviewF3D = 0x0003F000,\n'
        '    WGPUNativeSType_Force32 = 0x7FFFFFFF\n'
        '} WGPUNativeSType;\n'
        '\n'
        '/** flutter3d: the views a render pass or a render pipeline draws,\n'
        ' * one bit each, chained on its descriptor. */\n'
        'typedef struct WGPUMultiviewF3D {\n'
        '    WGPUChainedStruct chain;\n'
        '    uint32_t viewMask;\n'
        '} WGPUMultiviewF3D;\n',
  ),
  (
    file: 'src/lib.rs',
    from:
        '        occlusion_query_set: descriptor.occlusionQuerySet.as_ref().map(|v| v.id),\n'
        '        multiview_mask: None,\n',
    to:
        '        occlusion_query_set: descriptor.occlusionQuerySet.as_ref().map(|v| v.id),\n'
        '        multiview_mask: f3d_multiview_mask(descriptor.nextInChain),\n',
  ),
  (
    file: 'src/lib.rs',
    from:
        '        // TODO(wgpu.h)\n'
        '        multiview_mask: None,\n'
        '        // TODO(wgpu.h)\n'
        '        cache: None,\n',
    to:
        '        multiview_mask: f3d_multiview_mask(descriptor.nextInChain),\n'
        '        // TODO(wgpu.h)\n'
        '        cache: None,\n',
  ),
  (
    file: 'src/lib.rs',
    from: 'pub type Context = wgc::global::Global;\n',
    to:
        'pub type Context = wgc::global::Global;\n'
        '\n'
        '/// flutter3d: the view mask a `WGPUMultiviewF3D` chained on a pass\'s\n'
        '/// or a pipeline\'s descriptor names, if one is.\n'
        'unsafe fn f3d_multiview_mask(\n'
        '    mut chain: *mut native::WGPUChainedStruct,\n'
        ') -> Option<std::num::NonZeroU32> {\n'
        '    while let Some(link) = chain.as_ref() {\n'
        '        if link.sType as u32 == native::WGPUSType_MultiviewF3D as u32 {\n'
        '            let multiview = &*(chain as *const native::WGPUMultiviewF3D);\n'
        '            return std::num::NonZeroU32::new(multiview.viewMask);\n'
        '        }\n'
        '        chain = link.next;\n'
        '    }\n'
        '    None\n'
        '}\n',
  ),
];

/// The Rust triple for a release target of `wgpu_native.dart`, or null for
/// one this build does not cover.
String? wgpuNativeTriple(String target) => switch (target) {
  'macos-aarch64' => 'aarch64-apple-darwin',
  'macos-x86_64' => 'x86_64-apple-darwin',
  'ios-aarch64' => 'aarch64-apple-ios',
  'ios-aarch64-simulator' => 'aarch64-apple-ios-sim',
  'ios-x86_64-simulator' => 'x86_64-apple-ios',
  'linux-aarch64' => 'aarch64-unknown-linux-gnu',
  'linux-x86_64' => 'x86_64-unknown-linux-gnu',
  'android-aarch64' => 'aarch64-linux-android',
  'android-armv7' => 'armv7-linux-androideabi',
  'android-x86_64' => 'x86_64-linux-android',
  'android-i686' => 'i686-linux-android',
  'windows-aarch64-msvc' => 'aarch64-pc-windows-msvc',
  'windows-x86_64-msvc' => 'x86_64-pc-windows-msvc',
  // No release of these; `tool/build_wgpu_native_visionos.dart` builds them
  // (`wgpu_native_visionos.dart`).
  'visionos-aarch64' => 'aarch64-apple-visionos',
  'visionos-aarch64-simulator' => 'aarch64-apple-visionos-sim',
  _ => null,
};

/// [source] with [wgpuMultiviewEdits] made; the first text that is not
/// there exactly once, or null when every edit was made.
String? applyWgpuMultiviewEdits(Directory source) {
  for (final edit in wgpuMultiviewEdits) {
    final file = File('${source.path}/${edit.file}');
    if (!file.existsSync()) return '${edit.file} is missing';
    final text = file.readAsStringSync();
    final at = text.indexOf(edit.from);
    if (at < 0 || text.indexOf(edit.from, at + 1) >= 0) {
      return '${edit.file} does not hold, exactly once:\n${edit.from}';
    }
    file.writeAsStringSync(text.replaceFirst(edit.from, edit.to));
  }
  return null;
}

/// Where wgpu-native built for [target] lies under [shared]: its `lib`
/// and its `include`, laid out as the release's, once built.
///
/// [release] is the release unpacked by `fetchWgpuNative`: its `webgpu.h`
/// is the one header the source archive leaves out (a git submodule), and
/// it is the same file. [cargo] is the cargo to run; [environment] what an
/// Android build needs beside it (its linker, and bindgen's sysroot).
/// [name] is the directory under [shared], and [edits] what is made of the
/// source, in order: the multiview edits alone unless a build asks for more
/// (visionOS, `wgpu_native_visionos.dart`).
Future<Directory?> buildWgpuNativeMultiview({
  required String target,
  required Directory release,
  required Uri shared,
  required String? cargo,
  Map<String, String> environment = const <String, String>{},
  required void Function(String) say,
  String name = 'wgpu-native-multiview',
  List<String? Function(Directory)> edits = const <String? Function(Directory)>[
    applyWgpuMultiviewEdits,
  ],
}) async {
  final triple = wgpuNativeTriple(target);
  if (triple == null) {
    say('no multiview build of wgpu-native for $target: linking the release');
    return null;
  }
  if (cargo == null) {
    say(
      'multiview asked for, and no cargo to build wgpu-native: linking the '
      'release',
    );
    return null;
  }
  final home = Directory.fromUri(shared.resolve('$name/$wgpuNativeVersion/'));
  final source = Directory('${home.path}/source');
  final lib = Directory('${home.path}/$target/lib');
  final libraryName = triple.contains('windows')
      ? 'wgpu_native.lib'
      : 'libwgpu_native.a';
  final built = File('${lib.path}/$libraryName');
  final stamp = File('${lib.path}/.built');
  if (built.existsSync() &&
      stamp.existsSync() &&
      stamp.readAsStringSync() == wgpuNativeSourceSha256) {
    return Directory('${home.path}/$target');
  }
  if (!File('${source.path}/.edited').existsSync()) {
    final made = await _unpackSource(source, release, edits, say);
    if (!made) return null;
  }
  final targetDir = '${home.path}/cargo';
  final result = await Process.run(cargo, <String>[
    'build',
    '--release',
    '--lib',
    '--target',
    triple,
    '--manifest-path',
    '${source.path}/Cargo.toml',
    '--target-dir',
    targetDir,
  ], environment: environment);
  if (result.exitCode != 0) {
    say(
      'cargo could not build wgpu-native with multiview for $triple (is the '
      'target installed? `rustup target add $triple`; is libclang?): '
      'linking the release\n${result.stderr}',
    );
    return null;
  }
  final output = File('$targetDir/$triple/release/$libraryName');
  if (!output.existsSync()) {
    say('cargo built no ${output.path}: linking the release');
    return null;
  }
  lib.createSync(recursive: true);
  output.copySync(built.path);
  // The headers `csrc/` compiles against: the release's webgpu.h and the
  // edited wgpu.h, which declares `WGPUMultiviewF3D`.
  for (final (from, name) in <(String, String)>[
    ('${source.path}/ffi/webgpu-headers/webgpu.h', 'webgpu.h'),
    ('${source.path}/ffi/wgpu.h', 'wgpu.h'),
  ]) {
    File('${home.path}/$target/include/webgpu/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(File(from).readAsBytesSync())
      // Dated long before the build, as `fetchWgpuNative` dates the
      // release's: a header dated now reads as modified during it.
      ..setLastModifiedSync(DateTime.utc(2000));
  }
  stamp.writeAsStringSync(wgpuNativeSourceSha256);
  return Directory('${home.path}/$target');
}

/// Fetches the source archive into [source], checks it, puts the release's
/// `webgpu.h` where the submodule would be, and makes [edits].
Future<bool> _unpackSource(
  Directory source,
  Directory release,
  List<String? Function(Directory)> edits,
  void Function(String) say,
) async {
  final url = Uri.parse(
    'https://github.com/gfx-rs/wgpu-native/archive/refs/tags/'
    '$wgpuNativeVersion.tar.gz',
  );
  final List<int> bytes;
  try {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != 200) {
        say('fetching $url: HTTP ${response.statusCode}: linking the release');
        return false;
      }
      bytes = await response.fold<List<int>>(
        <int>[],
        (all, part) => all..addAll(part),
      );
    } finally {
      client.close();
    }
  } on IOException catch (e) {
    say('fetching $url: $e: linking the release');
    return false;
  }
  final actual = sha256.convert(bytes).toString();
  if (actual != wgpuNativeSourceSha256) {
    say(
      '$url has sha256 $actual, not $wgpuNativeSourceSha256: linking the '
      'release',
    );
    return false;
  }
  if (source.existsSync()) source.deleteSync(recursive: true);
  source.createSync(recursive: true);
  final archive = TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes));
  for (final entry in archive) {
    if (!entry.isFile) continue;
    // Each path starts with the archive's own directory.
    final slash = entry.name.indexOf('/');
    if (slash < 0) continue;
    File('${source.path}/${entry.name.substring(slash + 1)}')
      ..createSync(recursive: true)
      ..writeAsBytesSync(entry.content);
  }
  final header = File('${release.path}/include/webgpu/webgpu.h');
  if (!header.existsSync()) {
    say('the release has no include/webgpu/webgpu.h: linking the release');
    return false;
  }
  File('${source.path}/ffi/webgpu-headers/webgpu.h')
    ..createSync(recursive: true)
    ..writeAsBytesSync(header.readAsBytesSync());
  for (final apply in edits) {
    final refused = apply(source);
    if (refused != null) {
      say('wgpu-native $wgpuNativeVersion cannot take the edits: $refused');
      return false;
    }
  }
  File('${source.path}/.edited').writeAsStringSync(wgpuNativeSourceSha256);
  return true;
}

/// Cargo on the path, or where rustup puts it.
String? findCargo() {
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

/// What cargo needs beside it for [config]'s target: on Android, the NDK's
/// clang as the linker for the API level the app targets, and its sysroot
/// for bindgen, both found beside the C compiler the hook was given.
Map<String, String> wgpuNativeCargoEnvironment(CodeConfig config) {
  if (config.targetOS != OS.android) return const <String, String>{};
  final compiler = config.cCompiler?.compiler;
  final target = wgpuNativeTarget(config);
  final triple = target == null ? null : wgpuNativeTriple(target);
  if (compiler == null || triple == null) return const <String, String>{};
  final api = config.android.targetNdkApi;
  final clangTriple = triple == 'armv7-linux-androideabi'
      ? 'armv7a-linux-androideabi'
      : triple;
  final bin = File.fromUri(compiler).parent;
  final suffix = Platform.isWindows ? '.cmd' : '';
  final linker =
      '${bin.path}${Platform.pathSeparator}$clangTriple$api-clang$suffix';
  final sysroot = '${bin.parent.path}${Platform.pathSeparator}sysroot';
  final upper = triple.toUpperCase().replaceAll('-', '_');
  return <String, String>{
    'CARGO_TARGET_${upper}_LINKER': linker,
    'CC_${triple.replaceAll('-', '_')}': linker,
    'BINDGEN_EXTRA_CLANG_ARGS_${triple.replaceAll('-', '_')}':
        '--sysroot=$sysroot --target=$clangTriple$api',
  };
}
