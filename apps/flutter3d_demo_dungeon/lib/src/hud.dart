/// The dungeon's heads-up display.
///
/// Three hundred lines of `Text` and `Container` that were the largest single
/// thing in `main.dart` and had nothing to do with anything else in it. It
/// takes values and draws them; it holds no state and reads no simulation.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show ColorRole, ColorRoles;
import 'package:flutter3d_game_shooter/flutter3d_game_shooter.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart' hide Colors;

/// The colours the HUD draws a carried key in, by the key's name.
///
/// **Brass and iron are the keys this game's levels use**, and the table
/// had only the three it was first written with: both drew as the same
/// white mark, so a player holding one could not tell which from the HUD,
/// whatever their eyes. And colour alone is never all of it — each mark
/// carries its key's initial too, because `ColorVision.confusions` finds
/// brass running into red for a deutan and into yellow for a tritan.
const Map<String, Color> keyPipColours = <String, Color>{
  'blue': Color(0xFF3A6BF2),
  'red': Color(0xFFE52E29),
  'yellow': Color(0xFFF2D133),
  'brass': Color(0xFFC9A040),
  'iron': Color(0xFF7F8C99),
};

/// The colours this game gives meanings to: one per key, each a row in the
/// settings a player can change. See `ColorRoles`.
///
/// **And what can hurt you, and what can be picked up** — `N9`. Under the
/// high-contrast look the crypt goes grey and these two are the colours left
/// in it, ringed round every living monster and every pickup that is not a
/// key (a key is ringed in its own colour). Okabe and Ito's vermillion and
/// bluish green, which stay apart from each other for every common kind of
/// colour blindness; a player who runs one into a key's colour moves it here.
final ColorRoles dungeonColours = ColorRoles(<ColorRole>[
  for (final MapEntry(key: name, value: color) in keyPipColours.entries)
    ColorRole(
      'key.$name',
      '${name[0].toUpperCase()}${name.substring(1)} key',
      color,
    ),
  const ColorRole('monster', 'Monsters', Color(0xFFD55E00)),
  const ColorRole('pickup', 'Pickups', Color(0xFF009E73)),
]);

/// The heads-up display: health, armour, the weapon and its ammunition, the
/// keys carried, the kills and the level's last message, with a debug line
/// of the frame rate, the steps and the voices.
class Hud extends StatelessWidget {
  /// A display of what the screen hands it this frame; it reads nothing
  /// itself.
  const Hud({
    super.key,
    required this.captured,
    required this.fps,
    this.drawnWith,
    required this.steps,
    required this.dropped,
    this.behind = false,
    required this.voices,
    required this.particles,
    required this.position,
    required this.grounded,
    required this.weapon,
    required this.ammo,
    required this.hitFlash,
    required this.painFlash,
    required this.health,
    required this.kills,
    required this.monstersLeft,
    required this.message,
    required this.messageOpacity,
    required this.keys,
    required this.armor,
    required this.pouches,
    required this.powers,
    this.keyColours = keyPipColours,
  });

  /// Whether the pointer is captured, or needs no capturing; while it is not,
  /// the display asks for a click to play.
  final bool captured;

  /// Frames drawn a second, smoothed, for the debug line.
  final double fps;

  /// Which backend draws the frames and at what quality, for the debug
  /// line (`BackendReadout.describe`); null before the device opens.
  final String? drawnWith;

  /// Simulation steps taken since the level began, for the debug line.
  final int steps;

  /// Steps the loop dropped rather than simulated, for the debug line.
  final int dropped;

  /// Whether the machine is not keeping up.
  ///
  /// **A count of dropped steps is a number nobody reads**, and this game has
  /// had one in its debug line for as long as it has existed. What it means is
  /// that the game is running in slow motion and saying nothing about it, which
  /// is worth a sentence rather than an integer.
  final bool behind;

  /// Sounds actually playing. Zero with no audio device, and the only thing on
  /// screen that says whether the mixer is doing anything at all.
  final int voices;

