/// What a mesh is to everything that never draws it.
///
/// **No import of `flutter3d_hardware` here, and that is load-bearing rather
/// than tidy.** [DrawableGeometry] and [DeviceMesh] used to sit in this file;
/// they hold buffers a device made, so they name `GraphicsDevice`, so this file
/// named it, so `geometry.dart` did, so everything that generated or decoded a
/// mesh reached `package:flutter/widgets.dart` — because `GraphicsDevice.present`
/// returns a `Widget`. They now live in `device_mesh.dart`. See there for what
/// the one import cost while it was here.
library;

import 'package:vector_math/vector_math.dart';

import 'mesh_data.dart';

/// What the scene needs to know about a mesh, without knowing where it lives.
///
/// The scene graph asks a mesh for three things: how big it is (culling and
/// framing), whether it has anything to draw, and — for picking and collision —
/// its triangles. None of that requires a GPU, and stating so in an interface is
/// what keeps `lib/src/engine/scene/` free of the graphics backend.
///
/// That matters beyond tidiness. A scene layer that imports a backend can only
/// be exercised on a device, so transform composition, culling and raycasting
/// would all lose their unit tests to a dependency they never use. `DeviceMesh`
/// in `device_mesh.dart` implements this; so does [CpuMesh], for geometry that
/// has no reason to be uploaded.
///
/// **Mixed in, not implemented**, outside this library: a `base` type, so a
/// member added in a 1.x release arrives with a body and nothing that mixes
/// it in has to change.
abstract base mixin class MeshGeometry {
  /// Object-space bounds.
  Aabb3 get bounds;

  /// Count of vertices in the mesh.
  int get vertexCount;

  /// Count of indices in the mesh, three per triangle.
  int get indexCount;

  /// The CPU-side geometry, when it is still around.
  ///
  /// Null means "triangles unavailable" — raycasting then falls back to the
  /// bounding box, and normals cannot be drawn. no backend here has buffer
  /// readback, so this is the only way triangles can be had at all.
  MeshData? get source;

  /// Radius of the sphere around the bounds centre, used to frame a camera.
  double get boundingRadius;

  /// Bumped whenever the geometry changes in place — `DeviceMesh.
  /// overwriteVertices` — so a cache keyed on this mesh (a node's bounds)
  /// sees the change an identity check cannot. Zero for geometry that never
  /// changes.
  int get version => 0;
}

/// A mesh that lives only on the CPU.
///
/// For geometry that is queried but never drawn — collision proxies, navigation
/// meshes, a headless scene under test — and for the tests of everything that
/// consumes [MeshGeometry].
final class CpuMesh implements MeshGeometry {
  /// A mesh over [source], its bounds computed once here.
  CpuMesh(this.source) : bounds = source.computeBounds();

  @override
  final MeshData source;

  @override
  final Aabb3 bounds;

  @override
  int get vertexCount => source.vertexCount;

  @override
  int get indexCount => source.indexCount;

  /// Always zero: a CPU mesh is never overwritten in place.
  @override
  int get version => 0;

  /// Half the bounds' diagonal, in metres.
  @override
  double get boundingRadius {
    final extent = (bounds.max - bounds.min)..scale(0.5);
    return extent.length;
  }

  @override
  String toString() => 'CpuMesh($source)';
}
