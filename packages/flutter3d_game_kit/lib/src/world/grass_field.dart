import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart'
    show ParticleRandom;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Heightfield;
import 'package:vector_math/vector_math.dart';

import 'chunk_grid.dart';
import 'horizon.dart' show GroundHeight;

/// Where grass grows: the ground's height, and the rules of the terrain's
/// grass layer — how steep it may be, between which heights, and the
/// layer's painted mask.
///
/// The same three rules a terrain layers material blends its layers by
/// (height, slope, mask), so the blades stand where the ground is drawn
/// green and not on the rock of a cliff or under the snow line.
final class GrassGround {
  /// Ground [height]s, with grass where the slope is at most [maxSlope]
  /// radians, the height between [minHeight] and [maxHeight] metres, and
  /// the [mask] lets it.
  ///
  /// [slope] is the ground's steepness at a point in radians; when null it
  /// is worked out from [height] across [slopeStep] metres.
  const GrassGround({
    required this.height,
    this.slope,
    this.mask,
    this.maxSlope = 0.6,
    this.minHeight = double.negativeInfinity,
    this.maxHeight = double.infinity,
    this.slopeStep = 0.25,
  });

  /// Grass over [field], its slope the field's own triangles'.
  factory GrassGround.heightfield(
    Heightfield field, {
    double Function(double x, double z)? mask,
    double maxSlope = 0.6,
    double minHeight = double.negativeInfinity,
    double maxHeight = double.infinity,
  }) => GrassGround(
    height: field.heightAt,
    slope: field.slopeAt,
    mask: mask,
    maxSlope: maxSlope,
    minHeight: minHeight,
    maxHeight: maxHeight,
  );

  /// The height of the ground at `(x, z)`, m.
  final GroundHeight height;

  /// The steepness of the ground at `(x, z)`, radians from level, or null
  /// to work it out from [height].
  final double Function(double x, double z)? slope;

  /// The grass layer's painted weight at `(x, z)`, from 0 (none) to 1 (as
  /// thick as the density), or null for grass everywhere the other rules
  /// allow.
  final double Function(double x, double z)? mask;

  /// The steepest ground grass grows on, radians.
  final double maxSlope;

  /// The lowest ground grass grows on, in metres: above the shore.
  final double minHeight;

  /// The highest ground grass grows on, in metres: below the snow.
  final double maxHeight;

  /// How far apart the two samples are that a slope is worked out from,
  /// m, when [slope] is null.
  final double slopeStep;

  /// The steepness at `(x, z)`, radians.
  double slopeAt(double x, double z) {
    final own = slope;
    if (own != null) return own(x, z);
    final h = slopeStep;
    final dx = (height(x + h, z) - height(x - h, z)) / (2.0 * h);
    final dz = (height(x, z + h) - height(x, z - h)) / (2.0 * h);
    return Portable.atan2(math.sqrt(dx * dx + dz * dz), 1.0);
  }

  /// How likely a blade is to grow at `(x, z)`, from 0 to 1: nought where
  /// the slope or the height rules it out, the mask's weight elsewhere.
  double weightAt(double x, double z) {
    final y = height(x, z);
    if (y < minHeight || y > maxHeight) return 0.0;
    if (slopeAt(x, z) > maxSlope) return 0.0;
    return (mask?.call(x, z) ?? 1.0).clamp(0.0, 1.0);
  }
}

/// How thick a [GrassField] grows and how far it is drawn.
final class GrassSettings {
  /// A field [density] blades to the square metre where it grows thickest,
  /// in square chunks [chunkSize] metres a side, drawn out to
  /// [viewDistance] metres and whole within [fullDensityDistance].
  const GrassSettings({
    this.density = 12.0,
    this.chunkSize = 8.0,
    this.viewDistance = 40.0,
    this.fullDensityDistance = 10.0,
    this.minBladeHeight = 0.25,
    this.maxBladeHeight = 0.55,
    this.chunksPerUpdate = 4,
  }) : assert(density > 0.0),
       assert(chunkSize > 0.0),
       assert(viewDistance > 0.0),
       assert(fullDensityDistance > 0.0),
       assert(minBladeHeight > 0.0 && maxBladeHeight >= minBladeHeight),
       assert(chunksPerUpdate > 0);