  /// Particles alive. The same job the voice count does for sound: the only
  /// number that separates "never emitted" from "emitted and not drawn".
  final int particles;

  /// Where the player's body is, in metres, for the debug line.
  final Vector3 position;

  /// Whether the player's body is standing on something, for the debug line.
  final bool grounded;

  /// The weapon in hand.
  final WeaponDef weapon;

  /// Negative when the weapon needs none.
  final int ammo;

  /// Fades from one to zero after a shot connected.
  final double hitFlash;

  /// Fades from one to zero after the player was hurt; the red over the
  /// screen.
  final double painFlash;

  /// The player's health, drawn as a bar and a number.
  final Health health;

  /// Everything the crawl has killed, across every level of it.
  final int kills;

  /// Monsters still alive on this level.
  final int monstersLeft;

  /// The last thing the level said — a locked door, a key collected.
  final String message;

  /// Fades over the last part of the message's life rather than vanishing.
  final double messageOpacity;

  /// What the player is carrying, drawn as coloured pips.
  final Set<String> keys;

  /// The player's armour, drawn beside [health].
  final double armor;

  /// Every pouch, not only the one in use: a player deciding whether to switch
  /// needs to see what switching would cost.
  final Map<AmmoType, int> pouches;

  /// Seconds left on whatever is running.
  final Map<String, double> powers;

  /// The colour each carried key is marked in — the player's choice from
  /// [dungeonColours], or [keyPipColours] as the game has them.
  final Map<String, Color> keyColours;

