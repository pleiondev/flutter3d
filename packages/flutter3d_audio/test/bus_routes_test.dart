// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The bus tree as the SoLoud backend mixes it, and the reverb it hands
/// SoLoud for a `ReverbEffect`.
library;

import 'dart:math' as math;

import 'package:flutter3d_audio/flutter3d_audio.dart';
import 'package:flutter3d_audio/src/bus_routes.dart';
import 'package:flutter_test/flutter_test.dart';

/// The RT60 of a freeverb room of [roomSize], undamped: the passes its mean
/// comb takes to lose 60 dB, times the comb's length.
double _rt60(double roomSize) {
  final feedback = 0.7 + 0.28 * roomSize;
  return -3.0 / (math.log(feedback) / math.ln10) * 1378.0 / 44100.0;
}

BusMix _mix(
  AudioBus bus, {
  AudioBus? parent = AudioBus.master,
  double gain = 1.0,
  List<BusEffect> effects = const <BusEffect>[],
}) => BusMix(
  bus: bus,
  parent: bus == AudioBus.master ? null : parent,
  gain: gain,
  effects: effects,
);

void main() {
  test('the SoLoud backend mixes the buses, so it hears their reverb', () {
    // Before, the scene folded a bus into each voice and its reverb was
    // nowhere; a `MixingBackend` is handed the buses' effects.
    expect(SoLoudBackend(), isA<MixingBackend>());
  });

  group('BusRoutes', () {
    test('a voice plays at its own gain times every bus up to the master', () {
      final routes = BusRoutes()
        ..route('step', AudioBus.sfx)
        ..mix(_mix(AudioBus.sfx, gain: 0.5))
        ..mix(_mix(AudioBus.master, gain: 0.8));
      expect(routes.gainOf('step'), closeTo(0.4, 1e-9));
      // A voice nobody routed is on the master.
      expect(routes.gainOf('stray'), closeTo(0.8, 1e-9));
    });

    test('a nested bus routes through its parent, not straight out', () {
      const dialogue = AudioBus('dialogue');
      final routes = BusRoutes()
        ..route('line', dialogue)
        ..mix(_mix(dialogue, parent: AudioBus.sfx, gain: 0.5))
        ..mix(_mix(AudioBus.sfx, gain: 0.5));
      expect(routes.gainOf('line'), closeTo(0.25, 1e-9));
    });

    test('a low-pass anywhere on the way out dulls the voice', () {
      final routes = BusRoutes()
        ..route('torch', AudioBus.sfx)
        ..mix(
          _mix(
            AudioBus.master,
            effects: const <BusEffect>[LowPassEffect(LowPassEffect.wallHz)],
          ),
        );
      expect(routes.muffleOf('torch'), 1.0);
    });

    test('a reverb on the bus is the voice\'s, the larger send winning', () {
      final routes = BusRoutes()
        ..route('drip', AudioBus.sfx)
        ..route('theme', AudioBus.music);
      expect(routes.reverbOf('drip'), isNull);
      expect(routes.anyReverb, isFalse);

      routes
        ..mix(
          _mix(
            AudioBus.sfx,
            effects: const <BusEffect>[
              ReverbEffect(wet: 0.6, decaySeconds: 4.0),
            ],
          ),
        )
        ..mix(
          _mix(
            AudioBus.master,
            effects: const <BusEffect>[ReverbEffect(wet: 0.2)],
          ),
        );
      expect(routes.anyReverb, isTrue);
      expect(
        routes.reverbOf('drip'),
        const ReverbEffect(wet: 0.6, decaySeconds: 4.0),
      );
      // The music is not under the cave's bus, only the master's hall.
      expect(routes.reverbOf('theme'), const ReverbEffect(wet: 0.2));
    });

    test('a mix that changes nothing says so, and one that does says so', () {
      final routes = BusRoutes();
      expect(routes.mix(_mix(AudioBus.sfx, gain: 0.5)), isTrue);
      // A fresh list with the same effects is the same bus.
      expect(routes.mix(_mix(AudioBus.sfx, gain: 0.5)), isFalse);
      expect(
        routes.mix(
          _mix(
            AudioBus.sfx,
            gain: 0.5,
            effects: <BusEffect>[const ReverbEffect()],
          ),
        ),
        isTrue,
      );
      expect(
        routes.mix(
          _mix(
            AudioBus.sfx,
            gain: 0.5,
            effects: <BusEffect>[const ReverbEffect()],
          ),
        ),
        isFalse,
      );
    });

    test('a forgotten voice is off the list', () {
      final routes = BusRoutes()..route('one', AudioBus.sfx);
      expect(routes.voices, contains('one'));
      routes.forget('one');
      expect(routes.voices, isEmpty);
    });
  });

  group('freeverbRoomSize', () {
    test(
      'plays the tail a ReverbEffect asks for, inside freeverb\'s range',
      () {
        for (final seconds in <double>[0.8, 1.5, 3.0, 6.0]) {
          expect(_rt60(freeverbRoomSize(seconds)), closeTo(seconds, 1e-6));
        }
      },
    );

    test('clamps to the smallest and the largest room', () {
      expect(freeverbRoomSize(0.1), 0.0);
      expect(freeverbRoomSize(60.0), 1.0);
    });

    test('a longer tail is a larger room', () {
      expect(freeverbRoomSize(1.0), lessThan(freeverbRoomSize(2.0)));
    });
  });
}
