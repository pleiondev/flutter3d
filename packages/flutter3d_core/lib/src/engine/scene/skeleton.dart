import 'dart:math' as math;
import 'dart:typed_data';

import 'package:vector_math/vector_math.dart';

import 'mesh_node.dart';
import 'scene_node.dart';

/// A posed skeleton: joint nodes plus the matrices that undo their bind pose.
///
/// Sits on top of [SceneNode] rather than replacing it, which is what keeps
/// skinning and animation independent of each other. A joint is an ordinary
/// node; the animation player writes its transform the way it writes any other,
/// and this reads the result. Neither feature contains a line about the other.
///
/// The matrices go into a uniform array, the same mechanism the lights use and
/// for the same reason: shaders are compiled ahead of time, so a permutation per
/// joint count is not on the table. The spike behind that decision is recorded
/// in ARCHITECTURE.md §2.
final class Skeleton {
  /// A skeleton following [joints], with one inverse bind matrix each.
  ///
  /// Throws an [ArgumentError] when the two lists differ in length or there
  /// are more joints than [maxJoints].
  Skeleton({
    required List<SceneNode> joints,
    required List<Matrix4> inverseBindMatrices,
    this.skeletonRoot,
    this.name,
  }) : joints = List.unmodifiable(joints),
       _inverseBind = List<Matrix4>.of(inverseBindMatrices) {
    if (_inverseBind.length != joints.length) {
      throw ArgumentError(
        'Skeleton "${name ?? 'unnamed'}" has ${joints.length} joints and '
        '${_inverseBind.length} inverse bind matrices.',
      );
    }
    if (joints.length > maxJoints) {
      throw ArgumentError(
        'Skeleton "${name ?? 'unnamed'}" has ${joints.length} joints; the '
        'shader holds $maxJoints. Split the mesh or raise kMaxJoints in '
        'shaders/lib/skin.glsl and rebuild the bundle.',
      );
    }
  }

  /// Joints the shader can hold. Must match `kMaxJoints` in the GLSL.
  ///
  /// 64 rather than a larger round number because the whole array is written
  /// into the per-frame host buffer on every skinned draw: at 64 bytes a matrix
  /// this is a 4 KB upload, and doubling it doubles that cost for every skinned
  /// mesh whether or not it has the joints to justify it.
  ///
  /// A getter, not a constant, so the shader may hold more in a later release
  /// without breaking code that reads it.
  static int get maxJoints => _maxJoints;
  static const int _maxJoints = 64;

  /// The skin's name from the source file, or null; used in error messages.
  final String? name;

  /// The nodes being followed, in the order the vertex attribute indexes them.
  final List<SceneNode> joints;

  /// The node the skin hangs from, when the model named one.
  final SceneNode? skeletonRoot;

  final List<Matrix4> _inverseBind;

  /// Column-major joint matrices, laid out for the uniform array.
  ///
  /// Allocated once and rewritten in place: a skinned model updates this every
  /// frame, and a fresh list per frame is exactly the allocation pattern the
  /// render list was shaped to avoid.
  final Float32List matrices = Float32List(maxJoints * 16);

  /// How many joints the skeleton follows, a count, at most [maxJoints].
  int get jointCount => joints.length;

  /// Joint [index] in its bind pose, in the skinned mesh's own space: the
  /// inverse of its inverse bind matrix. Times the mesh's world matrix, where
  /// the joint stood when the skin was bound — the rest a ragdoll takes its
  /// joints' limits from.
  Matrix4 bindPoseOf(int index) => Matrix4.inverted(_inverseBind[index]);

