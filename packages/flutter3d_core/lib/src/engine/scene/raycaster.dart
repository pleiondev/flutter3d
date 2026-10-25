import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:vector_math/vector_math.dart';

import '../render/clipping.dart';
import '../render/render_view.dart' show RenderLayers;
import 'bvh.dart';
import 'camera_node.dart';
import 'instanced_mesh_node.dart';
import 'mesh_node.dart';
import 'posed_mesh.dart';
import 'scene.dart';
import 'scene_spheres.dart';

part 'raycaster_hit_tests.dart';

/// What a ray hit: the mesh, how far along the ray, and where.
///
/// **One per hit, and the caller's.** [Raycaster.intersectScene] fills a
/// scratch of its own while it tests candidates, which is where the hot
/// loop allocates nothing, and hands back a new result only for the one it
/// found, so a result kept, or handed to several listeners, never changes
/// underneath them. Its fields are final; the vectors are its own copies.
final class HitResult {
  HitResult._({
    required this.node,
    required this.distance,
    required this.point,
    required this.normal,
    required this.uv,
    required this.triangleIndex,
    required this.approximate,
    required this._origin,
    this.instanceIndex,
  });

  /// The mesh hit.
  final MeshNode? node;

  /// Distance along the ray, in meters.
  final double distance;

  /// Where the ray met the surface, in world space.
  final Vector3 point;

  /// Surface normal at the hit, in world space, unit length.
  ///
  /// Interpolated from the triangle's vertex normals when the mesh has them, so
  /// a smooth-shaded sphere reports a smoothly varying normal rather than the
  /// facet's. Falls back to the geometric normal otherwise.
  final Vector3 normal;

  /// Texture coordinate at the hit, zero when the mesh carries none.
  final Vector2 uv;

  /// Index of the triangle that was hit, or `-1` for an approximate hit.
  final int triangleIndex;

  /// Which instance of [node] was hit, when it is an `InstancedMeshNode`:
  /// its index in the batch, the one `InstancedMeshNode.readTransform`
  /// takes, as `PickResult.instance` answers it on the GPU. Null for a mesh
  /// that is not instanced.
  final int? instanceIndex;

  /// True when the mesh had no CPU-side geometry and the hit is against its
  /// bounding box instead.
  ///
  /// Worth surfacing rather than hiding: a caller placing a decal at the hit
  /// point needs to know the point is on a box, not on the surface.
  final bool approximate;

  /// The mesh hit; throws when there is none.
  MeshNode get requireNode => node!;

  /// Where [point] is in the world: the scene's origin when it was hit plus
  /// [point], in doubles.
  WorldPosition get position => WorldPosition(
    _origin.x + point.x,
    _origin.y + point.y,
    _origin.z + point.z,
  );
  final WorldPosition _origin;

  @override
  String toString() =>
      'HitResult(${node?.name ?? 'none'} at $distance, '
      'triangle $triangleIndex'
      '${instanceIndex == null ? '' : ', instance $instanceIndex'}'
      '${approximate ? ', approximate' : ''})';
}

/// What [Raycaster] writes while it tests candidates, reused from cast to
/// cast: picking runs on pointer moves, and a result object per candidate
/// mesh is the allocation this engine avoids everywhere else. Only the
/// nearest becomes a [HitResult].
final class _HitScratch {
  MeshNode? node;

  /// Along the ray, in meters.
  double distance = 0.0;
  final Vector3 point = Vector3.zero();
  final Vector3 normal = Vector3.zero();
  final Vector2 uv = Vector2.zero();
  int triangleIndex = -1;
  bool approximate = false;

  /// The instance hit, or -1 for a mesh that is not instanced.
  int instanceIndex = -1;

  void _reset() {
    node = null;
    distance = double.infinity;
    triangleIndex = -1;
    instanceIndex = -1;
    approximate = false;
    point.setZero();
    normal.setZero();
    uv.setZero();
  }

  HitResult _result(WorldPosition origin) => HitResult._(
    node: node,
    distance: distance,
    point: point.clone(),
    normal: normal.clone(),
    uv: uv.clone(),
    triangleIndex: triangleIndex,
    approximate: approximate,
    origin: origin,
    instanceIndex: instanceIndex < 0 ? null : instanceIndex,
  );
}

