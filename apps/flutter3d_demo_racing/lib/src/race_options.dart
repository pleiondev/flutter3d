/// The two things this game's own settings section offers: which physics a
/// race is stepped on, and whether the track effects are drawn.
///
/// **The physics is a simulation, so it carries its own number.** A race on
/// Rapier sweeps its cars through another library's floors, and a tape of it
/// replays bit for bit on Rapier and nowhere else; so a run recorded there
/// names [racingOnRapierSimulationVersion], and a build on the core refuses
/// it at step nought instead of drifting at step three hundred. The core is
/// the default and keeps [racingSimulationVersion] exactly as it was, which
/// is what keeps every tape recorded before this setting existed replaying.
///
/// **The effects only read the race.** Tyre marks, light trails, gravel that
/// bounces off the road, the scrape of a barrier and the screen at the start
/// line are all drawn from what a step already decided; turning them off
/// changes nothing a tape holds. Off on a phone unless the player turns them
/// on: they are fill rate and draw calls a handset spends on the race first.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter3d_physics_rapier/flutter3d_physics_rapier.dart';

/// Which physics a race is stepped on, as the settings file writes it.
enum RacePhysics {
  /// The run's own physics: the C core, or the Dart reference where the
  /// core will not start. What every tape before this setting was made on.
  core('core', 'Core'),

  /// Rapier, loaded when it is first chosen (the WebAssembly module in a
  /// browser), with a simulation number of its own.
  rapier('rapier', 'Rapier');

  const RacePhysics(this.id, this.label);

  /// What the settings file holds.
  final String id;

  /// What the settings panel calls it.
  final String label;

  /// The choice written [id], or [core] for anything else: a settings file
  /// is edited by hand.
  static RacePhysics of(String id) => switch (id) {
    'rapier' => rapier,
    _ => core,
  };
}

/// This game's own settings, under its own namespace.
abstract final class RaceSettingKeys {
  /// Which physics the next circuit is staged on: [RacePhysics.id].
  static const SettingKey<String> physics = SettingKey<String>(
    'racing.physics',
    fallback: 'core',
  );

  /// Whether the track effects are drawn; absent for the platform's answer
  /// ([effectsOn]).
  static const SettingKey<bool> effects = SettingKey<bool>(
    'racing.effects',
    fallback: true,
  );
}

/// The physics [settings] asks for.
RacePhysics physicsOf(GameSettings settings) =>
    RacePhysics.of(settings.valueOf(RaceSettingKeys.physics));

/// The racing quality table: one row for each costly track effect — the
/// start-line board's video, the gravel landing on the depth buffer, the
/// tyre marks and light trails — all from High, so on auto a warm device
/// gives up the board first and the trails last, before the view lowers
/// its row.
final GameQualityTable racingQualityTable = GameQualityTable(
  rows: GameQualityTable.standard.rows,
  effects: const <GameEffect>[
    GameEffect.videoSurfaces,
    GameEffect.depthCollision,
    GameEffect.ribbonTrails,
  ],
  from: <GameEffect, QualityLevel>{
    GameEffect.videoSurfaces: QualityLevel.high,
    GameEffect.ribbonTrails: QualityLevel.high,
  },
);

/// Whether the track effect [effect] is drawn under [settings]: the
/// player's answer for all of them, else as [quality] draws [effect], else
/// on unless the game runs on a phone ([handheld]).
bool trackEffectOn(
  GameSettings settings,
  GameEffect effect, {
  required bool handheld,
  GameQuality? quality,
}) =>
    settings.chosenValueOf(RaceSettingKeys.effects) ??
    quality?.allows(effect) ??
    !handheld;

/// Whether any track effect is drawn under [settings]: the player's answer,
/// else as [quality] draws a row of [racingQualityTable], else on unless the
/// game runs on a phone ([handheld]).
bool effectsOn(
  GameSettings settings, {
  required bool handheld,
  GameQuality? quality,
}) => racingQualityTable.effects.any(
  (effect) =>
      trackEffectOn(settings, effect, handheld: handheld, quality: quality),
);

/// The racing simulation stepped on Rapier: the genre's own rules, with
/// Rapier named as the solver that sweeps the cars, so a run of either is
/// refused by a build running the other.
const SimulationVersion racingOnRapierSimulationVersion = SimulationVersion(
  genre: 'racing',
  subsystems: <String, int>{'rapier': 1},
);

/// The simulation a race on [backend] runs: [racingOnRapierSimulationVersion]
/// on Rapier, the genre's own [racingSimulationVersion] on anything else.
SimulationVersion simulationVersionOn(PhysicsBackend backend) =>
    backend is RapierPhysics
    ? racingOnRapierSimulationVersion
    : racingSimulationVersion;

/// The backend a race asked to be on [asked] gets, and why it is not the one
/// asked for when it is not.
///
/// Rapier is loaded here, the first time it is asked for and not before, so
/// a browser that never races on it never fetches the module. Where it will
/// not load or is not built, the race goes on [fallback] and [reason] says
/// so, rather than failing to start.
Future<({PhysicsBackend backend, String? reason})> backendFor(
  RacePhysics asked, {
  required PhysicsBackend fallback,
}) async {
  if (asked != RacePhysics.rapier) return (backend: fallback, reason: null);
  try {
    await RapierPhysics.load();
  } catch (error) {
    return (
      backend: fallback,
      reason: 'Rapier did not load ($error); racing on the core',
    );
  }
  if (!RapierPhysics.isAvailable) {
    return (
      backend: fallback,
      reason: 'Rapier is not built for this platform; racing on the core',
    );
  }
  return (backend: const RapierPhysics(), reason: null);
}

/// The section of the settings panel that is this game's: the physics, and
/// the effects.
final class RaceOptionsSection extends SettingsSection {
  /// The game's own rows; [handheld] decides what the effects read as before
  /// the player has chosen.
  const RaceOptionsSection({required this.handheld, this.quality});

  /// Whether this is a phone, where the effects start off.
  final bool handheld;

  /// The preset whose default the effects switch shows until the player
  /// chooses.
  final GameQuality? quality;

  @override
  Widget build(SettingsSectionContext section) {
    final settings = section.settings;
    final current = settings.settings;
    final label = TextStyle(color: GameUiTheme.of(section.context).label);
    final chosen = physicsOf(current);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('Race', style: label.copyWith(fontSize: 16)),
        ),
        const SizedBox(height: 8),
        // Taken up by the next circuit: the one being raced was staged on
        // its physics and is recorded on it, start to flag.
        Text('Physics (next circuit)', style: label),
        Wrap(
          spacing: 6,
          children: <Widget>[
            for (final physics in RacePhysics.values)
              ChoiceChip(
                key: Key('race-physics-${physics.id}'),
                label: Text(physics.label),
                selected: physics == chosen,
                onSelected: (_) =>
                    settings.setValue(RaceSettingKeys.physics, physics.id),
              ),
          ],
        ),
        MergeSemantics(
          child: Row(
            children: <Widget>[
              Text('Track effects', style: label),
              Switch(
                key: const Key('race-effects'),
                value: effectsOn(current, handheld: handheld, quality: quality),
                onChanged: (bool on) =>
                    settings.setValue(RaceSettingKeys.effects, on),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
