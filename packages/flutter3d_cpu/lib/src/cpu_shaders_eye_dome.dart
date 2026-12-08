// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// Eye-dome lighting over the whole picture, on the software rasteriser —
/// `RenderSettings.eyeDome`.
///
/// `post/eye_dome.frag` line for line: each pixel darkened by the steps, in
/// powers of two of distance, by which it sits behind the eight pixels
/// `radius` away, read off the surface buffer's depth. The GLSL carries the
/// argument; what is here is the arithmetic in the same order.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'cpu_shader.dart';
import 'portable_log2.dart';

/// `post/eye_dome.frag`.
final class EyeDomeShader extends CpuFragmentShader {
  /// Keeps no state, so one const instance serves every draw;
  /// `builtinCpuShaders` files it under `EyeDome`.
  const EyeDomeShader();

  static const String _block = 'EyeDomeInfo';

  /// `NeighbourStep`: cardinal first, then the diagonals.
  static const List<(double, double)> _steps = <(double, double)>[
    (1.0, 0.0),
    (-1.0, 0.0),
    (0.0, 1.0),
    (0.0, -1.0),
    (1.0, 1.0),
    (-1.0, 1.0),
    (1.0, -1.0),
    (-1.0, -1.0),
  ];

  @override
  Vector4? run(Float32List v, ShaderBindings b, FragmentContext c) {
    final sceneTexture = b.textures['scene_texture'];
    if (sceneTexture == null) return Vector4(0.0, 0.0, 0.0, 1.0);
    final u = v[0];
    final w = v[1];
    final scene = sceneTexture.sample(u, w);
    final surface = b.textures['surface_texture'];
    if (surface == null) return scene;

    final params = b.vec4(_block, 'params', Vector4.zero());
    final screen = b.vec4(_block, 'screen', Vector4.zero());
    final depth = surface.sample(u, w).w;
    final own = portableLog2(math.max(depth, 1e-6));
    final reachX = screen.x * params.y;
    final reachY = screen.y * params.y;
    var response = 0.0;
    for (final (dx, dy) in _steps) {
      final near = surface.sample(u + dx * reachX, w + dy * reachY).w;
      final step = own - portableLog2(math.max(near, 1e-6));
      if (depth > 0.0 && near > 0.0 && step > 0.0) response += step;
    }
    final shade = math.exp(-params.x * response);
    return Vector4(scene.x * shade, scene.y * shade, scene.z * shade, scene.w);
  }
}
