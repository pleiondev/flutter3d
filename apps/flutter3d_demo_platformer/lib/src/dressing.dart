/// What a level's hazards are drawn as, and what stands about them to be
/// drawn too: which pits hold water and which molten metal, where water
/// spills into them over a ledge, where wood floats on them and where fires
/// burn — read from the level document.
///
/// **The level says it, on the pit itself.** A hazard that holds a liquid
/// carries it in its properties, beside its size and its damage:
///
///     {"type": "hazard", "name": "the deep", ...,
///      "props": {"size": [...], "instant": true,
///                "liquid": "water", "surface": -0.45,
///                "pours": [{"at": [12.0, 143.6], "rate": 0.08,
///                           "culvert": 0.7, "width": 1.5}],
///                "afloat": [{"at": [-16.0, 88.0], "raft": true}],
///                "coals": [[-19.0, -2.5, 43.0]]}}
///
/// and the braziers, which stand in no pit, are a list at the level's top:
/// `"braziers": [{"at": [-17.5, 0.0, -12.0]}]`. Until rc.3 this was a table
/// in the game keyed by the level's name, so a level renamed in the editor
/// lost its water and a new one could have none.
///
/// A hazard named here is still the same trigger volume it always was,
/// hurting as it always did; what the dressing adds is the water and the
/// fire in it, which `RunElements` builds into the run — the water holds
/// the runner up and back, a brazier burns them — and `LevelElements`
/// draws. So a change to it is a change to the run: the level's tapes are
/// recorded again with it. A level that says nothing keeps the red boxes it
/// has always had.
library;

import 'package:flutter3d_sim/flutter3d_sim.dart' show EntityDef, Level;

/// Water welling up at ([x], [z]) on a ledge over the pit named [into], at
/// [rate] m³/s, and running to the ledge's lip through a culvert [culvert]
/// metres under the ledge's top and [width] metres wide, whose mouth it
/// pours out of.
typedef Pour = ({
  String into,
  double x,
  double z,
  double rate,
  double culvert,
  double width,
});

/// A piece of wood floating on the pit named [pool], put in at ([x], [z]);
/// a [raft] of three logs where it is true, a plank where it is not.
typedef Afloat = ({String pool, double x, double z, bool raft});

/// What one pit holds, as its hazard says.
typedef _Pit = ({
  String name,
  bool molten,
  double surface,
  List<Pour> pours,
  List<Afloat> afloat,
  List<(double, double, double)> coals,
});

/// What one level dresses its hazards as.
final class Dressing {
  /// A level dressed with nothing unless told: [water] and [molten] pits by
  /// name, [spills], wood [afloat], [braziers] and [heaps].
  const Dressing({
    this.water = const <String, double>{},
    this.molten = const <String, double>{},
    this.spills = const <Pour>[],
    this.afloat = const <Afloat>[],
    this.braziers = const <(double, double, double)>[],
    this.heaps = const <(double, double, double)>[],
  });

  /// The hazards drawn as water, by name, and the height its surface is
  /// filled to, m: a little under the floor round the pit, so the bank
  /// stands over it.
  final Map<String, double> water;

  /// The hazards drawn as molten metal, by name, and its surface's height.
  final Map<String, double> molten;

  /// Where water spills into a pit over a ledge.
  final List<Pour> spills;

  /// The wood on the water, in the order the level's pits list it.
  final List<Afloat> afloat;

  /// Iron braziers of burning coal and wood, by where each stands.
  final List<(double, double, double)> braziers;

  /// Heaps of burning coal lying on the floor of a molten pit, by where
  /// each lies.
  final List<(double, double, double)> heaps;

  /// Whether there is anything at all to draw.
  bool get isEmpty =>
      water.isEmpty && molten.isEmpty && braziers.isEmpty && heaps.isEmpty;

  /// The key at the top of a level document its braziers are listed under.
  static const String braziersKey = 'braziers';

