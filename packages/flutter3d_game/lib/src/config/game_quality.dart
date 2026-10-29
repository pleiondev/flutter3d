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
/// **[cost] is what the effect was measured to add to a frame**, and it is
/// the order a warm or slow device gives its effects up in: on
/// [QualityPreset.auto], `GameQuality` turns off the costliest effect still
/// drawn before the view lowers its row. The engine's own are measured
/// (see [GameQualityTable] for how, and the order); a game measures its own
/// the same way, or leaves [cost] at nought for one that is never given up.
///
/// Two effects are equal by [id]. A game's own effect takes an id under its
/// own name (`crypt.torchSmoke`), as a setting does.
final class GameEffect {
  /// The effect called [id], drawn from [from] up, given up in the order of
  /// its [cost] when the frame has no room for it, and turned off by
  /// reduced motion when it [moves].
  const GameEffect(
    this.id, {
    this.from = QualityLevel.medium,
    this.moves = false,
    this.cost = 0.0,
  }) : assert(cost >= 0.0);

  /// A screen-space ripple from an explosion or an impact. It moves the
  /// whole picture, so reduced motion turns it off. Its full-screen pass:
  /// 364 ms of the reference frame.
  static const GameEffect shockwave = GameEffect(
    'flutter3d.shockwave',
    moves: true,
    cost: 364.0,
  );

  /// The camera shaking with a blast or a landing. On at every level: it
  /// costs nothing to draw, and reduced motion is what turns it off.
  static const GameEffect cameraShake = GameEffect(
    'flutter3d.cameraShake',
    from: QualityLevel.low,
    moves: true,
  );

  /// Ribbons behind what moves fast: a projectile, a tyre, a dash. Eight
  /// trails: 2 ms of the reference frame.
  static const GameEffect ribbonTrails = GameEffect(
    'flutter3d.ribbonTrails',
    cost: 2.0,
  );

  /// Particles that burst into more particles where they end. Four sparks
  /// from each of a burst's 120: 10 ms of the reference frame.
  static const GameEffect subEmitters = GameEffect(
    'flutter3d.subEmitters',
    cost: 10.0,
  );

  /// Particles that bounce off what the depth buffer shows. The depth
  /// pyramid read back for them: 8 ms of the reference frame.
  static const GameEffect depthCollision = GameEffect(
    'flutter3d.depthCollision',
    from: QualityLevel.high,
    cost: 8.0,
  );

  /// Grass over the ground; its count follows [GameQualityRow.density]. A
  /// field at full density: 54 ms of the reference frame.
  static const GameEffect grass = GameEffect('flutter3d.grass', cost: 54.0);

  /// Volumes of fog: mist in a valley, murk in a pit. Two volumes marched
  /// in 32 steps: 266 ms of the reference frame.
  static const GameEffect fogVolumes = GameEffect(
    'flutter3d.fogVolumes',
    from: QualityLevel.high,
    cost: 266.0,
  );

  /// Shadows from disc and tube lights. One disc lamp's soft shadow in
  /// place of its point shadow: 130 ms of the reference frame.
  static const GameEffect areaShadows = GameEffect(
    'flutter3d.areaShadows',
    from: QualityLevel.high,
    cost: 130.0,
  );

  /// Reflection probes projected onto a room's box and blended. Two probes
  /// boxed against the same two bare came out under the measurement's
  /// noise; one millisecond keeps it above the effects that cost nothing.
  static const GameEffect boxProbes = GameEffect(
    'flutter3d.boxProbes',
    from: QualityLevel.high,
    cost: 1.0,
  );

  /// A video playing on a surface of the world. A 640 × 360 frame written
  /// and drawn every frame: 16 ms of the reference frame.
  static const GameEffect videoSurfaces = GameEffect(
    'flutter3d.videoSurfaces',
    cost: 16.0,
  );

  /// Bones that swing after what carries them: hair, a scarf, a tail —
  /// since 1.0.0-rc.3. Solved on the CPU and drawing nothing of their own:
  /// 8 µs a chain of five a step, the cheapest effect ever given up.
  static const GameEffect springBones = GameEffect(
    'flutter3d.springBones',
    cost: 0.008,
  );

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
    springBones,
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

