/// The crypt's rooms as the walls say they are: found by rays from each
/// reflection probe, then used to project the probes onto their own walls
/// and to fill the pits and the corridors with mist.
///
/// **Found, not authored.** Five documents and the depths, which nobody
/// draws, all stand a probe in every room; the walls round a probe are a
/// handful of rays into the collision world the level already built. So a
/// level edited in the editor, or one of the depths made from its seed, has
/// its rooms the moment it loads, and no table here can fall out of step
/// with the brushes.
///
/// **Read from the world, never written to it.** Rays only, against the
/// level's own layer, so a monster standing in a room at load is not taken
/// for a wall and the run is the same run with all of this on or off.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart'
    show
        FogVolumeNode,
        FogVolumeShape,
        LinearColor,
        ProbeBox,
        ReflectionProbeNode,
        SceneNode;
import 'package:flutter3d_physics/flutter3d_physics.dart'
    show CollisionWorld, RayHit;
import 'package:flutter3d_sim/flutter3d_sim.dart' show CollisionLayers;
import 'package:vector_math/vector_math.dart';

/// One room round a probe: the box between its walls, floor and vault, the
/// floor most of it stands on, and the pit in it, if it has one.
final class CryptRoom {
  /// The room from [min] to [max] round [probe], standing on [floor], with
  /// [pit] sunk below it or none; a [passage] between rooms when said.
  CryptRoom({
    required this.probe,
    required this.min,
    required this.max,
    required this.floor,
    this.pit,
    this.passage = false,
  });

  /// Where the probe stands, which the rays were cast from; a passage's
  /// middle, for a passage, which has no probe.
  final Vector3 probe;

  /// Whether this was found as a way between rooms ([passagesBetween])
  /// rather than round a probe.
  final bool passage;

  /// The corner of the box at the lowest floor, west and north.
  final Vector3 min;

  /// The corner at the vault, east and south.
  final Vector3 max;

  /// The height most of the room's floor is at, metres: what a player
  /// walks on, as opposed to the bottom of a pit.
  final double floor;

  /// The part of the floor sunk well below [floor], or null for none.
  final Aabb3? pit;

  /// The box's extent on each axis, metres.
  Vector3 get size => max - min;

  /// The box's middle.
  Vector3 get center => (min + max)..scale(0.5);

  /// Whether this is a corridor rather than a room: no wider than a
  /// passage ([corridorWidth]) and at least twice as long as it is wide.
  bool get isCorridor {
    if (passage) return true;
    final narrow = math.min(size.x, size.z);
    final long = math.max(size.x, size.z);
    return narrow <= corridorWidth && long >= 2.0 * narrow;
  }

  /// The widest a passage is and still a corridor, metres: two people
  /// abreast with a sword drawn.
  static const double corridorWidth = 4.5;

  @override
  String toString() =>
      'CryptRoom(${min.storage.map((v) => v.toStringAsFixed(1)).join(',')} '
      '→ ${max.storage.map((v) => v.toStringAsFixed(1)).join(',')}'
      '${isCorridor ? ', corridor' : ''}${pit == null ? '' : ', pit'})';
}

/// The rooms of a level, one round each of [probes], found in [world].
///
/// From each probe rays along each axis find the walls and the vault,
/// [reach] metres at most where nothing stops them. **Seven rays a wall, and
/// the middle one of their distances**: one ray through a doorway would
/// carry the room's wall on into the next room, and a doorway is narrower
/// than the wall it is in, so most of the seven stop at the wall. A passage
/// is then walked along its length until it widens, which is where it
/// opens into a room. Then the floor is sampled every [cell] metres across
/// the box: the height most samples land on is the room's floor, and the
/// samples that land more than [pitDepth] below it are the pit.
List<CryptRoom> roomsAround(
  CollisionWorld world,
  Iterable<Vector3> probes, {
  double reach = 40.0,
  double cell = 1.0,
  double pitDepth = 1.2,
}) => <CryptRoom>[
  for (final probe in probes)
    _roomAround(world, probe, reach: reach, cell: cell, pitDepth: pitDepth),
];

