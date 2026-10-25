/// A world's cells loaded and unloaded by distance from a viewer, through
/// a `ResourceCache` and its memory budget.
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;

import '../render/memory_report.dart' show MemoryCategory;
import 'asset_load_state.dart';
import 'resource_cache.dart';

/// Keeps the cells near a viewer loaded and lets the far ones go: the
/// scheduler of a streamed world.
///
/// **Where the cells come from is the caller's.** A cell is a key [K] of
/// any type, and the streamer asks two functions about it: [cellsWithin],
/// the cells some point of which is within a radius of a position, and
/// [distanceTo], how far a position is from a cell. `flutter3d_sim`'s
/// `WorldCellGrid` has both, and its tear-offs are handed over as they are; a
/// world of hand-placed zones writes its own.
///
/// **Each [update] does three things, in this order.**
///
///  1. **Lets go of what is past [unloadRadius].** A cell that came in is
///     told to [onLeave] and its handle released, ranked by its distance so
///     the cache's budget evicts the farthest first; a load still waiting
///     for a slot is called off. Then the cache is [ResourceCache.trim]med,
///     so the budget is back under before step 3 asks whether it is.
///  2. **Re-ranks what it holds and waits for** by distance
///     ([priorityOf]), so the cache's queue starts the nearest load first
///     and its budget keeps the nearest released cell longest.
///  3. **Asks for what is within [loadRadius]**, nearest first, while the
///     budget has room for it; a cell it has no room for is [deferred] and
///     asked for on a later update, once something has gone.
///
/// **Two radii, so a cell at the edge does not flicker.** A cell comes in
/// within [loadRadius] and goes past [unloadRadius], which is at least as
/// far; a viewer pacing along one edge loads the cell once.
///
/// **Within the memory budget.** A value's size is known only when it
/// arrives, so with [expectedSize] the streamer counts what a cell will
/// cost before asking: what the budget holds, less what the cache holds
/// for nobody and would evict, plus what the loads on their way will
/// charge, plus this cell, has to fit the cell's category's limit and the
/// total. A world whose cells' sizes match their estimates stays within
/// its budget the whole walk. Without [expectedSize] it stops asking the
/// moment the budget is over (the use `MemoryBudget` names: "stop
/// streaming the moment it matters"), and the loads already running when
/// it went over still land. Either way the first cell of an empty world is
/// asked for, so a viewer never stands in nothing; and a released cell is
/// the cache's to keep or evict, the farthest first.
///
/// **Where each cell stands** is [stateOf], an [AssetLoadState] read from
/// the cache, `uploaded` for a cell that came in. A failed cell is said
/// once through the cache's `onIssue` and listed in [failed]; it is not
/// asked for again until it has gone past [unloadRadius] and come back.
///
/// **Not on the simulation's clock.** Cells come in when their loads land,
/// which no replay can repeat; a deterministic game applies [onEnter] at a
/// step it journals, and keeps a cell's run across an unload by its
/// snapshot (`flutter3d_sim`'s `CellRunState`).
final class CellStreamer<K, V> {
  /// A streamer of [cache]'s cells near a viewer, found by [cellsWithin]
  /// and measured by [distanceTo]: asked for within [loadRadius] metres,
  /// let go past [unloadRadius] ([loadRadius] when not given).
  ///
  /// Throws an [ArgumentError] for a radius that is negative or not
  /// finite, or an [unloadRadius] inside [loadRadius].
  CellStreamer({
    required this.cache,
    required this.cellsWithin,
    required this.distanceTo,
    required this.loadRadius,
    double? unloadRadius,
    this.priorityOf = priorityByDistance,
    this.expectedSize,
    this.onEnter,
    this.onLeave,
  }) : unloadRadius = unloadRadius ?? loadRadius {
    if (!(loadRadius >= 0) || !loadRadius.isFinite) {
      throw ArgumentError.value(loadRadius, 'loadRadius', 'not a distance');
    }
    if (!(this.unloadRadius >= loadRadius) || !this.unloadRadius.isFinite) {
      throw ArgumentError.value(
        unloadRadius,
        'unloadRadius',
        'a cell is let go no nearer than it is asked for ($loadRadius m)',
      );
    }
  }