  /// Blades to the square metre where every rule of the ground allows it.
  final double density;

  /// A chunk's side, m: the unit grass is streamed in, and one draw.
  final double chunkSize;

  /// How far from the eye a chunk is kept, in metres; past it there is no grass.
  final double viewDistance;

  /// How far from the eye every blade of a chunk is drawn, m. Further out a
  /// chunk draws fewer, falling with the square of the distance, so the
  /// blades to the pixel stay about the same.
  final double fullDensityDistance;

  /// The shortest blade, in metres.
  final double minBladeHeight;

  /// The tallest blade, in metres.
  final double maxBladeHeight;

  /// The most chunks one [GrassField.update] builds, nearest first: a
  /// teleport spreads its building over a few frames rather than one.
  final int chunksPerUpdate;

  /// The share of a chunk's blades drawn at [distance] metres from the eye:
  /// one within [fullDensityDistance], then falling with the square of the
  /// distance, and nought past [viewDistance].
  double densityAt(double distance) {
    if (distance > viewDistance) return 0.0;
    if (distance <= fullDensityDistance) return 1.0;
    final r = fullDensityDistance / distance;
    return r * r;
  }

  /// A copy with the given fields replaced; null leaves a field as it is.
  GrassSettings copyWith({
    double? density,
    double? chunkSize,
    double? viewDistance,
    double? fullDensityDistance,
    double? minBladeHeight,
    double? maxBladeHeight,
    int? chunksPerUpdate,
  }) => GrassSettings(
    density: density ?? this.density,
    chunkSize: chunkSize ?? this.chunkSize,
    viewDistance: viewDistance ?? this.viewDistance,
    fullDensityDistance: fullDensityDistance ?? this.fullDensityDistance,
    minBladeHeight: minBladeHeight ?? this.minBladeHeight,
    maxBladeHeight: maxBladeHeight ?? this.maxBladeHeight,
    chunksPerUpdate: chunksPerUpdate ?? this.chunksPerUpdate,
  );

  @override
  bool operator ==(Object other) =>
      other is GrassSettings &&
      other.density == density &&
      other.chunkSize == chunkSize &&
      other.viewDistance == viewDistance &&
      other.fullDensityDistance == fullDensityDistance &&
      other.minBladeHeight == minBladeHeight &&
      other.maxBladeHeight == maxBladeHeight &&
      other.chunksPerUpdate == chunksPerUpdate;

  @override
  int get hashCode => Object.hash(
    density,
    chunkSize,
    viewDistance,
    fullDensityDistance,
    minBladeHeight,
    maxBladeHeight,
    chunksPerUpdate,
  );
}

/// Grass over a terrain: blades scattered where the ground's grass layer
/// lets them grow, streamed in chunks round the eye, thinned with distance,
/// each chunk one instanced draw.
///
/// **Where a blade stands is decided by its chunk alone.** Each chunk
/// scatters its candidates from a stream keyed on [seed] and its cell, and
/// keeps those the ground allows ([GrassGround.weightAt]), so a chunk let go
/// and built again grows the same blades, and so does every run.
///
/// **Thinned without popping in order.** The candidates come out in random
/// order, so drawing the first part of a chunk's list is an even thinning of
/// the whole; [GrassSettings.densityAt] says how long a part, by the
/// chunk's distance from the eye.
///
/// ## What a blade hands its material
///
/// A blade is an instance of [blade] (a unit-tall blade standing on its
/// root, as [grassBladeMesh] builds), turned about the vertical and scaled
/// to its height, with its four numbers ([InstancedMeshNode.setInstanceData])
/// for the material's instanced vertex half, which sways it in the wind:
///
/// * `x` — its phase in the wind, from 0 to 1;
/// * `y` — its height, m;
/// * `z` — its stiffness, from 0.5 to 1: how little it bends;
/// * `w` — how far it has faded in, from 0 to 1: the last blades a thinned
///   chunk draws shrink towards nothing, so a change of distance grows and
///   shrinks blades rather than making them appear.
///
/// The colour of an instance is a slight variation of white, which the
/// material's own colour multiplies.
final class GrassField {
  /// Grass over [ground], each blade an instance of [blade] drawn with
  /// [material], grown as [settings] say from [seed].
  GrassField({
    required this.ground,
    required this.blade,
    required this.material,
    this.settings = const GrassSettings(),
    this.seed = 0,
    String name = 'grass',
  }) : node = SceneNode(name: name) {
    _grid = ChunkGrid<GrassChunk>(build: _build, drop: _drop);
  }