CryptRoom _roomAround(
  CollisionWorld world,
  Vector3 probe, {
  required double reach,
  required double cell,
  required double pitDepth,
}) {
  final hit = RayHit();
  double along(Vector3 direction, Vector3 from) =>
      world.rayCast(from, direction, reach, hit, mask: CollisionLayers.world)
      ? hit.distance
      : reach;

  final xAxis = Vector3(1.0, 0.0, 0.0);
  final zAxis = Vector3(0.0, 0.0, 1.0);
  final from = Vector3.zero();

  // The middle of seven distances to a wall along [direction], from points
  // spread [spread] metres either side of the probe along [across].
  double wall(Vector3 direction, Vector3 across, double spread) {
    final distances = <double>[
      for (final k in const <double>[-0.9, -0.6, -0.3, 0.0, 0.3, 0.6, 0.9])
        along(
          direction,
          from
            ..setFrom(probe)
            ..addScaled(across, spread * k),
        ),
    ]..sort();
    return distances[3];
  }

  // East, west, south, north; once from the probe's own rays, then twice
  // more with the seven spread across what the last pass found.
  _Walls refine(_Walls walls) {
    final (east, west, south, north) = walls;
    final acrossZ = math.min(math.min(south, north), _spreadCap);
    final acrossX = math.min(math.min(east, west), _spreadCap);
    return (
      wall(xAxis, zAxis, acrossZ),
      wall(-xAxis, zAxis, acrossZ),
      wall(zAxis, xAxis, acrossX),
      wall(-zAxis, xAxis, acrossX),
    );
  }

  final (east, west, south, north) = _alongPassage(
    refine(
      refine((
        along(xAxis, probe),
        along(-xAxis, probe),
        along(zAxis, probe),
        along(-zAxis, probe),
      )),
    ),
    probe,
    along: along,
  );
  final up = along(Vector3(0.0, 1.0, 0.0), probe);

  // The floor under every cell of the box, a little in from the walls so a
  // ray down the face of one does not count the wall's foot.
  final down = Vector3(0.0, -1.0, 0.0);
  final floors = <double>[];
  final samples = <(double, double, double)>[];
  for (var x = probe.x - west + cell * 0.5; x < probe.x + east; x += cell) {
    for (var z = probe.z - north + cell * 0.5; z < probe.z + south; z += cell) {
      from.setValues(x, probe.y, z);
      if (!world.rayCast(from, down, reach, hit, mask: CollisionLayers.world)) {
        continue;
      }
      floors.add(hit.point.y);
      samples.add((x, hit.point.y, z));
    }
  }
  final floor = floors.isEmpty
      ? probe.y - along(down, probe)
      : _mostCommon(floors);
  final sunk = <(double, double, double)>[
    for (final s in samples)
      if (s.$2 < floor - pitDepth) s,
  ];
  final lowest = sunk.fold(floor, (low, s) => math.min(low, s.$2));
  final pit = sunk.isEmpty
      ? null
      : Aabb3.minMax(
          Vector3(
            sunk.map((s) => s.$1).reduce(math.min) - cell * 0.5,
            lowest,
            sunk.map((s) => s.$3).reduce(math.min) - cell * 0.5,
          ),
          Vector3(
            sunk.map((s) => s.$1).reduce(math.max) + cell * 0.5,
            floor,
            sunk.map((s) => s.$3).reduce(math.max) + cell * 0.5,
          ),
        );
  return CryptRoom(
    probe: probe.clone(),
    min: Vector3(probe.x - west, lowest, probe.z - north),
    max: Vector3(probe.x + east, probe.y + up, probe.z + south),
    floor: floor,
    pit: pit,
  );
}

