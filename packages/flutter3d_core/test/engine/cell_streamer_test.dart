// Cells loaded and unloaded by distance through a ResourceCache: asked
// for nearest first, released past a wider radius, evicted by the memory
// budget farthest first, and never asked for while the budget is over.
//
// Mutation: release at the load radius instead of the unload radius and
// the cell at the edge flickers in and out; drop `trim` after a release and
// a walk carries every cell it passed until the next load lands; ask for
// cells in any order and the far cell takes the one slot first.
import 'dart:async';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show WorldPosition;
import 'package:test/test.dart';

/// Cells of 10 m along X: cell `i` covers `[10i, 10i + 10)`.
double _distance(int cell, WorldPosition from) {
  final low = cell * 10.0;
  if (from.x < low) return low - from.x;
  if (from.x > low + 10) return from.x - low - 10;
  return 0;
}

List<int> _within(WorldPosition center, double radius) => <int>[
  for (
    var i = ((center.x - radius) / 10).floor();
    i <= ((center.x + radius) / 10).floor();
    i++
  )
    if (_distance(i, center) <= radius) i,
]..sort((a, b) => _distance(a, center).compareTo(_distance(b, center)));

WorldPosition _at(double x) => WorldPosition(x, 0, 0);

/// Lets every load and handle that has finished be handed over.
Future<void> _settle() => Future<void>.delayed(Duration.zero);

