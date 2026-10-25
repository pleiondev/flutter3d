/// The per-node and per-triangle intersection tests, and the code that fills
/// the scratch a [HitResult] is copied from.
///
/// **A part of `raycaster.dart`, not a file of its own.** These are
/// [Raycaster]'s methods, reading and writing its private scratch fields
/// (`_a`, `_b`, `_c`, `_bary`, `_localRay`, `_hit`) that exist purely to avoid
/// allocating a `Vector3` per triangle in what is a hot loop on every pointer
/// move during picking. Making those public just to split the file would cost
/// the thing they are there for.
part of 'raycaster.dart';

/// Triangle- and box-level hit testing, kept apart from [Raycaster]'s public
/// setup and scene-traversal API above.
extension _RaycasterHitTests on Raycaster {
  /// Tests one node, writing into [_hit] when it beats [best].
  bool _intersectNode(MeshNode node, double best) {
    // Into the mesh's own space: one matrix applied to the ray instead of a
    // matrix applied to every vertex. Scale makes the local direction
    // non-unit, which is exactly right — it keeps t measured in world units.
    ray.transformInto(node.inverseSceneMatrix, _localRay);

    // A node drawing an empty window of its buffer, or none of its copies,
    // is drawn nowhere and hit nowhere — box answer included.
    final range = node.drawRange;
    if (range != null) {
      final available = node is InstancedMeshNode ? node.count : 1;
      if (range.windowIn(node.mesh.indexCount).count == 0 ||
          range.instancesOf(available) == 0) {
        return false;
      }
    }

    // A batch is tested a copy at a time, each where its own transform puts
    // the mesh: the triangles below are the mesh once, at the node, which is
    // where no instance of the batch need be.
    if (node is InstancedMeshNode) return _intersectInstances(node, best);

    final source = node.mesh.source;
    if (source == null) {
      // No CPU geometry: the bounding box is the best answer available, and
      // saying so beats reporting nothing or pretending it is exact.
      final t = rayAabb(_localRay, node.localBounds);
      if (t == noHit || t >= best || _clipped(node, t)) return false;
      _writeApproximateHit(node, t);
      return true;
    }

    // **Posed before the box test, not after** — `gfx-11n`. A box test in
    // local space rejects the common near-miss, where the sphere was hit but
    // the mesh inside it was not; the mesh's own box describes the bind pose,
    // so on a posed test it rejects exactly the rays this exists to catch. A
    // ray through a raised arm misses the box the arm was exported in, and
    // the triangles below never run. [PosedMesh] gathers the right box while
    // it poses, at one comparison a vertex.
    //
    // The skeleton is brought up to date for this node first. Its matrices are
    // whatever the last draw left there — a pose behind the one being cast
    // against when the animation stepped since, and all zeros before the first
    // frame, which poses every vertex onto the origin. The call is a no-op when
    // the pose and the transform are the ones already computed.
    final skeleton = node.skeleton;
    if (posed && skeleton != null) skeleton.update(node.sceneMatrix);
    final Float32List? skinned = posed && skeleton != null
        ? _posed.positionsOf(source, skeleton)
        : null;
    final box = skinned != null ? _posed.bounds : node.mesh.bounds;
    if (rayAabb(_localRay, box) == noHit) return false;

    return _intersectTriangles(node, source, best, skinned);
  }