  /// Where the grass grows.
  final GrassGround ground;

  /// The blade every instance draws.
  final MeshGeometry blade;

  /// What the blades are drawn with: the grass stage, or any material with
  /// an instanced vertex half.
  final RenderMaterial material;

  /// How thick and how far.
  final GrassSettings settings;

  /// What the scattering is keyed on: two fields of one seed grow alike.
  final int seed;

  /// The node the chunks hang under: add it to the scene, at its root.
  final SceneNode node;

  late final ChunkGrid<GrassChunk> _grid;

  /// The chunks built now.
  Iterable<GrassChunk> get chunks => _grid.chunks;

  /// The chunk at [cell], if it is built.
  GrassChunk? chunkAt(ChunkCell cell) => _grid[cell];

  /// Blades drawn now, over every chunk.
  int get drawn => _grid.chunks.fold(0, (sum, c) => sum + c.drawn);

  /// Streams the chunks round [eye], a point in the field's node's space
  /// (the camera's position, for a field at the root), and thins each one
  /// for its distance.
  void update(Vector3 eye) {
    _grid.coverAround(
      eye.x,
      eye.z,
      cellSize: settings.chunkSize,
      radius: settings.viewDistance,
      budget: settings.chunksPerUpdate,
    );
    for (final chunk in _grid.chunks) {
      final half = 0.5 * settings.chunkSize;
      final dx = eye.x - (chunk.cell.x * settings.chunkSize + half);
      final dz = eye.z - (chunk.cell.z * settings.chunkSize + half);
      final dy = eye.y - chunk.height;
      final distance = math.max(
        0.0,
        math.sqrt(dx * dx + dy * dy + dz * dz) - half * math.sqrt2,
      );
      chunk._thin(settings.densityAt(distance));
    }
  }

  /// Lets go of every chunk; the next [update] grows them again.
  void clear() => _grid.clear();

  GrassChunk _build(ChunkGridBuild request) {
    final cell = request.cell;
    final size = settings.chunkSize;
    final x0 = cell.x * size, z0 = cell.z * size;
    final random = ParticleRandom(seed)
      ..reseed((cell.x & 0xFFFF) | ((cell.z & 0xFFFF) << 16), 0x6A55);
    final candidates = (settings.density * size * size).round();
    final kept = <_Blade>[];
    var heightSum = 0.0;
    for (var i = 0; i < candidates; i++) {
      // Every candidate draws the same six numbers, kept or not, so one
      // ruled out does not move the blades after it.
      final u = random.nextDouble(), v = random.nextDouble();
      final chance = random.nextDouble();
      final yaw = random.nextDouble() * 2.0 * math.pi;
      final tall = random.nextDouble();
      final phase = random.nextDouble();
      final x = x0 + u * size, z = z0 + v * size;
      if (chance >= ground.weightAt(x, z)) continue;
      final y = ground.height(x, z);
      heightSum += y;
      kept.add(
        _Blade(
          x - x0,
          y,
          z - z0,
          yaw,
          settings.minBladeHeight +
              tall * (settings.maxBladeHeight - settings.minBladeHeight),
          phase,
        ),
      );
    }
    final chunk = GrassChunk._(
      cell,
      kept.isEmpty ? 0.0 : heightSum / kept.length,
      kept.isEmpty
          ? null
          : (InstancedMeshNode(
              blade,
              material,
              capacity: kept.length,
              name: 'grass ${cell.x},${cell.z}',
            )..setPosition(x0, 0.0, z0)),
      kept,
    );
    final instances = chunk.instances;
    if (instances != null) node.add(instances);
    return chunk;
  }

  void _drop(ChunkGridDrop<GrassChunk> dropped) {
    final instances = dropped.chunk.instances;
    if (instances != null) node.remove(instances);
  }
}

/// One square of a [GrassField]: its blades, and the draw that shows them.
final class GrassChunk {
  GrassChunk._(this.cell, this.height, this.instances, this._blades);

  /// Its square of the ground.
  final ChunkCell cell;

