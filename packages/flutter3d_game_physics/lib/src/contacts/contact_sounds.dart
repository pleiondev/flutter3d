import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';
import 'package:flutter3d_effects/flutter3d_effects.dart' show HearingScale;
import 'package:flutter3d_matter/flutter3d_matter.dart' show Materials;
import 'package:flutter3d_physics/flutter3d_physics.dart' show ContactPhase;
import 'package:flutter3d_sim/flutter3d_sim.dart' show ContactEvent;
import 'package:vector_math/vector_math.dart';

/// What one material sounds like when something meets it: struck once, slid
/// along, rolled over.
///
/// **The files are the timbre and the contact is the performance.** Each
/// sound plays as loud and as fast as its [HearingScale] says of what the
/// contact did: an impact on the impulse it was struck with, in
/// newton-seconds; a scrape and a roll on the power pressed through the
/// contact, newtons times metres per second. A scale's `quiet` is the
/// threshold below which nothing is heard.
///
/// **No dice.** Every sound here has a `rateVariance` of nought: the spread
/// that keeps ten impacts from sounding like one machine is [variance],
/// drawn from the contact itself, so a replay of a tape plays the same
/// speeds ([ContactSounds]). A table refuses a sound with a variance of
/// its own in debug.
final class ContactVoice {
  /// A material struck as [impact], slid along as [scrape] and rolled over
  /// as [roll], any of them null for silence; each on its scale, played
  /// [rate] times as fast, spread by [variance] either side.
  const ContactVoice({
    this.impact,
    this.scrape,
    this.roll,
    this.impactScale = ContactVoice.impacts,
    this.scrapeScale = ContactVoice.scrapes,
    this.rollScale = ContactVoice.rolls,
    this.rate = 1.0,
    this.variance = 0.05,
  });

  /// Impacts heard from a pebble tapped down, a hundredth of a
  /// newton-second, to a crate thrown off a cart, two hundred: at the
  /// recording's speed for a box dropped from a hand, five, and lower for
  /// a heavier blow.
  static const HearingScale impacts = HearingScale(
    quiet: 0.01,
    loud: 200.0,
    reference: 5.0,
  );

  /// Scrapes heard from a watt, a fingertip dragged, to two kilowatts, a
  /// crate shoved across a yard; faster the harder it is pushed.
  static const HearingScale scrapes = HearingScale(
    quiet: 1.0,
    loud: 2000.0,
    reference: 100.0,
    pitch: -0.08,
    slowest: 0.7,
    fastest: 1.5,
  );

  /// Rolls heard from half a watt, a marble, to half a kilowatt, a barrel
  /// on a ramp; faster the faster it turns.
  static const HearingScale rolls = HearingScale(
    quiet: 0.5,
    loud: 500.0,
    reference: 20.0,
    pitch: -0.1,
    slowest: 0.6,
    fastest: 1.6,
  );

  /// Played once as a contact begins; null for none.
  final SoundDef? impact;

  /// Held while one body slides over the other; null for none. Looping.
  final SoundDef? scrape;

  /// Held while one body rolls over the other; null for none. Looping.
  final SoundDef? roll;

  /// How an impact's impulse is heard, in newton-seconds.
  final HearingScale impactScale;

  /// How a slide's power is heard, in watts.
  final HearingScale scrapeScale;

  /// How a roll's power is heard, in watts.
  final HearingScale rollScale;

  /// A multiplier on every speed this voice plays at: glass is stone's
  /// impact played faster.
  final double rate;

  /// How far either side of its speed a sound may be dealt, a fraction:
  /// drawn from the contact, not from a generator.
  final double variance;

  /// Every sound this voice plays.
  Iterable<SoundDef> get sounds =>
      <SoundDef?>[impact, scrape, roll].whereType<SoundDef>();
}

/// Two materials that sound like neither alone when they meet: a voice of
/// their own in a [ContactSoundTable], heard whichever way round they come.
final class ContactPair {
  /// [a] meeting [b], heard as [voice].
  const ContactPair(this.a, this.b, this.voice);

  /// One material's catalogue id.
  final String a;

  /// The other's.
  final String b;

  /// What the two sound like together.
  final ContactVoice voice;
}

