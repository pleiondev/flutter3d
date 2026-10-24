/// Grass over a terrain, streamed round the eye and thinned with distance.
///
///     flutter test test/world/grass_field_test.dart
///
/// Blades grow only where the grass layer's rules let them (slope, height,
/// mask), stand on the ground, grow the same when a chunk is built again,
/// and fewer are drawn the further a chunk is from the eye.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_game_kit/world.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show Heightfield;
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

final MeshGeometry _blade = CpuMesh(grassBladeMesh());

GrassField _field(
  GrassGround ground, {
  GrassSettings settings = const GrassSettings(
    density: 4.0,
    chunkSize: 8.0,
    viewDistance: 40.0,
    fullDensityDistance: 8.0,
    chunksPerUpdate: 1000,
  ),
  int seed = 7,
}) => GrassField(
  ground: ground,
  blade: _blade,
  material: RenderMaterial(doubleSided: true),
  settings: settings,
  seed: seed,
);

/// Every drawn blade's root, in the field's space.
List<Vector3> _roots(GrassChunk chunk) {
  final batch = chunk.instances!;
  final m = Matrix4.zero();
  return <Vector3>[
    for (var i = 0; i < batch.count; i++)
      () {
        batch.readTransform(i, m);
        // The chunk's node stands at its corner; the tests' chunks are 8 m.
        return m.getTranslation() +
            Vector3(chunk.cell.x * 8.0, 0.0, chunk.cell.z * 8.0);
      }(),
  ];
}

void main() {
  test('blades stand on the ground under them', () {
    double ground(double x, double z) => 0.1 * x + 0.05 * z;
    final field = _field(GrassGround(height: ground))
      ..update(Vector3(4.0, 1.0, 4.0));
    final near = field.chunkAt(const ChunkCell(0, 0))!;
    expect(near.drawn, greaterThan(100));
    for (final root in _roots(near)) {
      expect(root.y, closeTo(ground(root.x, root.z), 1e-4));
      expect(root.x, inInclusiveRange(0.0, 8.0));
      expect(root.z, inInclusiveRange(0.0, 8.0));
    }
  });

  test('no grass on a cliff, above the snow line, or where the mask is '
      'clear', () {
    // A slope of 45 degrees for x > 0, flat for x < 0.
    double ground(double x, double z) => x > 0.0 ? x : 0.0;
    final steep = _field(GrassGround(height: ground))
      ..update(Vector3(0.0, 1.0, 4.0));
    for (final chunk in steep.chunks.where((c) => c.instances != null)) {
      for (final root in _roots(chunk)) {
        expect(root.x, lessThan(0.3), reason: 'a blade on the cliff');
      }
    }
    expect(steep.chunkAt(const ChunkCell(-1, 0))!.grown, greaterThan(100));

    final high = _field(GrassGround(height: (x, z) => 50.0, maxHeight: 40.0))
      ..update(Vector3(4.0, 51.0, 4.0));
    expect(high.drawn, 0);

    final painted = _field(
      GrassGround(height: (x, z) => 0.0, mask: (x, z) => z < 4.0 ? 1.0 : 0.0),
    )..update(Vector3(4.0, 1.0, 4.0));
    final chunk = painted.chunkAt(const ChunkCell(0, 0))!;
    expect(chunk.grown, greaterThan(50));
    for (final root in _roots(chunk)) {
      expect(root.z, lessThan(4.0));
    }
  });

  test('a mask of a half grows about half as thick', () {
    final full = _field(GrassGround(height: (x, z) => 0.0))
      ..update(Vector3(4.0, 1.0, 4.0));
    final half = _field(GrassGround(height: (x, z) => 0.0, mask: (x, z) => 0.5))
      ..update(Vector3(4.0, 1.0, 4.0));
    final a = full.chunkAt(const ChunkCell(0, 0))!.grown;
    final b = half.chunkAt(const ChunkCell(0, 0))!.grown;
    expect(a, 256, reason: 'four to the square metre over 64');
    expect(b, inInclusiveRange(100, 156));
  });

  test('a chunk let go and built again grows the same blades', () {
    final field = _field(GrassGround(height: (x, z) => 0.0))
      ..update(Vector3(4.0, 1.0, 4.0));
    final before = _roots(field.chunkAt(const ChunkCell(0, 0))!);
    // Walk away until it is dropped, and come back.
    field.update(Vector3(500.0, 1.0, 4.0));
    expect(field.chunkAt(const ChunkCell(0, 0)), isNull);
    field.update(Vector3(4.0, 1.0, 4.0));
    final after = _roots(field.chunkAt(const ChunkCell(0, 0))!);
    expect(after, hasLength(before.length));
    for (var i = 0; i < before.length; i++) {
      expect(after[i], before[i]);
    }
    // And another seed grows another field.
    final other = _field(GrassGround(height: (x, z) => 0.0), seed: 8)
      ..update(Vector3(4.0, 1.0, 4.0));
    expect(
      _roots(other.chunkAt(const ChunkCell(0, 0))!).first,
      isNot(before.first),
    );
  });

  test('fewer blades are drawn the further a chunk is', () {
    final field = _field(GrassGround(height: (x, z) => 0.0))
      ..update(Vector3(4.0, 1.0, 4.0));
    final near = field.chunkAt(const ChunkCell(0, 0))!;
    final middle = field.chunkAt(const ChunkCell(2, 0))!;
    final far = field.chunkAt(const ChunkCell(4, 0))!;
    expect(near.drawn, near.grown);
    expect(middle.drawn, lessThan(near.drawn));
    expect(far.drawn, lessThan(middle.drawn));
    expect(far.drawn, greaterThan(0));
    // Nothing past the view distance.
    expect(field.chunkAt(const ChunkCell(6, 0)), isNull);
    // The thinning edge fades rather than pops: the last drawn blade of a
    // thinned chunk is shorter than its own height.
    final batch = middle.instances!;
    final data = Vector4.zero();
    batch.readInstanceData(batch.count - 1, data);
    expect(data.w, lessThan(1.0));
    batch.readInstanceData(0, data);
    expect(data.w, 1.0);
  });

  test('grass over a heightfield takes its slope from the field', () {
    final heights = Float32List(17 * 17);
    for (var r = 0; r < 17; r++) {
      for (var c = 0; c < 17; c++) {
        // A wall rising along x past the middle.
        heights[r * 17 + c] = c > 8 ? (c - 8) * 2.0 : 0.0;
      }
    }
    final field = Heightfield(
      columns: 17,
      rows: 17,
      cellSize: 1.0,
      heights: heights,
    );
    final grass = _field(GrassGround.heightfield(field))
      ..update(Vector3(8.0, 1.0, 8.0));
    for (final chunk in grass.chunks.where((c) => c.instances != null)) {
      for (final root in _roots(chunk)) {
        expect(root.x <= 8.0 || root.x > 16.0, isTrue, reason: '$root');
      }
    }
  });

  test('the blade mesh is a metre tall, standing on its root', () {
    final blade = grassBladeMesh();
    final bounds = blade.computeBounds();
    expect(bounds.min.y, 0.0);
    expect(bounds.max.y, 1.0);
  });
}
