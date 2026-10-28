import 'package:flutter3d/flutter3d.dart'
    show
        AdaptiveQuality,
        AdaptiveQualitySettings,
        DeviceClass,
        QualityContext,
        QualityPolicy,
        QualityRow,
        QualitySetting,
        QualityTable,
        RenderStep;

import 'accommodations.dart';
import 'game_config.dart';

/// How much a game draws: low, medium or high — since 1.0.0-rc.3.
///
/// An open value class rather than an enum (ARCHITECTURE.md §13.1), ordered
/// by [rank], so a level added in a minor is not a break for every `switch`
/// written against three.
final class QualityLevel {
  const QualityLevel._(this.name, this.rank);

  /// The least a game draws: a smaller picture, the costly effects off.
  static const QualityLevel low = QualityLevel._('low', 0);

  /// The picture at full size, with the costliest effects off and the
  /// elements drawn light: what a phone draws by default.
  static const QualityLevel medium = QualityLevel._('medium', 1);

  /// Everything the game has: what a desktop draws by default.
  static const QualityLevel high = QualityLevel._('high', 2);

  /// Every level this version names, lowest first. A later version adds;
  /// nothing is removed or renamed within a major.
  static const List<QualityLevel> values = <QualityLevel>[low, medium, high];

  /// The level called [name], or null for a name this version does not know.
  static QualityLevel? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// `low`, `medium` or `high`.
  final String name;

  /// Higher draws more: the order levels compare in.
  final int rank;

  /// Whichever of this and [other] draws less.
  QualityLevel atMost(QualityLevel other) => other.rank < rank ? other : this;

  @override
  String toString() => name;
}

/// What the player picks in the settings: one of the three
/// [QualityLevel]s, held, or [auto] — since 1.0.0-rc.3.
///
/// Written to the settings file by [name] under
/// [GameSettingKeys.qualityPreset].
final class QualityPreset {
  const QualityPreset._(this.name, this.level);

  /// [QualityLevel.low], held.
  static const QualityPreset low = QualityPreset._('low', QualityLevel.low);

  /// [QualityLevel.medium], held.
  static const QualityPreset medium = QualityPreset._(
    'medium',
    QualityLevel.medium,
  );

  /// [QualityLevel.high], held.
  static const QualityPreset high = QualityPreset._('high', QualityLevel.high);

  /// The level follows what the frames cost on this device and how warm it
  /// is: `AdaptiveQuality` with the view's heat.
  static const QualityPreset auto = QualityPreset._('auto', null);

  /// Every preset this version names, in the order a settings row offers
  /// them. A later version adds; nothing is removed or renamed within a
  /// major.
  static const List<QualityPreset> values = <QualityPreset>[
    low,
    medium,
    high,
    auto,
  ];

  /// The preset called [name], or null for a name this version does not
  /// know, or none.
  static QualityPreset? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// `low`, `medium`, `high` or `auto`.
  final String name;

  /// The level held, or null for [auto].
  final QualityLevel? level;

  @override
  String toString() => name;
}

/// One effect a game turns on and off with its quality, by id — since
/// 1.0.0-rc.3.
///
/// **Every effect a game adds enters through here.** A shockwave, a ribbon
/// trail, a fog volume or a field of grass costs something on a phone, and
/// a game that switched each on where it was written would have a dozen
/// guesses about which device can afford what. Asking `GameQuality.allows`
/// instead keeps the answer in one table a player moves with one setting.
///
/// [from] is the lowest level the effect is drawn at, which a game's
/// [GameQualityTable] can move. [moves] marks an effect that moves the
/// picture itself — a shockwave's ripple, a shake — which the player's
/// reduced motion turns off whatever the level.
///
/// Two effects are equal by [id]. A game's own effect takes an id under its
/// own name (`crypt.torchSmoke`), as a setting does.
final class GameEffect {
  /// The effect called [id], drawn from [from] up, and turned off by reduced
  /// motion when it [moves].
  const GameEffect(
    this.id, {
    this.from = QualityLevel.medium,
    this.moves = false,
  });

  /// A screen-space ripple from an explosion or an impact. It moves the
  /// whole picture, so reduced motion turns it off.
  static const GameEffect shockwave = GameEffect(
    'flutter3d.shockwave',
    moves: true,
  );

