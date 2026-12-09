/// Fetches GLFW for the target a build hook builds for: the one pinned
/// release the window links.
///
/// A pinned release of glfw/glfw, its archive's sha256 checked against the
/// one written here, unpacked into the hook's shared output so a second
/// build does not fetch it again. Only the static library and the headers
/// are kept: the window's library links it in, so there is no second binary
/// to find at run time.
///
/// **macOS only, so far.** GLFW publishes a universal static library for
/// macOS and libraries for Windows; Linux has no binary release and would
/// build it from the source archive. A target without one here gets no
/// window: [fetchGlfw] says why and returns null, and the hook builds
/// nothing, so `runWindowed` refuses with the reason.
///
/// When there is no network, or a checksum that does not match, the same:
/// it says why and returns null.
library;

import 'dart:io';

import 'package:archive/archive.dart';
import 'package:code_assets/code_assets.dart';
import 'package:crypto/crypto.dart';

/// The release.
const String glfwVersion = '3.4';

/// Each archive's sha256, taken from the release's own download: GitHub
/// lists no digest for a release that old.
const Map<String, String> glfwArchives = <String, String>{
  'MACOS': '6775085bdae60312a3002bff2e39779a83bc72a7e1c810bd806fddb00cb35fd0',
};

/// The release's name for [config]'s target, or null when it has none.
String? glfwTarget(CodeConfig config) => switch (config.targetOS) {
  OS.macOS => 'MACOS',
  _ => null,
};

/// When every unpacked file says it was last modified: long before any
/// build, so a header is never newer than what was compiled against it.
final DateTime _unpackedAt = DateTime.utc(2000);

/// Where GLFW for [target] is unpacked under [shared]: its `include` and
/// `lib` directories. Fetches it the first time; null, after saying why
/// through [say], when it cannot.
Future<Directory?> fetchGlfw(
  String target,
  Uri shared,
  void Function(String) say,
) async {
  final expected = glfwArchives[target];
  if (expected == null) {
    say('no GLFW $glfwVersion for $target: building without a window');
    return null;
  }
  final home = Directory.fromUri(shared.resolve('glfw/$glfwVersion/$target/'));
  final done = File('${home.path}/.unpacked');
  if (done.existsSync() && done.readAsStringSync() == expected) return home;
  final url = Uri.parse(
    'https://github.com/glfw/glfw/releases/download/'
    '$glfwVersion/glfw-$glfwVersion.bin.$target.zip',
  );
  final List<int> bytes;
  try {
    final client = HttpClient();
    try {
      final request = await client.getUrl(url);
      final response = await request.close();
      if (response.statusCode != 200) {
        say(
          'fetching $url: HTTP ${response.statusCode}: building without a '
          'window',
        );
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
    say('fetching $url: $e: building without a window');
    return null;
  }
  final actual = sha256.convert(bytes).toString();
  if (actual != expected) {
    say('$url has sha256 $actual, not $expected: building without a window');
    return null;
  }
  // The headers and the static library: the dynamic one would be what the
  // linker prefers, and is not what is shipped.
  final archive = ZipDecoder().decodeBytes(bytes);
  final root = 'glfw-$glfwVersion.bin.$target/';
  home.createSync(recursive: true);
  for (final entry in archive) {
    if (!entry.isFile || !entry.name.startsWith(root)) continue;
    final name = entry.name.substring(root.length);
    final String kept;
    if (name.startsWith('include/GLFW/')) {
      kept = name;
    } else if (name == 'lib-universal/libglfw3.a') {
      kept = 'lib/libglfw3.a';
    } else {
      continue;
    }
    File('${home.path}/$kept')
      ..createSync(recursive: true)
      ..writeAsBytesSync(entry.content)
      ..setLastModifiedSync(_unpackedAt);
  }
  done.writeAsStringSync(expected);
  return home;
}

/// What the static GLFW needs linked beside it on [os].
List<String> glfwSystemFrameworks(OS os) => switch (os) {
  OS.macOS => const <String>['Cocoa', 'IOKit', 'CoreFoundation', 'QuartzCore'],
  _ => const <String>[],
};