  /// Tests every drawn instance of [batch], writing the nearest into [_hit]
  /// with its index when one beats [best].
  ///
  /// **Each copy is the mesh under the copy's transform**, read back with
  /// `readTransform`: the ray is first held against a sphere round the
  /// copy, in the node's space where [_localRay] already is, so a field of
  /// fifty thousand inverts a matrix only for the few copies near the ray;
  /// then it is brought into the mesh's own space through the copy's
  /// inverse and tested against the mesh's box and its triangles — or the
  /// box alone, approximate, when the mesh kept no CPU geometry. A distance
  /// stays in the scene's metres throughout, for the reason [_intersectNode]
  /// gives.
  bool _intersectInstances(InstancedMeshNode batch, double best) {
    final source = batch.mesh.source;
    final box = batch.mesh.bounds;
    final meshCenter = box.center;
    final meshRadius = (box.max - box.min).length * 0.5;
    final nodeRay = _nodeRay..setFrom(_localRay.origin, _localRay.direction);

    var nearest = best;
    var found = -1;
    // The copies the node's range draws, from the first, and no more.
    final drawn = batch.drawRange?.instancesOf(batch.count) ?? batch.count;
    for (var i = 0; i < drawn; i++) {
      batch.readTransform(i, _instance);
      final s = _instance.storage;
      final scale = math.sqrt(
        math.max(
          s[0] * s[0] + s[1] * s[1] + s[2] * s[2],
          math.max(
            s[4] * s[4] + s[5] * s[5] + s[6] * s[6],
            s[8] * s[8] + s[9] * s[9] + s[10] * s[10],
          ),
        ),
      );
      _instanceCenter.setFrom(meshCenter);
      _instance.transform3(_instanceCenter);
      final reach = raySphere(nodeRay, _instanceCenter, meshRadius * scale);
      if (reach == noHit || reach > nearest) continue;

      _instanceScene
        ..setFrom(batch.sceneMatrix)
        ..multiply(_instance);
      // A copy scaled to nothing has no inverse and nothing to hit.
      if (_instanceInverse.copyInverse(_instanceScene) == 0.0) continue;
      ray.transformInto(_instanceInverse, _localRay);
      if (rayAabb(_localRay, box) == noHit) continue;

      if (source == null) {
        final t = rayAabb(_localRay, box);
        if (t >= nearest || _clipped(batch, t)) continue;
        _writeApproximateHit(batch, t);
      } else {
        _instanceNormal
          ..setFrom(_instanceInverse)
          ..transpose();
        if (!_intersectTriangles(
          batch,
          source,
          nearest,
          null,
          normalMatrix: _instanceNormal,
        )) {
          continue;
        }
      }
      nearest = _hit.distance;
      found = i;
    }
    if (found < 0) return false;
    _hit.instanceIndex = found;
    return true;
  }

  /// [normalMatrix] turns a normal from the mesh's space into the scene's:
  /// the node's own unless an instance's is handed in.
  ///
  /// [skinned] is [PosedMesh]'s three-floats-a-vertex array when the node is
  /// posed, and null when this is the bind-pose loop it has always been. In
  /// the mesh's own space either way, which is the space the ray is already
  /// in, so the only thing that changes is where a vertex is read from and by
  /// what stride.
  bool _intersectTriangles(
    MeshNode node,
    MeshData mesh,
    double best,
    Float32List? skinned, {
    Matrix4? normalMatrix,
  }) {
    final indices = mesh.indices;
    final stride = skinned != null ? 3 : mesh.layout.floatsPerVertex;
    final vertices = skinned ?? mesh.vertices;

    // Only the triangles the node's range draws, from the same first index
    // the draw starts at, so a triangle outside the window is not hit.
    final window = node.drawRange?.windowIn(indices.length);
    final first = window?.first ?? 0;
    final end = window == null ? indices.length : first + window.count;

    var nearest = best;
    var nearestFirst = -1;
    var nearestU = 0.0;
    var nearestV = 0.0;

    for (var i = first; i + 2 < end; i += 3) {
      final ia = indices[i] * stride;
      final ib = indices[i + 1] * stride;
      final ic = indices[i + 2] * stride;

      _a.setValues(vertices[ia], vertices[ia + 1], vertices[ia + 2]);
      _b.setValues(vertices[ib], vertices[ib + 1], vertices[ib + 2]);
      _c.setValues(vertices[ic], vertices[ic + 1], vertices[ic + 2]);

      final t = rayTriangle(
        _localRay,
        _a,
        _b,
        _c,
        outUv: _bary,
        cullBackFace: cullBackFaces,
      );
      if (t == noHit || t >= nearest) continue;
      // Behind a section cut: the ray goes on through the hole.
      if (_clipped(node, t)) continue;

      nearest = t;
      nearestFirst = i;
      nearestU = _bary.x;
      nearestV = _bary.y;
    }

    if (nearestFirst < 0) return false;

    _writeTriangleHit(
      node,
      mesh,
      nearestFirst,
      nearest,
      nearestU,
      nearestV,
      normalMatrix ?? node.sceneNormalMatrix,
    );
    return true;
  }