/// What each meeting of materials sounds like, by their catalogue ids
/// (`PhysicalMaterial.id`, as a [ContactEvent] carries them).
///
/// **Each side is heard.** A crate of oak dropped on granite rings as oak
/// and as granite; dropped on an oak floor, as oak alone. So a table names
/// what each material sounds like ([materials]) and the meeting follows,
/// with no rule for which of two wins. A pair that sounds like neither — a
/// skate on ice — is given its own voice ([pairs]), which replaces both.
/// Two materials of which neither has an entry are heard as [fallback]; a
/// material without one beside a material with one is silent, as the
/// softer side of a meeting is.
///
/// **Data, and a game's own.** [standard] is the engine's materials heard
/// through this package's synthesised recordings ([assets]); a game writes
/// its own table for its own catalogue, or extends this one.
final class ContactSoundTable {
  /// A table of [materials] by catalogue id, [pairs] that replace them,
  /// and a [fallback] for two materials of which neither has an entry,
  /// null for silence. Asserts every sound has no `rateVariance` of its
  /// own (see [ContactVoice]).
  ContactSoundTable({
    Map<String, ContactVoice> materials = const <String, ContactVoice>{},
    List<ContactPair> pairs = const <ContactPair>[],
    this.fallback,
  }) : materials = Map<String, ContactVoice>.unmodifiable(materials),
       pairs = List<ContactPair>.unmodifiable(pairs),
       _pairs = <String, ContactVoice>{
         for (final p in pairs) _pairKey(p.a, p.b): p.voice,
       } {
    assert(
      all.every((s) => s.rateVariance == 0.0),
      'a contact sound deals its own spread from the contact: give each '
      "sound a rateVariance of nought (${all.where((s) => s.rateVariance != 0.0).map((s) => s.name).join(', ')})",
    );
  }

  /// Where this package keeps its recordings, as a bundle path.
  static const String assets = 'packages/flutter3d_game_physics/assets';

  /// Stone struck: a bright click, gone at once.
  static const SoundDef stoneImpact = SoundDef(
    name: 'impact.stone',
    asset: '$assets/impact_stone.wav',
    maxInstances: 6,
  );

  /// Wood struck: a hollow knock.
  static const SoundDef woodImpact = SoundDef(
    name: 'impact.wood',
    asset: '$assets/impact_wood.wav',
    maxInstances: 6,
  );

  /// Metal struck: ringing on.
  static const SoundDef metalImpact = SoundDef(
    name: 'impact.metal',
    asset: '$assets/impact_metal.wav',
    maxInstances: 4,
  );

  /// Something soft struck, or something the table does not know: a thud.
  static const SoundDef softImpact = SoundDef(
    name: 'impact.soft',
    asset: '$assets/impact_soft.wav',
    maxInstances: 6,
  );

  /// Stone slid along: gritty and bright.
  static const SoundDef stoneScrape = SoundDef(
    name: 'scrape.stone',
    asset: '$assets/scrape_stone_loop.wav',
    loop: true,
    maxInstances: 4,
  );

  /// Wood slid along: a softer rasp.
  static const SoundDef woodScrape = SoundDef(
    name: 'scrape.wood',
    asset: '$assets/scrape_wood_loop.wav',
    loop: true,
    maxInstances: 4,
  );

  /// Something rolled over a hard floor: a low rumble.
  static const SoundDef rolling = SoundDef(
    name: 'roll',
    asset: '$assets/roll_loop.wav',
    loop: true,
    maxInstances: 4,
  );

  static const ContactVoice _stone = ContactVoice(
    impact: stoneImpact,
    scrape: stoneScrape,
    roll: rolling,
  );
  static const ContactVoice _wood = ContactVoice(
    impact: woodImpact,
    scrape: woodScrape,
    roll: rolling,
  );
  static const ContactVoice _metal = ContactVoice(
    impact: metalImpact,
    scrape: stoneScrape,
    roll: rolling,
    rate: 1.2,
  );
  static const ContactVoice _soft = ContactVoice(impact: softImpact);

  /// The engine's catalogue (`Materials`) heard: stone, brick, concrete,
  /// marble, glass and ice as stone, glass and ice brighter; the woods as
  /// wood; the metals ringing; rubber, cardboard, paper, sand, soil and
  /// cotton as a thud with no scrape; anything else as a thud.
  static final ContactSoundTable standard = ContactSoundTable(
    materials: <String, ContactVoice>{
      for (final m in <String>[
        Materials.granite.id,
        Materials.marble.id,
        Materials.concrete.id,
        Materials.brick.id,
      ])
        m: _stone,
      Materials.glass.id: const ContactVoice(
        impact: stoneImpact,
        scrape: stoneScrape,
        roll: rolling,
        rate: 1.5,
      ),
      Materials.ice.id: const ContactVoice(
        impact: stoneImpact,
        scrape: stoneScrape,
        roll: rolling,
        rate: 1.25,
      ),
      for (final m in <String>[
        Materials.wood.id,
        Materials.oak.id,
        Materials.pine.id,
      ])
        m: _wood,
      for (final m in <String>[
        Materials.steel.id,
        Materials.aluminum.id,
        Materials.copper.id,
        Materials.gold.id,
      ])
        m: _metal,
      for (final m in <String>[
        Materials.rubber.id,
        Materials.cardboard.id,
        Materials.paper.id,
        Materials.sand.id,
        Materials.soil.id,
        Materials.cotton.id,
      ])
        m: _soft,
    },
    fallback: _soft,
  );