  /// Milliseconds the effect added to [GameQualityTable]'s reference frame,
  /// nought or more: only its order against the others is read. Nought is
  /// never given up for room.
  final double cost;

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

/// A game's three rows, one row per costly effect it draws, and where each
/// of those effects starts — since 1.0.0-rc.3.
///
/// **A level is a set of effect rows.** [effectsAt] is the set a preset
/// draws: every effect of [effects] whose start ([fromOf]) is at or under
/// the level. With the engine's effects as they come, that is
///
/// | Level | Effects drawn |
/// |---|---|
/// | low | camera shake |
/// | medium | low's, and shockwave, grass, ribbon trails, video surfaces, sub-emitters, spring bones |
/// | high | medium's, and fog volumes, area shadows, box probes, depth collision |
///
/// **[effects] is kept costliest first**, which is the order
/// [QualityPreset.auto] gives them up in on a warm or slow device, before
/// the view lowers its row. The effects were measured on 2026-10-29 on an
/// Apple M3 Pro, headless. Impeller's pass timings come only from the
/// example application built and drawing on the GPU, so each number is the
/// **software rasteriser's pass times** (`FrameResult.passes`): a 320 × 180
/// frame of a lit room — a floor, two walls, four crates, a sun and a
/// shadowed lamp, about 0.46 s a frame — drawn with the effect, interleaved
/// with the same room drawn without it, the median of eleven frames each
/// after three:
///
/// | Effect | Added, ms | Measured as |
/// |---|---|---|
/// | shockwave | 364 | the full-screen ripple's pass |
/// | fog volumes | 266 | two volumes marched in 32 steps |
/// | reef caustics | 150 | the full-screen pass reading its last frame |
/// | area shadows | 130 | a disc lamp's soft shadow for its point one |
/// | grass | 54 | a field at full density |
/// | reef soft coral | 45 | the subsurface look on every surface of the room |
/// | video surfaces | 16 | a 640 × 360 frame written and drawn a frame |
/// | sub-emitters | 10 | four sparks from each of a burst's 120 |
/// | depth collision | 8 | the depth pyramid read back |
/// | ribbon trails | 2 | eight trails |
/// | box probes | 1 | boxed over the same two probes bare: under the noise |
/// | spring bones | 0.008 | a chain of five, solved on the CPU |
/// | hollow wheel sounds | 0.001 | no pass of its own: given up last |
/// | camera shake | 0 | never given up |
///
/// The reef's and the hollow's rows are those games' own effects, listed in
/// their own tables. The rasteriser runs a stage written in the material
/// language — the shockwave, the caustics — through its interpreter, so a
/// full-screen pass weighs more there than on a GPU; the rest is arithmetic
/// per pixel, in proportion.
/// A game's own effects go in by their own measured [GameEffect.cost].
///
/// [standard] is a reasonable start for any game. A game that draws grass
/// on every phone says so with `from:`, and one with effects of its own
/// lists them with the engine's:
///
/// ```dart
/// final table = GameQualityTable(
///   rows: GameQualityTable.standard.rows,
///   effects: [...GameEffect.values, ReefLooks.caustics],
///   from: {GameEffect.grass: QualityLevel.low},
/// );
/// ```
final class GameQualityTable {
  /// A table of [rows], one per [QualityLevel], with a row for each of
  /// [effects] and those of [from] moved to start at another level. Throws
  /// [ArgumentError] when a level has no row or two, or an effect is listed
  /// twice.
  GameQualityTable({
    required List<GameQualityRow> rows,
    List<GameEffect> effects = GameEffect.values,
    Map<GameEffect, QualityLevel> from = const <GameEffect, QualityLevel>{},
  }) : rows = List<GameQualityRow>.unmodifiable(
         <GameQualityRow>[...rows]
           ..sort((a, b) => a.level.rank.compareTo(b.level.rank)),
       ),
       effects = List<GameEffect>.unmodifiable(_costliestFirst(effects)),
       _from = <String, QualityLevel>{
         for (final MapEntry(:key, :value) in from.entries) key.id: value,
       } {
    for (final level in QualityLevel.values) {
      if (this.rows.where((row) => row.level == level).length != 1) {
        throw ArgumentError('a quality table needs one row for $level');
      }
    }
    if (this.effects.toSet().length != this.effects.length) {
      throw ArgumentError('a quality table lists each effect once');
    }
  }

