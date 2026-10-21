import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_matter/flutter3d_matter.dart'
    show MatterState, PhysicalMaterial;

/// A grid of particles and the constraints between them, as flat arrays —
/// the shape every hot loop in this package walks without an allocation.
///
/// **Row-major in [cols]/[rows], row 0 pinned by [ClothMesh.grid].** A
/// particle's own index is `row * cols + col`; three consecutive doubles in
/// [positions]/[velocities] starting at `3 * index` are its own x/y/z.
final class ClothMesh {
  /// A mesh over the arrays given, held and not copied.
  ///
  /// Without shear pairs it has none and shears freely; without
  /// [restPositions] the rest shape is a copy of [positions].
  ClothMesh({
    required this.cols,
    required this.rows,
    required this.positions,
    required this.velocities,
    required this.invMass,
    required this.structuralPairs,
    required this.structuralRestLength,
    required this.bendPairs,
    required this.bendRestLength,
    required this.triangles,
    Int32List? shearPairs,
    Float64List? shearRestLength,
    Float64List? restPositions,
  }) : particleCount = cols * rows,
       shearPairs = shearPairs ?? Int32List(0),
       shearRestLength = shearRestLength ?? Float64List(0),
       restPositions = restPositions ?? Float64List.fromList(positions);

  /// A flat `cols * rows` grid of particles, `spacing` apart, lying in the
  /// XZ plane at `y = height` before gravity does anything to it — the top
  /// row (`row == 0`) pinned in place, so the sheet hangs rather than falls
  /// forever with nothing to react against.
  ///
  /// [pinCorners] pins the top row's own two ends only, instead of the
  /// whole row — a flag rather than a curtain. Both are real, common cloth
  /// setups; a curtain settles into a flatter, less oscillatory rest shape,
  /// which is what the test suite's own "comes to rest" checks lean on for
  /// a smaller number of steps.
  factory ClothMesh.grid({
    required int cols,
    required int rows,
    double spacing = 0.1,
    double height = 0,
    double mass = 0.05,
    bool pinCorners = false,
  }) {
    final particleCount = cols * rows;
    final positions = Float64List(3 * particleCount);
    final velocities = Float64List(3 * particleCount);
    final invMass = Float64List(particleCount);
    final invMassValue = mass <= 0 ? 0.0 : 1.0 / mass;

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final i = row * cols + col;
        positions[3 * i] = col * spacing;
        positions[3 * i + 1] = height;
        positions[3 * i + 2] = row * spacing;
        final pinned = row == 0 && (!pinCorners || col == 0 || col == cols - 1);
        invMass[i] = pinned ? 0.0 : invMassValue;
      }
    }

    final structuralPairs = <int>[];
    final structuralRestLength = <double>[];
    void addStructural(int a, int b) {
      structuralPairs
        ..add(a)
        ..add(b);
      structuralRestLength.add(_distance(positions, a, b));
    }

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final i = row * cols + col;
        if (col + 1 < cols) addStructural(i, i + 1);
        if (row + 1 < rows) addStructural(i, i + cols);
      }
    }

    final triangles = <int>[];
    for (var row = 0; row + 1 < rows; row++) {
      for (var col = 0; col + 1 < cols; col++) {
        final tl = row * cols + col;
        final tr = tl + 1;
        final bl = tl + cols;
        final br = bl + 1;
        // Two triangles per quad, wound the same way, sharing the tl-br
        // diagonal — the edge every bending constraint below crosses.
        triangles.addAll([tl, bl, br, tl, br, tr]);
      }
    }

    final shearPairs = <int>[];
    final shearRestLength = <double>[];
    for (var row = 0; row + 1 < rows; row++) {
      for (var col = 0; col + 1 < cols; col++) {
        final tl = row * cols + col;
        // The quad's two diagonals, as corner pairs.
        final corners = <int>[tl, tl + cols + 1, tl + 1, tl + cols];
        for (var k = 0; k < corners.length; k += 2) {
          final a = corners[k], b = corners[k + 1];
          shearPairs
            ..add(a)
            ..add(b);
          shearRestLength.add(_distance(positions, a, b));
        }
      }
    }

    // Cross-edge bending: skip-one neighbours along each row and column,
    // which is exactly the pair of corners a quad's own two triangles do
    // not share when the quad next to it is folded along their common
    // edge — the "cross-edge" the row's own text names, without carrying
    // a full per-quad dihedral-angle constraint to get there.
    final bendPairs = <int>[];
    final bendRestLength = <double>[];
    void addBend(int a, int b) {
      bendPairs
        ..add(a)
        ..add(b);
      bendRestLength.add(_distance(positions, a, b));
    }

    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final i = row * cols + col;
        if (col + 2 < cols) addBend(i, i + 2);
        if (row + 2 < rows) addBend(i, i + 2 * cols);
      }
    }

    return ClothMesh(
      cols: cols,
      rows: rows,
      positions: positions,
      velocities: velocities,
      invMass: invMass,
      structuralPairs: Int32List.fromList(structuralPairs),
      structuralRestLength: Float64List.fromList(structuralRestLength),
      bendPairs: Int32List.fromList(bendPairs),
      bendRestLength: Float64List.fromList(bendRestLength),
      triangles: Int32List.fromList(triangles),
      shearPairs: Int32List.fromList(shearPairs),
      shearRestLength: Float64List.fromList(shearRestLength),
    );
  }

  /// Particles along a row, a count.
  final int cols;

  /// Rows of particles, a count; row 0 is the top.
  final int rows;

  /// Particles in the mesh, a count: [cols] times [rows].
  final int particleCount;

  /// `3 * particleCount` doubles, x/y/z per particle.
  final Float64List positions;

  /// `3 * particleCount` doubles. A pinned particle's own velocity is never
  /// written by the solver (its `invMass` is zero, so no force or
  /// correction ever reaches it) and stays whatever it was constructed
  /// with — zero, from [ClothMesh.grid].
  final Float64List velocities;

  /// One entry per particle; zero for a pinned particle, `1 / mass`
  /// otherwise. Every correction in the solver is scaled by this, which is
  /// the entire mechanism a pin works through — no separate pinned flag.
  final Float64List invMass;

  /// Structural (edge-length) constraints, particle index pairs.
  final Int32List structuralPairs;

  /// The length each of [structuralPairs] rests at, in metres: one entry
  /// per pair.
  final Float64List structuralRestLength;

  /// Cross-edge bending constraints: for a pair of grid quads sharing an
  /// edge, the distance between the two corners the shared edge does not
  /// touch. Same pair/rest-length shape as [structuralPairs], solved with
  /// its own, softer compliance.
  final Int32List bendPairs;

  /// The distance each of [bendPairs] rests at, in metres: one entry per
  /// pair.
  final Float64List bendRestLength;

  /// Shear constraints: both diagonals of every grid quad, solved with their
  /// own compliance.
  ///
  /// **Without them a sheet has no resistance to shear at all.** The edges
  /// along rows and columns hold their lengths while each quad folds flat
  /// into a rhombus, so a square sheet dropped on a ball stretched its
  /// corners into strands that reached the floor, and what lay on the floor
  /// spread into a blot with no straight edge left. Empty for a mesh built
  /// without them, which then shears as before.
  final Int32List shearPairs;

  /// The length each of [shearPairs] rests at, in metres: one entry per
  /// pair, empty when there are none.
  final Float64List shearRestLength;

  /// Three particle indices per triangle, for wind's own drag-along-normal
  /// force. Two triangles per grid quad.
  final Int32List triangles;

  /// `3 * particleCount` doubles: where each particle sits in the sheet's
  /// own rest shape, flat and unstretched.
  ///
  /// **What self-collision asks "are these two neighbours?" of.** Two
  /// particles closer than `ClothSettings.selfCollisionThickness` in the
  /// rest shape are held apart, or together, by the sheet's own constraints,
  /// and pushing them apart as well would fight those; two further apart
  /// that come that close are two layers of a fold. Only distances are read
  /// from here, so a sheet moved or turned bodily after it was built keeps
  /// the same answer.
  ///
  /// A copy of [positions] as they were when the mesh was constructed,
  /// unless a rest shape is passed — for [ClothMesh.grid], the flat grid. A
  /// mesh built by hand in an already folded pose should pass its unfolded
  /// shape, or the layers it was built touching are taken for neighbours
  /// and never pushed apart.
  final Float64List restPositions;

  /// The mean rest length of the structural edges, the sheet's own spacing:
  /// the scale self-collision's default thickness is measured in. Zero for a
  /// mesh with no structural edges.
  late final double meanRestEdge = structuralRestLength.isEmpty
      ? 0.0
      : structuralRestLength.reduce((a, b) => a + b) /
            structuralRestLength.length;

  /// The mass of one particle of a grid ([ClothMesh.grid]) of [material]
  /// [thickness] metres thick and [spacing] apart: the share of the sheet
  /// each particle stands for, a square of [spacing] on a side, at the
  /// material's density at [state] (`MechanicalProperties.density`). Throws
  /// an [ArgumentError] for a material that says no density.
  ///
  /// Cotton (80 kg/m³ as a batting, the catalogue's figure) half a
  /// millimetre thick and a grid ten centimetres apart is 0.4 g a particle.
  static double particleMassOf(
    PhysicalMaterial material, {
    required double thickness,
    required double spacing,
    MatterState state = MatterState.standard,
  }) {
    final density =
        material.mechanical?.density?.at(state) ??
        (throw ArgumentError.value(material.id, 'material', 'says no density'));
    return density * thickness * spacing * spacing;
  }

  static double _distance(Float64List p, int a, int b) {
    final dx = p[3 * a] - p[3 * b];
    final dy = p[3 * a + 1] - p[3 * b + 1];
    final dz = p[3 * a + 2] - p[3 * b + 2];
    return math.sqrt(dx * dx + dy * dy + dz * dz);
  }
}