/// Casts rays against a [Scene] on the CPU.
///
/// Pure maths on top of the scene graph and the geometry layer, with no GPU
/// involvement — which is both what makes it testable without a device and the
/// only option available on the backend this was written against, which exposes
/// neither compute nor buffer
/// readback.
///
/// The traversal is deliberately the same shape as culling: a linear pass over
/// the scene's flat mesh registry, rejecting on the cached world bounding sphere
/// before touching a single triangle. A spatial index replaces that first pass
/// later without changing anything below it.
///
/// ## It hits a skinned mesh where the skeleton has it, and a morphed one
/// where it was modelled
///
/// **Skinning reaches these triangles as of `gfx-11n`; morphing still does
/// not.** A skinned mesh is posed on the host through [PosedMesh] before the
/// triangle test — a copy per node a ray actually reaches, kept while the
/// pose holds — so a shot at a running figure hits the arm where the arm is,
/// and a click selects the raised one. [posed] turns that off for a caller
/// who wants the authored shape.
///
/// A morphed mesh is still the base shape here: a face's jaw is shut however
/// wide the expression has it open. That is a decision rather than an
/// oversight and it is a different one — a blend shape moves every vertex
/// with no structure to exploit, where a skin moves them through a handful of
/// matrices — and `MorphBlend` is the tool for a caller that needs it, since
/// a mesh built from its output is one this hits exactly.
///
/// The bounding volumes follow both — see `MeshNode.skinReach` and
/// `MorphState.growth` — so a deformed model is found as a candidate and
/// culled correctly either way.
///
/// ## Not what a material's own vertex stage moved
///
/// A ray meets the mesh's own triangles, skinned as above, and nothing a
/// material's vertex block did to them on the GPU: a wave, glyphs laid
/// along a path, a billboard turned to the eye, a polyline widened on
/// screen. Geometry moved that way is hit where it was built, not where it
/// was drawn — and the pick pass (`Renderer.pickPixel`, `ObjectIdFrame`)
/// says the same, since it draws with the engine's vertex stages. A caller
/// that needs the moved shape hits a mesh built from the same function on
/// the host.
final class Raycaster {
  /// A raycaster with no ray set yet.
  Raycaster();

  /// The ray being cast, in the scene's own space: float32, relative to
  /// `Scene.origin`. [setFromWorld] aims it from a [WorldRay].
  final LocalRay ray = LocalRay.zero();

  /// [ray] in the world, given the [scene] whose space it is in — for a game
  /// handing a pick on to a simulation that works in world positions.
  WorldRay worldRayIn(Scene scene) =>
      WorldRay(scene.toWorld(ray.origin), ray.direction);

  /// Aims [ray] along [worldRay], in [scene]'s space — for a caller whose
  /// ray starts at a simulation's world position: the origin's
  /// difference from the scene's is narrowed to float32 once.
  Raycaster setFromWorld(WorldRay worldRay, Scene scene) {
    ray.setFrom(scene.toScene(worldRay.origin), worldRay.direction);
    ray.normalizeDirection();
    return this;
  }

  /// Maximum distance to consider. Anything further away is a miss.
  /// In metres.
  double maxDistance = double.infinity;

  /// Whether to ignore triangles facing away from the ray.
  ///
  /// Off by default: picking should find a surface the user can see, and a
  /// double-sided or inside-out mesh is still something they clicked on.
  bool cullBackFaces = false;

  /// Whether a skinned mesh is tested where its skeleton has it — `gfx-11n`.
  ///
  /// **On, which is a behaviour change and the point of the row.** A raycast
  /// used to hit the bind pose whatever the character was doing: a shot at a
  /// running figure missed, and a click on a raised arm selected nothing. The
  /// cost is a posed copy of the mesh — per node a ray actually reaches, kept
  /// while the pose holds — and [PosedMesh] carries the argument for why that
  /// bill is smaller than the one this class's own doc comment used to quote.
  ///
  /// Off gives the old answer exactly, for a caller who wants the authored
  /// shape: a tool measuring a model rather than a game shooting at one.
  bool posed = true;

