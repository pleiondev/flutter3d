/// The WGSL rewrite a multiview pass with view transforms draws its vertex
/// stages through: the stage as written, renamed, and an entry point of the
/// old name placing the position it returns through the view's matrix.
///
/// Plain Dart: the text is checked here, and compiled by wgpu-native where
/// the device has multiview (`flutter3d_app/test/wgpu_multiview_test.dart`).
library;

import 'package:flutter3d_wgpu/flutter3d_wgpu.dart';
import 'package:test/test.dart';

const String _direct = '''
@vertex fn main(@builtin(vertex_index) i: u32) -> @builtin(position) vec4<f32> {
  return vec4<f32>(f32(i), 0.0, 0.0, 1.0);
}
''';

const String _structured = '''
struct VertexOutput {
    @location(0) v_color: vec4<f32>,
    @builtin(position) @invariant gl_Position: vec4<f32>,
}

@vertex
fn main(@location(0) position: vec3<f32>, @location(1) color: array<f32, 4>) -> VertexOutput {
    return VertexOutput(vec4<f32>(color[0]), vec4<f32>(position, 1f));
}
''';

void main() {
  test('a position returned directly goes through the view\'s matrix', () {
    // Mutation: keep the attributes on the renamed stage, and wgpu refuses
    // a builtin on a function that is not an entry point.
    final wrapped = withWgslViewTransforms(_direct, 2);
    expect(wrapped, contains('fn f3d_stage_main(i: u32) -> vec4<f32> {'));
    expect(
      wrapped,
      contains(
        '@group($wgslViewTransformsGroup) @binding(0) var<uniform> '
        '$wgslViewTransformsName: array<mat4x4<f32>, 2>;',
      ),
    );
    expect(
      wrapped,
      contains(
        'fn main(@builtin(vertex_index) i: u32, @builtin(view_index) '
        'f3d_view_index: u32) -> @builtin(position) vec4<f32> {',
      ),
    );
    expect(
      wrapped,
      contains(
        'return $wgslViewTransformsName[f3d_view_index] * '
        'f3d_stage_main(i);',
      ),
    );
    expect(RegExp(r'@vertex').allMatches(wrapped), hasLength(1));
  });

  test('a returned structure has its position member placed', () {
    final wrapped = withWgslViewTransforms(_structured, 4);
    expect(
      wrapped,
      contains(
        'fn f3d_stage_main(position: vec3<f32>, color: array<f32, 4>) -> '
        'VertexOutput {',
      ),
    );
    expect(wrapped, contains('array<mat4x4<f32>, 4>'));
    expect(
      wrapped,
      contains(
        'f3d_out.gl_Position = $wgslViewTransformsName[f3d_view_index] * '
        'f3d_out.gl_Position;',
      ),
    );
    expect(wrapped, contains('var f3d_out = f3d_stage_main(position, color);'));
  });

  test('a stage that reads its view index keeps its own name for it', () {
    const reads = '''
@vertex fn main(@builtin(view_index) eye: u32) -> @builtin(position) vec4<f32> {
  return vec4<f32>(f32(eye), 0.0, 0.0, 1.0);
}
''';
    final wrapped = withWgslViewTransforms(reads, 2);
    expect(wrapped, contains('$wgslViewTransformsName[eye]'));
    expect(RegExp(r'@builtin\(view_index\)').allMatches(wrapped), hasLength(1));
  });

  test('a stage the rewrite cannot read is a FormatException', () {
    expect(
      () => withWgslViewTransforms('@fragment fn main() {}', 2),
      throwsFormatException,
    );
    expect(
      () => withWgslViewTransforms(
        'struct O { @location(0) c: vec4<f32>, }\n'
        '@vertex fn main() -> O { return O(vec4<f32>()); }',
        2,
      ),
      throwsFormatException,
    );
    expect(() => withWgslViewTransforms(_direct, 0), throwsRangeError);
  });
}
