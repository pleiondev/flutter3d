/// Contacts heard: [ContactSounds] turns a step's `ContactEvent`s into
/// impact, scrape and roll cues through a table of materials, the same on
/// every replay of a tape.
///
///     flutter test test/contacts/contact_sounds_test.dart
///
/// Each test was written against the mutation named in it: the change to the
/// package that would let it pass while the package was wrong.
library;

import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';
import 'package:flutter3d_game_physics/contacts.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

const double _dt = 1 / 60;

/// A crate of oak dropped from a metre onto a floor of [floor], stepped for
/// [steps] steps: every step's contacts, as the loop published them, and
/// the same encoded on the tape and read back, as a view replaying it hears
/// them.
({List<List<ContactEvent>> live, List<List<ContactEvent>> tape}) _drop(
  PhysicalMaterial floor, {
  int steps = 90,
}) {
  final world = CollisionWorld()
    ..add(
      Collider(
        shape: CollisionBox(Vector3(10.0, 0.5, 10.0)),
        position: Vector3(0.0, -0.5, 0.0),
        material: floor,
      ),
    );
  final dynamics = Dynamics(world: world)
    ..add(
      RigidBody(
        world: world,
        shape: CollisionBox(Vector3.all(0.3)),
        position: Vector3(0.0, 1.3, 0.0),
        material: Materials.oak,
      ),
    );
  final loop = EngineLoop(input: InputState());
  declareSimulationEvents(loop.events);
  final live = <List<ContactEvent>>[];
  final tape = <List<ContactEvent>>[];
  var heard = <ContactEvent>[];
  loop
    ..addSystem('drop', LoopPhase.rules, (c) {
      dynamics.step(c.dt);
      ContactEvent.publishAll(dynamics.contacts, c.publish);
    })
    ..events.onStep<ContactEvent>('test', (d) => heard.add(d.event))
    ..onStepEnd((_) {
      final codec = ContactEvent.codec;
      live.add(heard);
      tape.add(<ContactEvent>[
        for (final e in heard)
          codec.decode(
            EventDecodeContext(codec.encode(e), version: codec.version),
          )!,
      ]);
      heard = <ContactEvent>[];
    })
    ..runSteps(steps);
  return (live: live, tape: tape);
}

List<ContactCue> _hear(List<List<ContactEvent>> steps) {
  final sounds = ContactSounds();
  return <ContactCue>[for (final s in steps) ...sounds.step(s, _dt)];
}

ContactEvent _contact({
  ContactPhase phase = ContactPhase.begin,
  String? a = 'f3d.oak',
  String? b = 'f3d.granite',
  double impulse = 20.0,
  Vector3? velocity,
  Vector3? point,
  int bodyA = 1,
  int bodyB = 0,
}) => ContactEvent(
  bodyA: bodyA,
  bodyB: bodyB,
  materialA: a,
  materialB: b,
  phase: phase,
  point: point ?? Vector3(0.0, 0.0, 0.0),
  normal: Vector3(0.0, 1.0, 0.0),
  impulse: impulse,
  relativeVelocity: velocity ?? Vector3(0.0, -4.0, 0.0),
);

