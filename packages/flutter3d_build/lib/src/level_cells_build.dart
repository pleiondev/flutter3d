/// The build step of a streamed world: a level cut along a grid and written
/// out as the files a game loads cell by cell, with the manifest that names
/// them.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_sim/flutter3d_sim.dart'
    show Level, LevelCellManifest, LevelCells, WorldCellGrid;

/// Writes [level] cut along [grid] into [into]: the shared part as
/// `<level>.json`, each cell as `<level>@<cell>.json`, and the manifest as
/// `<level>.cells.json` ([LevelCellManifest]), the ground among the cells
/// when [streamGround]. Returns the manifest.
///
/// **Every file is written whole or not at all, and the manifest last.**
/// Each goes to a temporary name beside it and is renamed into place, so a
/// game reading the folder while the step runs finds the old set or the
/// new one; and the manifest only names files already there. A cell file
/// of an earlier cut that the new manifest does not name is deleted, so a
/// folder never holds a cell the world no longer has.
///
/// Deterministic: the same level and grid write the same bytes, so a
/// build can compare its output with what is committed.
LevelCellManifest writeLevelCells(
  Level level,
  WorldCellGrid grid,
  Directory into, {
  bool streamGround = false,
}) {
  final cells = LevelCells.split(level, grid, streamGround: streamGround);
  final manifest = cells.manifest;
  into.createSync(recursive: true);
  const encoder = JsonEncoder.withIndent('  ');

  void write(String name, Object? json) {
    final target = File('${into.path}${Platform.pathSeparator}$name');
    final partial = File('${target.path}.partial')
      ..writeAsStringSync('${encoder.convert(json)}\n', flush: true);
    partial.renameSync(target.path);
  }

  write(manifest.sharedFile, cells.shared.toJson());
  final named = <String>{manifest.sharedFile, manifest.file};
  for (final MapEntry(key: cell, value: part) in cells.cells.entries) {
    final name = manifest.fileOf(cell);
    named.add(name);
    write(name, part.toJson());
  }
  final prefix = '${manifest.level}@';
  for (final entry in into.listSync()) {
    final name = entry.uri.pathSegments.last;
    if (entry is File &&
        name.startsWith(prefix) &&
        name.endsWith('.json') &&
        !named.contains(name)) {
      entry.deleteSync();
    }
  }
  write(manifest.file, manifest.toJson());
  return manifest;
}
