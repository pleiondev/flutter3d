/// Wreck Reef's sea floor: a reef flat to the west where the boat rides at
/// anchor, the reef's wall dropping off it with heads of coral standing out
/// of the slope, and a sand plain beyond where the ship lies.
///
/// The floor is a function of where you stand, so the sea's grid, the
/// collision mesh and the mesh that is drawn are read off one shape.
library;

import 'dart:math' as math;

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

/// The sea's side, m, and how many cells of its grid a side.
const double reefSize = 64.0;

/// How many cells of the sea's grid a side.
const int seaCells = 64;

/// How wide each of the sea's cells is, in metres: one.
const double seaCell = reefSize / seaCells;

/// How many vertices a side the solid floor has.
const int floorCells = 128;

/// How far apart the solid floor's vertices are, in metres: half a metre.
const double floorCell = reefSize / floorCells;

/// How many vertices a side the floor that is drawn has: a quarter of a
/// metre apart, so a gully down the wall a few metres across is drawn by a
/// dozen or more of them, and down the wall, where half a metre of floor
/// falls a metre, its ledges are drawn rather than cut across. A phone
/// draws it half as fine.
const int drawnCells = 256;

/// The reef flat's depth, where its wall begins and ends, and the sand
/// plain's depth below it, m.
const double flatDepth = 4.0, wallTop = 18.0, wallFoot = 27.0;

/// The sand plain's depth under the sea's level, in metres. See
/// [flatDepth].
const double plainDepth = 14.5;

/// Where the boat rides, over the flat.
const double boatX = 12.0, boatZ = 32.0;

/// The ship: where its middle lies, which way its bow points, radians from
/// +x, and half its length and beam.
const double wreckX = 43.0, wreckZ = 34.0, wreckHeading = 0.55;

/// Half the ship's length and half her beam, in metres.
const double wreckHalfLength = 9.0, wreckHalfBeam = 2.6;

/// [wreckHeading] as a direction, worked out once and the same on every
/// machine: the scour in the floor and the ship's own frame both turn by it.
final SinCos wreckTurn = Portable.sinCos(wreckHeading);