  /// The posed copy, reused across casts and across nodes.
  final PosedMesh _posed = PosedMesh();

  /// The section cuts a hit must survive: a surface where the frame's
  /// `RenderSettings.clipping` takes it away is passed through, so a tap on
  /// the cut-away half of a model reaches what the cut opened. Null — the
  /// default — cuts nothing; hand the frame's settings in to pick what the
  /// screen shows. A node whose `MeshNode.clippable` is false is hit whole.
  ClippingSettings? clipping;

  /// The origin of the scene being cast into, for [clipping]'s world
  /// positions.
  WorldPosition _clipOrigin = WorldPosition.origin;

  final Vector3 _clipPoint = Vector3.zero();

  /// Whether the point [t] metres along [ray] is cut away for [node].
  bool _clipped(MeshNode node, double t) {
    final cut = clipping;
    if (cut == null || !cut.enabled || !node.clippable) return false;
    ray.pointAt(t, _clipPoint);
    return cut.clips(
      _clipOrigin.translated(_clipPoint.x, _clipPoint.y, _clipPoint.z),
    );
  }

  /// Optional spatial index, normally the render list's.
  ///
  /// Shared rather than owned: the renderer already rebuilds a tree over the
  /// same meshes every frame, and a second one would double both the memory and
  /// the rebuild cost to answer the same question.
  SceneBvh? bvh;

  /// Above this many meshes a tree is worth using.
  ///
  /// Higher than the render list's `defaultBvhThreshold` of 256, so a scene
  /// between the two culls through the tree and casts along the list. That
  /// costs nothing in answers — both paths run the same per-node tests — only
  /// in which one a cast takes.
  static const int bvhThreshold = 512;

  Float32List _spheres = Float32List(0);

  final _HitScratch _hit = _HitScratch();
  final LocalRay _localRay = LocalRay.zero();
  final Vector3 _a = Vector3.zero();
  final Vector3 _b = Vector3.zero();
  final Vector3 _c = Vector3.zero();
  final Vector2 _bary = Vector2.zero();
  final Matrix4 _inverseViewProjection = Matrix4.identity();
  final Vector3 _nearPoint = Vector3.zero();
  final Vector3 _farPoint = Vector3.zero();

  // One instance of a batch under test: its transform in the node's space,
  // that inside the node's in the scene's, the inverse that brings the ray
  // into the mesh's own space, and its normal matrix.
  final Matrix4 _instance = Matrix4.identity();
  final Matrix4 _instanceScene = Matrix4.identity();
  final Matrix4 _instanceInverse = Matrix4.identity();
  final Matrix4 _instanceNormal = Matrix4.identity();
  final Vector3 _instanceCenter = Vector3.zero();
  final LocalRay _nodeRay = LocalRay.zero();

  /// Aims the ray through a point in normalized device coordinates.
  ///
  /// NDC is `x` and `y` in `[-1, 1]` with **+Y up**, and depth in `[0, 1]` as
  /// every projection in this engine produces. The ray is built by unprojecting
  /// the near and far points of that NDC column, which is the one construction
  /// that works for perspective and orthographic cameras alike — an orthographic
  /// ray does not pass through the camera's position at all.
  Raycaster setFromNdc(
    CameraNode camera,
    double ndcX,
    double ndcY, {
    required double aspect,
  }) {
    _inverseViewProjection.setFrom(camera.viewProjection(aspect));
    _inverseViewProjection.invert();

    _nearPoint.setValues(ndcX, ndcY, 0.0);
    _farPoint.setValues(ndcX, ndcY, 1.0);
    _inverseViewProjection.perspectiveTransform(_nearPoint);
    _inverseViewProjection.perspectiveTransform(_farPoint);

    ray.origin.setFrom(_nearPoint);
    ray.direction
      ..setFrom(_farPoint)
      ..sub(_nearPoint);
    ray.normalizeDirection();
    return this;
  }

