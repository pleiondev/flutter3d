/// Markers pushed to a listener: `AnimationPlayer.onMarker` and
/// `AnimationGraph.onMarker`, the footstep heard below the game layer.
///
///     dart test test/animation_markers_test.dart
///
/// Steps are powers of two and markers sit on quarters, so the passes the
/// tests name are exact rather than close.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:test/test.dart';

/// A one-node clip [length] seconds long carrying [markers] in its extras,
/// as an exporter writes them.
AnimationClip _marked(
  String name,
  Map<double, String> markers, {
  double length = 1.0,
}) => AnimationClip(
  name: name,
  extras: <String, Object?>{
    'markers': <Object?>[
      for (final MapEntry(:key, :value) in markers.entries)
        <String, Object?>{'time': key, 'name': value},
    ],
  },
  tracks: <AnimationTrack>[
    AnimationTrack(
      nodeIndex: 0,
      path: AnimationPath.translation,
      interpolation: AnimationInterpolation.linear,
      times: Float32List.fromList(<double>[0.0, length]),
      values: Float32List.fromList(<double>[0, 0, 0, 1, 0, 0]),
      componentCount: 3,
    ),
  ],
);

AnimationPlayer _player(List<AnimationClip> clips) =>
    AnimationPlayer(clips: clips, targets: const <AnimationTarget?>[null]);

/// What [player] tells a listener over [steps] steps of [dt]: each marker's
/// name and the step it was heard on, counted from one.
List<String> _heard(AnimationPlayer player, int steps, double dt) {
  final heard = <String>[];
  var step = 0;
  final registration = player.onMarker(
    (PassedMarker m) => heard.add('${m.name}@$step'),
  );
  for (step = 1; step <= steps; step++) {
    player.advance(dt);
  }
  registration.cancel();
  return heard;
}