  /// The camera shaking with a blast or a landing. On at every level: it
  /// costs nothing to draw, and reduced motion is what turns it off.
  static const GameEffect cameraShake = GameEffect(
    'flutter3d.cameraShake',
    from: QualityLevel.low,
    moves: true,
  );

  /// Ribbons behind what moves fast: a projectile, a tyre, a dash.
  static const GameEffect ribbonTrails = GameEffect('flutter3d.ribbonTrails');

  /// Particles that burst into more particles where they end.
  static const GameEffect subEmitters = GameEffect('flutter3d.subEmitters');

  /// Particles that bounce off what the depth buffer shows.
  static const GameEffect depthCollision = GameEffect(
    'flutter3d.depthCollision',
    from: QualityLevel.high,
  );

  /// Grass over the ground; its count follows [GameQualityRow.density].
  static const GameEffect grass = GameEffect('flutter3d.grass');

  /// Volumes of fog: mist in a valley, murk in a pit.
  static const GameEffect fogVolumes = GameEffect(
    'flutter3d.fogVolumes',
    from: QualityLevel.high,
  );

  /// Shadows from disc and tube lights.
  static const GameEffect areaShadows = GameEffect(
    'flutter3d.areaShadows',
    from: QualityLevel.high,
  );

  /// Reflection probes projected onto a room's box and blended.
  static const GameEffect boxProbes = GameEffect(
    'flutter3d.boxProbes',
    from: QualityLevel.high,
  );

  /// A video playing on a surface of the world.
  static const GameEffect videoSurfaces = GameEffect('flutter3d.videoSurfaces');

  /// The engine's own effects, in the order above. A game's own effects,
  /// under its own name, are not listed: they are its table's to know.
  static const List<GameEffect> values = <GameEffect>[
    shockwave,
    cameraShake,
    ribbonTrails,
    subEmitters,
    depthCollision,
    grass,
    fogVolumes,
    areaShadows,
    boxProbes,
    videoSurfaces,
  ];

  /// The engine's effect called [id], or null for an id this version does
  /// not know, a game's own among them.
  static GameEffect? byName(String id) {
    for (final value in values) {
      if (value.id == id) return value;
    }
    return null;
  }

  /// The id the effect is known by, `<namespace>.<name>`.
  final String id;

  /// The lowest level the effect is drawn at, unless a table moves it.
  final QualityLevel from;

  /// Whether the effect moves the picture, so reduced motion turns it off.
  final bool moves;

  @override
  bool operator ==(Object other) => other is GameEffect && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'GameEffect($id)';
}

/// What one [QualityLevel] draws — since 1.0.0-rc.3.
final class GameQualityRow {
  /// The row of [level]: the renderer's levers at [setting], the elements
  /// drawn in full when [fullElements], and [density] of the grass and the
  /// particles a game scales.
  const GameQualityRow({
    required this.level,
    required this.setting,
    required this.fullElements,
    required this.density,
  }) : assert(density > 0.0 && density <= 1.0);

  /// The level this row is.
  final QualityLevel level;

  /// The render scale and effect tier the view draws at while this row is
  /// held. At [QualitySetting.full] the view draws the game's own settings
  /// untouched.
  final QualitySetting setting;

  /// Whether the waters and fires draw everything, or their light version:
  /// `ElementsQuality.of(phone: !fullElements)`, which
  /// `flutter3d_game_physics`' `elementsQualityOf` reads from a row.
  final bool fullElements;

  /// The share of grass blades and scaled particles drawn, above nought
  /// and at most one.
  final double density;

  @override
  String toString() => 'GameQualityRow($level, $setting)';
}

/// A game's three rows and where each of its effects starts — since
/// 1.0.0-rc.3.
///
/// [standard] is a reasonable start for any game. A game that draws grass
/// on every phone says so with `from:`:
///
/// ```dart
/// final table = GameQualityTable(
///   rows: GameQualityTable.standard.rows,
///   from: {GameEffect.grass: QualityLevel.low},
/// );
/// ```
final class GameQualityTable {
  /// A table of [rows], one per [QualityLevel], with the effects of [from]
  /// moved to start at another level. Throws [ArgumentError] when a level
  /// has no row or two.
  GameQualityTable({
    required List<GameQualityRow> rows,
    Map<GameEffect, QualityLevel> from = const <GameEffect, QualityLevel>{},
  }) : rows = List<GameQualityRow>.unmodifiable(
         <GameQualityRow>[...rows]
           ..sort((a, b) => a.level.rank.compareTo(b.level.rank)),
       ),
       _from = <String, QualityLevel>{
         for (final MapEntry(:key, :value) in from.entries) key.id: value,
       } {
    for (final level in QualityLevel.values) {
      if (this.rows.where((row) => row.level == level).length != 1) {
        throw ArgumentError('a quality table needs one row for $level');
      }
    }
  }

