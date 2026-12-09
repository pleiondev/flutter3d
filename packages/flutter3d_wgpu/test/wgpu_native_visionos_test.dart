/// The visionOS build of wgpu-native: the edits it makes to the release's
/// source, and the targets it builds for.
///
/// No network and no cargo here: the edits are made to a tree holding the
/// texts they look for as many times as the release's source holds them.
library;

import 'dart:io';

import 'package:test/test.dart';

import '../tool/hook/wgpu_native_multiview.dart';
import '../tool/hook/wgpu_native_visionos.dart';

/// A source tree holding each text the edits look for [extra] more times
/// than they expect.
Directory _tree({int extra = 0}) {
  final root = Directory.systemTemp.createTempSync('wgpu_native_source');
  final byFile = <String, StringBuffer>{};
  final seen = <String>{};
  for (final edit in wgpuVisionOsEdits) {
    if (!seen.add('${edit.file}|${edit.from}')) continue;
    final buffer = byFile[edit.file] ??= StringBuffer();
    for (var i = 0; i < edit.times + extra; i++) {
      buffer.write('// before\n${edit.from}\n// after\n');
    }
  }
  for (final MapEntry(:key, :value) in byFile.entries) {
    File('${root.path}/$key')
      ..createSync(recursive: true)
      ..writeAsStringSync(value.toString());
  }
  return root;
}

void main() {
  test('the edits open the Metal functions and add the texture import', () {
    final root = _tree();
    addTearDown(() => root.deleteSync(recursive: true));
    expect(applyWgpuVisionOsEdits(root), isNull);
    final rust = File('${root.path}/src/lib.rs').readAsStringSync();
    final conv = File('${root.path}/src/conv.rs').readAsStringSync();
    final header = File('${root.path}/ffi/wgpu.h').readAsStringSync();
    final cargo = File('${root.path}/Cargo.toml').readAsStringSync();
    // Mutation: leave one cfg without visionos, and that Metal function
    // builds as a stub answering NULL on visionOS.
    const bare = 'any(target_os = "ios", target_os = "macos")';
    expect(rust, isNot(contains(bare)));
    expect(conv, isNot(contains(bare)));
    expect(
      rust,
      contains('pub unsafe extern "C" fn wgpuDeviceCreateTextureFromMetalF3D('),
    );
    expect(rust, contains('create_texture_from_hal('));
    expect(
      header,
      contains(
        'WGPUTexture wgpuDeviceCreateTextureFromMetalF3D(WGPUDevice device, ',
      ),
    );
    expect(cargo, contains('not(target_os = "visionos")'));
    expect(cargo, contains('objc2-metal = '));
  });

  test('a text there more often than the release holds it stops the build', () {
    final more = _tree(extra: 1);
    addTearDown(() => more.deleteSync(recursive: true));
    expect(applyWgpuVisionOsEdits(more), contains('not '));

    final empty = Directory.systemTemp.createTempSync('wgpu_native_source');
    addTearDown(() => empty.deleteSync(recursive: true));
    expect(applyWgpuVisionOsEdits(empty), contains('is missing'));
  });

  test('the visionOS targets have their Rust triples and bindgen SDKs', () {
    expect(wgpuNativeTriple('visionos-aarch64'), 'aarch64-apple-visionos');
    expect(
      wgpuNativeTriple('visionos-aarch64-simulator'),
      'aarch64-apple-visionos-sim',
    );
    expect(wgpuNativeVisionOsEnvironment('aarch64-apple-darwin'), isEmpty);
  });
}
