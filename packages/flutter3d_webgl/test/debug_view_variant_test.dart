/// The engine's GLSL ES table keeps the debug views to the twins.
///
/// The translation keeps the preprocessor's lines for the browser's compiler
/// to apply, so the plain stages still have `WriteDebugView` in their text,
/// under an `#ifdef F3D_DEBUG_VIEWS` nothing in them defines. What keeps the
/// views out of what the browser compiles is that define, and this holds it:
/// each twin (`<stage>Debug`) defines it before its first line of code, and no
/// other stage defines it anywhere. `debug_view_variant_test.dart` in
/// `flutter3d_shaders` holds the sources themselves with the conditionals
/// applied.
///
///     flutter test --platform chrome test/debug_view_variant_test.dart
@TestOn('browser')
library;

import 'package:flutter3d_webgl/engine_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final define = RegExp(r'^\s*#\s*define\s+F3D_DEBUG_VIEWS\b', multiLine: true);
  final fragment = webGlEngineShaders.fragment;

  test('every twin defines F3D_DEBUG_VIEWS', () {
    final twins = fragment.keys.where((name) => name.endsWith('Debug'));
    // As many as WebGPU's table has: the six lighting models twice, the
    // impostor, and the stages that gained debug views since.
    expect(twins, hasLength(20));
    for (final twin in twins) {
      expect(define.hasMatch(fragment[twin]!), isTrue, reason: twin);
      expect(
        fragment,
        contains(twin.substring(0, twin.length - 'Debug'.length)),
        reason: '$twin twins nothing',
      );
    }
  });

  test('no plain stage defines it, so none compiles the views', () {
    final defining = <String>[
      for (final MapEntry(:key, :value) in fragment.entries)
        if (!key.endsWith('Debug') && define.hasMatch(value)) key,
    ];
    expect(defining, isEmpty);
  });
}