  /// High draws the game's own settings untouched with the elements in full;
  /// medium keeps the picture at full size with the elements light and the
  /// grass at six tenths; low draws at seven tenths of the size, at the
  /// second effect tier, with a third of the grass.
  static final GameQualityTable standard = GameQualityTable(
    rows: const <GameQualityRow>[
      GameQualityRow(
        level: QualityLevel.low,
        setting: QualitySetting(renderScale: 0.7, tier: 2),
        fullElements: false,
        density: 0.35,
      ),
      GameQualityRow(
        level: QualityLevel.medium,
        setting: QualitySetting.full,
        fullElements: false,
        density: 0.6,
      ),
      GameQualityRow(
        level: QualityLevel.high,
        setting: QualitySetting.full,
        fullElements: true,
        density: 1.0,
      ),
    ],
  );

  /// One row per level, lowest first.
  final List<GameQualityRow> rows;

  final Map<String, QualityLevel> _from;

  /// The row of [level].
  GameQualityRow operator [](QualityLevel level) =>
      rows.firstWhere((row) => row.level == level);

  /// The lowest level [effect] is drawn at in this table.
  QualityLevel fromOf(GameEffect effect) => _from[effect.id] ?? effect.from;

  /// Whether [effect] is drawn at [level].
  bool allows(GameEffect effect, QualityLevel level) =>
      level.rank >= fromOf(effect).rank;

  /// The level an `AdaptiveQuality` row at [setting] stands for: high while
  /// nothing is reduced, medium through the first effect tier down to six
  /// tenths of the size, low past either.
  QualityLevel levelAt(QualitySetting setting) {
    if (setting.tier == 0 && setting.renderScale >= 0.85) {
      return QualityLevel.high;
    }
    if (setting.tier <= 1 && setting.renderScale >= 0.6) {
      return QualityLevel.medium;
    }
    return QualityLevel.low;
  }
}

/// The quality a game draws at, from the player's preset and, on [auto],
/// the frames themselves — since 1.0.0-rc.3.
///
/// **One controller for the view and for the game.** [adaptive] is handed
/// to the view (`ViewSettings(quality:)`), which draws every frame at its
/// row and feeds the frame's time and the device's heat back into it. The
/// game asks [level], [row] and [allows] for what it draws itself — grass,
/// trails, a shockwave — so the picture and the effects come down together.
/// A held preset pins the view at its row; [QualityPreset.auto] lets it move.
///
/// **A look, never the simulation.** Nothing here is read by a step, so a
/// replay is the same at every preset.
///
/// ```dart
/// final quality = GameQuality.of(config, Accommodations.of(context),
///     phone: touch);
/// Flutter3dView(view: ViewSettings(quality: quality.adaptive), ...);
/// if (quality.allows(GameEffect.shockwave)) post.add(shockwave);
/// ```
final class GameQuality {
  /// A controller over [table] (the [GameQualityTable.standard] one when
  /// null) at [preset], never above [ceiling] on [QualityPreset.auto],
  /// keeping [cameraMotion] of the camera's involuntary motion, with the
  /// view's rows from [renderTable] (the desktop's measured one when null)
  /// chosen under [adaptiveSettings].
  GameQuality({
    GameQualityTable? table,
    this._preset = QualityPreset.auto,
    this.ceiling = QualityLevel.high,
    this.cameraMotion = 1.0,
    QualityTable? renderTable,
    this.adaptiveSettings = const AdaptiveQualitySettings(enabled: true),
  }) : table = table ?? GameQualityTable.standard,
       renderTable = renderTable ?? QualityTable.of(DeviceClass.desktop) {
    _adaptive = _make();
  }