/// The passages leading out of [rooms]: each doorway in a room's walls
/// followed out for as long as what lies beyond it stays narrow.
///
/// **The rooms have probes and the passages between them do not**, so a
/// passage is found from the rooms at its ends: a row of rays from inside
/// the room at knee height, one every half metre along a wall, finds the
/// gaps that run on past it; a gap at least [doorway] metres wide is a
/// doorway; and from just beyond it the passage is walked outwards half a
/// metre at a time until it widens into the next room or ends. One found
/// from both of its ends is kept once.
List<CryptRoom> passagesBetween(
  CollisionWorld world,
  List<CryptRoom> rooms, {
  double reach = 40.0,
  double doorway = 1.0,
  double shortest = 2.0,
}) {
  final hit = RayHit();
  double along(Vector3 direction, Vector3 from) =>
      world.rayCast(from, direction, reach, hit, mask: CollisionLayers.world)
      ? hit.distance
      : reach;
  final found = <CryptRoom>[];
  final at = Vector3.zero();
  const step = 0.5;
  for (final room in rooms) {
    final knee = room.floor + 1.2;
    final centre = Vector3(room.center.x, knee, room.center.z);
    for (final (out, across) in <(Vector3, Vector3)>[
      (Vector3(1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0)),
      (Vector3(-1.0, 0.0, 0.0), Vector3(0.0, 0.0, 1.0)),
      (Vector3(0.0, 0.0, 1.0), Vector3(1.0, 0.0, 0.0)),
      (Vector3(0.0, 0.0, -1.0), Vector3(1.0, 0.0, 0.0)),
    ]) {
      final toWall = (room.size.dot(out.clone()..absolute())) * 0.5;
      final halfAcross = (room.size.dot(across)) * 0.5;
      // Where along the wall the rays run on past it, in runs.
      final open = <double>[
        for (var t = -halfAcross + step; t < halfAcross; t += step)
          if (along(
                out,
                at
                  ..setFrom(centre)
                  ..addScaled(across, t),
              ) >
              toWall + 1.0)
            t,
      ];
      for (final (first, last) in _runs(open, step)) {
        if (last - first + step < doorway) continue;
        final middle = (first + last) * 0.5;
        // Out through the doorway, while what is either side stays narrow.
        final widths = <double>[];
        var length = 0.0;
        for (var s = toWall + step; s < reach; s += step) {
          at
            ..setFrom(centre)
            ..addScaled(across, middle)
            ..addScaled(out, s);
          final width = along(across, at) + along(-across, at);
          if (width > CryptRoom.corridorWidth * 1.25 || along(out, at) < step) {
            break;
          }
          widths.add(width);
          length = s - toWall;
        }
        if (length < shortest || widths.isEmpty) continue;
        widths.sort();
        final width = widths[widths.length ~/ 2];
        final mid = centre.clone()
          ..addScaled(across, middle)
          ..addScaled(out, toWall + length * 0.5);
        if (found.any((p) => _holds(p, mid))) continue;
        final half =
            (out.clone()..absolute()) * (length * 0.5) + across * (width * 0.5);
        found.add(
          CryptRoom(
            probe: mid,
            min: Vector3(mid.x - half.x, room.floor, mid.z - half.z),
            max: Vector3(mid.x + half.x, room.floor + 3.0, mid.z + half.z),
            floor: room.floor,
            passage: true,
          ),
        );
      }
    }
  }
  return found;
}

/// The runs of consecutive values in [sorted], [step] apart: each as its
/// first and last value.
List<(double, double)> _runs(List<double> sorted, double step) {
  final runs = <(double, double)>[];
  for (final t in sorted) {
    if (runs.isNotEmpty && t - runs.last.$2 <= step * 1.01) {
      runs[runs.length - 1] = (runs.last.$1, t);
    } else {
      runs.add((t, t));
    }
  }
  return runs;
}

/// Whether [point] is in [room]'s box, seen from above, half a metre in
/// hand.
bool _holds(CryptRoom room, Vector3 point) =>
    point.x >= room.min.x - 0.5 &&
    point.x <= room.max.x + 0.5 &&
    point.z >= room.min.z - 0.5 &&
    point.z <= room.max.z + 0.5;

