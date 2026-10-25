/// The engine's WGSL keeps the debug views to the twins.
///
/// glslang applied the conditionals before naga wrote a line, so the text is
/// what the device compiles: a plain stage must not name `WriteDebugView` at
/// all, and its twin (`<stage>Debug`, compiled with `F3D_DEBUG_VIEWS`) must
/// have the function and its call.
library;

import 'package:flutter3d_webgpu/engine_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fragment = webGpuEngineShaders.fragment;

  test('no plain stage carries the debug views', () {
    final carrying = <String>[
      for (final MapEntry(:key, :value) in fragment.entries)
        if (!key.endsWith('Debug') && value.wgsl.contains('WriteDebugView'))
          key,
    ];
    expect(carrying, isEmpty);
  });

  test('every twin does, beside the stage it twins', () {
    final twins = fragment.keys.where((name) => name.endsWith('Debug'));
    expect(twins, hasLength(18));
    for (final twin in twins) {
      final wgsl = fragment[twin]!.wgsl;
      expect(wgsl, contains('WriteDebugView'), reason: twin);
      expect(
        fragment,
        contains(twin.substring(0, twin.length - 'Debug'.length)),
        reason: '$twin twins nothing',
      );
    }
  });
}