void main() {
  group('AnimationPlayer.onMarker', () {
    test('a loop tells each marker once a cycle, the one at nought as it '
        'wraps onto it', () {
      // Mutation: test `at <= b` instead of `at < b`, and a marker on a
      // step's boundary is told twice.
      final player = _player(<AnimationClip>[
        _marked('walk', <double, String>{0.0: 'left', 0.5: 'right'}),
      ])..play(index: 0);
      expect(_heard(player, 9, 0.25), <String>[
        'left@1',
        'right@3',
        'left@5',
        'right@7',
        'left@9',
      ]);
    });

    test('a step crossing two markers tells both, in clip order, and a long '
        'step tells every pass', () {
      final player = _player(<AnimationClip>[
        _marked('walk', <double, String>{0.5: 'b', 0.25: 'a'}),
      ])..play(index: 0);
      expect(_heard(player, 1, 0.75), <String>['a@1', 'b@1']);
      // From 0.75 two whole cycles on: a, b, a, b.
      expect(_heard(player, 1, 2.0), <String>['a@1', 'b@1', 'a@1', 'b@1']);
    });

    test('the marker says which clip and spells the state as clipNames '
        'does', () {
      final player = _player(<AnimationClip>[
        _marked('idle', const <double, String>{}),
        _marked('walk', <double, String>{0.25: 'step'}),
      ])..play(index: 1);
      final heard = <PassedMarker>[];
      player.onMarker(heard.add);
      player.advance(0.5);
      expect(heard, <PassedMarker>[
        const PassedMarker(state: 'walk', name: 'step', clip: 1),
      ]);
    });

    test('backwards, markers come in reverse clip order', () {
      final player =
          _player(<AnimationClip>[
              _marked('walk', <double, String>{0.25: 'a', 0.5: 'b'}),
            ])
            ..play(index: 0)
            ..seek(0.75)
            ..speed = -1.0;
      expect(_heard(player, 1, 0.625), <String>['b@1', 'a@1']);
    });

    test('a ping-pong tells a marker going and coming back, and the end '
        'once at the turn', () {
      final player = _player(<AnimationClip>[
        _marked('nod', <double, String>{0.5: 'mid', 1.0: 'end'}),
      ])..play(index: 0);
      player.wrap = AnimationWrap.pingPong;
      // A marker on a step's far end is the next step's: the turn lands on
      // the end, and the step leaving it tells it.
      expect(_heard(player, 8, 0.25), <String>['mid@3', 'end@5', 'mid@7']);
    });

    test('a clip played once tells a marker at its very end as it stops', () {
      final player = _player(<AnimationClip>[
        _marked('swing', <double, String>{0.5: 'hit', 1.0: 'done'}),
      ])..play(index: 0);
      player.wrap = AnimationWrap.once;
      expect(_heard(player, 8, 0.25), <String>['hit@3', 'done@4']);
    });

    test('seeking passes nothing, and a cancelled listener hears no more', () {
      final player = _player(<AnimationClip>[
        _marked('walk', <double, String>{0.25: 'step'}),
      ])..play(index: 0);
      final heard = <PassedMarker>[];
      final registration = player.onMarker(heard.add);
      player
        ..seek(0.5)
        ..seek(0.0);
      expect(heard, isEmpty, reason: 'a scrubber is not footsteps');
      registration.cancel();
      player.advance(0.5);
      expect(heard, isEmpty);
    });

    test('a listener cancelled by another during a step hears nothing more '
        'of it', () {
      final player = _player(<AnimationClip>[
        _marked('walk', <double, String>{0.25: 'a', 0.5: 'b'}),
      ])..play(index: 0);
      final second = <String>[];
      late final Registration later;
      player.onMarker((PassedMarker m) => later.cancel());
      later = player.onMarker((PassedMarker m) => second.add(m.name));
      player.advance(0.75);
      expect(second, isEmpty);
    });

    test('during a crossfade only the clip entered is heard', () {
      final player =
          _player(<AnimationClip>[
              _marked('walk', <double, String>{0.5: 'walk-step'}),
              _marked('run', <double, String>{0.25: 'run-step'}),
            ])
            ..play(index: 0)
            ..advance(0.25)
            ..crossFadeTo(1, fade: const Duration(seconds: 1));
      expect(_heard(player, 1, 0.5), <String>['run-step@1']);
    });
  });

  group('AnimationGraph.onMarker', () {
    AnimationGraph graph() => AnimationGraph(
      machine: AnimationStateMachine(
        parameters: AnimationParameterSchema(const <AnimationParameter>[]),
        entry: 'walk',
        states: const <AnimationState>[
          AnimationState(
            name: 'walk',
            clip: 'walk',
            markers: <AnimationMarker>[AnimationMarker(0.5, 'right')],
          ),
        ],
        transitions: const <AnimationTransition>[],
      ),
      clips: <AnimationClip>[
        _marked('walk', <double, String>{0.0: 'left'}),
      ],
      pose: AnimationPose.fromNodes(<ModelNode>[ModelNode()]),
    );

    test('a listener hears what passed holds, as each step passes it', () {
      // Mutation: drop the fire from `evaluate`, and nobody hears a step
      // that `passed` lists.
      final g = graph();
      final heard = <PassedMarker>[];
      final listed = <PassedMarker>[];
      g.onMarker(heard.add);
      for (var i = 0; i < 8; i++) {
        listed.addAll((g..evaluate(0.25)).passed);
      }
      expect(heard, listed);
      expect(
        <String>[for (final m in heard) m.name],
        <String>['left', 'right', 'left', 'right'],
      );
      expect(heard.first.clip, isNull, reason: 'a graph names the state');
    });

    test('a restore tells nobody, and a cancelled listener hears no more', () {
      final g = graph();
      final heard = <PassedMarker>[];
      final registration = g.onMarker(heard.add);
      final saved = g.save();
      g.restore(saved);
      expect(heard, isEmpty);
      registration.cancel();
      g.evaluate(0.25);
      expect(g.passed, isNotEmpty);
      expect(heard, isEmpty);
    });
  });
}
