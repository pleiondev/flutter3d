/// What a run did in each cell of a streamed level, kept while the cell is
/// unloaded and carried in the run's snapshot.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show SnapshotPart, SnapshotRestoreContext;

import 'cell_grid.dart';

/// The run's state of every cell of a streamed level, loaded or not: one
/// [SnapshotPart] that keeps what happened in a cell while it is away.
///
/// **A cell's state is a snapshot part of its own.** When a cell's contents
/// come in, the game builds a part for them (the doors it opened, the
/// crates it broke, the monsters left standing) and [attach]es it; when the
/// cell leaves, [detach] captures that part and keeps what it wrote, and
/// the next [attach] of the cell restores it into the fresh contents. A
/// walk away and back finds the cell as the run left it, not as the level
/// file has it.
///
/// **Registered once, it covers every use of a snapshot.** Added to the
/// engine's `Snapshots`, its [capture] holds the loaded cells' parts,
/// captured live, beside the kept state of the cells away, so a save, a
/// rewind, a replay's checkpoint and the double-step check see the whole
/// run whether a cell is in memory or not. [restore] puts each loaded
/// cell's state back into its part and keeps the rest for when their cells
/// come in. A loaded cell the snapshot holds nothing for is left as it is,
/// the leniency `Snapshots` has about a part a snapshot does not hold.
///
/// **Versioned like any part.** What a cell's part wrote is kept with the
/// version it wrote it at, and a part older than the state it is handed
/// is refused at [attach], naming the cell, as `Snapshots` refuses a part.
final class CellRunState extends SnapshotPart {
  /// The cells' state, under [id] in a snapshot.
  CellRunState({this.id = 'flutter3d.cells'});

  @override
  final String id;

  final Map<CellKey, SnapshotPart> _attached = <CellKey, SnapshotPart>{};
  final Map<CellKey, _Kept> _kept = <CellKey, _Kept>{};

  /// Whether [cell]'s contents are in, with a part attached.
  bool isAttached(CellKey cell) => _attached.containsKey(cell);

  /// Whether a state is kept for [cell] while it is away.
  bool holds(CellKey cell) => _kept.containsKey(cell);

  /// The cells a state is kept for, in key order.
  List<CellKey> get away => _kept.keys.toList()..sort();

  /// [cell]'s contents came in, with [part] holding their state: what was
  /// kept for the cell, if anything, is restored into [part] now.
  ///
  /// Throws a [StateError] when [cell] is attached already, or when what
  /// was kept for it was written by a newer version of its part than
  /// [part] reads (the state is kept, for a build that can read it).
  void attach(CellKey cell, SnapshotPart part) {
    if (_attached.containsKey(cell)) {
      throw StateError('Cell ${cell.name} is attached already.');
    }
    final kept = _kept[cell];
    if (kept != null) {
      _restoreInto(cell, part, kept);
      _kept.remove(cell);
    }
    _attached[cell] = part;
  }

  /// [cell]'s contents are leaving: its part is captured, the state kept
  /// for the next [attach], and the part forgotten.
  ///
  /// Throws a [StateError] for a cell that is not attached.
  void detach(CellKey cell) {
    final part = _attached.remove(cell);
    if (part == null) {
      throw StateError('Cell ${cell.name} is not attached.');
    }
    _kept[cell] = _Kept(part.version, part.capture());
  }

  void _restoreInto(CellKey cell, SnapshotPart part, _Kept kept) {
    if (kept.version > part.version) {
      throw StateError(
        'Cell ${cell.name}\'s state was written at version ${kept.version} '
        'of its part, and the part attached reads up to ${part.version}.',
      );
    }
    part.restore(SnapshotRestoreContext(kept.data, version: kept.version));
  }

  /// Every cell's state by its [CellKey.name], loaded cells captured now
  /// and the away ones as kept, in key order; null when no cell has any.
  @override
  Object? capture() {
    final cells = <CellKey>{..._attached.keys, ..._kept.keys}.toList()..sort();
    if (cells.isEmpty) return null;
    return <String, Object?>{
      for (final cell in cells)
        cell.name: switch (_attached[cell]) {
          final part? => _Kept(part.version, part.capture()).toJson(),
          null => _kept[cell]!.toJson(),
        },
    };
  }

  /// Puts back what [capture] wrote: into the part of each loaded cell it
  /// holds, and kept for the others, replacing what was kept before.
  @override
  void restore(SnapshotRestoreContext context) {
    final data = context.data;
    final written = <CellKey, _Kept>{
      if (data is Map<Object?, Object?>)
        for (final MapEntry(:key, :value) in data.entries)
          ?CellKey.tryParse('$key'): ?_Kept.fromJson(value),
    };
    _kept.clear();
    for (final MapEntry(key: cell, value: kept) in written.entries) {
      final part = _attached[cell];
      if (part == null) {
        _kept[cell] = kept;
      } else {
        _restoreInto(cell, part, kept);
      }
    }
  }

  @override
  String toString() =>
      'CellRunState(${_attached.length} attached, ${_kept.length} away)';
}

/// What a cell's part wrote, and the version it wrote it at.
final class _Kept {
  const _Kept(this.version, this.data);

  static _Kept? fromJson(Object? json) => switch (json) {
    {'version': final num version, 'data': final data} => _Kept(
      version.toInt(),
      data,
    ),
    _ => null,
  };

  final int version;
  final Object? data;

  Map<String, Object?> toJson() => <String, Object?>{
    'version': version,
    'data': data,
  };
}