void main() {
  test('a walk loads and unloads its cells within the memory budget', () async {
    final budget = MemoryBudget(total: 700);
    final loaded = <int>[];
    final disposed = <int>[];
    final cache = ResourceCache<int, int>(
      load: (int cell) async {
        loaded.add(cell);
        return cell;
      },
      dispose: disposed.add,
      budget: budget,
      sizeOf: (_) => 100,
      categoryOf: (_) => MemoryCategory.meshes,
    );
    final entered = <int>[];
    final left = <int>[];
    final streamer = CellStreamer<int, int>(
      cache: cache,
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 15,
      unloadRadius: 25,
      onEnter: (CellChange<int, int> change) => entered.add(change.cell),
      onLeave: (CellChange<int, int> change) => left.add(change.cell),
    );
    for (var x = 0.0; x <= 300; x += 5) {
      streamer.update(_at(x));
      await _settle();
      expect(budget.used, lessThanOrEqualTo(700), reason: 'at $x m');
      final under = (x / 10).floor();
      expect(streamer.entered, contains(under), reason: 'at $x m');
      for (final cell in streamer.entered) {
        expect(_distance(cell, _at(x)), lessThanOrEqualTo(25));
      }
    }
    // Every cell along the way came in once and, but the last few, left
    // once; 27 to 31 are still within 25 m of the end.
    expect(entered.toSet(), <int>{for (var i = -2; i <= 31; i++) i});
    expect(entered, hasLength(34));
    expect(left.toSet(), <int>{for (var i = -2; i < 27; i++) i});
    expect(left, hasLength(29));
    // Cells far behind went from the cache too, the first walked away from
    // first.
    expect(disposed, isNotEmpty);
    expect(disposed.first, -2);
    expect(disposed, orderedEquals(List<int>.of(disposed)..sort()));
    expect(cache.length, lessThanOrEqualTo(7));
  });

  test(
    'a cell between the radii stays; past the outer one it leaves',
    () async {
      final cache = ResourceCache<int, int>(load: (int cell) async => cell);
      final streamer = CellStreamer<int, int>(
        cache: cache,
        cellsWithin: _within,
        distanceTo: _distance,
        loadRadius: 4,
        unloadRadius: 15,
      );
      streamer.update(_at(5));
      await _settle();
      expect(streamer.entered, <int>[0]);
      streamer.update(_at(18));
      await _settle();
      expect(streamer.entered.toSet(), <int>{0, 1, 2});
      streamer.update(_at(26));
      await _settle();
      expect(streamer.entered.toSet(), <int>{1, 2, 3});
      expect(
        streamer.stateOf(0),
        AssetLoadState.uploaded,
        reason: 'released but still cached: nothing evicts it',
      );
      expect(streamer.isEntered(0), isFalse);
    },
  );

  test(
    'the nearest cell takes the slot; one walked away from is called off',
    () async {
      final pending = <int, Completer<int>>{};
      final cache = ResourceCache<int, int>(
        load: (int cell) => (pending[cell] = Completer<int>()).future,
        maxConcurrentLoads: 1,
      );
      final streamer = CellStreamer<int, int>(
        cache: cache,
        cellsWithin: _within,
        distanceTo: _distance,
        loadRadius: 12,
      );
      streamer.update(_at(15));
      expect(pending.keys, <int>[1]);
      expect(streamer.stateOf(0), AssetLoadState.queued);
      expect(streamer.stateOf(2), AssetLoadState.queued);
      // Walked west: cell 2 is out of reach before its load began.
      streamer.update(_at(5));
      expect(cache.loadStateOf(2), isNull);
      pending[1]!.complete(1);
      await _settle();
      expect(pending.keys, <int>[1, 0]);
      expect(streamer.isWanted(2), isFalse);
    },
  );

  test('while the budget is over, no further cell is asked for', () async {
    final budget = MemoryBudget(total: 150);
    final cache = ResourceCache<int, int>(
      load: (int cell) async => cell,
      budget: budget,
      sizeOf: (_) => 100,
    );
    final streamer = CellStreamer<int, int>(
      cache: cache,
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 0,
      unloadRadius: 30,
    );
    streamer.update(_at(5));
    await _settle();
    streamer.update(_at(15));
    await _settle();
    expect(budget.isOver(), isTrue);
    streamer.update(_at(25));
    await _settle();
    expect(streamer.entered.toSet(), <int>{0, 1});
    expect(streamer.deferred, <int>[2]);
    expect(streamer.stateOf(2), isNull);
    // Walking on lets cell 0 go, the budget trims it, and cell 4 comes in;
    // cell 1 is within 30 m of 45 m and stays.
    streamer.update(_at(45));
    await _settle();
    expect(cache.contains(0), isFalse);
    expect(streamer.entered.toSet(), <int>{1, 4});
  });

  test('with an expected size, the loads on their way count too', () async {
    ResourceCache<int, int> cacheOver(MemoryBudget budget) =>
        ResourceCache<int, int>(
          load: (int cell) async => cell,
          budget: budget,
          sizeOf: (_) => 100,
        );
    final budget = MemoryBudget(total: 250);
    final streamer = CellStreamer<int, int>(
      cache: cacheOver(budget),
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 15,
      expectedSize: (_) => 100,
    );
    streamer.update(_at(5));
    await _settle();
    expect(budget.used, 200);
    expect(streamer.entered.toSet(), <int>{0, -1});
    expect(streamer.deferred, <int>[1, 2]);

    // Asked only whether the budget is over, all four go out at once.
    final blind = MemoryBudget(total: 250);
    CellStreamer<int, int>(
      cache: cacheOver(blind),
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 15,
    ).update(_at(5));
    await _settle();
    expect(blind.used, 400);
  });

  test('a failed cell is not asked for again until it comes back', () async {
    var tries = 0;
    final cache = ResourceCache<int, int>(
      load: (int cell) async {
        if (cell == 0) tries++;
        throw StateError('no cell $cell');
      },
    );
    final streamer = CellStreamer<int, int>(
      cache: cache,
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 0,
    );
    streamer.update(_at(5));
    await _settle();
    streamer.update(_at(6));
    await _settle();
    expect(tries, 1);
    expect(streamer.failed, <int>[0]);
    streamer.update(_at(30));
    streamer.update(_at(5));
    await _settle();
    expect(tries, 2);
  });

  test('dispose leaves every cell and calls off every load', () async {
    final pending = Completer<int>();
    final cache = ResourceCache<int, int>(
      load: (int cell) async => cell == 1 ? pending.future : cell,
    );
    final left = <int>[];
    final streamer = CellStreamer<int, int>(
      cache: cache,
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 5,
      onLeave: (CellChange<int, int> change) => left.add(change.cell),
    );
    streamer.update(_at(8));
    await _settle();
    streamer.dispose();
    expect(left, <int>[0]);
    expect(cache.referenceCount(0), 0);
    expect(cache.referenceCount(1), 0);
    expect(() => streamer.update(_at(8)), throwsStateError);
  });

  test('a change says why: entered, walked away from, or torn down', () async {
    final cache = ResourceCache<int, int>(load: (int cell) async => cell * 7);
    final changes = <CellChange<int, int>>[];
    final streamer = CellStreamer<int, int>(
      cache: cache,
      cellsWithin: _within,
      distanceTo: _distance,
      loadRadius: 0,
      onEnter: changes.add,
      onLeave: changes.add,
    );
    streamer.update(_at(5));
    await _settle();
    streamer.update(_at(25));
    await _settle();
    streamer.dispose();
    String line(CellChange<int, int> change) =>
        '${change.reason.name} ${change.cell}=${change.value} '
        'at ${change.viewer.x} ${change.distance}';
    expect(changes.map(line), <String>[
      'entered 0=0 at 5.0 0.0',
      'outOfRange 0=0 at 25.0 15.0',
      'entered 2=14 at 25.0 0.0',
      'disposed 2=14 at 25.0 0.0',
    ]);
    expect(CellChangeReason.byName('outOfRange'), CellChangeReason.outOfRange);
    expect(CellChangeReason.byName('evicted'), isNull);
  });

  test('refuses an unload radius inside the load radius', () {
    expect(
      () => CellStreamer<int, int>(
        cache: ResourceCache<int, int>(load: (int c) async => c),
        cellsWithin: _within,
        distanceTo: _distance,
        loadRadius: 10,
        unloadRadius: 5,
      ),
      throwsArgumentError,
    );
  });

  group('ResourceCache.trim', () {
    test('evicts what nobody holds while the budget is over', () async {
      final budget = MemoryBudget(total: 150);
      final disposed = <String>[];
      final cache = ResourceCache<String, int>(
        load: (String key) async => key.length,
        dispose: (int value) => disposed.add('$value'),
        budget: budget,
        sizeOf: (_) => 100,
      );
      final a = await cache.acquire('a');
      final bb = await cache.acquire('bb');
      expect(budget.isOver(), isTrue);
      bb.release();
      expect(cache.trim(), 1);
      expect(disposed, <String>['2']);
      expect(budget.isOver(), isFalse);
      expect(cache.trim(), 0);
      a.release();
    });
  });
}
