/// What a full-screen stage of an application's own is told about the
/// directional shadow map — `FullscreenEffect.readsShadowMap`, since
/// 1.0.0-rc.3. Not exported: the block's layout is the contract, and the
/// renderer is the one thing that fills it.
library;

import 'dart:typed_data';

import 'render_node.dart';

/// The uniform block a stage reading the shadow map declares, by member,
/// in std140 order. The layout `lib/shadow_map_input.glsl` declares.
final class ShadowMapInputBlock {
  /// A block of identities and noughts: no map, every point lit.
  ShadowMapInputBlock() {
    for (final matrix in <Float32List>[
      inverseViewProjection,
      shadowMatrix,
      shadowMatrixFar,
      shadowMatrixFarthest,
    ]) {
      matrix
        ..[0] = 1.0
        ..[5] = 1.0
        ..[10] = 1.0
        ..[15] = 1.0;
    }
  }

  /// Screen to world, for a stage turning the surface buffer's depth back
  /// into a point; carries the framebuffer origin as the engine's own
  /// passes' matrices do.
  final Float32List inverseViewProjection = Float32List(16);

  /// The nearest cascade, world to the light's clip space.
  final Float32List shadowMatrix = Float32List(16);

  /// The second cascade, or a copy of the first.
  final Float32List shadowMatrixFar = Float32List(16);

  /// The third cascade, or a copy of the first.
  final Float32List shadowMatrixFarthest = Float32List(16);

  /// xyz: where the eye is. w: one while a map is bound, nought otherwise.
  final Float32List camera = Float32List(4);

  /// xyz: the way the camera looks, a unit vector. w: unclaimed.
  final Float32List forward = Float32List(4);

  /// x, y: where the first and second cascades end. z: how many cascades,
  /// nought for none. w: unclaimed.
  final Float32List cascades = Float32List(4);

  /// x, y, z: each cascade's depth bias. w: how the map stores its depth,
  /// the modes `lib/shadow_storage.glsl` lists.
  final Float32List bias = Float32List(4);

  /// Every member by the name the GLSL gives it.
  late final Map<String, Float32List> members = <String, Float32List>{
    'inverse_view_projection': inverseViewProjection,
    'shadow_matrix': shadowMatrix,
    'shadow_matrix_far': shadowMatrixFar,
    'shadow_matrix_farthest': shadowMatrixFarthest,
    'camera': camera,
    'forward': forward,
    'cascades': cascades,
    'bias': bias,
  };
}

/// Fills a [ShadowMapInputBlock] with a frame's cascades, eye and storage:
/// the renderer's, which owns them.
typedef ShadowMapInputWriter = void Function(
  RenderFrame frame,
  ShadowMapInputBlock block,
);

/// The writer each renderer registers for itself, by the services it lends
/// its nodes. Held beside the renderer rather than as a member of it, so the
/// block's type stays out of the renderer's API. Services that are not a
/// renderer have none, and a stage then reads every point as lit.
final Expando<ShadowMapInputWriter> shadowMapInputWriters =
    Expando<ShadowMapInputWriter>('shadow map input');