  /// What each material sounds like, by catalogue id.
  final Map<String, ContactVoice> materials;

  /// Meetings with a voice of their own.
  final List<ContactPair> pairs;

  /// Two materials of which neither has an entry, or none at all; null for
  /// silence.
  final ContactVoice? fallback;

  final Map<String, ContactVoice> _pairs;

  static String _pairKey(String a, String b) =>
      a.compareTo(b) <= 0 ? '$a\u0000$b' : '$b\u0000$a';

  /// The voices [a] meeting [b] is heard as, either null for no material:
  /// their pair's, else each side's that has one (once, if both are the
  /// same voice), else [fallback], else none.
  List<ContactVoice> voicesFor(String? a, String? b) {
    if (a != null && b != null) {
      final pair = _pairs[_pairKey(a, b)];
      if (pair != null) return <ContactVoice>[pair];
    }
    final va = a == null ? null : materials[a];
    final vb = b == null ? null : materials[b];
    return switch ((va, vb)) {
      (null, null) => <ContactVoice>[?fallback],
      (final ContactVoice x, null) ||
      (null, final ContactVoice x) => <ContactVoice>[x],
      (final ContactVoice x, final ContactVoice y) when identical(x, y) =>
        <ContactVoice>[x],
      (final ContactVoice x, final ContactVoice y) => <ContactVoice>[x, y],
    };
  }

  /// Every sound the table can play, each once: what to preload.
  List<SoundDef> get all => <SoundDef>{
    for (final v in materials.values) ...v.sounds,
    for (final p in pairs) ...p.voice.sounds,
    ...?fallback?.sounds,
  }.toList();
}

/// Which of the three a [ContactCue] is. An open set: a `switch` over it
/// ends with a wildcard.
final class ContactCueKind {
  const ContactCueKind._(this.name);

  /// A contact begun: played once.
  static const ContactCueKind impact = ContactCueKind._('impact');

  /// One body sliding over another: held while it slides.
  static const ContactCueKind scrape = ContactCueKind._('scrape');

  /// One body rolling over another: held while it rolls.
  static const ContactCueKind roll = ContactCueKind._('roll');

  /// Every kind this version names. A later version appends.
  static const List<ContactCueKind> values = <ContactCueKind>[
    impact,
    scrape,
    roll,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static ContactCueKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name.
  final String name;

  @override
  String toString() => 'ContactCueKind.$name';
}

/// One sound a contact makes: which [sound], of which [kind], where, how
/// loud and how fast. A plain value, equal to another of the same fields,
/// so two runs of one tape can be compared cue for cue.
final class ContactCue {
  /// A cue of [sound] for the contact [key], heard at [at] at [gain] and
  /// played at [rate].
  const ContactCue({
    required this.kind,
    required this.sound,
    required this.key,
    required this.at,
    required this.gain,
    required this.rate,
  });

  /// An impact, a scrape or a roll.
  final ContactCueKind kind;

  /// What it plays.
  final SoundDef sound;

  /// The contact it is of, the same from step to step while the contact
  /// lasts: what a scrape's or a roll's loop is held by.
  final int key;

  /// Where, as the contact's point.
  final Vector3 at;

  /// How loud, a fraction from nought to one.
  final double gain;

  /// How fast, a multiplier on the recording's own speed.
  final double rate;

  @override
  bool operator ==(Object other) =>
      other is ContactCue &&
      other.kind == kind &&
      identical(other.sound, sound) &&
      other.key == key &&
      other.at == at &&
      other.gain == gain &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(kind, sound, key, at, gain, rate);