  /// What [level] dresses its hazards as: each hazard holding a `liquid`
  /// with its `surface`, and the level's [braziersKey]. Nothing for a level
  /// that says none of it.
  ///
  /// Throws a [FormatException] for a `liquid` that is neither `water` nor
  /// `molten`, or a pour, a piece of wood, a heap or a brazier without its
  /// place: a level that meant water and got none would play another run.
  static Dressing of(Level level) {
    final pits = <_Pit>[
      for (final entity in level.entities)
        ?_pit(entity),
    ];
    return Dressing(
      water: <String, double>{
        for (final p in pits)
          if (!p.molten) p.name: p.surface,
      },
      molten: <String, double>{
        for (final p in pits)
          if (p.molten) p.name: p.surface,
      },
      spills: <Pour>[for (final p in pits) ...p.pours],
      afloat: <Afloat>[for (final p in pits) ...p.afloat],
      heaps: <(double, double, double)>[for (final p in pits) ...p.coals],
      braziers: switch (level.unknown[braziersKey]) {
        null => const <(double, double, double)>[],
        final List<Object?> rows => <(double, double, double)>[
          for (final row in rows) _point(_at(row, 3, braziersKey)),
        ],
        final other => throw FormatException(
          '"$braziersKey" is a list of braziers, not $other',
        ),
      },
    );
  }

  /// What the hazard [entity] holds, or null for one that holds no liquid.
  static _Pit? _pit(EntityDef entity) {
    final liquid = entity.string('liquid');
    final name = entity.name;
    if (liquid == null || name == null) return null;
    final where = 'hazard "$name"';
    final molten = switch (liquid) {
      'water' => false,
      'molten' => true,
      _ => throw FormatException(
        '$where holds "$liquid"; a pit holds "water" or "molten"',
      ),
    };
    final surface =
        entity.number('surface') ??
        (throw FormatException('$where holds $liquid with no "surface"'));
    List<Object?> rows(String key) => switch (entity.properties[key]) {
      null => const <Object?>[],
      final List<Object?> list => list,
      final other => throw FormatException(
        '$where: "$key" is a list, not $other',
      ),
    };
    return (
      name: name,
      molten: molten,
      surface: surface,
      pours: <Pour>[
        for (final row in rows('pours'))
          () {
            final at = _at(row, 2, '$where\'s pours');
            final pour = row! as Map<String, Object?>;
            return (
              into: name,
              x: at[0],
              z: at[1],
              rate: _number(pour, 'rate', where),
              culvert: _number(pour, 'culvert', where),
              width: _number(pour, 'width', where),
            );
          }(),
      ],
      afloat: <Afloat>[
        for (final row in rows('afloat'))
          () {
            final at = _at(row, 2, '$where\'s afloat');
            final raft = (row! as Map<String, Object?>)['raft'] == true;
            return (pool: name, x: at[0], z: at[1], raft: raft);
          }(),
      ],
      coals: <(double, double, double)>[
        for (final row in rows('coals')) _point(_numbers(row, 3, where)),
      ],
    );
  }

  /// The [count] numbers of the `at` of [row], an object of [where]'s.
  static List<double> _at(Object? row, int count, String where) =>
      switch (row) {
        {'at': final Object? at} => _numbers(at, count, where),
        _ => throw FormatException('every one of $where has an "at"'),
      };

  /// [value] as a list of [count] numbers.
  static List<double> _numbers(Object? value, int count, String where) =>
      switch (value) {
        final List<Object?> list
            when list.length == count && list.every((v) => v is num) =>
          <double>[for (final v in list) (v! as num).toDouble()],
        _ => throw FormatException(
          '$where: $value is not a place of $count numbers',
        ),
      };

  static (double, double, double) _point(List<double> p) => (p[0], p[1], p[2]);

  static double _number(Map<String, Object?> row, String key, String where) =>
      switch (row[key]) {
        final num n => n.toDouble(),
        _ => throw FormatException('$where: a pour with no "$key"'),
      };
}