  /// A controller at the player's preset from [settings], their camera
  /// motion with [system]'s as the fallback, and the device's default when
  /// they have not chosen: medium on a [phone], high elsewhere, and on
  /// [QualityPreset.auto] never above medium on a phone.
  factory GameQuality.of(
    GameSettings settings,
    Accommodations system, {
    required bool phone,
    GameQualityTable? table,
    QualityTable? renderTable,
  }) => GameQuality(
    table: table,
    preset: presetOf(settings, phone: phone),
    ceiling: phone ? QualityLevel.medium : QualityLevel.high,
    cameraMotion: cameraMotionOf(settings, system),
    renderTable:
        renderTable ??
        QualityTable.of(phone ? DeviceClass.phone : DeviceClass.desktop),
  );

  /// The preset in [settings], or the device's default when the player has
  /// not chosen one: [QualityPreset.medium] on a [phone], which draws as a
  /// phone drew before there were presets, and [QualityPreset.high]
  /// elsewhere, which draws the game's own settings untouched.
  static QualityPreset presetOf(GameSettings settings, {required bool phone}) =>
      QualityPreset.byName(settings.valueOf(GameSettingKeys.qualityPreset)) ??
      (phone ? QualityPreset.medium : QualityPreset.high);

  /// How much of the camera's involuntary motion the player keeps: their
  /// choice, or [system]'s.
  static double cameraMotionOf(GameSettings settings, Accommodations system) =>
      settings.chosenValueOf(GameSettingKeys.cameraMotion) ??
      system.cameraMotion;

  /// What each level draws, and where each effect starts.
  final GameQualityTable table;

  /// The view's measured rows, which [adaptive] chooses between.
  final QualityTable renderTable;

  /// What [adaptive] aims at on [QualityPreset.auto].
  final AdaptiveQualitySettings adaptiveSettings;

  /// The highest level [QualityPreset.auto] reaches. A held preset is the
  /// player's and is not capped.
  final QualityLevel ceiling;

  /// How much of the camera's involuntary motion the player keeps, from
  /// nought to one. At nought every effect that [GameEffect.moves] is off.
  double cameraMotion;

  QualityPreset _preset;
  late AdaptiveQuality _adaptive;

  /// The preset the player chose.
  QualityPreset get preset => _preset;

  /// Picks [value]; a different preset makes a new [adaptive], which the
  /// game hands to its view again.
  set preset(QualityPreset value) {
    if (value == _preset) return;
    _preset = value;
    _adaptive = _make();
  }

  /// The controller the view draws with, `ViewSettings(quality:)`. The same
  /// object until [preset] changes, so the view keeps what it measured.
  AdaptiveQuality get adaptive => _adaptive;

  /// The level drawn at: the preset's, or on [QualityPreset.auto] the one
  /// [adaptive]'s row stands for, no higher than [ceiling].
  QualityLevel get level =>
      _preset.level ?? table.levelAt(_adaptive.row.setting).atMost(ceiling);

  /// What [level] draws.
  GameQualityRow get row => table[level];

  /// Whether [effect] is drawn now: at [level] by [table], and not while
  /// the player keeps none of the camera's motion when it [GameEffect.moves].
  bool allows(GameEffect effect) =>
      !(effect.moves && cameraMotion <= 0.0) && table.allows(effect, level);

  /// Reads the player's preset and camera motion from [settings] again,
  /// with [system]'s as the fallback; answers whether [adaptive] changed,
  /// which is when the game hands its view the new one.
  bool update(
    GameSettings settings,
    Accommodations system, {
    required bool phone,
  }) {
    final before = _adaptive;
    preset = presetOf(settings, phone: phone);
    cameraMotion = cameraMotionOf(settings, system);
    return !identical(before, _adaptive);
  }

  AdaptiveQuality _make() {
    final held = _preset.level;
    if (held == null) {
      return AdaptiveQuality(renderTable, settings: adaptiveSettings);
    }
    final setting = table[held].setting;
    final index = renderTable.rows.indexWhere(
      (QualityRow row) => row.setting == setting,
    );
    // Held: nothing is shed, and every frame lands back on the row.
    return AdaptiveQuality(
      renderTable,
      settings: adaptiveSettings.copyWith(
        enabled: true,
        sheddable: const <RenderStep>{},
      ),
      policy: _Pinned(index < 0 ? 0 : index),
    );
  }
}

/// A policy that answers one row whatever the frames cost.
final class _Pinned extends QualityPolicy {
  const _Pinned(this.index);

  final int index;

  @override
  int? choose(QualityContext context) => index;
}