  /// The cache the cells load through; its budget, queue and load states
  /// are the streamer's.
  final ResourceCache<K, V> cache;

  /// The cells some point of which is within a radius of a position.
  final Iterable<K> Function(WorldPosition center, double radius) cellsWithin;

  /// How far a position is from the nearest point of a cell, in metres.
  final double Function(K cell, WorldPosition from) distanceTo;

  /// How near a cell has to be to be asked for, in metres.
  final double loadRadius;

  /// How far a cell has to be to be let go, in metres; at least
  /// [loadRadius].
  final double unloadRadius;

  /// How much a cell at a distance is wanted: the rank its load waits at
  /// and its value is evicted by. [priorityByDistance] by default.
  final ResourcePriority Function(double distance) priorityOf;

  /// What a cell's value will be charged when it arrives, in bytes, as
  /// near as the world can say before loading it (a cell's file size, the
  /// count of what stands in it); null asks only whether the budget is
  /// over. See "Within the memory budget" above.
  final int Function(K cell)? expectedSize;

  /// Told when a cell's value is in and the cell still wanted, with
  /// [CellChangeReason.entered]: where a game adds what stands in it.
  final void Function(CellChange<K, V> change)? onEnter;

  /// Told when a cell that came in is let go, before its handle is
  /// released, so its value is still whole: where a game takes what stands
  /// in it out and keeps its state.
  ///
  /// [CellChange.reason] says why: [CellChangeReason.outOfRange] for a cell
  /// the viewer walked away from, [CellChangeReason.disposed] for every
  /// cell [dispose] lets go, which a game tearing the world down need not
  /// keep the state of.
  final void Function(CellChange<K, V> change)? onLeave;

  /// [ResourcePriority.visible] for a cell the viewer is in, one rank less
  /// for each metre farther: nearer is wanted more, and every cell in
  /// reach above [ResourcePriority.normal] for the first hundred metres.
  static ResourcePriority priorityByDistance(double distance) =>
      ResourcePriority(ResourcePriority.visible.rank - distance.ceil());

  final Map<K, ResourceRequest<K, V>> _asked = <K, ResourceRequest<K, V>>{};
  final Map<K, ResourceHandle<V>> _held = <K, ResourceHandle<V>>{};
  final Set<K> _failed = <K>{};
  List<K> _deferred = <K>[];
  WorldPosition? _viewer;
  bool _disposed = false;

  /// Where the last [update] put the viewer, or null before the first.
  WorldPosition? get viewer => _viewer;

  /// The cells that came in and have not been let go.
  Iterable<K> get entered => _held.keys;

  /// Whether [cell] came in and has not been let go.
  bool isEntered(K cell) => _held.containsKey(cell);

  /// [cell]'s value while it is [entered], or null.
  V? valueOf(K cell) => _held[cell]?.value;

  /// Whether [cell] is asked for or in: within reach at the last [update].
  bool isWanted(K cell) => _held.containsKey(cell) || _asked.containsKey(cell);

  /// The cells within [loadRadius] at the last [update] that were not
  /// asked for because the budget was over, nearest first.
  List<K> get deferred => List<K>.unmodifiable(_deferred);

  /// The cells whose load failed, not asked for again until they have gone
  /// out of reach and come back.
  List<K> get failed => List<K>.unmodifiable(_failed);

  /// Where [cell] stands: [AssetLoadState.uploaded] once it came in, the
  /// cache's state while it loads or after it was let go and is still
  /// cached, null when the cache holds nothing for it.
  AssetLoadState? stateOf(K cell) => _held.containsKey(cell)
      ? AssetLoadState.uploaded
      : cache.loadStateOf(cell);

