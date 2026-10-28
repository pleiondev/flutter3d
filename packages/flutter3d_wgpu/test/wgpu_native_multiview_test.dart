/// The hook's multiview build of wgpu-native: the edits it makes to the
/// release's source, and the targets it builds for.
///
/// No network and no cargo here: the edits are made to a tree holding the
/// texts they look for, as the release's source holds them.
library;

import 'dart:io';

import 'package:test/test.dart';

import '../tool/hook/wgpu_native.dart';
import '../tool/hook/wgpu_native_multiview.dart';

/// A source tree holding every text the edits look for, [times] times.
Directory _tree({int times = 1}) {
  final root = Directory.systemTemp.createTempSync('wgpu_native_source');
  final byFile = <String, StringBuffer>{};
  for (final edit in wgpuMultiviewEdits) {
    final buffer = byFile[edit.file] ??= StringBuffer();
    for (var i = 0; i < times; i++) {
      buffer.write('// before\n${edit.from}// after\n');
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
  test('the edits chain the view mask on a pass and a pipeline', () {
    final root = _tree();
    addTearDown(() => root.deleteSync(recursive: true));
    expect(applyWgpuMultiviewEdits(root), isNull);
    final rust = File('${root.path}/src/lib.rs').readAsStringSync();
    final header = File('${root.path}/ffi/wgpu.h').readAsStringSync();
    // Mutation: leave either `multiview_mask: None` in place, and wgpu-core
    // is never told the views, which draws only the first layer.
    expect(rust, isNot(contains('multiview_mask: None')));
    expect(
      'multiview_mask: f3d_multiview_mask(descriptor.nextInChain)'.allMatches(
        rust,
      ),
      hasLength(2),
    );
    expect(rust, contains('unsafe fn f3d_multiview_mask('));
    expect(
      header,
      contains(
        'WGPUSType_MultiviewF3D = 0x${wgpuMultiviewSType.toRadixString(16).toUpperCase().padLeft(8, '0')},',
      ),
    );
    expect(header, contains('} WGPUMultiviewF3D;'));
  });

  test('a text that is missing, or there twice, stops the build', () {
    final twice = _tree(times: 2);
    addTearDown(() => twice.deleteSync(recursive: true));
    expect(applyWgpuMultiviewEdits(twice), contains('exactly once'));

    final empty = Directory.systemTemp.createTempSync('wgpu_native_source');
    addTearDown(() => empty.deleteSync(recursive: true));
    expect(applyWgpuMultiviewEdits(empty), contains('is missing'));
  });

  test('every release target has a Rust triple to build for', () {
    for (final target in wgpuNativeArchives.keys) {
      expect(wgpuNativeTriple(target), isNotNull, reason: target);
    }
    expect(wgpuNativeTriple('android-aarch64'), 'aarch64-linux-android');
    expect(wgpuNativeTriple('nowhere'), isNull);
  });
}