double _smooth(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

/// Value noise of two octaves on a fixed lattice: the floor's ripples and
/// hummocks, the same every run.
double _noise(double x, double z) {
  double octave(double x, double z) {
    final i = x.floor(), j = z.floor();
    final fx = x - i, fz = z - j;
    final sx = fx * fx * (3 - 2 * fx), sz = fz * fz * (3 - 2 * fz);
    final a = latticeAt(i, j), b = latticeAt(i + 1, j);
    final c = latticeAt(i, j + 1), d = latticeAt(i + 1, j + 1);
    return a + (b - a) * sx + (c - a) * sz + (a - b - c + d) * sx * sz;
  }

  return 0.6 * octave(x / 5, z / 5) + 0.25 * octave(x / 1.7, z / 1.7);
}

/// The noise's number in nought to one at lattice point (i, j).
///
/// The second multiply wants 62 bits, and on the web an `int` is a double
/// that keeps 53: the bits kept here came out otherwise there, and the
/// floor stood at other depths in a browser than in the dive the VM
/// recorded. So it is done by [_lowWordProduct], whose answer is the VM's.
double latticeAt(int i, int j) {
  final int seeded = (i * 374761393 + j * 668265263) & 0x7fffffff;
  final int mixed =
      _lowWordProduct(seeded ^ (seeded >> 13), 1274126177) & 0x7fffffff;
  return (mixed & 0xffff) / 0xffff;
}

/// The low 32 bits of `a * b` for [a] and [b] under 2^32, every
/// intermediate under 2^53, where the VM and a browser are both exact: [a]
/// in sixteen-bit halves, the high half's product cut to the bits that land
/// under 2^32 before it is moved up there.
int _lowWordProduct(int a, int b) {
  final int low = (a & 0xffff) * b;
  final int high = (((a >> 16) * b) & 0xffff) * 0x10000;
  return (low + high) & 0xffffffff;
}

/// The coral heads standing out of the wall and the flat's edge: where,
/// and how wide and high.
const List<(double, double, double, double)> coralHeads =
    <(double, double, double, double)>[
      (17.0, 14.0, 2.2, 2.4),
      (19.5, 24.0, 1.8, 3.0),
      (22.0, 40.0, 2.6, 3.4),
      (18.0, 50.0, 2.0, 2.2),
      (24.5, 31.0, 1.6, 2.6),
      (21.0, 7.0, 2.4, 2.8),
      (26.0, 55.0, 1.9, 2.5),
    ];

/// The floor's height at (x, z), m: nought is the sea's surface.
double floorAt(double x, double z) {
  // Down the wall from the flat to the plain, the wall's line wandering.
  final edge = wallTop + 2.0 * Portable.sin(z * 0.21);
  final drop = _smooth(edge, edge + (wallFoot - wallTop), x);
  var h = -flatDepth - (plainDepth - flatDepth) * drop;
  // The plain sinks a little further out; the flat and the plain ripple.
  h -= 1.5 * _smooth(wallFoot, reefSize, x);
  h += 0.5 * _noise(x, z) - 0.25;
  // Coral heads: rounded mounds rising off the slope.
  for (final (cx, cz, r, rise) in coralHeads) {
    final d = math.sqrt((x - cx) * (x - cx) + (z - cz) * (z - cz)) / r;
    if (d < 1.0) h += rise * (1.0 - d * d) * (1.0 - d * d);
  }
  // A scour round the ship, where the current dug the sand.
  final dx = x - wreckX, dz = z - wreckZ;
  final along = dx * wreckTurn.cos + dz * wreckTurn.sin;
  final across = -dx * wreckTurn.sin + dz * wreckTurn.cos;
  final reachAlong = along / (wreckHalfLength + 3.0);
  final reachAcross = across / (wreckHalfBeam + 3.0);
  final scour = math.sqrt(reachAlong * reachAlong + reachAcross * reachAcross);
  if (scour < 1.0) h -= 0.6 * (1.0 - scour * scour);
  return h;
}

/// How much of rock the floor is at (x, z), nought sand to one reef: where
/// the floor is steep, where a coral head rises off it, and in patches over
/// the flat, whose top is old reef with sand lying in its hollows.
double rockinessAt(double x, double z) {
  final steep = ((1.0 - _normalAt(x, z).y) * 6.0).clamp(0.0, 1.0);
  var head = 0.0;
  for (final (cx, cz, r, _) in coralHeads) {
    final d = math.sqrt((x - cx) * (x - cx) + (z - cz) * (z - cz)) / r;
    head = math.max(head, (1.4 - d * 1.2).clamp(0.0, 1.0));
  }
  final edge = wallTop + 2.0 * Portable.sin(z * 0.21);
  final flat =
      x < edge + 1.0 &&
      Portable.sin(x * 0.9 + 2.0 * Portable.sin(z * 0.43)) +
              Portable.sin(z * 0.7 + 1.3 * Portable.sin(x * 0.37)) >
          0.6;
  return math.max(math.max(steep, head), flat ? 1.0 : 0.0);
}

/// The smooth floor's upward normal at (x, z).
Vector3 _normalAt(double x, double z) {
  const d = floorCell;
  return Vector3(
    -(floorAt(x + d, z) - floorAt(x - d, z)) / (2 * d),
    1.0,
    -(floorAt(x, z + d) - floorAt(x, z - d)) / (2 * d),
  )..normalize();
}

/// How far the floor that is drawn stands above the one the diver touches,
/// m: where it is rock, lumps up to half a metre high, and down the wall
/// ledges and gullies, so the reef is a rough crust rather than a picture
/// of one on a smooth slope; it gives out to nothing on the sand, as the
/// reef does. The diver's solid floor stays the smooth one: a quarter of a
/// metre under the lumps on most of the rock is too little to be seen to
/// sink into it.
///
/// The relief is made as a depth into the rock along its normal, and the
/// floor is a height, so the depth is handed back as the height that cuts
/// as deep: over by the normal's upward share. On the flat that is the
/// depth itself; down the wall, where the floor falls near two metres in
/// one, twice it. Measured as a height, the wall's ledges and gullies
/// would be half as deep as they were made, and the wall that much
/// smoother. The wall is nowhere steeper than a share of 0.4, about 66°;
/// the coral heads' flanks are, down to a quarter, and there the share is
/// taken as 0.4 all the same, so a lump on a head's flank is not handed
/// back as a height of metres.
double reliefAt(double x, double z) {
  final t = ((rockinessAt(x, z) - 0.2) / 0.6).clamp(0.0, 1.0);
  final h = floorAt(x, z);
  // Over the reef's face: across it along z, and down it by the way
  // travelled over it rather than across it, as its picture is laid, so a
  // lump on the wall is as round as one on the flat rather than drawn out
  // down it by the wall's fall.
  final down = x - h;
  final wall = _smooth(-5.0, -7.0, h) * _smooth(-15.5, -13.0, h);
  // Lumps; down the wall as far in as out, so they stand off the solid
  // floor there no more than they do on the flat.
  final lumps =
      _noise(down * 1.1 + 31.0, z * 1.1 + 7.0) +
      0.6 * _noise(down * 2.2 + 5.0, z * 2.2 + 13.0) -
      0.8 * wall;
  // Down the wall, ledges near three metres apart in depth and wandering,
  // as a reef grows outwards in its own terraces: under each lip the wall
  // is cut back into the solid floor rather than built out from it, so the
  // diver swimming along it may hang off it but never stands inside it.
  // Each lip is rounded over its last fifth: cut off square, the floor's
  // vertices would draw it as a row of teeth wherever it crosses them.
  final phase = h / 2.8 + 1.5 * _noise(x * 0.4 + 3.0, z * 0.4 + 11.0);
  final back = 1.0 - (phase - phase.floorToDouble());
  final under = back * (1.0 - _smooth(0.8, 1.0, back));
  // And gullies down it a few metres apart, wandering, between buttresses:
  // a reef's front grows out where its corals stand and is kept cut back
  // where the sand and rubble pour down it, spur and groove (Shinn 1963,
  // J. Sediment. Petrol. 33). Cut back into the solid floor as the ledges
  // are.
  final across = z / 4.5 + 0.8 * _noise(down * 0.35 + 17.0, z * 0.35 + 3.0);
  final gully = 0.5 - 0.5 * Portable.cos(2.0 * math.pi * across);
  final depth =
      0.4 * lumps - wall * (0.65 * under * under + 1.0 * gully * gully);
  return t * t * (3.0 - 2.0 * t) * depth / math.max(_normalAt(x, z).y, 0.4);
}

/// The floor that is drawn: [floorAt] with the reef's [reliefAt] on it,
/// for whatever grows on the reef to stand on.
double drawnFloorAt(double x, double z) => floorAt(x, z) + reliefAt(x, z);

/// The sea's floor, a height a cell of a grid [cells] a side of [cell]
/// metres, x fastest: the lowest of the floor over the cell, so whatever
/// lies on the finer floor that is drawn and touched is in the water the
/// grid holds, and the sea lifts it.
List<double> floorGrid({int cells = seaCells, double cell = seaCell}) {
  double lowest(int i, int j) {
    var low = double.infinity;
    for (var b = 0; b <= 4; b++) {
      for (var a = 0; a <= 4; a++) {
        low = math.min(low, floorAt((i + a / 4) * cell, (j + b / 4) * cell));
      }
    }
    return low;
  }

  return <double>[
    for (var j = 0; j < cells; j++)
      for (var i = 0; i < cells; i++) lowest(i, j),
  ];
}
