/// The sandbox as a streamed world: its edits and its ground cut along a
/// grid of cells into one document per cell, the way a world too big to
/// hold is kept, and read back a cell at a time.
///
/// **The same files `writeLevelCells` writes.** The world becomes a `Level`
/// — the ground as a heightfield of the surface each column stands to, each
/// edit an entity where its block is, the body an entity of its own — cut by
/// `LevelCells.split` with the ground streamed, and written through the
/// game's `Storage` as `sandbox.json`, `sandbox@<cell>.json` and the
/// manifest `sandbox.cells.json`, byte for byte what the build step writes
/// into a folder (`test/world_cells_test.dart` holds the two equal). Kept
/// beside the save, not instead of it: the save is the one the game opens.
///
/// **Read back near or whole.** [SandboxCells.near] loads only the cells
/// within a radius of a point, each with its tile of ground and the edits
/// standing in it, as a streamer would; [SandboxCells.snapshot] loads them
/// all and gives back the save they were cut from.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart' show Storage;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show
        CellKey,
        EntityDef,
        Heightfield,
        Level,
        LevelCellManifest,
        LevelCells,
        Snapshot,
        SnapshotFields,
        WorldCellGrid;
import 'package:flutter3d_voxel/flutter3d_voxel.dart';

/// The level the world is written as, and the prefix of every file.
const String sandboxCellsLevel = 'sandbox';

/// How wide a cell is, in metres: a chunk's width, so the world of four
/// chunks by four is sixteen cells.
const double sandboxCellSize = 16.0;

/// The grid the world is cut along.
final WorldCellGrid sandboxCellGrid = WorldCellGrid(sandboxCellSize);

/// The key in the shared level's document the world's size and terrain go
/// under: this game's own, by its package name.
const String worldKey = 'flutter3d_demo_sandbox.world';

/// An edit's entity type: a block put where the terrain had another, or
/// dug out where it had one ([Voxels.empty]).
const String editType = 'flutter3d_demo_sandbox.edit';

/// The body's entity type.
const String bodyType = 'flutter3d_demo_sandbox.body';

/// The world [snapshot] holds (`SandboxRun.snapshot`), as a level: the
/// ground a heightfield sampled at every corner of a column, at the height
/// of the top of its highest block; every edit an entity at its block's
/// middle, the block it leaves in its properties; the body where it stands,
/// facing its yaw, the rest of the save in its properties.
Level sandboxWorldLevel(Snapshot snapshot) {
  final data = snapshot.data;
  final worldJson = (data['world']! as Map<Object?, Object?>)
      .cast<String, Object?>();
  final world = VoxelWorld.fromJson(worldJson);
  final columns = world.sizeX + 1;
  final rows = world.sizeZ + 1;
  final heights = Float32List(columns * rows);
  for (var r = 0; r < rows; r++) {
    for (var c = 0; c < columns; c++) {
      heights[r * columns + c] = _top(
        world,
        c < world.sizeX ? c : world.sizeX - 1,
        r < world.sizeZ ? r : world.sizeZ - 1,
      ).toDouble();
    }
  }
  final body = (data['body']! as List<Object?>)
      .map((v) => (v! as num).toDouble())
      .toList();
  return Level(
    name: sandboxCellsLevel,
    heightfield: Heightfield(
      columns: columns,
      rows: rows,
      cellSize: 1.0,
      heights: heights,
    ),
    entities: <EntityDef>[
      EntityDef(
        type: bodyType,
        id: 'body',
        position: WorldPosition(body[0], body[1], body[2]),
        yaw: data.number('yaw'),
        properties: <String, Object?>{
          'pitch': data.number('pitch'),
          'slot': data.integer('slot'),
          'hour': data.number('hour'),
        },
      ),
      for (final row in (worldJson['edits'] as List<Object?>?) ?? const [])
        if (row case [final int x, final int y, final int z, final int block])
          EntityDef(
            type: editType,
            id: 'edit ${x}_${y}_$z',
            position: WorldPosition(x + 0.5, y + 0.5, z + 0.5),
            properties: <String, Object?>{'block': block},
          ),
    ],
    source: <String, Object?>{
      worldKey: <String, Object?>{
        'chunks': worldJson['chunks'],
        'terrain': worldJson['terrain'],
      },
    },
  );
}

/// The height of the top of the highest block in column ([x], [z]): nought
/// for a column dug to the bottom.
int _top(VoxelWorld world, int x, int z) {
  for (var y = world.sizeY - 1; y >= 0; y--) {
    if (world.isSolid(x, y, z)) return y + 1;
  }
  return 0;
}

