/// Ways between floors that a level puts there by hand: a ladder up a wall,
/// a door the bake saw closed, a teleporter.
///
/// ## Written in the level, placed by the bake
///
/// A level holds a link as an entity of type `nav_link`: its `at` is where
/// a body gets on, its `to` where it gets off, both [WorldPosition]s in
/// doubles as every place in a level is. The bake takes each end into the
/// mesh's own space — float32, relative to the level's origin, the frame
/// its brushes are rasterised in — and onto the polygon under it, or the
/// nearest within a body's reach of it when the end is on a floor's eroded
/// rim, where the foot of a ladder usually is. An end with no polygon near
/// it leaves its link out, and the mesh says which in
/// [NavMesh.unplacedLinks], rather than baking a way to nowhere.
///
/// ## Not filtered by a body's reach
///
/// A jump is a fact about a body, and a route filters jumps by the reach of
/// the one asking. An authored link is a fact about the level: whoever comes
/// to the foot of the ladder may climb it. What crossing it costs is the
/// level's to say ([NavLinkDef.cost]); by default the straight line between
/// its ends, as a jump's flight is priced.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Severity, WorldPosition, WorldPositionVector;
import 'package:vector_math/vector_math.dart';

import '../../level/entity_kind.dart';
import '../../level/level.dart';
import '../../level/level_issue.dart';
import 'mesh_links.dart';

/// A way between two places the walk does not join, put there by hand.
final class NavLinkDef {
  /// A link a body gets on at [start] and off at [end], called [kind], both
  /// ways unless [bidirectional] is false, priced at its length unless
  /// [cost] says otherwise.
  const NavLinkDef({
    required this.start,
    required this.end,
    this.kind = 'link',
    this.bidirectional = true,
    this.cost,
  });

  /// The type a level's entity has to be read as one: `nav_link`.
  static const String entityType = 'nav_link';

  /// The link [entity] describes, or null when it is not a `nav_link` or
  /// has no `to`.
  ///
  /// `at` is [start]; the properties are `to` (three numbers, [end]),
  /// `kind` (text, `link` when absent), `bidirectional` (false for a link
  /// climbed from [start] to [end] only) and `cost` (metres of walking).
  static NavLinkDef? fromEntity(EntityDef entity) {
    if (entity.type != entityType) return null;
    final to = entity.properties['to'];
    if (to is! List || to.length < 3 || to.take(3).any((v) => v is! num)) {
      return null;
    }
    final kind = entity.properties['kind'];
    return NavLinkDef(
      start: entity.position,
      end: WorldPosition(
        (to[0] as num).toDouble(),
        (to[1] as num).toDouble(),
        (to[2] as num).toDouble(),
      ),
      kind: kind is String && kind.isNotEmpty ? kind : 'link',
      bidirectional: entity.properties['bidirectional'] != false,
      cost: entity.number('cost'),
    );
  }

  /// Every link [level]'s entities describe, in the entities' order.
  static List<NavLinkDef> inLevel(Level level) => <NavLinkDef>[
    for (final entity in level.entities) ?fromEntity(entity),
  ];

  /// Where a body gets on.
  final WorldPosition start;

  /// Where a body gets off.
  final WorldPosition end;

  /// What it is, for the body that reaches it: `ladder`, `door`. Never
  /// empty.
  final String kind;

  /// Whether a body may take it from [end] back to [start] as well.
  final bool bidirectional;

  /// What crossing it costs a route, in metres of walking; null for the
  /// straight line between its ends.
  final double? cost;

  @override
  bool operator ==(Object other) =>
      other is NavLinkDef &&
      other.start == start &&
      other.end == end &&
      other.kind == kind &&
      other.bidirectional == bidirectional &&
      other.cost == cost;

  @override
  int get hashCode => Object.hash(start, end, kind, bidirectional, cost);

  @override
  String toString() =>
      'NavLinkDef($kind $start ${bidirectional ? '<->' : '->'} $end)';
}

/// The `nav_link` kind: pure data, read by the bake, checked here.
final class NavLinkKind extends EntityKind {
  /// The `nav_link` kind.
  const NavLinkKind() : super(NavLinkDef.entityType);

  @override
  void validate(EntityCheck check) {
    final entity = check.entity;
    void refuse(String message) => check.out.add(
      LevelIssue(Severity.error, message, where: check.scope.describe(entity)),
    );
    final to = entity.properties['to'];
    if (to is! List || to.length < 3 || to.take(3).any((v) => v is! num)) {
      refuse('has no "to", three numbers saying where a body gets off');
    }
    final cost = entity.properties['cost'];
    if (cost != null && (cost is! num || cost < 0)) {
      refuse('has a cost of $cost; a link is priced in metres, nought or more');
    }
  }
}

/// [defs] placed on a mesh: each end found on the polygon [polygonAt] puts
/// it on, or the one [nearest] finds within reach, the ends in the mesh's
/// space. The links in order, a two-way def's back link straight after it;
/// the defs that found no polygon for an end into [unplaced].
List<NavMeshLink> placeOffMeshLinks(
  Iterable<NavLinkDef> defs, {
  required int Function(Vector3 at) polygonAt,
  required int Function(Vector3 at, Vector3 out) nearest,
  required List<NavLinkDef> unplaced,
}) {
  final links = <NavMeshLink>[];
  for (final def in defs) {
    final start = def.start.toVector3Relative(WorldPosition.origin);
    final end = def.end.toVector3Relative(WorldPosition.origin);
    final from = _place(start, polygonAt, nearest);
    final to = _place(end, polygonAt, nearest);
    if (from < 0 || to < 0 || from == to) {
      unplaced.add(def);
      continue;
    }
    NavMeshLink link(int a, int b, Vector3 s, Vector3 e) => NavMeshLink(
      from: a,
      to: b,
      start: s.clone(),
      end: e.clone(),
      rise: e.y - s.y,
      gap:
          (e - s
                ..y = 0.0)
              .length,
      kind: def.kind,
      cost: def.cost,
    );
    links.add(link(from, to, start, end));
    if (def.bidirectional) links.add(link(to, from, end, start));
  }
  return links;
}

/// The polygon under [at], [at] left as it is; or the nearest within reach,
/// [at] moved onto it; or −1.
int _place(
  Vector3 at,
  int Function(Vector3 at) polygonAt,
  int Function(Vector3 at, Vector3 out) nearest,
) {
  final under = polygonAt(at);
  if (under >= 0) return under;
  final onMesh = Vector3.zero();
  final near = nearest(at, onMesh);
  if (near >= 0) at.setFrom(onMesh);
  return near;
}
