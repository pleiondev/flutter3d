import 'package:vector_math/vector_math.dart' show Vector3;

import '../scene/mesh_node.dart';
import '../scene/scene_node.dart';
import 'contributor_registry.dart';

/// What `Renderer.pick` is asked: a point of the frame.
///
/// **The question grows by fields, never by a second method.** A minor adds
/// what a pick may ask (a radius, a layer mask, a wish for depth) as optional
/// fields here, and what it reports about a mesh (an instance, a depth, a
/// world position) as fields of [PickResult]; what a contributor drew there
/// comes back in [contributors]. A caller written against 1.0 asks and reads
/// the same way.
final class PickRequest {
  /// A question about the point [u], [v] of the frame; [contributors], when
  /// given, is asked to hold what the contributors drew there as well.
  const PickRequest(this.u, this.v, {this.contributors});

  /// Where across the frame, as a 0..1 fraction of its width from the left.
  /// A point outside 0..1 is clamped to the frame's edge.
  final double u;

  /// Where down the frame, as a 0..1 fraction of its height from the top.
  final double v;

  /// Where the frame that answers this pick puts what the scene's
  /// contributors drew under the point — a splat, a point of a cloud —
  /// or null, the default, to ask the meshes alone.
  ///
  /// **A mesh answers as a [PickResult], a contributor as a
  /// [ContributorHit], and one pick asks both.** The id pass draws meshes,
  /// so a contributor is asked instead: each active one's
  /// `PassContributor.hitTest` is handed the ray through the point, in the
  /// frame that draws the ids, and what they answer is in [contributors]
  /// before the pick's future completes. Null asks nothing of them, which
  /// costs what rc.2's pick cost.
  final ContributorHits? contributors;
}

/// What one pick found among the contributors — `PickRequest.contributors`,
/// filled by the frame that answers the pick.
///
/// **Made by the caller, filled by the engine.** A caller that wants
/// contributors hands a new one to the pick and reads it once the pick's
/// future completes:
///
/// ```dart
/// final hits = ContributorHits();
/// final mesh = await renderer.pick(PickRequest(u, v, contributors: hits));
/// final splat = hits.nearest;
/// ```
///
/// A pick abandoned by `Renderer.dispose`, or one whose frame failed, leaves
/// it as it was: [wasAnswered] says whether a frame filled it.
final class ContributorHits {
  /// An empty holder, for one pick to fill.
  ContributorHits();

  List<ContributorHit> _all = const <ContributorHit>[];
  bool _answered = false;

  /// Every contributor that answered, nearest first: by
  /// [ContributorHit.distance], with a hit that gives none after every hit
  /// that does, in drawing order. Empty before a frame answers and when
  /// nothing a contributor drew is under the point.
  List<ContributorHit> get all => _all;

  /// The first of [all], or null when it is empty.
  ContributorHit? get nearest => _all.isEmpty ? null : _all.first;

  /// Whether a frame has asked the contributors for this holder's pick. A
  /// holder handed to two picks holds the later frame's answer.
  bool get wasAnswered => _answered;

  /// Puts [hits] here, ordered as [all] says. The renderer's, called by the
  /// frame that answers the pick.
  void fill(List<ContributorHit> hits) {
    final ordered = List<ContributorHit>.of(hits);
    final drawn = <ContributorHit, int>{
      for (var i = 0; i < ordered.length; i++) ordered[i]: i,
    };
    ordered.sort((ContributorHit a, ContributorHit b) {
      final da = a.distance;
      final db = b.distance;
      if (da != null && db != null && da != db) return da.compareTo(db);
      if ((da == null) != (db == null)) return da == null ? 1 : -1;
      return drawn[a]!.compareTo(drawn[b]!);
    });
    _all = List<ContributorHit>.unmodifiable(ordered);
    _answered = true;
  }
}

/// What a [PassContributor] drew under a pick's point — its answer to
/// `PassContributor.hitTest`, gathered in `PickRequest.contributors`.
///
/// **Beside [PickResult], never inside it.** A pick result names a mesh,
/// always; what a contributor draws is not a mesh — a splat, a point of a
/// cloud, a particle — and names itself here. Fields a minor adds are
/// optional, so a contributor written against 1.0 answers the same way.
///
/// **Not occluded by meshes.** The contributor answers from the ray alone,
/// so a cloud behind a wall still answers; a caller comparing the two reads
/// [distance] against the mesh's.
final class ContributorHit {
  /// What [contributor] drew under the point: [element] of [node], at
  /// [distance] along the ray and [position] in the scene, each where the
  /// contributor can say.
  const ContributorHit(
    this.contributor, {
    this.node,
    this.element,
    this.distance,
    this.position,
  });

  /// Which contributor answered — the one registered with
  /// `renderSteps.addContributor`.
  final PassContributor contributor;

  /// The node whose content was hit, when [contributor] draws for one —
  /// a `PointCloudNode`, the node a splat cloud hangs from — or null.
  final SceneNode? node;

  /// Which of [contributor]'s elements: point `element` of a cloud's
  /// positions, splat `element` of a splat cloud. Null where the
  /// contributor has no elements to name.
  final int? element;

  /// How far along the pick's ray, in the scene's metres from the ray's
  /// origin at the camera's near plane, the hit lies; null when the
  /// contributor cannot say.
  final double? distance;

  /// Where the hit is, in scene space (float32, relative to
  /// `Scene.origin`); null when the contributor cannot say.
  final Vector3? position;

  @override
  String toString() =>
      'ContributorHit(${contributor.runtimeType}'
      '${element == null ? '' : ' element $element'}'
      '${distance == null ? '' : ' at $distance'})';
}

/// What `Renderer.pick` answers: what is drawn at the point asked.
///
/// A pick that finds nothing answers null rather than a result with no
/// node, so every result names what was hit.
final class PickResult {
  /// The answer that [node] is drawn at the point — copy [instance] of it,
  /// when it is an instanced batch.
  const PickResult(this.node, {this.instance});

  /// The mesh whose pixel is under the point. An instanced batch answers as
  /// the batch, and [instance] says which of its copies.
  final MeshNode node;

  /// Which instance of [node] is under the point, when [node] is an
  /// `InstancedMeshNode`: its index in the batch, the one
  /// `InstancedMeshNode.readTransform` takes. Null for a mesh that is not
  /// instanced.
  ///
  /// Null for a batch too in one case: when the frame's draws and their
  /// instances together need more than the id target's 16,777,215 numbers,
  /// a batch that does not fit is drawn as one id, as rc.2 drew every batch,
  /// and answers as the batch alone.
  final int? instance;
}