  /// Aims the ray through a point in widget coordinates.
  ///
  /// [x] and [y] are measured from the top-left, the way Flutter reports a
  /// pointer position, in the same units as [width] and [height]. Keeping the
  /// conversion here rather than at the call site is worth it: the Y flip and
  /// the aspect ratio are exactly the two things that get silently reversed.
  Raycaster setFromScreen(
    CameraNode camera,
    double x,
    double y, {
    required double width,
    required double height,
  }) {
    if (width <= 0.0 || height <= 0.0) {
      throw ArgumentError(
        'Viewport must have a positive size, got '
        '${width}x$height.',
      );
    }
    return setFromNdc(
      camera,
      (x / width) * 2.0 - 1.0,
      1.0 - (y / height) * 2.0,
      aspect: width / height,
    );
  }

  /// The nearest mesh the ray hits, or null.
  ///
  /// The result is a new object, the caller's to keep: the candidates are
  /// tested in a scratch of this caster's, and only the nearest is copied
  /// out.
  HitResult? intersectScene(
    Scene scene, {
    int layerMask = RenderLayers.all,
    bool visibleOnly = true,
  }) {
    _hit._reset();
    _clipOrigin = scene.origin;
    var best = maxDistance;

    final meshes = scene.meshes;

    /// One candidate, whichever way it arrived.
    ///
    /// The tree may only skip meshes the ray provably misses, so everything it
    /// does produce runs the same tests the linear pass would — which is what
    /// keeps the two paths returning the same hit.
    void consider(MeshNode node) {
      if (visibleOnly && !node.isVisibleInHierarchy) return;
      if ((node.layerMask & layerMask) == 0) return;
      if (node.mesh.indexCount == 0) return;

      // The same cheap rejection culling uses, against the same cached sphere.
      final sphereDistance = raySphere(
        ray,
        node.sceneBoundsCenter,
        node.sceneBoundsRadius,
      );
      if (sphereDistance == noHit || sphereDistance > best) return;

      if (_intersectNode(node, best)) best = _hit.distance;
    }

    final tree = bvh;
    if (tree != null && meshes.length >= bvhThreshold) {
      _spheres = ensureSphereCapacity(_spheres, meshes.length);
      tree.refresh(_spheres, meshes.length, packSceneSpheres(meshes, _spheres));
      // maxDistance, not `best`: the closure narrows `best` as it goes, but the
      // traversal order is not front-to-back, so a node rejected on a stale
      // bound could be the nearest hit.
      tree.queryRay(
        ray,
        (index) => consider(meshes[index]),
        maxDistance: maxDistance,
      );
    } else {
      for (var i = 0; i < meshes.length; i++) {
        consider(meshes[i]);
      }
    }

    return _hit.node == null ? null : _hit._result(scene.origin);
  }
}

/// A ray in the world: an origin in double precision and a unit direction —
/// decision 2 and 3 of the API review (`Ray` collided with vector_math's;
/// the float32 ray of the geometry library is `LocalRay`).
///
/// What a pick, a line of sight or a projectile is described in when it may
/// start kilometres from the origin. A [Raycaster] works in its scene's own
/// space; [Raycaster.setFromWorld] and [Raycaster.worldRayIn] cross over.
final class WorldRay {
  /// A ray from [origin] along [direction], which is normalised (a zero
  /// direction stays zero).
  WorldRay(this.origin, Vector3 direction)
    : direction = direction.length2 > 0.0
          ? direction.normalized()
          : direction.clone();

  /// Where the ray starts.
  final WorldPosition origin;

  /// Which way it goes: unit length, float32.
  final Vector3 direction;

  /// The point [distance] metres along the ray.
  WorldPosition at(double distance) => origin.translated(
    direction.x * distance,
    direction.y * distance,
    direction.z * distance,
  );

  /// This ray relative to [from], as the geometry library's float32 ray.
  LocalRay relativeTo(WorldPosition from) {
    final d = origin.relativeTo(from);
    return LocalRay(Vector3(d.x, d.y, d.z), direction);
  }

  @override
  bool operator ==(Object other) =>
      other is WorldRay &&
      other.origin == origin &&
      other.direction == direction;

  @override
  int get hashCode =>
      Object.hash(origin, direction.x, direction.y, direction.z);

  @override
  String toString() => 'WorldRay($origin -> $direction)';
}