  @override
  String toString() =>
      'ContactCue(${kind.name} ${sound.name} #$key, gain $gain, rate $rate)';
}

/// Physics contacts heard: each [ContactEvent] of a step turned into impact,
/// scrape and roll cues through a [ContactSoundTable], and played on a
/// game's [AudioScene].
///
/// **Deterministic on tapes.** [step] is a function of the contacts it is
/// given, in their order, and of the steps before: no clock, no generator.
/// A speed's spread is drawn from the contact (its bodies, its feature and
/// the bits of its point), so the run, its replay and a view decoding the
/// events off the tape hear the same cues. The scene's own play-rate
/// generator is never reached: the table's sounds have no variance of
/// their own.
///
/// **Steps hear, frames play.** A step's contacts go to [step] as the step
/// ends; [play] once a frame plays the impacts heard since and holds a
/// looping voice to every contact still scraping or rolling at the last
/// step. A frame with no step in it keeps the loops as they were.
///
///     final heard = <ContactEvent>[];
///     loop.events.onStep<ContactEvent>('sounds', (d) => heard.add(d.event));
///     loop.onStepEnd((s) {
///       contactSounds.step(heard, stepSeconds);
///       heard.clear();
///     });
///     // once a frame, in the audio phase:
///     contactSounds.play(scene);
///
/// Everything plays on [bus], each sound's own unless one is given.
final class ContactSounds {
  /// Contacts heard through [table], [ContactSoundTable.standard] by
  /// default, on [bus] when one is given; a contact begun again within
  /// [hushSeconds] of its last impact, a tenth of a second unless told
  /// otherwise, is not heard again: a crate settling on a corner knocks
  /// once, not on every bounce of the solver.
  ContactSounds({ContactSoundTable? table, this.bus, this.hushSeconds = 0.1})
    : table = table ?? ContactSoundTable.standard;

  /// What each meeting of materials sounds like.
  final ContactSoundTable table;

  /// The bus everything plays on, or null for each sound's own.
  final AudioBus? bus;

  /// How long after an impact the same contact is not heard striking
  /// again, in seconds.
  final double hushSeconds;

  final Map<int, double> _hush = <int, double>{};
  final List<ContactCue> _impacts = <ContactCue>[];
  List<ContactCue> _held = const <ContactCue>[];
  bool _stepped = false;
  final Map<SoundDef, HeldVoices> _loops = <SoundDef, HeldVoices>{};

  /// How many looping voices are held, scrapes and rolls together.
  int get held => _loops.values.fold(0, (n, v) => n + v.count);

  /// The scrapes and rolls of the last step, as [play] holds them.
  List<ContactCue> get holding => List<ContactCue>.unmodifiable(_held);

  /// A step's [contacts] heard, [dt] seconds after the last step: its
  /// cues, the impacts in the contacts' order and then the scrapes and
  /// rolls in theirs.
  ///
  /// A contact that [ContactPhase.begin]s is an impact, as loud as the
  /// impulse it was struck with. One that persists while its bodies'
  /// points slide past each other scrapes, as loud as the power the slide
  /// presses through (the impulse over [dt] times the slip). One that
  /// persists without slipping, while [rollingSpeed] says a body of it
  /// moves, rolls, as loud as that power at that speed; with no
  /// [rollingSpeed], nothing rolls, since a contact alone cannot tell a
  /// ball rolling from one at rest.
  List<ContactCue> step(
    Iterable<ContactEvent> contacts,
    double dt, {
    double Function(int body)? rollingSpeed,
  }) {
    final cues = <ContactCue>[];
    final held = <ContactCue>[];
    for (final key in _hush.keys.toList()) {
      final left = _hush[key]! - dt;
      if (left <= 0.0) {
        _hush.remove(key);
      } else {
        _hush[key] = left;
      }
    }
    for (final c in contacts) {
      final voices = table.voicesFor(c.materialA, c.materialB);
      if (voices.isEmpty) continue;
      final key = contactKey(c.bodyA, c.bodyB, c.feature);
      final spread = _spread(c);
      if (c.phase == ContactPhase.begin) {
        if (_hush.containsKey(key)) continue;
        final struck = <ContactCue>[
          for (final v in voices)
            if ((v.impact, v.impactScale.loudness(c.impulse)) case (
              final SoundDef sound,
              final double gain,
            ) when gain > 0.0)
              ContactCue(
                kind: ContactCueKind.impact,
                sound: sound,
                key: key,
                at: Vector3.copy(c.point),
                gain: gain,
                rate:
                    v.impactScale.rate(c.impulse) *
                    v.rate *
                    (1.0 + spread * v.variance),
              ),
        ];
        if (struck.isNotEmpty) _hush[key] = hushSeconds;
        cues.addAll(struck);
      } else if (c.phase == ContactPhase.persist && dt > 0.0) {
        final force = c.impulse / dt;
        final v = c.relativeVelocity;
        final n = c.normal;
        final along = v.dot(n);
        final slip = math.sqrt(math.max(0.0, v.length2 - along * along));
        for (final voice in voices) {
          final scraping = voice.scrapeScale.loudness(force * slip);
          final scrape = voice.scrape;
          if (scrape != null && scraping > 0.0) {
            held.add(
              ContactCue(
                kind: ContactCueKind.scrape,
                sound: scrape,
                key: key,
                at: Vector3.copy(c.point),
                gain: scraping,
                rate:
                    voice.scrapeScale.rate(force * slip) *
                    voice.rate *
                    (1.0 + spread * voice.variance),
              ),
            );
            continue;
          }
          final roll = voice.roll;
          if (roll == null || rollingSpeed == null || scraping > 0.0) continue;
          final speed = math.max(rollingSpeed(c.bodyA), rollingSpeed(c.bodyB));
          final rolling = voice.rollScale.loudness(force * speed);
          if (rolling <= 0.0) continue;
          held.add(
            ContactCue(
              kind: ContactCueKind.roll,
              sound: roll,
              key: key,
              at: Vector3.copy(c.point),
              gain: rolling,
              rate:
                  voice.rollScale.rate(force * speed) *
                  voice.rate *
                  (1.0 + spread * voice.variance),
            ),
          );
        }
      }
    }
    _impacts.addAll(cues);
    _held = held;
    _stepped = true;
    return <ContactCue>[...cues, ...held];
  }