  /// Moves the viewer to [viewer]: lets go of the cells past
  /// [unloadRadius], re-ranks the rest and asks for those within
  /// [loadRadius] the budget has room for.
  ///
  /// Throws a [StateError] after [dispose].
  void update(WorldPosition viewer) {
    if (_disposed) throw StateError('CellStreamer used after dispose.');
    _viewer = viewer;

    final leaving = <K>[
      for (final cell in _held.keys)
        if (distanceTo(cell, viewer) > unloadRadius) cell,
    ];
    for (final cell in leaving) {
      _leave(cell, viewer, CellChangeReason.outOfRange);
    }
    final calledOff = <K>[
      for (final cell in _asked.keys)
        if (distanceTo(cell, viewer) > unloadRadius) cell,
    ];
    for (final cell in calledOff) {
      _asked.remove(cell)!.cancel();
    }
    _failed.removeWhere((K cell) => distanceTo(cell, viewer) > unloadRadius);
    if (leaving.isNotEmpty) cache.trim();

    for (final MapEntry(key: cell, value: handle) in _held.entries) {
      handle.priority = priorityOf(distanceTo(cell, viewer));
    }
    for (final MapEntry(key: cell, value: request) in _asked.entries) {
      request.priority = priorityOf(distanceTo(cell, viewer));
    }

    final reach =
        <(double, int, K)>[
          for (final (index, cell) in cellsWithin(viewer, loadRadius).indexed)
            if (!isWanted(cell) && !_failed.contains(cell))
              (distanceTo(cell, viewer), index, cell),
        ]..sort((a, b) {
          final nearer = a.$1.compareTo(b.$1);
          return nearer != 0 ? nearer : a.$2.compareTo(b.$2);
        });
    final expected = expectedSize;
    // What the loads asked for and not yet arrived will charge, by
    // category; a value that has arrived is in the budget already.
    final pending = <MemoryCategory, int>{};
    if (expected != null) {
      for (final cell in _asked.keys) {
        if (cache.isLoaded(cell)) continue;
        final category = cache.categoryOf(cell);
        pending[category] = (pending[category] ?? 0) + expected(cell);
      }
    }
    final deferred = <K>[];
    for (final (distance, _, cell) in reach) {
      if (distance > loadRadius) continue;
      if (_fits(cell, pending)) {
        if (expected != null) {
          final category = cache.categoryOf(cell);
          pending[category] = (pending[category] ?? 0) + expected(cell);
        }
        _ask(cell, distance);
      } else {
        deferred.add(cell);
      }
    }
    _deferred = deferred;
  }

  /// Whether [cell] may be asked for now, with [pending] bytes on their
  /// way: by [expectedSize] against the budget less what the cache could
  /// evict, or without it, whether the budget is under. The first cell of
  /// an empty world always may.
  bool _fits(K cell, Map<MemoryCategory, int> pending) {
    final budget = cache.budget;
    if (budget == null || (_held.isEmpty && _asked.isEmpty)) return true;
    final category = cache.categoryOf(cell);
    final expected = expectedSize;
    if (expected == null) return !budget.isOverFor(category);
    final size = expected(cell);
    bool within(int? limit, int used, int free, int coming) =>
        limit == null || used - free + coming + size <= limit;
    return within(
          budget.limitOf(category),
          budget.usedOf(category),
          cache.unheldBytes(category: category),
          pending[category] ?? 0,
        ) &&
        within(
          budget.total,
          budget.used,
          cache.unheldBytes(),
          pending.values.fold(0, (int all, int bytes) => all + bytes),
        );
  }

