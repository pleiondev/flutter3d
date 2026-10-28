/// The valley heard: what [PhysicsHearing] reads off the world, played.
library;

import 'package:flutter3d_audio/flutter3d_audio.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart';
import 'package:flutter3d_game_physics/contacts.dart'
    show ContactSoundTable, ContactSounds;

/// A looping voice held to every fire and every fall of water, as loud as
/// the physics says, and a splash played once for each one heard.
final class HollowSound {
  /// Sound for the valley, played in [_scene] as [_hearing] hears the
  /// physics, and the car's rollers as [wheels] heard them, when given.
  HollowSound(this._scene, this._hearing, {this.wheels});

  /// The rollers' contacts, heard step by step; played here once a frame.
  final ContactSounds? wheels;

  static const String _from = 'packages/flutter3d_effects/assets';

  /// Full within a few metres, halving with each doubling of distance past
  /// that, gone across the valley.
  static const Attenuation _near = InverseRolloff(
    reference: 5.0,
    maximum: 70.0,
  );

  /// A fire's crackle, looped: one voice held to each fire, as loud as it
  /// burns.
  static const SoundDef fire = SoundDef(
    name: 'fire',
    asset: '$_from/fire_loop.wav',
    loop: true,
    attenuation: _near,
    maxInstances: 12,
  );

  /// Falling water, looped: one voice held to each fall, heard further off
  /// than a fire.
  static const SoundDef falls = SoundDef(
    name: 'falls',
    asset: '$_from/falls_loop.wav',
    loop: true,
    attenuation: InverseRolloff(reference: 8.0, maximum: 90.0),
    maxInstances: 6,
  );

  /// Something landing in water, played once for each splash heard.
  static const SoundDef splash = SoundDef(
    name: 'splash',
    asset: '$_from/splash.wav',
    attenuation: _near,
    rateVariance: 0.1,
  );

  /// Every sound the valley plays, the bank they are loaded from.
  /// The contact sounds are in it too, for the rollers.
  static final SoundBank bank = SoundBank(<SoundDef>[
    fire,
    falls,
    splash,
    ...ContactSoundTable.standard.all,
  ]);

  final AudioScene _scene;
  final PhysicsHearing _hearing;
  final HeldVoices _fires = HeldVoices(fire);
  final HeldVoices _falls = HeldVoices(falls);

  /// The frame heard from [listener].
  void update(AudioListener listener) {
    _fires.hold(_scene, _hearing.fires.map(_held));
    _falls.hold(_scene, _hearing.falls.map(_held));
    for (final s in _hearing.splashes) {
      _scene.play(splash, s.at)
        ..gain = s.loudness
        ..rate = s.rate;
    }
    // Played once: the valley steps at its own rate now, and a frame that
    // ran no step would otherwise hear the last step's splashes again.
    _hearing.splashes.clear();
    wheels?.play(_scene);
    _scene.update(listener);
  }

  static Held _held(Audible a) =>
      Held(key: a.key, at: a.at, gain: a.loudness, rate: a.rate);

  /// Every voice stopped, for the window closing.
  void stop() => _scene.stopAll();
}
