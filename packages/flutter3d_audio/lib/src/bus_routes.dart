// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;

import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';

/// The bus tree as a backend that mixes it sees it: which bus each voice is
/// on, and what each bus does, so a voice's own levels become the levels it
/// plays at.
///
/// **Plain Dart, apart from the engine**, so the arithmetic is tested where
/// an audio device is not: `SoLoudBackend` keeps one and asks it, per voice,
/// for the gain, the muffle and the reverb send to hand SoLoud.
///
/// A bus not yet handed over by `mixBus` counts as one at unit gain with no
/// effects, which is what a bus nobody has touched is.
///
/// [V] is what the backend calls a voice: SoLoud's `SoundHandle`.
final class BusRoutes<V> {
  final Map<V, AudioBus> _voiceBus = <V, AudioBus>{};
  final Map<AudioBus, _Bus> _buses = <AudioBus, _Bus>{};

  /// Puts [voice] on [bus].
  void route(V voice, AudioBus bus) => _voiceBus[voice] = bus;

  /// Forgets [voice], once it has stopped.
  void forget(V voice) => _voiceBus.remove(voice);

  /// The bus [voice] is on: the master until [route] said otherwise.
  AudioBus busOf(V voice) => _voiceBus[voice] ?? AudioBus.master;

  /// Every voice routed and not forgotten.
  Iterable<V> get voices => _voiceBus.keys;

  /// Takes what [mix] says one bus does, and answers whether that changed
  /// anything a voice plays at: a backend re-applies its voices only then.
  bool mix(BusMix mix) {
    final next = _Bus(
      parent: mix.parent,
      gain: mix.gain,
      effects: List<BusEffect>.unmodifiable(mix.effects),
    );
    final last = _buses[mix.bus];
    if (last != null && last.sameAs(next)) return false;
    _buses[mix.bus] = next;
    return true;
  }

  /// The gain [voice]'s buses apply, linear: each bus's own, from its bus up
  /// to the master.
  double gainOf(V voice) => gainOfBus(busOf(voice));

  /// The gain [bus] and every bus above it apply, linear.
  double gainOfBus(AudioBus bus) {
    var gain = 1.0;
    for (AudioBus? at = bus; at != null; at = _parentOf(at)) {
      gain *= _buses[at]?.gain ?? 1.0;
    }
    return gain;
  }

  /// How dull [voice]'s buses make it, from 0 to 1: the strongest
  /// [LowPassEffect] on its bus or any bus above, as the mixer folds it for
  /// a flat backend.
  double muffleOf(V voice) {
    var muffle = 0.0;
    for (AudioBus? at = busOf(voice); at != null; at = _parentOf(at)) {
      for (final effect in _buses[at]?.effects ?? const <BusEffect>[]) {
        if (effect is LowPassEffect) muffle = math.max(muffle, effect.muffle);
      }
    }
    return muffle;
  }

  /// The reverb [voice] is sent to, or null when no bus on its way out has
  /// one: of several, the one with the largest send, since one voice is
  /// heard in one room.
  ReverbEffect? reverbOf(V voice) {
    ReverbEffect? reverb;
    for (AudioBus? at = busOf(voice); at != null; at = _parentOf(at)) {
      for (final effect in _buses[at]?.effects ?? const <BusEffect>[]) {
        if (effect is ReverbEffect &&
            (reverb == null || effect.wet > reverb.wet)) {
          reverb = effect;
        }
      }
    }
    return reverb;
  }

  /// Whether any bus handed over carries a reverb now.
  bool get anyReverb => _buses.values.any(
    (bus) => bus.effects.any((effect) => effect is ReverbEffect),
  );

  AudioBus? _parentOf(AudioBus bus) {
    if (bus == AudioBus.master) return null;
    final known = _buses[bus];
    return known == null ? AudioBus.master : known.parent;
  }

  /// Forgets every voice and bus.
  void clear() {
    _voiceBus.clear();
    _buses.clear();
  }
}

final class _Bus {
  _Bus({required this.parent, required this.gain, required this.effects});

  final AudioBus? parent;

  /// A linear gain.
  final double gain;
  final List<BusEffect> effects;

  bool sameAs(_Bus other) {
    if (other.parent != parent || other.gain != gain) return false;
    if (other.effects.length != effects.length) return false;
    for (var i = 0; i < effects.length; i++) {
      if (other.effects[i] != effects[i]) return false;
    }
    return true;
  }
}

/// SoLoud's freeverb room size, from 0 to 1, whose tail falls by 60 dB in
/// [decaySeconds]: what a [ReverbEffect] is played with.
///
/// **Freeverb's tail is its comb filters'.** Each feeds back
/// `0.7 + 0.28 * roomSize` of itself every pass, and its eight passes are
/// [_combSeconds] long on average, so a sound loses 60 dB — a thousandth of
/// its amplitude — after `-3 / log10(feedback)` passes. Solved for the room
/// size and clamped to what freeverb can do: from about 0.6 s (the smallest
/// room) to about 10 s (the largest); damping shortens it a little, which a
/// listener hears as a softer room rather than a smaller one.
double freeverbRoomSize(double decaySeconds) {
  if (decaySeconds <= 0.0) return 0.0;
  final feedback = math.pow(10.0, -3.0 * _combSeconds / decaySeconds);
  return ((feedback - 0.7) / 0.28).clamp(0.0, 1.0).toDouble();
}

/// The mean length of freeverb's eight comb filters, in seconds: 1116 to
/// 1617 samples at 44.1 kHz, as Jezar's tuning has them.
const double _combSeconds = 1378.0 / 44100.0;