  @override
  Widget build(BuildContext context) {
    // Inside a `SafeArea`: the corners this HUD writes in are under the
    // cutout on a notched handset held in landscape.
    return SafeArea(
      child: Stack(
        children: <Widget>[
          // The crosshair, which turns red the moment a shot connects. A hit
          // marker is the cheapest feedback in a shooter and the one players
          // notice the absence of.
          Center(
            child: SizedBox(
              width: 5.0 + hitFlash * 4.0,
              height: 5.0 + hitFlash * 4.0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Color.lerp(
                    Colors.white70,
                    const Color(0xFFFF5B4A),
                    hitFlash,
                  ),
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          Positioned(
            left: 12.0,
            top: 12.0,
            child: DefaultTextStyle(
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.0,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'fps ${fps.toStringAsFixed(0)}   '
                    'steps this frame $steps   dropped $dropped   '
                    'voices $voices   particles $particles',
                  ),
                  if (drawnWith case final String drawn) Text(drawn),
                  Text(
                    'x ${position.x.toStringAsFixed(1)}  '
                    'y ${position.y.toStringAsFixed(1)}  '
                    'z ${position.z.toStringAsFixed(1)}  '
                    '${grounded ? 'grounded' : 'airborne'}',
                  ),
                ],
              ),
            ),
          ),
          // A red wash on being hurt. Drawn under everything else so the numbers
          // stay legible exactly when they matter most.
          if (painFlash > 0.0)
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.1,
                    colors: <Color>[
                      const Color(0x00FF2A18),
                      Color.lerp(
                        const Color(0x00FF2A18),
                        const Color(0xAAFF2A18),
                        painFlash,
                      )!,
                    ],
                  ),
                ),
                child: const SizedBox.expand(),
              ),
            ),
          Positioned(
            left: 20.0,
            bottom: 18.0,
            child: DefaultTextStyle(
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22.0,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'HEALTH',
                    style: TextStyle(color: Colors.white54, fontSize: 12.0),
                  ),
                  Text(
                    health.isAlive ? '${health.current.round()}' : 'DEAD',
                    style: TextStyle(
                      color: health.current > 30.0
                          ? Colors.white
                          : const Color(0xFFFF6B5A),
                      fontSize: 22.0,
                    ),
                  ),
                  Text(
                    'kills $kills   left $monstersLeft',
                    style: const TextStyle(
                      color: Colors.white38,
                      fontSize: 11.0,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 20.0,
            bottom: 18.0,
            child: DefaultTextStyle(
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22.0,
                fontFeatures: <FontFeature>[FontFeature.tabularFigures()],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  Text(
                    weapon.name.toUpperCase(),
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 12.0,
                    ),
                  ),
                  Text(ammo < 0 ? '∞' : '$ammo'),
                ],
              ),
            ),
          ),
          // Above the crosshair rather than at the bottom of the screen: it
          // answers something the player just did, and their eyes are here.
          if (messageOpacity > 0.0 && message.isNotEmpty)
            Align(
              alignment: const Alignment(0.0, -0.35),
              child: Opacity(
                opacity: messageOpacity,
                child: Text(
                  message,
                  style: const TextStyle(
                    color: Color(0xFFF2E4C8),
                    fontSize: 17.0,
                    shadows: <Shadow>[Shadow(blurRadius: 6.0)],
                  ),
                ),
              ),
            ),

          // Armour beside health, in the corner the eye already goes to.
          if (armor > 0.0)
            Align(
              alignment: Alignment.bottomLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 132.0, bottom: 24.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Text(
                      'ARMOUR',
                      style: TextStyle(color: Colors.white38, fontSize: 12.0),
                    ),
                    Text(
                      '${armor.round()}',
                      style: const TextStyle(
                        color: Color(0xFF8FC6E8),
                        fontSize: 34.0,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // Every pouch, the one in use picked out. A row of small numbers
          // rather than four labelled lines: it is glanced at, not read.
          Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 24.0, bottom: 84.0),
              // `Wrap` rather than `Row`: this one is bounded by the screen, so
              // at a large text size a row of four pouches overflows and Flutter
              // paints the yellow bars over the game. Wrapping puts the fourth on
              // a second line, which is what a glance wants anyway.
              child: Wrap(
                alignment: WrapAlignment.end,
                children: <Widget>[
                  for (final entry in pouches.entries)
                    Padding(
                      padding: const EdgeInsets.only(left: 14.0),
                      child: Text(
                        '${entry.key.name.substring(0, 3).toUpperCase()} '
                        '${entry.value}',
                        style: TextStyle(
                          color: entry.key == weapon.ammo
                              ? Colors.white
                              : Colors.white30,
                          fontSize: 13.0,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),

          if (powers.isNotEmpty)
            Align(
              alignment: const Alignment(0.0, -0.75),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  for (final power in powers.entries)
                    Text(
                      '${power.key.toUpperCase()}  ${power.value.ceil()}',
                      style: const TextStyle(
                        color: Color(0xFFE8D48F),
                        fontSize: 15.0,
                        letterSpacing: 1.5,
                      ),
                    ),
                ],
              ),
            ),

          if (keys.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 84.0),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    for (final key in keys)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4.0),
                        child: SizedBox(
                          width: 14.0,
                          height: 22.0,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: keyColours[key] ?? Colors.white70,
                              borderRadius: BorderRadius.circular(3.0),
                            ),
                            child: Center(
                              child: Text(
                                key.isEmpty ? '' : key[0].toUpperCase(),
                                key: ValueKey<String>('key-pip:$key'),
                                style: const TextStyle(
                                  color: Color(0xDD101010),
                                  fontSize: 11.0,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),

          if (!captured)
            const Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.all(24.0),
                child: Text(
                  'Click to look around  ·  WASD to move  ·  Space to jump  ·  '
                  'E to use  ·  Esc to release the pointer',
                  style: TextStyle(color: Colors.white54),
                ),
              ),
            ),
          if (behind)
            Positioned(
              right: 24,
              top: 24,
              child: Text(
                'This machine is behind — the game is running slowly.',
                style: TextStyle(
                  color: Colors.amber.withValues(alpha: 0.9),
                  fontSize: 13,
                  shadows: const <Shadow>[
                    Shadow(blurRadius: 8, color: Colors.black87),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