  /// This skeleton's inverse binds over the nodes under [root] that carry
  /// its joints' names: a garment's skin worn over a body.
  ///
  /// **A garment is exported with its own copy of the body's joints**, bound
  /// in the same rest pose, and has to follow the body's joints rather than
  /// its copy's. The bind matrices stay this skeleton's, which is what keeps
  /// the cloth where it was modelled; only the nodes change. [nameOf] says
  /// which name to look for under [root] for one of this skeleton's joints,
  /// its own name when null, for a garment whose joints carry a prefix the
  /// body's do not. The first node of [root]'s subtree with the name wins,
  /// [root] included, and a joint of a skinned mesh under [root] wins over a
  /// node that is not one: a body exported from Blender names a part
  /// parented to a bone after the bone, so its `Torso` mesh node sits under
  /// `Body` and comes before the `Torso` joint deeper down. [skeletonRoot]
  /// is matched the same way, and is null when [root] has no node of its
  /// name.
  ///
  /// Throws an [ArgumentError] naming every joint [root] has no node for;
  /// a skeleton with a hole would fold part of the garment to the origin.
  Skeleton rebound(
    SceneNode root, {
    String? Function(SceneNode joint)? nameOf,
  }) {
    final bodyJoints = <SceneNode>{};
    root.traverse((node) {
      if (node case MeshNode(skeleton: final skin?)) {
        bodyJoints.addAll(skin.joints);
      }
    });
    final byName = <String, SceneNode>{};
    // The body's joints first, then any node for a name still missing.
    for (final jointsOnly in <bool>[true, false]) {
      root.traverse((node) {
        if (node.name case final String name
            when !jointsOnly || bodyJoints.contains(node)) {
          byName.putIfAbsent(name, () => node);
        }
      });
    }
    String? wanted(SceneNode joint) =>
        nameOf == null ? joint.name : nameOf(joint);
    final missing = <String>[
      for (final joint in joints)
        if (byName[wanted(joint)] == null) wanted(joint) ?? '(unnamed)',
    ];
    if (missing.isNotEmpty) {
      throw ArgumentError(
        'Skeleton "${name ?? 'unnamed'}" cannot be rebound to '
        '"${root.name ?? 'unnamed'}": no node there is called '
        '${missing.join(', ')}.',
      );
    }
    final skeletonRoot = this.skeletonRoot;
    return Skeleton(
      joints: <SceneNode>[for (final joint in joints) byName[wanted(joint)]!],
      inverseBindMatrices: _inverseBind,
      skeletonRoot: skeletonRoot == null ? null : byName[wanted(skeletonRoot)],
      name: name,
    );
  }

  final Matrix4 _scratch = Matrix4.identity();
  final Matrix4 _measure = Matrix4.identity();

  /// One matrix reused for every joint, rather than one allocated per joint per
  /// call — `gfx-64n`. A sixty-four joint character reached by four primitives
  /// across three passes was allocating seven hundred and sixty-eight of these
  /// a frame, in a class whose own [matrices] comment says the array exists to
  /// avoid exactly that.
  final Matrix4 _joint = Matrix4.identity();

  /// The pose and the mesh transform [matrices] was last computed for.
  int _posedVersion = -1;
  final Matrix4 _posedMeshToScene = Matrix4.zero();

  int _updates = 0;

  /// How many times [update] has done the work, as against been asked to.
  ///
  /// Here because the saving is invisible otherwise: a character split across
  /// four materials looks identical whether its pose is computed once or twelve
  /// times, and a count is what a test can hold.
  int get updateCount => _updates;

  /// How far one unit of the mesh's own space reaches once it is skinned.
  ///
  /// **A skinned mesh's vertex positions are not in metres.** A rig exported
  /// from Blender routinely carries them at a hundredth of one: the size lives
  /// in the joint hierarchy, and `jointWorld * inverseBind` is what carries a
  /// vertex out into the world. So anything measured off the vertex buffer — a
  /// bounding box, a bounding radius, a reach — is a number in that small space
  /// and means nothing beside a joint position until it is brought out.
  ///
  /// Both models this repository ships are like that. The crypt's monsters are
  /// authored at a hundredth and the platformer's hero at a fortieth, so a mesh
  /// whose own radius reads 0.02 is a body that reaches half a metre off the
  /// bone.
  ///
  /// Read off the first joint, because at any one moment every joint carries
  /// the same skin-to-world scale — they differ in rotation and position, which
  /// is what a pose is, not in how big the space is.
  double get skinScale {
    if (joints.isEmpty) return 1.0;
    _measure
      ..setFrom(joints.first.sceneMatrix)
      ..multiply(_inverseBind.first);
    final storage = _measure.storage;
    return math.sqrt(
      storage[0] * storage[0] +
          storage[1] * storage[1] +
          storage[2] * storage[2],
    );
  }