/// The distances from a probe to its room's walls: east, west, south,
/// north.
typedef _Walls = (double, double, double, double);

/// The furthest the seven rays of a wall are spread either side, metres:
/// past it a big hall's pillars start to count as its walls.
const double _spreadCap = 6.0;

/// [walls] with a passage's two ends brought in to where it widens.
///
/// The seven rays down a passage all leave it by the same doorway at its
/// end and stop at the far wall of the room beyond, so a corridor found by
/// them alone runs on through the rooms at both ends. Walked a metre at a
/// time from the probe, a passage is as long as it stays narrow.
_Walls _alongPassage(
  _Walls walls,
  Vector3 probe, {
  required double Function(Vector3 direction, Vector3 from) along,
}) {
  final (east, west, south, north) = walls;
  final wide = east + west, deep = south + north;
  final narrow = math.min(wide, deep);
  if (narrow > CryptRoom.corridorWidth || math.max(wide, deep) < 2.0 * narrow) {
    return walls;
  }
  final lengthwise = deep > wide
      ? Vector3(0.0, 0.0, 1.0)
      : Vector3(1.0, 0.0, 0.0);
  final across = deep > wide ? Vector3(1.0, 0.0, 0.0) : Vector3(0.0, 0.0, 1.0);
  final at = Vector3.zero();
  // How far along [sign] the passage stays narrow, up to [limit].
  double reach(double sign, double limit) {
    for (var d = 1.0; d < limit; d += 1.0) {
      at
        ..setFrom(probe)
        ..addScaled(lengthwise, sign * d);
      final width = along(across, at) + along(-across, at);
      if (width > narrow * 1.25 + 0.5) return d;
    }
    return limit;
  }

  return deep > wide
      ? (east, west, reach(1.0, south), reach(-1.0, north))
      : (reach(1.0, east), reach(-1.0, west), south, north);
}

/// The height most of [heights] are at, to a quarter of a metre; the
/// lowest of those tied.
double _mostCommon(List<double> heights) {
  final counts = <int, int>{};
  for (final h in heights) {
    final key = (h * 4.0).round();
    counts[key] = (counts[key] ?? 0) + 1;
  }
  final best = counts.entries.reduce(
    (a, b) =>
        b.value > a.value || (b.value == a.value && b.key < a.key) ? b : a,
  );
  // The samples in the winning band, averaged, rather than the band's
  // middle: a floor at 0.1 is at 0.1, not at 0.
  final band = heights.where((h) => (h * 4.0).round() == best.key);
  return band.reduce((a, b) => a + b) / band.length;
}

/// Each of [probes] projected onto the walls of the room it stands in, and
/// blended with its neighbour across a doorway; with [on] false, every
/// probe back to a bare cube.
///
/// [rooms] are in [probes]' order, as [roomsAround] returns them for the
/// probes' positions.
void boxProbes(
  List<ReflectionProbeNode> probes,
  List<CryptRoom> rooms, {
  required bool on,
  double blend = 1.0,
}) {
  for (var i = 0; i < probes.length && i < rooms.length; i++) {
    final probe = probes[i];
    final room = rooms[i];
    probe.box = on
        ? ProbeBox(
            size: room.size,
            center: room.center - room.probe,
            blendDistance: math.min(blend, room.size.x * 0.25),
          )
        : null;
  }
}