  void _ask(K cell, double distance) {
    final request = cache.request(cell, priority: priorityOf(distance));
    _asked[cell] = request;
    request.handle.then(
      (ResourceHandle<V> handle) {
        // Handed over a moment before it was called off, which a cancel
        // then cannot undo: let go of it here, so nobody holds it.
        if (!identical(_asked[cell], request)) {
          handle
            ..priority = priorityOf(distanceTo(cell, _viewer!))
            ..release();
          if (!_disposed) cache.trim();
          return;
        }
        _asked.remove(cell);
        _held[cell] = handle;
        final viewer = _viewer!;
        onEnter?.call(
          CellChange<K, V>(
            cell: cell,
            value: handle.value,
            viewer: viewer,
            reason: CellChangeReason.entered,
            distance: distanceTo(cell, viewer),
          ),
        );
      },
      onError: (Object _, StackTrace _) {
        // Called off: already forgotten. Failed: said through the cache's
        // `onIssue`, and remembered so it is not asked for every update.
        if (identical(_asked[cell], request)) {
          _asked.remove(cell);
          _failed.add(cell);
        }
      },
    );
  }

  void _leave(K cell, WorldPosition viewer, CellChangeReason reason) {
    final handle = _held.remove(cell)!;
    final distance = distanceTo(cell, viewer);
    onLeave?.call(
      CellChange<K, V>(
        cell: cell,
        value: handle.value,
        viewer: viewer,
        reason: reason,
        distance: distance,
      ),
    );
    handle
      ..priority = priorityOf(distance)
      ..release();
  }

  /// Lets go of every cell, telling [onLeave] of each that came in, and
  /// calls off every load still waiting. The streamer is not used after.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final viewer = _viewer ?? WorldPosition.origin;
    for (final cell in _held.keys.toList()) {
      _leave(cell, viewer, CellChangeReason.disposed);
    }
    for (final request in _asked.values) {
      request.cancel();
    }
    _asked.clear();
    _deferred = <K>[];
    cache.trim();
  }

  @override
  String toString() =>
      'CellStreamer(${_held.length} in, ${_asked.length} loading, '
      '${_deferred.length} deferred)';
}

/// One cell coming in or going, as [CellStreamer.onEnter] and
/// [CellStreamer.onLeave] are told it.
///
/// **A value, not positional parameters**, so a minor adds what a change
/// carries (the step a deterministic game journals it at, the budget that
/// pushed a cell out) as fields of this class, and a callback written
/// against 1.0 reads the same fields it did.
final class CellChange<K, V> {
  /// [cell], whose value is [value], coming in or going for [reason] with
  /// the viewer at [viewer], [distance] metres from it.
  const CellChange({
    required this.cell,
    required this.value,
    required this.viewer,
    required this.reason,
    required this.distance,
  });

  /// The cell.
  final K cell;

  /// The cell's value, whole: just arrived, or not yet released.
  final V value;

  /// Where the viewer stood: the last [CellStreamer.update]'s position, or
  /// [WorldPosition.origin] for a streamer disposed before its first.
  final WorldPosition viewer;

  /// Why the cell came in or went.
  final CellChangeReason reason;

  /// How far [viewer] is from the nearest point of the cell, in metres.
  final double distance;

  @override
  String toString() =>
      'CellChange($cell, ${reason.name}, ${distance.toStringAsFixed(1)} m)';
}

/// Why a cell came in or went: an open set, so a later version may name
/// more (a cell pushed out by the budget), and a `switch` over it keeps a
/// default.
final class CellChangeReason {
  const CellChangeReason._(this.name);

  /// Its value arrived and the cell is still wanted.
  static const CellChangeReason entered = CellChangeReason._('entered');

  /// The viewer went farther than [CellStreamer.unloadRadius] from it.
  static const CellChangeReason outOfRange = CellChangeReason._('outOfRange');

  /// [CellStreamer.dispose] let go of every cell: the world is torn down,
  /// not walked away from.
  static const CellChangeReason disposed = CellChangeReason._('disposed');

  /// Every value this version names, in declaration order.
  static const List<CellChangeReason> values = <CellChangeReason>[
    entered,
    outOfRange,
    disposed,
  ];

  /// The value called [name], or null for one this version does not know.
  static CellChangeReason? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// What a log calls it.
  final String name;

  @override
  String toString() => 'CellChangeReason.$name';
}