  /// The impacts heard since the last [play] played on [scene], and a
  /// looping voice held to every scrape and roll of the last step; when no
  /// step came between, the loops are left as they were.
  void play(AudioScene scene) {
    for (final cue in _impacts) {
      scene.play(cue.sound, cue.at, bus: bus)
        ..gain = cue.gain
        ..rate = cue.rate;
    }
    _impacts.clear();
    if (!_stepped) return;
    _stepped = false;
    final bySound = <SoundDef, List<Held>>{};
    for (final cue in _held) {
      (bySound[cue.sound] ??= <Held>[]).add(
        Held(key: cue.key, at: cue.at, gain: cue.gain, rate: cue.rate),
      );
    }
    for (final sound in bySound.keys) {
      _loops.putIfAbsent(sound, () => HeldVoices(sound, bus: bus));
    }
    for (final entry in _loops.entries) {
      entry.value.hold(scene, bySound[entry.key] ?? const <Held>[]);
    }
  }

  /// Every voice stopped and every contact forgotten, for a level taken
  /// down.
  void silence() {
    for (final loop in _loops.values) {
      loop.silence();
    }
    _loops.clear();
    _hush.clear();
    _impacts.clear();
    _held = const <ContactCue>[];
    _stepped = false;
  }

  /// The key a contact of [bodyA] and [bodyB] on [feature] is held by: the
  /// same for the same three on every run and every platform.
  static int contactKey(int bodyA, int bodyB, int feature) =>
      _mix(_mix(_mix(0x2545F491, bodyA), bodyB), feature) & 0x3fffffff;

  /// A number from minus one to one drawn from [c]: its bodies, its feature
  /// and the bits of its point, so the same contact on a replay draws the
  /// same and two crates landing at once do not.
  static double _spread(ContactEvent c) {
    final bits = ByteData(8);
    var h = contactKey(c.bodyA, c.bodyB, c.feature);
    for (final x in <double>[c.point.x, c.point.y, c.point.z]) {
      bits.setFloat64(0, x);
      h = _mix(_mix(h, bits.getUint32(0)), bits.getUint32(4));
    }
    return (h & 0xffff) / 0xffff * 2.0 - 1.0;
  }

  /// One round of a 32-bit hash: [h] and [x] mixed, in arithmetic that
  /// gives the same bits natively and in the browser.
  static int _mix(int h, int x) {
    var m = (h ^ (x & 0xffffffff)) & 0xffffffff;
    m = _mul32(m ^ (m >>> 16), 0x85ebca6b);
    m = _mul32(m ^ (m >>> 13), 0xc2b2ae35);
    return (m ^ (m >>> 16)) & 0xffffffff;
  }

  /// [a] times [b] modulo 2³², kept within 53 bits on the way.
  static int _mul32(int a, int b) {
    final lo = (a & 0xffff) * b;
    final hi = ((a >>> 16) * b) & 0xffff;
    return (lo + (hi << 16)) & 0xffffffff;
  }
}