  // Costliest first; equal costs keep the order they were listed in.
  static List<GameEffect> _costliestFirst(List<GameEffect> effects) {
    final indexed =
        <(int, GameEffect)>[
          for (var i = 0; i < effects.length; i++) (i, effects[i]),
        ]..sort((a, b) {
          final byCost = b.$2.cost.compareTo(a.$2.cost);
          return byCost != 0 ? byCost : a.$1.compareTo(b.$1);
        });
    return <GameEffect>[for (final (_, effect) in indexed) effect];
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

  /// One row per effect the game draws, costliest first: the order
  /// [QualityPreset.auto] gives them up in. An effect left out is still
  /// drawn by its level, and never given up for room.
  final List<GameEffect> effects;

  final Map<String, QualityLevel> _from;

  /// The effect rows [level] draws, costliest first: what a preset held at
  /// [level] is.
  List<GameEffect> effectsAt(QualityLevel level) => <GameEffect>[
    for (final effect in effects)
      if (allows(effect, level)) effect,
  ];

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
/// **On auto the costliest effect goes before the picture does.** When a
/// frame is late — the device warm, its budget shrunk by the heat, or the
/// scene heavier — and the view would lower its row, the costliest of the
/// table's effect rows still drawn is given up instead ([effectsShed]), one
/// at a time, until the frames fit or none is left; then the rows come
/// down. They come back the other way round. [onEffectsChanged] says when.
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
  /// chosen under [adaptiveSettings]; [onEffectsChanged] is told when an
  /// effect is given up for room or comes back.
  GameQuality({
    GameQualityTable? table,
    this._preset = QualityPreset.auto,
    this.ceiling = QualityLevel.high,
    this.cameraMotion = 1.0,
    QualityTable? renderTable,
    this.adaptiveSettings = const AdaptiveQualitySettings(enabled: true),
    this.onEffectsChanged,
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
    void Function(GameEffectsChange change)? onEffectsChanged,
  }) => GameQuality(
    table: table,
    onEffectsChanged: onEffectsChanged,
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

  /// Told each time [QualityPreset.auto] gives an effect up for room or
  /// brings one back, which is when a game that read [allows] once reads it
  /// again. Null tells nobody.
  final void Function(GameEffectsChange change)? onEffectsChanged;

  QualityPreset _preset;
  late AdaptiveQuality _adaptive;
  final List<GameEffect> _shed = <GameEffect>[];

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

  /// Whether [effect] is drawn now: at [level] by [table], not given up for
  /// room ([effectsShed]), and not while the player keeps none of the
  /// camera's motion when it [GameEffect.moves].
  bool allows(GameEffect effect) =>
      _drawable(effect, level) && !_shed.contains(effect);

  /// The effects [QualityPreset.auto] has given up for room, in the order
  /// they went: the costliest drawn first. Empty on a held preset, which
  /// draws every effect of its level whatever the frames cost.
  List<GameEffect> get effectsShed => List<GameEffect>.unmodifiable(_shed);

  bool _drawable(GameEffect effect, QualityLevel level) =>
      !(effect.moves && cameraMotion <= 0.0) && table.allows(effect, level);

  /// The costliest of [table]'s effect rows drawn at [level] and not given
  /// up yet, or null when none with a cost is left.
  GameEffect? _costliestDrawn(QualityLevel level) {
    for (final effect in table.effects) {
      if (effect.cost <= 0.0) return null;
      if (_drawable(effect, level) && !_shed.contains(effect)) return effect;
    }
    return null;
  }

  void _give(GameEffect effect) {
    _shed.add(effect);
    onEffectsChanged?.call(
      GameEffectsChange(effect: effect, shed: true, effectsShed: effectsShed),
    );
  }

  void _bringBack() {
    final effect = _shed.removeLast();
    onEffectsChanged?.call(
      GameEffectsChange(effect: effect, shed: false, effectsShed: effectsShed),
    );
  }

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
    if (_shed.isNotEmpty) {
      // A new preset starts with every effect of its level: what was given
      // up was given up for the frames of the one before.
      final back = List<GameEffect>.of(_shed.reversed);
      _shed.clear();
      for (final effect in back) {
        onEffectsChanged?.call(
          GameEffectsChange(effect: effect, shed: false, effectsShed: const []),
        );
      }
    }
    if (held == null) {
      return AdaptiveQuality(
        renderTable,
        settings: adaptiveSettings,
        policy: _Shedding(this),
      );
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

/// What [GameQuality.onEffectsChanged] is told: one effect given up for
/// room on [QualityPreset.auto], or brought back — since 1.0.0-rc.3.
final class GameEffectsChange {
  /// [effect] given up when [shed], brought back when not, leaving
  /// [effectsShed].
  const GameEffectsChange({
    required this.effect,
    required this.shed,
    required this.effectsShed,
  });

  /// The effect that went or came back.
  final GameEffect effect;

  /// Whether [effect] was given up; false when it came back.
  final bool shed;

  /// Every effect given up now, in the order they went.
  final List<GameEffect> effectsShed;

  @override
  String toString() =>
      'GameEffectsChange(${shed ? 'shed' : 'back'} ${effect.id})';
}

/// On [QualityPreset.auto], the effects given up before the rows: the
/// costliest drawn goes when a frame is late and the view would step down,
/// and they come back, last gone first, when the frames have had room for
/// [AdaptiveQualitySettings.climbFrames] running.
///
/// The view's own rule decides when a frame no longer fits: the frame's
/// time against the budget, which the device's heat shrinks
/// ([AdaptiveQualitySettings.thermalBudgetShare]). This one only answers
/// what goes first.
final class _Shedding extends QualityPolicy {
  _Shedding(this.quality);

  final GameQuality quality;

  /// Frames after an effect goes before the next may while the frames are
  /// only tight: the frame's time reaches the controller a frame or two
  /// late.
  static const int _settleFrames = 3;

  int _settle = 0;
  int _roomFor = 0;
  // The row the first effect went at: rows under it come back before the
  // effects, rows above it after them, the reverse of how they went.
  int _shedAt = -1;

  @override
  int? choose(QualityContext context) {
    final settings = quality.adaptiveSettings;
    final budget =
        settings.budget.inMicroseconds *
        settings.thermalBudgetShare(context.thermalPressure);
    if (_settle > 0) _settle--;
    final shed = quality._shed;
    if (context.choice > context.current) {
      _roomFor = 0;
      final level = quality.table
          .levelAt(context.table.rows[context.current].setting)
          .atMost(quality.ceiling);
      final next = quality._costliestDrawn(level);
      if (next == null) return null;
      // A frame over the whole budget is late now, and one goes each frame;
      // one only tight waits to see what the last to go gave back.
      final late = context.micros > budget;
      if (context.micros > budget * settings.headroom &&
          (late || _settle == 0)) {
        if (shed.isEmpty) _shedAt = context.current;
        quality._give(next);
        _settle = _settleFrames;
      }
      // Held while an effect is left to give up: the view's estimate comes
      // down slower than the frame does once one has gone.
      return context.current;
    }
    if (shed.isEmpty || context.current > _shedAt) {
      _roomFor = 0;
      return null;
    }
    if (context.micros <= budget * settings.restoreHeadroom) {
      _roomFor++;
      if (_roomFor >= settings.climbFrames) {
        _roomFor = 0;
        quality._bringBack();
      }
    } else {
      _roomFor = 0;
    }
    // The rows above the one the effects went at wait for them.
    return context.choice < context.current && shed.isNotEmpty
        ? context.current
        : null;
  }
}

/// A policy that answers one row whatever the frames cost.
final class _Pinned extends QualityPolicy {
  const _Pinned(this.index);

  final int index;

  @override
  int? choose(QualityContext context) => index;
}
