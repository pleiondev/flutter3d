/// Fetches what the build hook compiles the OpenXR shim against and ships
/// beside it: the OpenXR headers, the Khronos loader for Android and
/// Windows, and the Vulkan headers where the target's SDK has none.
///
/// Pinned releases, each archive's sha256 checked against the one written
/// here and unpacked into the hook's shared output, so a second build does
/// not fetch it again. When there is no network or a checksum does not
/// match, each fetch says why and returns null, and the hook builds no
/// shim: the session then refuses to open, saying the library is missing,
/// and an app built offline still runs everything but the headset.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

/// The OpenXR SDK release: the loader the app ships and the headers.
const String openXrVersion = '1.1.63';

/// The Android loader, as an AAR: `jni/<abi>/libopenxr_loader.so` and the
/// headers under `prefab/modules/headers/include`.
const String openXrAndroidSha256 =
    '622419d2f6741c3443a3beb4779af0764318edd01830de967f24c741ebcded73';

/// The Windows loader: `<arch>/bin/openxr_loader.dll` and `include/`.
const String openXrWindowsSha256 =
    '01c631aeabbfe0879540f77ef833416c532a20746285b494630160c23588b771';

/// The Vulkan headers, a tag of KhronosGroup/Vulkan-Headers.
const String vulkanHeadersTag = 'vulkan-sdk-1.4.341.0';

const String vulkanHeadersSha256 =
    'd73bc5036b6556b741f6985ff600ca720308c5f2850e4a43ceb498bd3de069e7';

/// When every unpacked file says it was last modified: long before any
/// build, so a header is never newer than the library compiled from it.
final DateTime _unpackedAt = DateTime.utc(2000);

/// Where the OpenXR SDK's archive for [os] is unpacked under [shared]:
/// the AAR for Android and for every target's headers, the Windows zip for
/// Windows. Null, after saying why through [say], when it cannot be had.
Future<Directory?> fetchOpenXr(
  OS os,
  Uri shared,
  void Function(String) say,
) async {
  final windows = os == OS.windows;
  final name = windows
      ? 'openxr_loader_windows-$openXrVersion.zip'
      : 'openxr_loader_for_android-$openXrVersion.aar';
  return _fetch(
    url: Uri.parse(
      'https://github.com/KhronosGroup/OpenXR-SDK-Source/releases/download/'
      'release-$openXrVersion/$name',
    ),
    sha256Hex: windows ? openXrWindowsSha256 : openXrAndroidSha256,
    home: Directory.fromUri(shared.resolve('openxr/$openXrVersion/$name/')),
    keep: (String path) =>
        path.contains('include/openxr/') ||
        path.endsWith('/libopenxr_loader.so') ||
        path.endsWith('/bin/openxr_loader.dll'),
    say: say,
  );
}

/// The `include` directory of an unpacked OpenXR archive.
String openXrInclude(Directory home, OS os) => os == OS.windows
    ? '${home.path}/include'
    : '${home.path}/prefab/modules/headers/include';

/// The loader in an unpacked OpenXR archive for [config]'s target, or null
/// where it ships none (Linux and macOS use the system's, iOS has none).
File? openXrLoader(Directory home, CodeConfig config) {
  final arch = config.targetArchitecture;
  final String? path = switch (config.targetOS) {
    OS.android => switch (arch) {
      Architecture.arm64 => 'jni/arm64-v8a/libopenxr_loader.so',
      Architecture.arm => 'jni/armeabi-v7a/libopenxr_loader.so',
      Architecture.x64 => 'jni/x86_64/libopenxr_loader.so',
      Architecture.ia32 => 'jni/x86/libopenxr_loader.so',
      _ => null,
    },
    OS.windows => switch (arch) {
      Architecture.x64 => 'x64/bin/openxr_loader.dll',
      // The release has no desktop ARM64 build, only a UWP one.
      Architecture.ia32 => 'Win32/bin/openxr_loader.dll',
      _ => null,
    },
    _ => null,
  };
  if (path == null) return null;
  final file = File('${home.path}/$path');
  return file.existsSync() ? file : null;
}

/// Where the Vulkan headers are unpacked under [shared]: the `include`
/// directory. Null, after saying why, when they cannot be had.
Future<Directory?> fetchVulkanHeaders(
  Uri shared,
  void Function(String) say,
) async {
  final home = await _fetch(
    url: Uri.parse(
      'https://github.com/KhronosGroup/Vulkan-Headers/archive/refs/tags/'
      '$vulkanHeadersTag.tar.gz',
    ),
    sha256Hex: vulkanHeadersSha256,
    home: Directory.fromUri(
      shared.resolve('vulkan-headers/$vulkanHeadersTag/'),
    ),
    keep: (String path) =>
        path.contains('/include/vulkan/') ||
        path.contains('/include/vk_video/'),
    say: say,
    strip: 'Vulkan-Headers-$vulkanHeadersTag/',
  );
  return home == null ? null : Directory('${home.path}/include');
}

Future<Directory?> _fetch({
  required Uri url,
  required String sha256Hex,
  required Directory home,
  required bool Function(String path) keep,
  required void Function(String) say,
  String strip = '',
}) async {
  final done = File('${home.path}/.unpacked');
  if (done.existsSync() && done.readAsStringSync() == sha256Hex) return home;
  final List<int> bytes;
  try {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(url)).close();
      if (response.statusCode != 200) {
        say('fetching $url: HTTP ${response.statusCode}: no OpenXR shim');
        return null;
      }
      bytes = await response.fold<List<int>>(
        <int>[],
        (all, part) => all..addAll(part),
      );
    } finally {
      client.close();
    }
  } on IOException catch (e) {
    say('fetching $url: $e: no OpenXR shim');
    return null;
  }
  final actual = sha256.convert(bytes).toString();
  if (actual != sha256Hex) {
    say('$url has sha256 $actual, not $sha256Hex: no OpenXR shim');
    return null;
  }
  final archive = url.path.endsWith('.tar.gz')
      ? TarDecoder().decodeBytes(GZipDecoder().decodeBytes(bytes))
      : ZipDecoder().decodeBytes(bytes);
  home.createSync(recursive: true);
  for (final entry in archive) {
    if (!entry.isFile || !keep(entry.name)) continue;
    final name = entry.name.startsWith(strip)
        ? entry.name.substring(strip.length)
        : entry.name;
    File('${home.path}/$name')
      ..createSync(recursive: true)
      ..writeAsBytesSync(entry.content)
      ..setLastModifiedSync(_unpackedAt);
  }
  done.writeAsStringSync(sha256Hex);
  return home;
}
