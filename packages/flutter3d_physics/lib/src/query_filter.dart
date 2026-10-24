import 'collider.dart';
import 'sweep_hit.dart';

/// Which colliders a query meets: one object that each of a world's four
/// queries — `CollisionWorld.rayCast`, `sweep`, `depenetrate` and `overlap`
/// — takes as `filter:`, so a game writes its rule once (a weapon's shot,
/// a foot's floor, a ragdoll that does not hit itself) and hands the same
/// rule to all four.
///
/// **Beside each query's own parameters, not instead of them.** A query
/// given both meets what both allow: its `mask` and [mask] together, neither
/// its `ignore` nor [ignore], and only what its `allow` and [allow] both
/// accept. [triggers], when given, decides whether triggers are met; null
/// leaves it to the query, whose default its own documentation states —
/// a ray and a sweep and a depenetration meet only what blocks, an overlap
/// meets triggers too.
///
/// **A filter with an [allow] is answered in Dart.** A backend's core that
/// casts a world's rays and sweeps (`WorldRays`, `WorldSweeps`) cannot call a
/// Dart function, so a query with a predicate, or that meets triggers, is
/// walked by the world itself, as a sweep with a `ContactFilter` always was.
/// Layers and one ignored collider still go to the core.
///
/// Immutable and cheap: keep one per rule rather than building one per
/// query.
final class QueryFilter {
  /// A filter meeting the layers in [mask], every one by default, passing
  /// through [ignore], meeting triggers as [triggers] says (the query's own
  /// default when null), and asking [allow] about each candidate.
  const QueryFilter({
    this.mask = Layers.all,
    this.ignore,
    this.triggers,
    this.allow,
  });

  /// The layers met: a collider whose layer has no bit here is passed by.
  final int mask;

  /// A collider passed through: the one asking, usually.
  final Collider? ignore;

  /// Whether triggers are met, or null for the query's own default.
  final bool? triggers;

  /// Asked of each candidate the other rules let through, with the
  /// collider and the face met: for a ray, the face it hit; for a sweep, the
  /// face crossed; for a depenetration, the way it would push; an overlap
  /// has no face, and hands a zero normal. As [ContactFilter] says, the
  /// contact is scratch: read it, do not keep it.
  final ContactFilter? allow;

  @override
  String toString() =>
      'QueryFilter(mask: 0x${mask.toRadixString(16)}'
      '${ignore == null ? '' : ', ignore'}'
      '${triggers == null ? '' : ', triggers: $triggers'}'
      '${allow == null ? '' : ', allow'})';
}

/// [a] and [b] asked together: null when both are, the one given when only
/// one is. The package's own, for the queries that merge a filter's
/// predicate with their own.
ContactFilter? bothFilters(ContactFilter? a, ContactFilter? b) {
  if (a == null) return b;
  if (b == null) return a;
  return (SweptContact contact) => a(contact) && b(contact);
}