/// The files [snapshot]'s world is written as, by name, in the order they
/// are written: the shared part, each cell, the manifest last.
Map<String, String> sandboxCellFiles(Snapshot snapshot) {
  final cells = LevelCells.split(
    sandboxWorldLevel(snapshot),
    sandboxCellGrid,
    streamGround: true,
  );
  final manifest = cells.manifest;
  String text(Object? json) => '${_encoder.convert(json)}\n';
  return <String, String>{
    manifest.sharedFile: text(cells.shared.toJson()),
    for (final MapEntry(key: cell, value: part) in cells.cells.entries)
      manifest.fileOf(cell): text(part.toJson()),
    manifest.file: text(manifest.toJson()),
  };
}

const JsonEncoder _encoder = JsonEncoder.withIndent('  ');

/// Writes [snapshot]'s world into [storage] as its cells, the manifest last
/// so a reader never finds one naming a file not yet there, and forgets
/// the cells an earlier write had that this one does not.
///
/// Throws what [Storage.write] throws.
Future<LevelCellManifest> writeSandboxCells(
  Snapshot snapshot,
  Storage storage,
) async {
  final files = sandboxCellFiles(snapshot);
  final manifestFile = '$sandboxCellsLevel.cells.json';
  final before = await SandboxCells.open(storage);
  for (final MapEntry(key: name, value: text) in files.entries) {
    await storage.write(name, text);
  }
  final manifest = LevelCellManifest.fromJson(
    jsonDecode(files[manifestFile]!) as Map<String, Object?>,
  );
  if (before != null) {
    for (final cell in before.manifest.cells) {
      final name = before.manifest.fileOf(cell);
      if (!files.containsKey(name)) await storage.remove(name);
    }
  }
  return manifest;
}

/// A world written as cells, read back from a [Storage] cell by cell.
final class SandboxCells {
  SandboxCells._(this._storage, this.manifest, this._shared);

  /// The world [storage] holds as cells, or null when it holds none.
  ///
  /// Throws a [FormatException] for a manifest or a shared part that does
  /// not read.
  static Future<SandboxCells?> open(Storage storage) async {
    final manifestText = await storage.read('$sandboxCellsLevel.cells.json');
    if (manifestText == null) return null;
    final manifest = LevelCellManifest.fromJson(
      jsonDecode(manifestText) as Map<String, Object?>,
    );
    final sharedText = await storage.read(manifest.sharedFile);
    if (sharedText == null) {
      throw FormatException('${manifest.sharedFile} is missing');
    }
    return SandboxCells._(
      storage,
      manifest,
      Level.fromJson(jsonDecode(sharedText) as Map<String, Object?>),
    );
  }

  final Storage _storage;

  /// What was written: the grid, and every cell there is a file of.
  final LevelCellManifest manifest;

  final Level _shared;

  /// The cells within [radius] metres of [center] that were written, each
  /// read: what a streamer loads round a body.
  Future<Map<CellKey, Level>> near(WorldPosition center, double radius) async {
    final written = manifest.cells.toSet();
    return <CellKey, Level>{
      for (final cell in manifest.grid.cellsWithin(center, radius))
        if (written.contains(cell)) cell: await _cell(cell),
    };
  }

  Future<Level> _cell(CellKey cell) async {
    final name = manifest.fileOf(cell);
    final text = await _storage.read(name);
    if (text == null) throw FormatException('$name is missing');
    return Level.fromJson(jsonDecode(text) as Map<String, Object?>);
  }

  /// Every cell read and put back together: the save the world was cut
  /// from, as `SandboxRun.snapshot` wrote it.
  ///
  /// Throws a [FormatException] for a cell named and missing, or a shared
  /// part without the world's size and terrain.
  Future<Snapshot> snapshot() async {
    final described = _shared.unknown[worldKey];
    if (described is! Map) {
      throw FormatException('${manifest.sharedFile} has no $worldKey');
    }
    final chunks = (described['chunks']! as List<Object?>).cast<int>();
    final world = VoxelWorld(
      chunksX: chunks[0],
      chunksY: chunks[1],
      chunksZ: chunks[2],
      terrain: VoxelTerrain.fromJson(
        (described['terrain']! as Map<Object?, Object?>)
            .cast<String, Object?>(),
      ),
    );
    EntityDef? body;
    for (final cell in manifest.cells) {
      for (final entity in (await _cell(cell)).entities) {
        if (entity.type == bodyType) body = entity;
        if (entity.type != editType) continue;
        final p = entity.position;
        world.edit(
          p.x.floor(),
          p.y.floor(),
          p.z.floor(),
          (entity.properties['block']! as num).toInt(),
        );
      }
    }
    if (body == null) throw const FormatException('no cell holds the body');
    return Snapshot(<String, Object?>{
      'world': world.toJson(),
      'body': <double>[body.position.x, body.position.y, body.position.z],
      'yaw': body.yaw,
      'pitch': (body.properties['pitch']! as num).toDouble(),
      'slot': (body.properties['slot']! as num).toInt(),
      'hour': (body.properties['hour']! as num).toDouble(),
    });
  }
}