/// The mist the crypt lies under: a pool in every pit and a low bank down
/// every corridor, in the level's own fog colour.
///
/// Drawn by the volumetric fog only, so placing these changes nothing while
/// it is off. At most [FogVolumeNode.maxDrawn] are drawn a frame, the first
/// attached first, so [CryptMist.nearest] shows the ones round the eye and
/// hides the rest.
final class CryptMist {
  /// The mist of [rooms], tinted [color], in a level whose player starts
  /// on a floor at [levelFloor]: a room sunk more than [sunk] metres below
  /// it is a pit of its own, filled to that floor.
  CryptMist(
    List<CryptRoom> rooms, {
    required LinearColor color,
    required double levelFloor,
    double sunk = 1.0,
  }) : volumes = List<FogVolumeNode>.unmodifiable(<FogVolumeNode>[
         for (final room in _distinct(rooms)) ...[
           if (room.pit case final pit?)
             _box(
               'pit mist',
               pit.min,
               Vector3(pit.max.x, room.floor + pitHeadroom, pit.max.z),
               density: pitDensity,
               color: color,
               edge: 0.25,
             )
           else if (room.floor < levelFloor - sunk)
             _box(
               'pit mist',
               Vector3(room.min.x, room.floor, room.min.z),
               Vector3(room.max.x, levelFloor + pitHeadroom, room.max.z),
               density: pitDensity,
               color: color,
               edge: 0.25,
             ),
           if (room.isCorridor)
             _box(
               'corridor mist',
               Vector3(room.min.x, room.floor, room.min.z),
               Vector3(room.max.x, room.floor + corridorDepth, room.max.z),
               density: corridorDensity,
               color: color,
               edge: 0.4,
             ),
         ],
       ]);

  /// Every volume, in the rooms' order: a room's pit before its corridor.
  final List<FogVolumeNode> volumes;

  /// [rooms] with each box once: a hall with four probes in it is found
  /// four times, and is one hall.
  static Iterable<CryptRoom> _distinct(List<CryptRoom> rooms) {
    final seen = <(double, double, double, double, double, double)>{};
    return rooms.where(
      (r) => seen.add((r.min.x, r.min.y, r.min.z, r.max.x, r.max.y, r.max.z)),
    );
  }

  /// How far over the floor a pit's mist spills, metres.
  static const double pitHeadroom = 0.4;

  /// A pit's mist, per metre: thick enough that the bottom of a three-metre
  /// pit is a guess.
  static const double pitDensity = 0.9;

  /// How deep the bank down a corridor lies, metres: a shallow fog's
  /// depth under the knee, below the eye.
  static const double corridorDepth = 1.1;

  /// A corridor's bank, per metre.
  static const double corridorDensity = 0.35;

  static FogVolumeNode _box(
    String name,
    Vector3 min,
    Vector3 max, {
    required double density,
    required LinearColor color,
    required double edge,
  }) {
    final size = max - min;
    return FogVolumeNode(
        shape: FogVolumeShape.box,
        density: density,
        color: color,
        edge: edge,
        name: name,
      )
      ..setPositionFrom((min + max)..scale(0.5))
      ..setScale(size.x, size.y, size.z);
  }

  /// Every volume under [parent].
  void addTo(SceneNode parent) {
    for (final volume in volumes) {
      parent.add(volume);
    }
  }

  /// Every volume taken out of the scene it is in.
  void remove() {
    for (final volume in volumes) {
      volume.removeFromParent();
    }
  }

  /// Shows the [FogVolumeNode.maxDrawn] volumes nearest [eye] and hides the
  /// rest, so the frame's few places go to the mist the player can see.
  void nearest(Vector3 eye) {
    if (volumes.length <= FogVolumeNode.maxDrawn) return;
    final at = Vector3.zero();
    final distances = <FogVolumeNode, double>{
      for (final volume in volumes) volume: _distance2(volume, eye, at),
    };
    final byDistance = <FogVolumeNode>[...volumes]
      ..sort((a, b) => distances[a]!.compareTo(distances[b]!));
    for (var i = 0; i < byDistance.length; i++) {
      byDistance[i].isVisible = i < FogVolumeNode.maxDrawn;
    }
  }

  /// The squared distance from [eye] to [volume], read into [at].
  static double _distance2(FogVolumeNode volume, Vector3 eye, Vector3 at) {
    volume.readPosition(at);
    final dx = at.x - eye.x, dy = at.y - eye.y, dz = at.z - eye.z;
    return dx * dx + dy * dy + dz * dz;
  }
}