  void _writeApproximateHit(MeshNode node, double t) {
    _hit
      ..node = node
      ..distance = t
      ..triangleIndex = -1
      ..approximate = true;
    ray.pointAt(t, _hit.point);
    // The box face is not known here, so the only honest normal points back
    // along the ray.
    _hit.normal
      ..setFrom(ray.direction)
      ..negate();
    if (_hit.normal.length2 > 0.0) _hit.normal.normalize();
    _hit.uv.setZero();
  }

  /// [base] is the triangle's first index: a range may start a triangle at
  /// an index that is not a multiple of three, and the corners are read
  /// from where the draw read them.
  void _writeTriangleHit(
    MeshNode node,
    MeshData mesh,
    int base,
    double t,
    double u,
    double v,
    Matrix4 normalMatrix,
  ) {
    _hit
      ..node = node
      ..distance = t
      ..triangleIndex = base ~/ 3
      ..approximate = false;
    ray.pointAt(t, _hit.point);

    final layout = mesh.layout;
    final stride = layout.floatsPerVertex;
    final vertices = mesh.vertices;
    final ia = mesh.indices[base] * stride;
    final ib = mesh.indices[base + 1] * stride;
    final ic = mesh.indices[base + 2] * stride;

    final w = 1.0 - u - v;

    final normalOffset = layout.floatOffsetOf(VertexLayout.normal.name);
    if (normalOffset >= 0) {
      _hit.normal.setValues(
        vertices[ia + normalOffset] * w +
            vertices[ib + normalOffset] * u +
            vertices[ic + normalOffset] * v,
        vertices[ia + normalOffset + 1] * w +
            vertices[ib + normalOffset + 1] * u +
            vertices[ic + normalOffset + 1] * v,
        vertices[ia + normalOffset + 2] * w +
            vertices[ib + normalOffset + 2] * u +
            vertices[ic + normalOffset + 2] * v,
      );
    } else {
      // Geometric normal from the winding, for geometry with no normals.
      _a.setValues(vertices[ia], vertices[ia + 1], vertices[ia + 2]);
      _b.setValues(vertices[ib], vertices[ib + 1], vertices[ib + 2]);
      _c.setValues(vertices[ic], vertices[ic + 1], vertices[ic + 2]);
      _b.sub(_a);
      _c.sub(_a);
      _b.crossInto(_c, _hit.normal);
    }

    // The inverse transpose, not the world matrix: under non-uniform scale the
    // two differ, and using the wrong one tilts every normal the pick reports.
    normalMatrix.rotate3(_hit.normal);
    if (_hit.normal.length2 > 0.0) {
      _hit.normal.normalize();
    } else {
      _hit.normal
        ..setFrom(ray.direction)
        ..negate()
        ..normalize();
    }

    final uvOffset = layout.floatOffsetOf(VertexLayout.texcoord.name);
    if (uvOffset >= 0) {
      _hit.uv.setValues(
        vertices[ia + uvOffset] * w +
            vertices[ib + uvOffset] * u +
            vertices[ic + uvOffset] * v,
        vertices[ia + uvOffset + 1] * w +
            vertices[ib + uvOffset + 1] * u +
            vertices[ic + uvOffset + 1] * v,
      );
    } else {
      _hit.uv.setZero();
    }
  }
}
