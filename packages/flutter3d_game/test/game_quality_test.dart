/// The quality a game draws at: the player's preset, the frames on auto,
/// and the effects that come and go with it.
///
///     flutter test test/game_quality_test.dart
library;

import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

/// A desktop table where every row costs its share of the full frame, so a
/// slow frame has somewhere cheaper to go.
QualityTable _table() => QualityTable(
  deviceClass: DeviceClass.desktop,
  rows: <QualityRow>[
    for (final setting in QualitySetting.grid)
      QualityRow(
        setting,
        cost:
            setting.renderScale *
            setting.renderScale *
            (1.0 - setting.tier * 0.2),
        flip: (1.0 - setting.renderScale) + setting.tier * 0.05,
      ),
  ],
);

void main() {
  test('a player who has not chosen gets what the device drew before', () {
    // Mutation: default a phone to high and its waters draw in full, which
    // a phone did not do before there were presets.
    const settings = GameSettings();
    expect(GameQuality.presetOf(settings, phone: false), QualityPreset.high);
    expect(GameQuality.presetOf(settings, phone: true), QualityPreset.medium);

    final desktop = GameQuality.of(
      settings,
      const Accommodations(),
      phone: false,
      renderTable: _table(),
    );
    expect(desktop.row.setting, QualitySetting.full);
    expect(desktop.row.fullElements, isTrue);
    final phone = GameQuality.of(
      settings,
      const Accommodations(),
      phone: true,
      renderTable: _table(),
    );
    expect(phone.row.setting, QualitySetting.full);
    expect(phone.row.fullElements, isFalse);
  });

  test('the preset is read by name, and a name it does not know is the '
      'default', () {
    final chosen = const GameSettings().withValue(
      GameSettingKeys.qualityPreset,
      'low',
    );
    expect(GameQuality.presetOf(chosen, phone: false), QualityPreset.low);
    final unknown = const GameSettings().withValue(
      GameSettingKeys.qualityPreset,
      'ultra',
    );
    expect(GameQuality.presetOf(unknown, phone: false), QualityPreset.high);
  });

  test('a held preset draws the view at its row whatever the frames cost', () {
    // Mutation: leave the pin out and a slow frame steps a held low preset
    // to the table's cheapest row, or a held high one down at all.
    final quality = GameQuality(
      preset: QualityPreset.high,
      renderTable: _table(),
    );
    for (var i = 0; i < 40; i++) {
      quality.adaptive.recordFrame(60000);
    }
    expect(quality.adaptive.row.setting, QualitySetting.full);
    const full = RenderSettings();
    expect(identical(quality.adaptive.apply(full), full), isTrue);

    quality.preset = QualityPreset.low;
    for (var i = 0; i < 3; i++) {
      quality.adaptive.recordFrame(1000);
    }
    expect(
      quality.adaptive.row.setting,
      GameQualityTable.standard[QualityLevel.low].setting,
    );
    expect(quality.level, QualityLevel.low);
  });

  test('auto gives its effects up, then comes down with slow frames', () {
    final quality = GameQuality(renderTable: _table());
    expect(quality.level, QualityLevel.high);
    expect(quality.allows(GameEffect.fogVolumes), isTrue);

    final slow = quality.adaptive.settings.budget.inMicroseconds * 4;
    for (var i = 0; i < 30; i++) {
      quality.adaptive.recordFrame(slow);
    }

    expect(
      quality.effectsShed,
      GameQualityTable.standard
          .effectsAt(QualityLevel.high)
          .where((e) => e.cost > 0.0),
      reason: 'every effect with a cost goes before the picture does',
    );
    expect(quality.level, isNot(QualityLevel.high));
    expect(
      quality.allows(GameEffect.fogVolumes),
      isFalse,
      reason: 'a fog volume is a high-level effect',
    );
    expect(quality.allows(GameEffect.cameraShake), isTrue);
  });

  test('auto never climbs past the ceiling', () {
    final quality = GameQuality(
      ceiling: QualityLevel.medium,
      renderTable: _table(),
    );
    expect(quality.adaptive.row.setting, QualitySetting.full);
    expect(quality.level, QualityLevel.medium);
  });

  test('reduced motion turns off what moves the picture at every level', () {
    // Mutation: drop the motion gate and a player who asked the system for
    // less movement still gets a ripple across the screen on every blast.
    final quality = GameQuality(
      preset: QualityPreset.high,
      renderTable: _table(),
    );
    expect(quality.allows(GameEffect.shockwave), isTrue);
    expect(quality.allows(GameEffect.cameraShake), isTrue);

    quality.update(
      const GameSettings(),
      const Accommodations(reduceMotion: true),
      phone: false,
    );

    expect(quality.allows(GameEffect.shockwave), isFalse);
    expect(quality.allows(GameEffect.cameraShake), isFalse);
    expect(
      quality.allows(GameEffect.ribbonTrails),
      isTrue,
      reason: 'a trail does not move the picture',
    );
  });

  test(
    'the engine\'s effects are listed and found by id, a game\'s are not',
    () {
      // Mutation: leave one out of `values`, and byName loses it.
      for (final effect in GameEffect.values) {
        expect(GameEffect.byName(effect.id), same(effect));
      }
      expect(GameEffect.values, hasLength(11));
      expect(GameEffect.values.map((e) => e.id).toSet(), hasLength(11));
      expect(GameEffect.byName('crypt.dressing'), isNull);
    },
  );

  test('a game moves where an effect starts', () {
    final table = GameQualityTable(
      rows: GameQualityTable.standard.rows,
      from: <GameEffect, QualityLevel>{GameEffect.grass: QualityLevel.low},
    );
    expect(table.allows(GameEffect.grass, QualityLevel.low), isTrue);
    expect(
      GameQualityTable.standard.allows(GameEffect.grass, QualityLevel.low),
      isFalse,
    );
  });

  test('a table with a level missing is refused', () {
    expect(
      () => GameQualityTable(
        rows: GameQualityTable.standard.rows.take(2).toList(),
      ),
      throwsArgumentError,
    );
  });

  test('update answers whether the view needs the new controller', () {
    final quality = GameQuality.of(
      const GameSettings(),
      const Accommodations(),
      phone: false,
      renderTable: _table(),
    );
    final before = quality.adaptive;
    expect(
      quality.update(
        const GameSettings(),
        const Accommodations(),
        phone: false,
      ),
      isFalse,
    );
    expect(identical(quality.adaptive, before), isTrue);
    expect(
      quality.update(
        const GameSettings().withValue(GameSettingKeys.qualityPreset, 'auto'),
        const Accommodations(),
        phone: false,
      ),
      isTrue,
    );
    expect(quality.preset, QualityPreset.auto);
  });

  group('the effect rows', () {
    test('are kept costliest first, each once', () {
      // Mutation: keep them in the order listed, and heat gives up camera
      // shake's nothing before a fog volume's march.
      final effects = GameQualityTable.standard.effects;
      for (var i = 1; i < effects.length; i++) {
        expect(
          effects[i - 1].cost,
          greaterThanOrEqualTo(effects[i].cost),
          reason: '${effects[i - 1]} before ${effects[i]}',
        );
      }
      expect(effects.first, GameEffect.shockwave);
      expect(effects.last, GameEffect.cameraShake);
      expect(
        () => GameQualityTable(
          rows: GameQualityTable.standard.rows,
          effects: const <GameEffect>[GameEffect.grass, GameEffect.grass],
        ),
        throwsArgumentError,
      );
    });

    test('low, medium and high are the documented sets', () {
      // Mutation: move an engine effect's start, and a preset draws a set
      // its documentation does not name.
      final table = GameQualityTable.standard;
      expect(table.effectsAt(QualityLevel.low), <GameEffect>[
        GameEffect.cameraShake,
      ]);
      expect(table.effectsAt(QualityLevel.medium).toSet(), <GameEffect>{
        GameEffect.cameraShake,
        GameEffect.shockwave,
        GameEffect.grass,
        GameEffect.ribbonTrails,
        GameEffect.videoSurfaces,
        GameEffect.subEmitters,
        GameEffect.springBones,
      });
      expect(table.effectsAt(QualityLevel.high).toSet(), <GameEffect>{
        ...table.effectsAt(QualityLevel.medium),
        GameEffect.fogVolumes,
        GameEffect.areaShadows,
        GameEffect.boxProbes,
        GameEffect.depthCollision,
      });
      // A held preset draws its set, and gives nothing up for room.
      for (final preset in <QualityPreset>[
        QualityPreset.low,
        QualityPreset.medium,
        QualityPreset.high,
      ]) {
        final quality = GameQuality(preset: preset, renderTable: _table());
        for (var i = 0; i < 10; i++) {
          quality.adaptive.recordFrame(
            quality.adaptive.settings.budget.inMicroseconds * 3,
            thermalPressure: 1.0,
          );
        }
        expect(quality.effectsShed, isEmpty, reason: '$preset');
        expect(
          <GameEffect>[
            for (final effect in table.effects)
              if (quality.allows(effect)) effect,
          ],
          table.effectsAt(preset.level!),
          reason: '$preset',
        );
      }
    });

    test('a warm device gives up the costliest effect first, and keeps the '
        'picture', () {
      // Mutation: leave the shedding policy off auto, and the warm frame
      // lowers the view's row with every effect of the level still drawn.
      final changes = <GameEffectsChange>[];
      final quality = GameQuality(
        renderTable: _table(),
        onEffectsChanged: changes.add,
      );
      // Twelve milliseconds fit a cool device's 16.7 with room.
      const frame = 12000;
      for (var i = 0; i < 5; i++) {
        quality.adaptive.recordFrame(frame, thermalPressure: 0.0);
      }
      expect(quality.effectsShed, isEmpty);
      expect(changes, isEmpty);

      // Hot, the budget is six tenths of it, and the same frame is late.
      quality.adaptive.recordFrame(frame, thermalPressure: 1.0);
      expect(quality.effectsShed, <GameEffect>[GameEffect.shockwave]);
      expect(quality.allows(GameEffect.shockwave), isFalse);
      expect(quality.allows(GameEffect.fogVolumes), isTrue);
      expect(quality.adaptive.row.setting, QualitySetting.full);
      expect(quality.level, QualityLevel.high);
      expect(changes.single.effect, GameEffect.shockwave);
      expect(changes.single.shed, isTrue);

      // Still late: the next costliest, in the measured order.
      quality.adaptive.recordFrame(frame, thermalPressure: 1.0);
      quality.adaptive.recordFrame(frame, thermalPressure: 1.0);
      expect(quality.effectsShed, <GameEffect>[
        GameEffect.shockwave,
        GameEffect.fogVolumes,
        GameEffect.areaShadows,
      ]);
      expect(quality.adaptive.row.setting, QualitySetting.full);
    });

    test('they come back, last gone first, once the frames have room', () {
      // Mutation: never bring one back, and a phone that cooled down draws
      // without its fog for the rest of the session.
      final quality = GameQuality(renderTable: _table());
      quality.adaptive.recordFrame(12000, thermalPressure: 0.0);
      quality.adaptive.recordFrame(12000, thermalPressure: 1.0);
      quality.adaptive.recordFrame(12000, thermalPressure: 1.0);
      expect(quality.effectsShed, <GameEffect>[
        GameEffect.shockwave,
        GameEffect.fogVolumes,
      ]);
      final settings = quality.adaptive.settings;
      for (var i = 0; i < settings.climbFrames; i++) {
        quality.adaptive.recordFrame(5000, thermalPressure: 0.0);
      }
      expect(quality.effectsShed, <GameEffect>[GameEffect.shockwave]);
      for (var i = 0; i < settings.climbFrames; i++) {
        quality.adaptive.recordFrame(5000, thermalPressure: 0.0);
      }
      expect(quality.effectsShed, isEmpty);
      expect(quality.allows(GameEffect.shockwave), isTrue);
    });

    test('a new preset starts with every effect of its level', () {
      final quality = GameQuality(renderTable: _table());
      quality.adaptive.recordFrame(12000, thermalPressure: 0.0);
      quality.adaptive.recordFrame(12000, thermalPressure: 1.0);
      expect(quality.effectsShed, isNotEmpty);
      quality.preset = QualityPreset.high;
      expect(quality.effectsShed, isEmpty);
      expect(quality.allows(GameEffect.shockwave), isTrue);
    });
  });

  test('a level maps from the row auto stands at', () {
    final table = GameQualityTable.standard;
    expect(table.levelAt(QualitySetting.full), QualityLevel.high);
    expect(
      table.levelAt(const QualitySetting(renderScale: 0.85, tier: 1)),
      QualityLevel.medium,
    );
    expect(
      table.levelAt(const QualitySetting(renderScale: 1.0, tier: 2)),
      QualityLevel.low,
    );
    expect(
      table.levelAt(const QualitySetting(renderScale: 0.5, tier: 0)),
      QualityLevel.low,
    );
  });
}