  /// The mean height of its blades' roots, in metres: where its distance from the
  /// eye is measured from.
  final double height;

  /// The draw, or null for a chunk where nothing grows.
  final InstancedMeshNode? instances;

  final List<_Blade> _blades;

  /// Blades the ground let grow here.
  int get grown => _blades.length;

  /// Blades drawn now: the first part of [grown] its distance allows.
  int get drawn => instances?.count ?? 0;

  /// The share last drawn, so an unchanged one writes nothing.
  double _share = -1.0;

  /// The blades the last fifth of a thinned list fades over.
  static const double _fadeShare = 0.2;

  void _thin(double share) {
    final batch = instances;
    if (batch == null || share == _share) return;
    _share = share;
    final count = (share * _blades.length).ceil().clamp(0, _blades.length);
    final fadeFrom = share >= 1.0
        ? count
        : (count * (1.0 - _fadeShare)).floor();
    final transform = Matrix4.identity();
    final data = Vector4.zero();
    for (var i = 0; i < count; i++) {
      final blade = _blades[i];
      final fade = i < fadeFrom
          ? 1.0
          : ((count - i) / math.max(1, count - fadeFrom)).clamp(0.0, 1.0);
      final scale = blade.height * (0.25 + 0.75 * fade);
      transform
        ..setIdentity()
        ..setTranslationRaw(blade.x, blade.y, blade.z)
        ..rotateY(blade.yaw)
        ..scaleByDouble(scale, scale, scale, 1.0);
      batch.setTransform(i, transform);
      batch.setInstanceData(
        i,
        data..setValues(blade.phase, blade.height, blade.stiffness, fade),
      );
      batch.setColor(i, blade.tint);
    }
    batch.count = count;
  }
}

final class _Blade {
  _Blade(this.x, this.y, this.z, this.yaw, this.height, this.phase)
    : stiffness = 0.5 + 0.5 * ((phase * 7.0) % 1.0),
      tint = _shade(0.85 + 0.15 * ((phase * 13.0) % 1.0));

  final double x, y, z, yaw, height, phase, stiffness;
  final LinearColor tint;

  static LinearColor _shade(double shade) =>
      LinearColor(shade, shade, shade, 1.0);
}

/// A blade of grass a metre tall, standing on its root at the origin and
/// narrowing to a point, in [segments] pieces up its height: the mesh a
/// [GrassField] scales to each blade's height. Facing +Z, its normals
/// leaning back towards the root so a field reads round rather than flat;
/// draw it double-sided.
MeshData grassBladeMesh({int segments = 4, double width = 0.06}) {
  assert(segments > 0 && width > 0.0);
  final layout = VertexLayout.standard;
  final stride = layout.floatsPerVertex;
  final vertices = Float32List((segments * 2 + 1) * stride);
  void put(int i, double x, double y, double u, double v) {
    final at = i * stride;
    vertices
      ..[at] = x
      ..[at + 1] = y
      ..[at + 2] = 0.0
      ..[at + 3] = 0.0
      ..[at + 4] = 0.3
      ..[at + 5] = 0.954
      ..[at + 6] = u
      ..[at + 7] = v
      ..[at + 8] = 1.0
      ..[at + 9] = 0.0
      ..[at + 10] = 0.0
      ..[at + 11] = 1.0
      ..[at + 12] = 1.0
      ..[at + 13] = 1.0
      ..[at + 14] = 1.0
      ..[at + 15] = 1.0;
  }

  for (var s = 0; s < segments; s++) {
    final t = s / segments;
    final half = 0.5 * width * (1.0 - t);
    put(2 * s, -half, t, 0.0, 1.0 - t);
    put(2 * s + 1, half, t, 1.0, 1.0 - t);
  }
  put(segments * 2, 0.0, 1.0, 0.5, 0.0);
  final indices = <int>[];
  for (var s = 0; s < segments - 1; s++) {
    final a = 2 * s;
    indices.addAll(<int>[a, a + 1, a + 2, a + 1, a + 3, a + 2]);
  }
  final a = 2 * (segments - 1);
  indices.addAll(<int>[a, a + 1, segments * 2]);
  return MeshData(
    layout: layout,
    vertices: vertices,
    indices: Uint32List.fromList(indices),
  );
}