void main() {
  test('a crate dropped on stone and on wood sounds different, the same on '
      'every replay', () {
    // The acceptance line. Mutation: hear every meeting as the fallback,
    // or draw the spread from a generator — the two floors sound alike, or
    // the replay of the tape differs from the run.
    final stone = _drop(Materials.granite);
    final wood = _drop(Materials.oak);

    final onStone = _hear(stone.live);
    final onWood = _hear(wood.live);
    Set<SoundDef> impactsOn(List<ContactCue> cues) => <SoundDef>{
      for (final c in cues)
        if (c.kind == ContactCueKind.impact) c.sound,
    };
    expect(onStone, isNotEmpty);
    expect(impactsOn(onStone), <SoundDef>{
      ContactSoundTable.woodImpact,
      ContactSoundTable.stoneImpact,
    });
    expect(impactsOn(onWood), <SoundDef>{ContactSoundTable.woodImpact});

    // The run, a second run, and the tape read back hear cue for cue alike.
    expect(_hear(_drop(Materials.granite).live), onStone);
    expect(_hear(stone.tape), onStone);
    expect(_hear(wood.tape), onWood);
  });

  test('an impact is as loud as the blow, and a heavier one plays lower', () {
    // Mutation: a fixed gain for every impact — a tap and a slam are one
    // sound.
    final sounds = ContactSounds(
      table: ContactSoundTable(
        materials: <String, ContactVoice>{
          'f3d.oak': const ContactVoice(
            impact: ContactSoundTable.woodImpact,
            variance: 0.0,
          ),
        },
      ),
    );
    final tap = sounds.step(<ContactEvent>[
      _contact(impulse: 0.5, bodyA: 1),
    ], _dt).single;
    final slam = sounds.step(<ContactEvent>[
      _contact(impulse: 150.0, bodyA: 2),
    ], _dt).single;
    expect(slam.gain, greaterThan(tap.gain));
    expect(slam.rate, lessThan(tap.rate));
    expect(
      sounds.step(<ContactEvent>[_contact(impulse: 0.001, bodyA: 3)], _dt),
      isEmpty,
      reason: 'below the scale\'s quiet, nothing is heard',
    );
  });

  test('a contact settling on a corner knocks once within the hush', () {
    // Mutation: drop the hush — the solver's bounce begins it again and
    // a crate coming to rest rattles.
    final sounds = ContactSounds();
    final once = <ContactCue>[
      ...sounds.step(<ContactEvent>[_contact()], _dt),
      ...sounds.step(<ContactEvent>[_contact(phase: ContactPhase.end)], _dt),
      ...sounds.step(<ContactEvent>[_contact()], _dt),
    ];
    expect(once.where((c) => c.kind == ContactCueKind.impact), hasLength(2));
    expect(once.map((c) => c.sound).toSet(), <SoundDef>{
      ContactSoundTable.woodImpact,
      ContactSoundTable.stoneImpact,
    }, reason: 'both sides heard once, not twice');
    for (var i = 0; i < 6; i++) {
      sounds.step(const <ContactEvent>[], _dt);
    }
    expect(sounds.step(<ContactEvent>[_contact()], _dt), hasLength(2));
  });

  test('two crates landing at once are dealt different speeds, each the '
      'same on a replay', () {
    // Mutation: a spread of nought, or one from the scene's generator —
    // identical, or not reproducible.
    ContactCue land(int body, double x) =>
        ContactSounds(
          table: ContactSoundTable(
            materials: <String, ContactVoice>{
              'f3d.oak': const ContactVoice(
                impact: ContactSoundTable.woodImpact,
              ),
            },
          ),
        ).step(<ContactEvent>[
          _contact(bodyA: body, b: null, point: Vector3(x, 0.0, 0.0)),
        ], _dt).single;
    expect(land(1, 0.25).rate, isNot(land(2, 1.5).rate));
    expect(land(1, 0.25), land(1, 0.25));
    expect(
      ContactSounds.contactKey(1, 0, 0),
      ContactSounds.contactKey(1, 0, 0),
    );
    expect(
      ContactSounds.contactKey(1, 0, 0),
      isNot(ContactSounds.contactKey(1, 0, 1)),
    );
  });

  test('a body sliding scrapes, held while it slides and let go when it '
      'stops', () {
    // Mutation: hold the loop on every persisting contact — a crate at
    // rest scrapes forever.
    final scene = AudioScene(backend: SilentBackend());
    final sounds = ContactSounds();
    final sliding = sounds.step(<ContactEvent>[
      _contact(
        phase: ContactPhase.persist,
        impulse: 3.0,
        velocity: Vector3(1.5, 0.0, 0.0),
      ),
    ], _dt);
    expect(sliding.map((c) => c.kind).toSet(), <ContactCueKind>{
      ContactCueKind.scrape,
    });
    expect(sliding.map((c) => c.sound).toSet(), <SoundDef>{
      ContactSoundTable.woodScrape,
      ContactSoundTable.stoneScrape,
    });
    sounds.play(scene);
    expect(sounds.held, 2);

    // A frame with no step keeps the loops.
    sounds.play(scene);
    expect(sounds.held, 2);

    // At rest: pressed, but not slipping.
    expect(
      sounds.step(<ContactEvent>[
        _contact(
          phase: ContactPhase.persist,
          impulse: 3.0,
          velocity: Vector3.zero(),
        ),
      ], _dt),
      isEmpty,
    );
    sounds.play(scene);
    expect(sounds.held, 0);
  });

  test('a body rolling is heard only when the game says how fast it goes', () {
    // Mutation: roll on any contact without slip — every crate at rest
    // rumbles.
    final rolling = _contact(
      phase: ContactPhase.persist,
      impulse: 0.2,
      velocity: Vector3(0.01, 0.0, 0.0),
      a: 'f3d.steel',
    );
    final sounds = ContactSounds();
    expect(sounds.step(<ContactEvent>[rolling], _dt), isEmpty);
    final cues = sounds.step(
      <ContactEvent>[rolling],
      _dt,
      rollingSpeed: (body) => body == 1 ? 2.0 : 0.0,
    );
    expect(cues.map((c) => c.kind).toSet(), <ContactCueKind>{
      ContactCueKind.roll,
    });
    expect(
      sounds.step(<ContactEvent>[rolling], _dt, rollingSpeed: (body) => 0.0),
      isEmpty,
      reason: 'a ball at rest does not rumble',
    );
  });

  test('a pair of its own replaces both sides, whichever way round', () {
    // Mutation: look the pair up in one order only.
    const skate = ContactVoice(impact: ContactSoundTable.metalImpact);
    final table = ContactSoundTable(
      materials: <String, ContactVoice>{
        'f3d.steel': const ContactVoice(impact: ContactSoundTable.stoneImpact),
      },
      pairs: const <ContactPair>[ContactPair('f3d.steel', 'f3d.ice', skate)],
    );
    expect(table.voicesFor('f3d.ice', 'f3d.steel'), <ContactVoice>[skate]);
    expect(table.voicesFor('f3d.steel', 'f3d.ice'), <ContactVoice>[skate]);
    expect(table.voicesFor('f3d.steel', null), hasLength(1));
    expect(
      table.voicesFor('acme.cheese', null),
      isEmpty,
      reason: 'no fallback',
    );
    expect(
      ContactSoundTable.standard.voicesFor('acme.cheese', null).single.impact,
      ContactSoundTable.softImpact,
    );
  });

  test('impacts play once on the scene, at their gain and speed, and every '
      'standard sound is one of this package\'s recordings with no variance '
      'of its own', () {
    // Mutation: leave the impacts queued after a play — each frame plays
    // them again. Or give a sound a rateVariance — the scene's generator
    // deals it and a replay is no longer the run.
    final scene = AudioScene(backend: SilentBackend());
    final sounds = ContactSounds()..step(<ContactEvent>[_contact()], _dt);
    sounds
      ..play(scene)
      ..play(scene);
    expect(scene.emitters, hasLength(2));
    for (final e in scene.emitters) {
      expect(e.gain, greaterThan(0.0));
    }
    for (final s in ContactSoundTable.standard.all) {
      expect(s.rateVariance, 0.0, reason: s.name);
      expect(s.asset, startsWith(ContactSoundTable.assets));
    }
    expect(
      () => ContactSoundTable(
        fallback: const ContactVoice(
          impact: SoundDef(name: 'dice', asset: 'x.wav', rateVariance: 0.1),
        ),
      ),
      throwsA(isA<AssertionError>()),
    );
    sounds.silence();
    expect(sounds.held, 0);
  });
}
