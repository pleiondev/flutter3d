/// A lighting model that answers both sides of a surface is handed each
/// light as one `BothSidesLight`: the side it falls on, its signed cosine,
/// its direction and the shadow, transcribed from `ShadeBothSides` in
/// `lit_models.glsl`.
///
///     dart test test/both_sides_shade_test.dart
///
/// Mutation: hand the model the light behind as `front`, or the unsigned
/// cosine, and a leaf lit from below reads as lit from above.
library;

import 'dart:typed_data';

import 'package:flutter3d_cpu/src/cpu_shader.dart';
import 'package:flutter3d_cpu/src/cpu_shaders_lighting.dart';
import 'package:flutter3d_cpu/src/cpu_shaders_surface.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// One point light in slot zero at [y] metres above the origin.
ShaderBindings _pointAt(double y) =>
    ShaderBindings(<String, Map<String, Float32List>>{
      'FragInfo': <String, Float32List>{
        'light_position': Float32List.fromList(<double>[0, y, 0, 1]),
        'light_color': Float32List.fromList(<double>[1, 1, 1, 10]),
        'light_direction': Float32List.fromList(<double>[0, -1, 0, 5]),
        'light_cone': Float32List.fromList(<double>[0, 0, 0.5, 0]),
        'light_params': Float32List.fromList(<double>[1, 0, 0, 0]),
        'frame_params': Float32List.fromList(<double>[0, 1, 0, 0]),
      },
    }, const <String, BoundTexture>{});

/// A surface at the origin facing up.
Surface _facingUp() => Surface(
  Vector3.all(0.5),
  1,
  Vector3(0, 1, 0),
  Vector3.zero(),
  Vector3.zero(),
  0,
  0.5,
  Vector3(0, 1, 0),
  1,
  Vector4(1, 0, 0, 1),
);

/// The lights a both-sides model is handed for the light at [y].
List<BothSidesLight> _handed(double y) {
  final heard = <BothSidesLight>[];
  accumulateLightsBothSides(
    _facingUp(),
    _pointAt(y),
    FragmentContext(),
    shade: (Surface s, BothSidesLight light) {
      heard.add(light);
      return Vector3.zero();
    },
  );
  return heard;
}

void main() {
  test('a light above falls on the front, at a positive cosine', () {
    final light = _handed(1).single;
    expect(light.front, isNotNull);
    expect(light.back, isNull);
    expect(light.cosine, greaterThan(0.9));
    expect(light.toLight.y, greaterThan(0.9));
    expect(light.visibility, 1.0);
  });

  test('a light below falls on the back, at a negative cosine', () {
    final light = _handed(-1).single;
    expect(light.front, isNull);
    expect(light.back, isNotNull);
    expect(light.cosine, lessThan(-0.9));
    expect(light.toLight.y, lessThan(-0.9));
  });
}