  /// Recomputes [matrices] for the current pose.
  ///
  /// [meshToScene] is the scene transform of the node the skinned mesh hangs
  /// from. The glTF formula is
  ///
  /// ```
  /// jointMatrix = inverse(meshToScene) * jointWorld * inverseBind
  /// ```
  ///
  /// and every term earns its place. `inverseBind` takes a vertex from model
  /// space into the joint's local space as it was when the model was bound;
  /// `jointWorld` puts it back out into the world through wherever the joint has
  /// since moved; `inverse(meshToScene)` returns it to the mesh's own space,
  /// because the renderer is about to apply that transform again. Drop the last
  /// term and a skinned model is placed twice.
  /// **Once per skeleton per frame — `gfx-64n`.** The call is reached from mesh
  /// encoding, the pick pass and both shadow passes, once per primitive in
  /// each, so a character split across four materials recomputed and re-uploaded
  /// the same sixty-four matrices a dozen times for one pose. The guard is the
  /// pose stamp plus the mesh transform, which together are everything the
  /// result depends on; the cube shadow pass had a version of it as a set of
  /// nodes, and this is that generalised to every caller at once.
  ///
  /// Two skinned nodes sharing one skeleton at different transforms will fall
  /// through it in turn, which is correct and no worse than before.
  void update(Matrix4 meshToScene) {
    final version = poseVersion;
    if (version == _posedVersion && _posedMeshToScene == meshToScene) return;
    _posedVersion = version;
    _posedMeshToScene.setFrom(meshToScene);
    _updates++;

    _scratch.setFrom(meshToScene);
    _scratch.invert();

    for (var i = 0; i < joints.length; i++) {
      _joint
        ..setFrom(_scratch)
        ..multiply(joints[i].sceneMatrix)
        ..multiply(_inverseBind[i]);

      final storage = _joint.storage;
      final base = i * 16;
      for (var e = 0; e < 16; e++) {
        matrices[base + e] = storage[e];
      }
    }

    // Everything past the joint count stays identity, so a shader reading a
    // stale slot — a mesh whose weights name a joint the skeleton does not have
    // — leaves the vertex where it is instead of sending it to the origin.
    for (var i = joints.length; i < maxJoints; i++) {
      final base = i * 16;
      for (var e = 0; e < 16; e++) {
        matrices[base + e] = e % 5 == 0 ? 1.0 : 0.0;
      }
    }
  }

  /// World-space bounds of the posed skeleton, padded by [reach].
  ///
  /// A skinned mesh's own bounds describe its bind pose, which is a different
  /// shape from wherever the animation has put it — culling against them makes
  /// a running character vanish as it leans out of a box it left several frames
  /// ago. The joints are where the mesh actually is, and [reach] covers the
  /// distance flesh hangs off the bone.
  Aabb3 computeBounds({double reach = 0.0}) {
    if (joints.isEmpty) return Aabb3();

    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = -double.infinity,
        maxY = -double.infinity,
        maxZ = -double.infinity;

    final position = Vector3.zero();
    for (final joint in joints) {
      joint.readScenePosition(position);
      if (position.x < minX) minX = position.x;
      if (position.y < minY) minY = position.y;
      if (position.z < minZ) minZ = position.z;
      if (position.x > maxX) maxX = position.x;
      if (position.y > maxY) maxY = position.y;
      if (position.z > maxZ) maxZ = position.z;
    }

    return Aabb3.minMax(
      Vector3(minX - reach, minY - reach, minZ - reach),
      Vector3(maxX + reach, maxY + reach, maxZ + reach),
    );
  }

  /// A version stamp that changes whenever any joint moves.
  ///
  /// Lets a consumer skip the update entirely for a skeleton at rest, using the
  /// same mechanism the world matrices already use. Summed rather than hashed
  /// because the stamps are globally unique and monotonic, so a sum cannot
  /// repeat without one of them going backwards.
  int get poseVersion {
    var total = joints.length;
    for (final joint in joints) {
      total += joint.matrixVersion;
    }
    return total;
  }

  @override
  String toString() =>
      'Skeleton(${name ?? 'unnamed'}, ${joints.length} joints)';
}
