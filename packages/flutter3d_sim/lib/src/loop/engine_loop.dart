import 'package:flutter3d_fields/flutter3d_fields.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_physics/flutter3d_physics.dart' show CollisionWorld;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:vector_math/vector_math.dart';

import '../actors/actor_hurt.dart' show ActorDied, ActorHurt;
import '../cinema/sequence_player.dart' show SequenceSignal;
import '../ecs/ecs_world.dart';
import '../ecs/material_state_component.dart';
import '../ecs/snapshots.dart';
import '../input/input_state.dart';
import '../input/input_tape.dart';
import '../save/snapshot.dart';
import '../save/state_digest.dart';
import 'contact_event.dart';
import 'determinism_check.dart';
import 'engine_time.dart';
import 'frame_cadence.dart';
import 'loop_change.dart';
import 'probes.dart';
import 'published_worlds.dart';
import 'sim_queries.dart';
import 'system_access.dart';
import 'time_source.dart';

part 'event_bus.dart';
part 'subsystems.dart';

/// The engine's frame: input, the fixed steps phase by phase, the
/// post-step, then the frame's phases — animate, audio, camera, render, ui.
///
/// **The engine owns the frame**, which the loop before it did not: it ran
/// the steps and each game wrote the rest of its frame by hand, three games
/// in the same order and two in their own. Here the order is the loop's and a game
/// or a plugin adds to it by phase.
///
/// ## A frame
///
/// 1. **Input.** The view movement since the last stepped frame is drained
///    and spread evenly over this frame's steps.
/// 2. **The steps.** As many as the clock owes, each:
///    * at its boundary, the changes due — plugins switched, a step rate
///      changed, a replay's recorded changes — applied and journalled;
///    * the tape applied or the look added, the recorders written, the
///      latches opened;
///    * the step phases in order — `input`, `movers`, `physics`, `elements`,
///      `rules`, `publish` and any a plugin added between them — each
///      running its systems in order;
///    * the step channel delivered and digested, the latches closed.
/// 3. **The post-step.** The frame channel delivered: the steps' events,
///    reconciled across a rollback, then the frame's own.
/// 4. **The frame phases**, in order, with the simulated time this frame
///    accepted and the interpolation alpha.
///
/// ## Time
///
/// * **The step rate is the world's** ([WorldTiming]); `dt` is one step of
///   it, always.
/// * **The time scale** changes how many steps a real second runs, not
///   `dt`. Half speed is half the steps, each the same size, so a slowed run
///   arrives at the same state as a fast one. Journalled for a replay to
///   pace by.
/// * **Lost time is announced** ([CatchUp], [TimeLost]), never silently
///   dropped.
///
/// ## Determinism
///
/// Phases and systems are ordered by constraints and registration order,
/// never by a hash map. Plugins switch only at a step boundary, and the
/// switch is journalled with its step; [schedule] makes a recorded journal's
/// changes at the same steps in a replay. A step reads no clock: the wall
/// clock is read by whoever calls [frame], and reaches a step only as a
/// count of steps.
///
/// ## The world, its snapshots and what it publishes
///
/// * **[world] is the simulation's model** (item 27): an [EcsWorld] every
///   system reaches as `LoopContext.world`. Commands a system defers run at
///   the end of its phase.
/// * **[snapshots] is the one path for state** — [capture], [restore],
///   [digest], [rewindTo], the double-step check, a rewind buffer, a
///   timeline — with the world as its first part and every plugin's own
///   state beside it: a genre's run under its plugin id, a physics world's
///   origin ([carryWithOrigin]).
/// * **[published] is what the view reads** (item 19): built after every
///   step while anybody reads it ([onPublished], or a frame system reading
///   `LoopContext.published`), immutable, with the world's published
///   components, double-precision positions and the steps' events, encoded.
///   A frame phase reads that and not [world]: `LoopContext.world` throws
///   there.
/// * **[queries] are the questions the view may ask by name**
///   (`SimulationHandle.ask`), answered against the world between steps.
/// * **[origin] is the floating origin** (item 18): [shiftOrigin] moves it,
///   calls the hooks that move what is held in float32, and publishes
///   [OriginShifted].
///
/// **In a debug build a step can be run twice to prove it.** Handed a
/// [DeterminismCheck], the loop steps each checked step from a snapshot,
/// puts the snapshot back and steps it again, and names the first system —
/// and the plugin that added it — whose two runs differ. Armed inside an
/// `assert`, so a release build steps once whatever it was handed.
final class EngineLoop extends LoopRegistry {
  /// A loop reading [input], stepping [world] (a fresh one when null) and
  /// installing [plugins] in order.
  ///
  /// [materials] null takes the first [MaterialCatalog] in [registries], or
  /// the built-in one. [reconcileWindow] is in steps (600, ten seconds at
  /// 60 Hz) and [stepEventLimit] is the most events one step may publish
  /// (4096); both must be above nought. [longestFrameSeconds] is in seconds.
  ///
  /// [pluginDevice] is what the device the loop's frames draw on reports,
  /// by the names a manifest's `requires` and `nativeApis` use; a plugin
  /// the device does not meet is installed switched off, with the key that
  /// refused it (`PluginStatus.refusedBy`). Without it neither key is
  /// checked: a loop with no device — a server, a test — runs every plugin
  /// its backend allows. Since 1.0.0-rc.3.
  EngineLoop({
    required this.input,
    EcsWorld? world,
    WorldTiming timing = const WorldTiming(),
    this.simulationBase = SimulationVersion.engineOnly,
    this.catchUp = const CatchUp.announce(),
    this.drainLook,
    this.longestFrameSeconds = 0.25,
    Iterable<Flutter3dPlugin> plugins = const <Flutter3dPlugin>[],
    Iterable<PluginRegistry> registries = const <PluginRegistry>[],
    MaterialCatalog? materials,
    String? backend,
    PluginDevice? pluginDevice,
    int reconcileWindow = 600,
    int stepEventLimit = 4096,
    this.determinismCheck,
    this.profile = SimulationProfile.deterministic,
  }) : _timing = timing, // ignore: prefer_initializing_formals
       materials =
           materials ??
           registries.whereType<MaterialCatalog>().firstOrNull ??
           MaterialCatalog.builtIn(),
       world = world ?? EcsWorld(),
       events = EventBus._(
         reconcileWindow: reconcileWindow,
         stepEventLimit: stepEventLimit,
       ) {
    // Armed only where assertions run: a debug build and a test. A release
    // build never evaluates this, so it never steps twice.
    // And only under a profile that promises bits: an `accurate` run is
    // held to analytic tests, and two runs of one of its steps need not
    // agree to the last bit for the profile to be keeping its word.
    assert(() {
      _checking = determinismCheck != null && profile.isBitExact;
      return true;
    }());
    for (final phase in LoopPhase.stepPhases) {
      _addPhase(
        phase,
        _builtInAfter(LoopPhase.stepPhases, phase),
        const [],
        null,
      );
    }
    for (final phase in LoopPhase.framePhases) {
      _addPhase(
        phase,
        _builtInAfter(LoopPhase.framePhases, phase),
        const [],
        null,
      );
    }
    this.world.components
      ..add<WorldOrigin>(WorldOrigin.codec)
      ..add<MaterialStateComponent>(
        MaterialStateComponent.codec,
        published: true,
      )
      ..add<WorldPosition>(const WorldPositionCodec(), published: true)
      ..add<Probe>(Probe.codec);
    events.declare<OriginShifted>(
      OriginShifted.eventName,
      description:
          'The floating origin moved: what is held in float32 moved the other '
          'way.',
      codec: OriginShifted.codec,
    );
    _snapshots = Snapshots(world: this.world);
    _hearFaults(registries);
    _plugins = PluginManager(
      loop: this,
      events: events,
      registries: <PluginRegistry>[
        ...registries,
        this.world.components,
        snapshots,
        queries,
        publishedWorlds,
        probeSamplers,
        _fields,
        _subsystems,
        if (!registries.contains(this.materials)) this.materials,
      ],
      backend: backend,
      device: pluginDevice,
      profile: profile,
    )..installAll(plugins);
  }

  /// Publishes on the frame channel what every [PluginFaultSource] among
  /// [registries] reports: a renderer's quarantined nodes beside this
  /// loop's own quarantined systems. A registry's companions are looked
  /// through as a plugin's `maybeRegistry` looks, so the editor's events,
  /// which come with its pieces, report their listeners' throws here too;
  /// a source reached twice is heard once.
  ///
  /// **Held weakly.** A renderer outlives the loops it is lent to — a page
  /// of product cards over one — and a listener that held the bus would
  /// keep every loop it ever served; one whose bus is gone takes itself
  /// off at the next fault.
  void _hearFaults(Iterable<PluginRegistry> registries) {
    Iterable<PluginRegistry> withCompanions(Iterable<PluginRegistry> of) =>
        of.expand(
          (registry) => <PluginRegistry>[
            registry,
            ...withCompanions(registry.companions),
          ],
        );
    final bus = WeakReference<EventBus>(events);
    final sources = withCompanions(registries)
        .whereType<PluginFaultSource>()
        .toSet();
    for (final source in sources) {
      late final Registration listening;
      listening = source.onFault((PluginFaulted fault) {
        final target = bus.target;
        if (target == null) {
          listening.cancel();
          return;
        }
        target.publishFrame(fault);
      });
    }
  }

  static List<String> _builtInAfter(List<LoopPhase> chain, LoopPhase phase) {
    final at = chain.indexOf(phase);
    return at == 0 ? const <String>[] : <String>[chain[at - 1].name];
  }

  /// What devices write into and each step reads, and what a tape plays
  /// back into.
  final InputState input;

  /// The simulation's world: what every system is handed as
  /// `LoopContext.world`.
  final EcsWorld world;

  late final Snapshots _snapshots;

  /// Every part of the state, the world first: the one way it is captured,
  /// restored and digested. Plugins reach it as
  /// `host.registry<SnapshotRegistry>()`.
  Snapshots get snapshots => _snapshots;

  /// The questions the view may ask by name, answered against [world]
  /// between two steps (`SimulationHandle.ask`). Plugins reach it as
  /// `host.registry<SimulationQueryRegistry>()`.
  final SimQueries queries = SimQueries();

  /// The worlds besides [world] whose published components the view reads:
  /// a genre's run, staged per level in a world of its own, which the genre
  /// adds when its simulation is set. Plugins reach it as
  /// `host.registry<PublishedWorlds>()`.
  final PublishedWorlds publishedWorlds = PublishedWorlds();

  /// The physical materials this engine knows: the engine's own
  /// (`MaterialCatalog.builtIn`) and every enabled plugin's, a data
  /// plugin's `materials:` among them. The catalogue handed in — as
  /// `materials`, or among the `registries` — or a fresh built-in one.
  /// Plugins reach it as `host.registry<MaterialCatalog>()`.
  ///
  /// **What staging hands a world**: a game that stages a `CollisionWorld`
  /// for this loop gives it this catalogue (`CollisionWorld.materials`), so
  /// a level's medium, a collider's material and a liquid named by a
  /// plugin's id resolve against the plugins this engine has.
  final MaterialCatalog materials;

  /// The engine's and the genre's simulation numbers, without the plugins':
  /// [simulationVersion] adds those.
  final SimulationVersion simulationBase;

  /// The simulation this loop runs: [simulationBase] with every enabled
  /// simulation plugin's own number and every running subsystem's, under
  /// [profile]. What a run file and a network hello carry.
  ///
  /// **Composed from the subsystems that run**, so a solver registered with
  /// [subsystems] and switched on by a profile this loop does not run is in
  /// none of it: the default simulation's version, and every tape and match
  /// recorded on it, are the same with the solver registered as without.
  SimulationVersion get simulationVersion => simulationBase
      .withPlugins(plugins.simulationVersions)
      .withSubsystems(_subsystems.versions)
      .withProfile(profile);

  late final _LoopFields _fields = _LoopFields(this);
  late final _LoopSubsystems _subsystems = _LoopSubsystems(this);

  /// The fields this simulation knows: grids of a quantity declared by the
  /// application and its plugins, a host field's values made here and kept
  /// in [snapshots] when a subsystem writes it. Plugins reach it as
  /// `host.registry<FieldRegistry>()`.
  FieldRegistry get fields => _fields;

  /// The solvers registered with what they read and write: each runs in its
  /// phase when it runs under [profile], and [simulationVersion] names the
  /// ones that do. Plugins reach it as `host.registry<SubsystemRegistry>()`.
  SubsystemRegistry get subsystems => _subsystems;

  /// What this simulation promises about its numbers:
  /// [SimulationProfile.deterministic], bit for bit on every platform,
  /// unless a laboratory or a twin asks for another.
  ///
  /// Carried by [simulationVersion], so a run recorded under one profile is
  /// refused under the other and a match forms only within one; handed to
  /// every plugin as `PluginHost.profile`; and what the double-step check
  /// asks: a [determinismCheck] runs only under a profile that
  /// [SimulationProfile.isBitExact].
  final SimulationProfile profile;

  /// [world]'s properties under this loop's [profile]: what a game calls
  /// where it stages a physics world for this loop, so the bodies' own
  /// integrators read the profile the loop runs (`WorldProperties.profile`).
  /// Unchanged — the same value — when the world already says it.
  void stageWorld(CollisionWorld world) {
    if (world.properties.profile == profile) return;
    world.properties = world.properties.copyWith(profile: profile);
  }

  /// The bus: step and frame channels.
  final EventBus events;

  late final PluginManager _plugins;

  /// The plugins: installed at construction, switched at step boundaries.
  PluginManager get plugins => _plugins;

  /// The policy for frames that bring more time than may be stepped.
  final CatchUp catchUp;

  /// Takes the view movement accumulated since the last call, into `out`:
  /// added to, never assigned, so two devices drained in turn both count. The
  /// movement is spread evenly over the frame's steps.
  final void Function(Vector2 out)? drainLook;

  /// The longest real frame accepted, in seconds; the excess is announced
  /// as [TimeLostReason.longFrame] rather than stepped through — a debugger's
  /// pause or a backgrounded app is not a quarter of a minute of play.
  final double longestFrameSeconds;

  /// Where each live step's input is written, after the tape or the look is
  /// applied and before the latches open. A resimulated step writes nothing:
  /// it was written the first time.
  final List<InputTapeRecorder> recorders = <InputTapeRecorder>[];

  /// Drives the input from a tape while set: each step's frame is applied in
  /// place of the devices' look until the tape runs out.
  InputTapePlayback? playback;

  /// Whether the simulation is stopped: no steps, no time handed to the
  /// clock, latches dropped, held keys kept. The frame phases still run, with
  /// no simulated time.
  bool isPaused = false;

  /// The double-step check this loop was handed, armed or not.
  final DeterminismCheck? determinismCheck;

  bool _checking = false;

  /// Whether steps are being run twice: a [determinismCheck] was given,
  /// assertions are on and the [profile] promises bits. Read by a conformance run that wants to know the
  /// check it asked for is really running.
  bool get checksDeterminism => _checking;

  final List<void Function(StepEventSummary summary)> _stepObservers =
      <void Function(StepEventSummary summary)>[];
  final List<void Function(LoopChange change)> _changeObservers =
      <void Function(LoopChange change)>[];

  /// Calls [observer] after every step with what the step published. A
  /// recording keeps the digests; a debug overlay counts.
  Registration onStepEnd(void Function(StepEventSummary summary) observer) {
    _stepObservers.add(observer);
    return Registration(() => _stepObservers.remove(observer));
  }

  final List<void Function(InputState input)> _inputSources =
      <void Function(InputState input)>[];

  /// Calls [source] at the start of every live step, after the look is added
  /// and before [recorders] write the step's input: the place for input that
  /// arrives as values rather than from a device — `LocalSimulation.submit`
  /// — to be put into [input], so it is on the tape like a key press.
  ///
  /// Not called while a tape plays ([playback]), which is the step's whole
  /// input, nor for a resimulated step, whose input was written the first
  /// time.
  Registration onStepInput(void Function(InputState input) source) {
    _inputSources.add(source);
    return Registration(() => _inputSources.remove(source));
  }

  /// Calls [observer] with every change journalled, as it is made.
  Registration onChange(void Function(LoopChange change) observer) {
    _changeObservers.add(observer);
    return Registration(() => _changeObservers.remove(observer));
  }

  WorldTiming _timing;
  WorldTiming? _nextTiming;
  double _timeScale = 1.0;
  int _step = 0;
  double _accumulator = 0.0;
  double _alpha = 0.0;
  double _lastFrame = 0.0;
  double _realFrame = 0.0;
  bool _wasPaused = false;
  int _lostSteps = 0;
  double _lostSeconds = 0.0;
  final Vector2 _look = Vector2.zero();
  final List<LoopChange> _journal = <LoopChange>[];
  final List<LoopChange> _scheduled = <LoopChange>[];

  final List<_Phase> _phases = <_Phase>[];
  final List<_System> _systems = <_System>[];
  final List<_SystemSet> _sets = <_SystemSet>[];
  int _registered = 0;
  bool _ordered = false;
  List<_PhaseRun> _stepRuns = const <_PhaseRun>[];
  List<_PhaseRun> _frameRuns = const <_PhaseRun>[];
  List<UnorderedAccess> _unordered = const <UnorderedAccess>[];
  late final _Context _context = _Context(this);

  /// The world's timing, as of the last step boundary.
  WorldTiming get timing => _timing;

  /// Seconds one step covers: the world's.
  double get stepSeconds => _timing.stepSeconds;

  /// How many steps have run since the start, or since [rewindTo].
  int get step => _step;

  /// Where the frame sits between the last two steps, in `[0, 1)`.
  double get alpha => _alpha;

  /// Simulated seconds the last [frame] accepted: scaled, clamped, nought
  /// while paused. What anything advanced beside the simulation uses.
  double get lastFrame => _lastFrame;

  /// Whole steps the clock owed and never ran, in total.
  int get lostSteps => _lostSteps;

  /// Simulated seconds never run, in total — whole steps and long frames.
  ///
  /// For a frame overlay or a pacing report that wants the total rather
  /// than each [TimeLost] — what `Pace` is handed.
  double get lostSeconds => _lostSeconds;

  /// Every change made since the start, oldest first.
  List<LoopChange> get journal => List<LoopChange>.unmodifiable(_journal);

  /// How many steps a real second runs, as a fraction of the world's rate.
  ///
  /// **Multiplies with the clock's own scale.** A frame runs what [time]
  /// hands it times this: [TimeSource.scaled] or a [VirtualTime] at a half
  /// under a time scale of a half runs a quarter of the world's rate. This
  /// is journalled ([LoopTimeScale]), and so is a [VirtualTime] that is
  /// [time] ([LoopVirtualTime]); [TimeSource.scaled] is not.
  double get timeScale => _timeScale;

  /// Sets the time scale from the next frame on, and journals it at the
  /// current step. Nought holds the world still without pausing it: frames
  /// go on, input is read, no step runs.
  set timeScale(double scale) {
    if (!scale.isFinite || scale < 0.0) {
      throw ArgumentError.value(
        scale,
        'scale',
        'a time scale is nought or more',
      );
    }
    if (scale == _timeScale) return;
    _timeScale = scale;
    _journalChange(LoopTimeScale(step: _step, scale: scale));
  }

  /// Puts the world's timing in place at the next step boundary, and
  /// journals it there: a change of step rate changes the simulation.
  void changeTiming(WorldTiming timing) => _nextTiming = timing;

  /// Makes [changes] — a recorded run's journal — at their steps as this
  /// loop reaches them. Steps count from this loop's [step], so a replay
  /// that starts a recording's tape calls [rewindTo] with 0 first.
  void schedule(Iterable<LoopChange> changes) {
    final list = List<LoopChange>.of(changes);
    plugins.schedule(<PluginChange>[
      for (final change in list)
        if (change is LoopPluginChange) change.change,
    ]);
    final all = <LoopChange>[
      ..._scheduled,
      ...list.where((change) => change is! LoopPluginChange),
    ];
    // Stable by step: `List.sort` is not, and two changes at one step stay
    // in the order they were journalled.
    final order = List<int>.generate(all.length, (i) => i)
      ..sort((a, b) {
        final byStep = all[a].step.compareTo(all[b].step);
        return byStep != 0 ? byStep : a.compareTo(b);
      });
    _scheduled
      ..clear()
      ..addAll(<LoopChange>[for (final i in order) all[i]]);
  }

  /// Every part of the state, through [snapshots].
  Snapshot capture() => snapshots.capture();

  /// Puts every part of the state back to [snapshot], through [snapshots].
  ///
  /// Throws a [StateError] when [snapshot] holds none of this loop's parts —
  /// a run's own `save()` handed to the loop, say — rather than leaving the
  /// state where it was.
  ///
  /// An origin [snapshot] puts back somewhere else runs every
  /// [onOriginShift] hook and publishes [OriginShifted] on the frame
  /// channel, as [shiftOrigin] does.
  void restore(Snapshot snapshot) {
    snapshots.restore(snapshot);
    _readOrigin();
  }

  /// A number that differs when any part of the state does.
  int digest() => snapshots.digest();

  /// Puts the loop at step [step]: a rollback, a scrub, a replay from the
  /// start.
  ///
  /// **Through [snapshots], the one path.** With [state] — a [capture] taken
  /// after [step] steps — every part is restored from it. Without it, the
  /// loop restores the capture it kept of that step ([keep]).
  ///
  /// **A rewind always restores something.** Throws a [StateError] when
  /// [state] is missing and no capture of [step] is kept, and when [state]
  /// holds none of the loop's parts: a rewind that restored nothing would
  /// set the count back and leave the world where it was, which is the
  /// failure a rollback cannot see. A game whose state is a genre's run is
  /// covered, since the genre adds its run as a part.
  void rewindTo(int step, {Snapshot? state}) {
    if (step < 0) {
      throw ArgumentError.value(step, 'step', 'a step is nought or more');
    }
    final restoring = state ?? _kept[step];
    if (restoring == null) {
      throw StateError(
        'nothing to rewind to step $step from: pass the state captured '
        'there, or keep captures with keep(). Kept: '
        '${_kept.isEmpty ? 'none' : (_kept.keys.toList()..sort()).join(', ')}',
      );
    }
    restore(restoring);
    _step = step;
    _kept.removeWhere((at, _) => at > step);
  }

  /// Keeps a [capture] of the state after every [every] steps for the last
  /// [window] steps, so [rewindTo] can go back without being handed one —
  /// starting with the state as it is now, so the step the keeping began at
  /// is one it can go back to. Nought switches it off, which is the default:
  /// a capture costs a save of the whole world.
  void keep({required int window, int every = 1}) {
    if (window < 0 || every < 1) {
      throw ArgumentError('a window of nought or more, every one or more');
    }
    _keepWindow = window;
    _keepEvery = every;
    if (window == 0) {
      _kept.clear();
    } else {
      _kept[_step] = snapshots.capture();
    }
  }

  int _keepWindow = 0;
  int _keepEvery = 1;
  final Map<int, Snapshot> _kept = <int, Snapshot>{};

  /// The steps [rewindTo] can go back to without being handed a state.
  List<int> get keptSteps => _kept.keys.toList()..sort();

  void _keepIfDue() {
    if (_keepWindow == 0 || _step % _keepEvery != 0) return;
    _kept[_step] = snapshots.capture();
    _kept.removeWhere((at, _) => at < _step - _keepWindow);
  }

  // ---------------------------------------------------------------------------
  // What the view reads.

  // Null until the first state is built. A listener that registers before
  // any step (a `LocalSimulation` does, in its constructor) must not turn the
  // first read into `PublishedState.empty`: the isolate's handle published
  // that across as its step 0, with none of the components the world held.
  PublishedState? _published;
  final List<void Function(PublishedState state)> _publishedListeners =
      <void Function(PublishedState state)>[];

  // Whether anything has read [published]: from then on every step
  // publishes, as it does while anybody listens.
  bool _read = false;

  bool get _publishing => _read || _publishedListeners.isNotEmpty;

  /// The state the last step published: what the view reads of the
  /// simulation.
  ///
  /// **Built once somebody reads it**, and after every step from then on: the
  /// first read — a view's, a frame system's through `LoopContext.published`
  /// — is answered with the state as it stands and turns publishing on, as a
  /// listener ([onPublished]) does. A loop nothing reads encodes nothing for
  /// a view.
  PublishedState get published {
    final built = _published;
    if (built != null && _publishing) return built;
    _read = true;
    events._collecting = true;
    final state = _build();
    _published = state;
    return state;
  }

  /// Calls [listener] with the state every step publishes from now on, and
  /// starts publishing.
  Registration onPublished(void Function(PublishedState state) listener) {
    _publishedListeners.add(listener);
    events._collecting = true;
    return Registration(() {
      _publishedListeners.remove(listener);
      events._collecting = _publishing;
    });
  }

  PublishedState _build() {
    final sources = <EcsWorld>[world, ...publishedWorlds.worlds];
    final components = <String, Map<Entity, Object?>>{};
    final positions = <Entity, WorldPosition>{};
    for (final source in sources) {
      for (final MapEntry(:key, :value)
          in source.publishedComponents().entries) {
        if (value.isEmpty) continue;
        if (components.containsKey(key)) {
          throw StateError(
            'the published component "$key" comes from two worlds, whose '
            'entities are numbered apart; publish it from one, or give the '
            "other world's component an id of its own",
          );
        }
        components[key] = value;
      }
      final placed = source.publishedPositions();
      if (placed.isEmpty) continue;
      if (positions.isNotEmpty) {
        throw StateError(
          'positions are published from two worlds, whose entities are '
          'numbered apart; set WorldPosition in one of them',
        );
      }
      positions.addAll(placed);
    }
    return PublishedState(
      step: _step,
      seconds: _step * stepSeconds,
      origin: _origin,
      components: components,
      positions: positions,
      events: events._takeCollected(),
      simulation: simulationVersion,
      probes: _probes,
    );
  }

  List<ProbeReading> _probes = const <ProbeReading>[];

  /// What every [Probe] in [world] read at the end of the last step, in
  /// ascending entity order: what [published] carries and a [ProbeTrace]
  /// records. Empty before the first step and in a world with no probe.
  List<ProbeReading> get probeReadings => _probes;

  /// The samplers a [Probe] reads its quantity through, by quantity id.
  /// Plugins reach it as `host.registry<ProbeSamplers>()`.
  final ProbeSamplers probeSamplers = ProbeSamplers();

  /// Publishes the state as it stands, outside a step: the probes read
  /// again, [published] rebuilt and every [onPublished] listener called.
  ///
  /// **For a rewind that stays where it lands.** [rewindTo] does not
  /// publish, since a rollback resimulates at once and each of its steps
  /// publishes; a scrub to a keyframe, or a return to the present, steps
  /// nothing, and without this the view would show the moment before until
  /// the next step. Does nothing while nothing reads [published].
  void republish() {
    if (!_publishing) return;
    _probes = readProbes(
      world,
      probeSamplers,
      step: _step,
      seconds: _step * stepSeconds,
    );
    _publish();
  }

  void _publish() {
    if (!_publishing) return;
    final state = _build();
    _published = state;
    for (final listener in List.of(_publishedListeners)) {
      listener(state);
    }
  }

  // ---------------------------------------------------------------------------
  // The floating origin.

  WorldPosition _origin = WorldPosition.origin;
  final List<void Function(OriginShifted shift)> _originHooks =
      <void Function(OriginShifted shift)>[];

  /// The world position the simulation's float32 local frame is relative
  /// to. Positions held as [WorldPosition] do not depend on it.
  WorldPosition get origin => _origin;

  /// Calls [hook] whenever the origin moves, before anything else runs: the
  /// place to move bodies (`CollisionWorld.shiftOrigin`, which
  /// [carryWithOrigin] installs) and particles (`ParticleSystem.shiftOrigin`)
  /// by the opposite of the shift.
  Registration onOriginShift(void Function(OriginShifted shift) hook) {
    _originHooks.add(hook);
    return Registration(() => _originHooks.remove(hook));
  }

  /// Carries [world]'s colliders and characters with the loop's origin from
  /// now on, and makes its origin part of the snapshots — the loop holds the
  /// origin, and the argument is what it carries: [onOriginShift] with
  /// `CollisionWorld.shiftOrigin`, and `CollisionWorld.originPart` added to
  /// [snapshots], so a rewind across a shift puts the bodies back in the
  /// frame they were captured in. The physics hook a game with a world
  /// larger than float32 holds installs once.
  Registration carryWithOrigin(CollisionWorld world) {
    final moving = onOriginShift((shift) => world.shiftOrigin(shift.to));
    final saving = snapshots.add(world.originPart);
    return Registration(() {
      moving.cancel();
      saving.cancel();
    });
  }

  /// Moves the origin to [to]: every hook moves what it holds, then
  /// [OriginShifted] is published — on the step channel from inside a step,
  /// so a replay shifts at the same step, and the view hears it once.
  ///
  /// The origin is part of the world's snapshot while it is away from the
  /// world origin, so a rewind puts it back too.
  void shiftOrigin(WorldPosition to) {
    if (to == _origin) return;
    final shift = OriginShifted(from: _origin, to: to);
    _origin = to;
    _storeOrigin();
    for (final hook in List.of(_originHooks)) {
      hook(shift);
    }
    events.publish(shift);
  }

  void _storeOrigin() {
    if (_origin == WorldPosition.origin) {
      world.removeResource<WorldOrigin>();
    } else {
      world.setResource<WorldOrigin>(WorldOrigin(_origin));
    }
  }

  /// Reads the origin a restore put back and, when it moved, tells what
  /// follows it: every [onOriginShift] hook, then the view, on the frame
  /// channel, unless [announce] is false.
  ///
  /// **Without this a rewind across a shift left the scene, the particles and
  /// the audio in the frame it was rewound from.** A hook that moves to
  /// `shift.to` (`CollisionWorld.shiftOrigin`) finds itself there already,
  /// since the physics origin is a part restored first; a hook that holds
  /// what no snapshot holds moves it back.
  ///
  /// The double-step check restores between its two runs with [announce]
  /// false: the first run's events were discarded, so the view never heard
  /// the shift it undoes.
  void _readOrigin({bool announce = true}) {
    final was = _origin;
    _origin = world.resource<WorldOrigin>()?.at ?? WorldPosition.origin;
    if (_origin == was) return;
    final shift = OriginShifted(from: was, to: _origin);
    for (final hook in List.of(_originHooks)) {
      hook(shift);
    }
    if (announce) events.publishFrame(shift);
  }

  /// Forgets the time the clock holds that no step has run yet: a level that
  /// took seconds to load, whose wait happened in no game. The next frame
  /// starts from an empty accumulator, nothing is announced as lost, and the
  /// step count and the input are left alone.
  void resetClock() {
    _accumulator = 0.0;
    _alpha = 0.0;
  }

  /// One displayed frame of [dt] real seconds. Returns how many steps ran.
  int frame(double dt) {
    final real = dt.isFinite && dt > 0.0 ? dt : 0.0;
    _realFrame = real < longestFrameSeconds ? real : longestFrameSeconds;
    final steps = _advance(real);
    events._deliverFrame();
    _runFrame();
    return steps;
  }

  /// The frame-rate cap the vsync driver holds to — `A1.5`. Null, the
  /// default, runs a frame every refresh [frameAtVsync] is called for.
  FrameCadence? cadence;

  /// One refresh of the display at [vsync], the ticker's timestamp: a
  /// [frame] when [cadence] says this refresh is one to draw on, and nothing
  /// otherwise. Returns the steps run, or null for a refresh skipped.
  ///
  /// **The skipped refresh is not lost time.** The next frame drawn is
  /// handed every second since the last one — [FrameCadence.due] measures
  /// from the frame drawn, not from the refresh before — so a game held to
  /// sixty on a 120 Hz screen steps as many times a second as one that is
  /// not, two steps a frame where it was one.
  ///
  /// [seconds], when given, is the frame's length as the caller measured it
  /// — a `FrameClock` on the wall, which a stalled ticker's timestamps are
  /// not — summed over the skipped refreshes; the cadence's own measure is
  /// used otherwise.
  ///
  /// Without [seconds], a frame's length is [time]'s: the wall clock between
  /// the frames drawn, or what a scaled, logged or hand-moved source says.
  int? frameAtVsync(Duration vsync, {double? seconds}) {
    final measured = seconds;
    if (measured != null) _skippedSeconds += measured;
    final paced = cadence;
    final previous = _lastVsync;
    final elapsed = paced != null
        ? paced.due(vsync, clock: time)
        : time.elapsed(
            _span
              ..from = previous ?? vsync
              ..to = vsync,
          );
    if (paced != null && elapsed == null) return null;
    _lastVsync = vsync;
    final dt = measured != null ? _skippedSeconds : (elapsed ?? 0.0);
    _skippedSeconds = 0.0;
    return frame(dt);
  }

  /// What [frameAtVsync] was told while it skipped, for the frame it draws.
  double _skippedSeconds = 0.0;

  /// The vsync of the last frame [frameAtVsync] drew without a [cadence].
  Duration? _lastVsync;

  /// What [time] is asked with, set before every frame.
  final FrameSpan _span = FrameSpan();

  /// The loop's clock: how many simulated seconds a frame drawn by
  /// [frameAtVsync] brings — [TimeSource.realTime] unless a game, a
  /// laboratory or a twin says otherwise. The fixed step is the world's
  /// whatever this is; the clock decides how many of them a frame runs.
  ///
  /// Read by [cadence] too, so the refreshes it draws on bring this clock's
  /// time. [frame] and [runSteps] take their time from their caller and do
  /// not read it.
  ///
  /// A [VirtualTime] set here is journalled: each change to its speed or
  /// its pause is a [LoopVirtualTime] at the step it was made, and a
  /// [schedule]d one is made on the [VirtualTime] this reads then.
  TimeSource get time => _time;
  TimeSource _time = const TimeSource.realTime();
  set time(TimeSource source) {
    if (identical(source, _time)) return;
    _clockChanges?.cancel();
    _clockChanges = null;
    _time = source;
    if (source is VirtualTime) {
      _clockSeen = (speed: source.speed, paused: source.isPaused);
      _clockChanges = source.onChange(() {
        if (!_settingClock) _journalClock();
      });
    }
  }

  /// What the loop is told of the [VirtualTime] that is [time].
  Registration? _clockChanges;

  /// The speed and pause last journalled for the [VirtualTime] that is
  /// [time], so a change to its step alone journals nothing.
  ({double speed, bool paused})? _clockSeen;

  /// True while a scheduled change sets the clock, which journals once
  /// after both fields are set rather than once a field.
  bool _settingClock = false;

  void _journalClock() {
    final clock = _time;
    if (clock is! VirtualTime) return;
    final now = (speed: clock.speed, paused: clock.isPaused);
    if (now == _clockSeen) return;
    _clockSeen = now;
    _journalChange(
      LoopVirtualTime(step: _step, speed: now.speed, paused: now.paused),
    );
  }

  /// Runs [count] steps now, whatever the clock says, through the same door
  /// as [frame]: a cutscene skipped, a rollback re-stepping, a replay.
  ///
  /// [resimulated] marks steps run again after a [rewindTo]: step systems
  /// see it, the recorders skip the steps, and the frame channel reconciles
  /// their events with what it already showed. The frame channel is
  /// delivered at the next [frame].
  void runSteps(int count, {bool resimulated = false}) {
    for (var i = 0; i < count; i++) {
      _stepOnce(0.0, 0.0, resimulated: resimulated);
    }
  }

  int _advance(double real) {
    if (isPaused) {
      _wasPaused = true;
      _lastFrame = 0.0;
      _look.setZero();
      drainLook?.call(_look);
      input.endStep();
      return 0;
    }
    if (_wasPaused) {
      _wasPaused = false;
      _accumulator = 0.0;
    }
    if (real > longestFrameSeconds) {
      _lose(
        (real - longestFrameSeconds) * _timeScale,
        0,
        TimeLostReason.longFrame,
      );
    }
    _lastFrame = _realFrame * _timeScale;
    _accumulator += _lastFrame;

    final step = stepSeconds;
    var steps = 0;
    while (_accumulator >= step && steps < catchUp.maxStepsPerFrame) {
      _accumulator -= step;
      steps++;
    }
    if (_accumulator >= step && _accumulator > catchUp.backlog) {
      final owed = _accumulator ~/ step;
      final over = ((_accumulator - catchUp.backlog) / step).ceil();
      final dropped = over < owed ? over : owed;
      _accumulator -= dropped * step;
      _lose(dropped * step, dropped, TimeLostReason.overBudget);
    }
    if (_accumulator < 0.0) _accumulator = 0.0;
    final whole = _accumulator ~/ step;
    _alpha = (_accumulator - whole * step) / step;
    if (_alpha >= 1.0 || _alpha < 0.0) _alpha = 0.0;

    if (steps == 0) return 0;
    _look.setZero();
    drainLook?.call(_look);
    final perStep = 1.0 / steps;
    final lookX = _look.x * perStep;
    final lookY = _look.y * perStep;
    for (var i = 0; i < steps; i++) {
      _stepOnce(lookX, lookY, resimulated: false);
    }
    return steps;
  }

  void _lose(double seconds, int steps, TimeLostReason reason) {
    if (seconds <= 0.0) return;
    _lostSeconds += seconds;
    _lostSteps += steps;
    events.publishFrame(
      TimeLost(seconds: seconds, steps: steps, reason: reason),
    );
  }

  void _stepOnce(double lookX, double lookY, {required bool resimulated}) {
    _boundary();
    final tape = playback;
    if (tape != null && !tape.isFinished) {
      tape.applyTo(input);
    } else {
      input.addLook(lookX, lookY);
      if (!resimulated) {
        for (final source in List.of(_inputSources)) {
          source(input);
        }
      }
    }
    if (!resimulated) {
      for (var r = 0; r < recorders.length; r++) {
        recorders[r].record(input);
      }
    }
    input.beginStep();
    final check = determinismCheck;
    final checked =
        _checking && check != null && !resimulated && _step % check.every == 0;
    final StepDivergence? divergence;
    final StepEventSummary summary;
    if (checked) {
      _CheckedStep(:summary, :divergence) = _checkedStep(check);
    } else {
      events._beginStep(_step, resimulated: resimulated);
      _runStepPhases(resimulated, null);
      summary = events._endStep();
      divergence = null;
    }
    input.endStep();
    _step++;
    // Read after the publish phase, from the world the step left: reading
    // changes nothing, so a reading moves no digest.
    _probes = readProbes(
      world,
      probeSamplers,
      step: _step,
      seconds: _step * stepSeconds,
    );
    _keepIfDue();
    _publish();
    _fields._publishAfterStep();
    for (final observer in List.of(_stepObservers)) {
      observer(summary);
    }
    if (divergence != null) {
      // Reported once the step is over, so a throw leaves the loop at a
      // step boundary rather than halfway through one.
      final report = check!.onDivergence;
      if (report == null) throw DeterminismError(divergence);
      report(divergence);
    }
  }

  /// Runs the step phases once. [trace], when given, gets the check's
  /// digest after every system, in the order they ran.
  void _runStepPhases(bool resimulated, List<int>? trace) {
    _context
      ..step = _step
      ..dt = stepSeconds
      ..realDt = 0.0
      ..alpha = 0.0
      ..isResimulated = resimulated;
    final digest = trace == null
        ? null
        : (determinismCheck!.digest ?? snapshots.digest);
    world
      ..beginStep(_step)
      // Whatever a frame phase deferred runs before the step, not in it.
      ..applyCommands();
    for (final run in _stepRuns) {
      _context.phase = run.phase;
      for (final system in run.systems) {
        try {
          if (system.runsIn(_context)) system.system(_context);
        } on Object catch (error, stack) {
          _stepFailed(system, error, stack);
          rethrow;
        }
        // A system its conditions held back is traced too, so the trace
        // stays one entry a system.
        if (digest != null) trace!.add(digest());
      }
      world.applyCommands();
    }
  }

  /// A step-phase [system] threw [error]: **the step fails, loudly.** The
  /// error goes on to whoever ran the step, as it always did, since the
  /// simulation cannot go on without a system that decides it and a
  /// replay that skipped one would be another run. Before it goes, the
  /// failure is published on the frame channel ([PluginFaulted], not
  /// quarantined), and the step is closed on the bus, so whatever is
  /// published after it is not filed under a step that never ended.
  void _stepFailed(_System system, Object error, StackTrace stack) {
    events
      .._abortStep()
      ..publishFrame(
        PluginFaulted(
          plugin: system.scope?.manifest.id,
          subject: system.name,
          kind: PluginFaultKind.system,
          error: error,
          stackTrace: stack,
          quarantined: false,
        ),
      );
  }

  /// A frame-phase [system] threw [error]: **it is quarantined, and the
  /// frame goes on.** Left out of every frame after this one, reported on
  /// the frame channel ([PluginFaulted]) and in [quarantinedSystems]. A frame
  /// phase is the view's — what is drawn, heard, shown — and one broken
  /// overlay is not a reason to stop drawing the rest. Adding it again, or
  /// switching its plugin off and on, lets it run again.
  void _quarantine(_System system, Object error, StackTrace stack) {
    final fault = system.fault = PluginFaulted(
      plugin: system.scope?.manifest.id,
      subject: system.name,
      kind: PluginFaultKind.system,
      error: error,
      stackTrace: stack,
    );
    events.publishFrame(fault);
  }

  /// The frame-phase systems that threw and are left out of the frames since,
  /// each with what it threw, in the order they were added. Empty while every
  /// system runs.
  List<PluginFaulted> get quarantinedSystems => <PluginFaulted>[
    for (final system in _systems) ?system.fault,
  ];

  /// One step run twice from the same state — see [DeterminismCheck]. The
  /// second run is the real one; the first is put back before it.
  _CheckedStep _checkedStep(DeterminismCheck check) {
    if (check.capture == null && snapshots.holdsNothing) {
      // Refused rather than passed: a check of a world with nothing in it
      // agrees with itself whatever the systems do, and a green check that
      // checked nothing is worse than none.
      throw StateError(
        'the determinism check has nothing to compare at step $_step: the '
        "loop's snapshots hold an empty world and no other part. A genre "
        "adds its run as a part when it is installed and given a "
        'simulation; state kept anywhere else needs a SnapshotPart '
        '(snapshots.add), or the check its own capture, restore and digest',
      );
    }
    final capture = check.capture ?? snapshots.capture;
    final restoreState =
        check.restore ??
        (Object? state) {
          snapshots.restore(state! as Snapshot);
          _readOrigin(announce: false);
        };
    final digestState = check.digest ?? snapshots.digest;
    final before = capture();
    final start = digestState();

    events._beginStep(_step, resimulated: false);
    final first = <int>[];
    _runStepPhases(false, first);
    final firstEvents = events._discardStep();
    final firstEnd = digestState();

    restoreState(before);
    final restored = digestState();

    events._beginStep(_step, resimulated: false);
    final second = <int>[];
    _runStepPhases(false, second);
    final summary = events._endStep();
    final secondEnd = digestState();

    if (restored != start) {
      return _CheckedStep(
        summary,
        StepDivergence(
          step: _step,
          reason:
              'the state read back after restoring is not the state the step '
              'began from (digest $restored, not $start), so the check '
              'cannot tell one run from the other. The snapshot leaves '
              'something out: capture and restore must cover everything a '
              'step system writes',
        ),
      );
    }
    final systems = <_PhasedSystem>[
      for (final run in _stepRuns)
        for (final system in run.systems) _PhasedSystem(run.phase, system),
    ];
    for (var i = 0; i < systems.length && i < first.length; i++) {
      if (first[i] == second[i]) continue;
      final _PhasedSystem(:phase, :system) = systems[i];
      return _CheckedStep(
        summary,
        StepDivergence(
          step: _step,
          system: system.name,
          phase: phase,
          owner: system.scope?.manifest.id,
          reason:
              'system "${system.name}" in ${phase.name}, added by '
              '${system.owner}, gave two answers from one state: every '
              'system before it agreed. It reads something a step may not — '
              'a clock, an unseeded Random, a hash map\'s order, a field it '
              'keeps outside the snapshot',
        ),
      );
    }
    if (firstEvents != summary.digest) {
      return _CheckedStep(
        summary,
        StepDivergence(
          step: _step,
          reason:
              'every system left the same state and the step\'s events '
              'differ: a step subscriber published something else the '
              'second time',
        ),
      );
    }
    if (firstEnd != secondEnd) {
      return _CheckedStep(
        summary,
        StepDivergence(
          step: _step,
          reason:
              'every system left the same state and the state after the '
              'step\'s subscribers differs: a step subscriber changed the '
              'world in two ways',
        ),
      );
    }
    return _CheckedStep(summary, null);
  }

  /// Applies what is due before step [_step]: a replay's scheduled changes,
  /// a new world, the plugins' pending switches. Then sorts what changed.
  void _boundary() {
    while (_scheduled.isNotEmpty && _scheduled.first.step <= _step) {
      switch (_scheduled.removeAt(0)) {
        case LoopTimeScale(:final scale):
          if (scale != _timeScale) {
            _timeScale = scale;
            _journalChange(LoopTimeScale(step: _step, scale: scale));
          }
        case LoopVirtualTime(:final speed, :final paused):
          if (_time case final VirtualTime clock) {
            _settingClock = true;
            try {
              clock
                ..speed = speed
                ..isPaused = paused;
            } finally {
              _settingClock = false;
            }
            _journalClock();
          }
        case LoopStepRate(:final rate):
          _nextTiming = WorldTiming(stepRate: rate);
        case LoopPluginChange():
          break;
      }
    }
    final next = _nextTiming;
    if (next != null) {
      _nextTiming = null;
      if (next != _timing) {
        _timing = next;
        _journalChange(LoopStepRate(step: _step, rate: next.stepRate));
      }
    }
    if (plugins.hasPending) {
      final applied = plugins.applyPending(_step);
      if (applied.isNotEmpty) {
        _ordered = false;
        events._markOrderChanged();
        for (final change in applied) {
          _journalChange(LoopPluginChange(change));
        }
      }
    }
    _orderToRun();
  }

  /// Sorts what changed before the loop runs it, and in a debug build
  /// refuses a step phase where two systems touch one state unordered
  /// ([validateOrder]): every test that steps the loop finds the pair the
  /// first time it steps.
  void _orderToRun() {
    if (_ordered) return;
    _order();
    assert(_unordered.isEmpty || (throw UnorderedAccessException(_unordered)));
  }

  void _journalChange(LoopChange change) {
    _journal.add(change);
    for (final observer in List.of(_changeObservers)) {
      observer(change);
    }
  }

  void _runFrame() {
    _orderToRun();
    _context
      ..step = _step
      ..dt = _lastFrame
      ..realDt = _realFrame
      ..alpha = _alpha
      ..isResimulated = false;
    for (final run in _frameRuns) {
      _context.phase = run.phase;
      for (final system in run.systems) {
        if (system.fault != null) continue;
        try {
          if (system.runsIn(_context)) system.system(_context);
        } on Object catch (error, stack) {
          _quarantine(system, error, stack);
        }
      }
    }
    // What the frame phases published goes out with the next post-step.
  }

  // ---------------------------------------------------------------------------
  // The registry.

  @override
  Registration addPhase(
    LoopPhase phase, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) => _addPhase(phase, after, before, null);

  @override
  Registration addSystem(
    String name,
    LoopPhase phase,
    LoopSystem system, {
    SystemSettings settings = const SystemSettings(),
  }) => _addSystem(name, phase, system, settings, null);

  @override
  Registration configureSet(String name, SystemSetSettings settings) =>
      _configureSet(name, settings, null);

  /// Runs [assimilation] as a system of [LoopPhase.input] under [name], each
  /// step handed the step's `InputState.externalThisStep`.
  @override
  Registration addAssimilation(
    String name,
    Assimilation assimilation, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) => _addSystem(
    name,
    LoopPhase.input,
    _assimilating(assimilation),
    SystemSettings(after: after, before: before),
    null,
  );

  LoopSystem _assimilating(Assimilation assimilation) {
    final context = _Assimilating(this);
    return (_) => assimilation.assimilate(context);
  }

  @override
  LoopRegistry forPlugin(PluginScope scope) => _ScopedLoop(this, scope);

  // A phase is looked up under the name it has now, so a plugin or a file
  // that names one by its former name (`LoopPhase.formerNames`) still finds
  // it.
  Registration _addPhase(
    LoopPhase named,
    List<String> afterNamed,
    List<String> beforeNamed,
    PluginScope? scope,
  ) {
    final phase = named.current;
    _refuseOutside(scope, phase.name, 'the ${phase.kind.name} phase');
    final after = afterNamed.map(LoopPhase.currentName).toList();
    final before = beforeNamed.map(LoopPhase.currentName).toList();
    for (final existing in _phases) {
      if (existing.phase.name == phase.name) {
        throw NameTakenException(
          phase.name,
          what: 'the phase',
          owner: existing.owner,
        );
      }
    }
    for (final name in <String>[...after, ...before]) {
      final anchor = _phases.where((p) => p.phase.name == name).firstOrNull;
      if (anchor == null || anchor.phase.kind != phase.kind) {
        throw ArgumentError.value(
          name,
          'after/before',
          '${phase.name} is ordered against "$name", which is not a '
              '${phase.kind.name} phase of this loop',
        );
      }
    }
    final entry = _Phase(
      phase,
      List<String>.unmodifiable(after),
      List<String>.unmodifiable(before),
      scope,
      _registered++,
    );
    _phases.add(entry);
    _ordered = false;
    final registration = Registration(() {
      _phases.remove(entry);
      _ordered = false;
    });
    scope?.track(registration);
    return registration;
  }

  Registration _addSystem(
    String name,
    LoopPhase named,
    LoopSystem system,
    SystemSettings settings,
    PluginScope? scope,
  ) {
    final phase = named.current;
    _refuseOutside(scope, name, 'the system');
    final existing = _systems.where((s) => s.name == name).firstOrNull;
    if (existing != null) {
      throw NameTakenException(
        name,
        what: 'the system',
        owner: existing.owner,
        detail: 'it runs in ${existing.phase.name}',
      );
    }
    if (!_phases.any((p) => p.phase == phase)) {
      throw ArgumentError.value(
        phase.name,
        'phase',
        'system "$name" was added to ${phase.kind.name} phase '
            '"${phase.name}", which is not in this loop',
      );
    }
    final entry = _System(
      name,
      phase,
      system,
      List<String>.unmodifiable(settings.after),
      List<String>.unmodifiable(settings.before),
      scope,
      _registered++,
      reads: List<String>.unmodifiable(settings.reads),
      writes: List<String>.unmodifiable(settings.writes),
      runIf: settings.runIf,
      inSet: List<String>.unmodifiable(settings.inSet),
    );
    _systems.add(entry);
    _ordered = false;
    final registration = Registration(() {
      _systems.remove(entry);
      _ordered = false;
    });
    scope?.track(registration);
    return registration;
  }

  Registration _configureSet(
    String name,
    SystemSetSettings settings,
    PluginScope? scope,
  ) {
    _refuseOutside(scope, name, 'the system set');
    final existing = _sets.where((s) => s.name == name).firstOrNull;
    if (existing != null) {
      throw NameTakenException(
        name,
        what: 'the system set',
        owner: existing.owner,
        detail: 'a set is configured once',
      );
    }
    final entry = _SystemSet(name, settings, scope, _registered++);
    _sets.add(entry);
    _ordered = false;
    final registration = Registration(() {
      _sets.remove(entry);
      _ordered = false;
    });
    scope?.track(registration);
    return registration;
  }

  /// The settings the set called [name] was configured with, or null for a
  /// set nobody configured.
  SystemSetSettings? setSettings(String name) =>
      _sets.where((s) => s.name == name).firstOrNull?.settings;

  /// The phases of [kind], in the order they run.
  List<LoopPhase> phases(PhaseKind kind) {
    if (!_ordered) _order();
    return <LoopPhase>[
      for (final run in kind == PhaseKind.step ? _stepRuns : _frameRuns)
        run.phase,
    ];
  }

  /// The names of [phase]'s systems, in the order they run.
  List<String> systemsIn(LoopPhase phase) {
    final current = phase.current;
    if (!_ordered) _order();
    final runs = current.kind == PhaseKind.step ? _stepRuns : _frameRuns;
    return <String>[
      for (final run in runs)
        if (run.phase == current)
          for (final system in run.systems) system.name,
    ];
  }

  /// Sorts phases and systems. Throws a [ConstraintCycleException] naming the
  /// cycle when the constraints have no order.
  void _order() {
    final phases = List<_Phase>.of(_phases)..sort(_Entry.compare);
    final systems = List<_System>.of(_systems)..sort(_Entry.compare);
    _readSets(systems);
    List<_PhaseRun> runsOf(PhaseKind kind) {
      final ordered = orderByConstraints<_Phase>(
        <_Phase>[
          for (final p in phases)
            if (p.phase.kind == kind) p,
        ],
        nameOf: (p) => p.phase.name,
        after: (p) => p.after,
        before: (p) => p.before,
        what: '${kind.name} phases',
      );
      return <_PhaseRun>[
        for (final p in ordered)
          _PhaseRun(
            p.phase,
            orderByConstraints<_System>(
              <_System>[
                for (final s in systems)
                  if (s.phase == p.phase) s,
              ],
              nameOf: (s) => s.name,
              after: (s) => s.orderedAfter,
              before: (s) => s.orderedBefore,
              what: 'systems in ${p.phase.name}',
            ),
          ),
      ];
    }

    _stepRuns = runsOf(PhaseKind.step);
    _frameRuns = runsOf(PhaseKind.frame);
    // In registration order within each phase, so a pair is named first
    // registered first.
    _unordered = <UnorderedAccess>[
      for (final run in _stepRuns)
        ...unorderedAccessIn(run.phase, <SystemAccess>[
          for (final s in systems)
            if (s.phase == run.phase)
              SystemAccess(
                s.name,
                after: s.orderedAfter,
                before: s.orderedBefore,
                reads: s.reads,
                writes: s.writes,
              ),
        ]),
    ];
    _ordered = true;
  }

  /// Reads the sets into each of [systems]: its order with every set it
  /// names turned into that set's members in its phase and every configured
  /// set it is in adding its order, and its conditions — its own, then each
  /// set's in the order it lists them.
  ///
  /// A set's members are found by what they say (`SystemSettings.inSet`),
  /// so a set needs no adding and a member added later joins it at the next
  /// sort. A name a system declares itself is kept as it is; a set's order
  /// naming one of its own members is not turned against that member.
  void _readSets(List<_System> systems) {
    final configured = <String, _SystemSet>{
      for (final set in _sets) set.name: set,
    };
    for (final system in systems) {
      final phase = system.phase;
      List<String> membersOf(String set) => <String>[
        for (final other in systems)
          if (!identical(other, system) &&
              other.phase == phase &&
              other.inSet.contains(set))
            other.name,
      ];
      final sets = <SystemSetSettings>[
        for (final name in system.inSet)
          if (configured[name] case final set? when set.reaches(phase.kind))
            set.settings,
      ];
      List<String> ordered(
        List<String> own,
        List<String> Function(SystemSetSettings set) ofSet,
      ) => <String>[
        for (final name in own) ...<String>[name, ...membersOf(name)],
        for (final set in sets)
          for (final name in ofSet(set))
            if (name != system.name) ...<String>[name, ...membersOf(name)],
      ];
      system
        ..orderedAfter = ordered(system.after, (set) => set.after)
        ..orderedBefore = ordered(system.before, (set) => set.before)
        ..conditions = <RunCondition>[
          ?system.runIf,
          for (final set in sets) ?set.runIf,
        ];
    }
  }

  /// Every pair of systems in one step phase that touch the same state —
  /// one of them writing it, as their `reads:` and `writes:` declare — with
  /// nothing ordering them; empty when the loop has none.
  ///
  /// **Only the step phases**, where a replay has to run the systems in the
  /// order the recording did. A frame phase's order changes what is shown,
  /// never what the simulation decides.
  List<UnorderedAccess> unorderedAccess() {
    if (!_ordered) _order();
    return List<UnorderedAccess>.unmodifiable(_unordered);
  }

  /// Throws an [UnorderedAccessException] naming every pair
  /// [unorderedAccess] finds.
  ///
  /// **A debug build asks this itself**, at the first step or frame after
  /// a system is added or removed, so a test that steps a loop with such a
  /// pair fails there. A release build never asks; a tool, a plugin's
  /// conformance or an application that wants the answer in release calls
  /// this.
  void validateOrder() {
    final pairs = unorderedAccess();
    if (pairs.isNotEmpty) throw UnorderedAccessException(pairs);
  }
}

/// Throws a [PluginException] when [scope]'s plugin may not register [name]
/// as [what]: a name outside its namespace (D23,
/// `PluginManifest.nameProblem`). The application, with no scope, names
/// what it likes.
void _refuseOutside(PluginScope? scope, String name, String what) {
  if (scope?.manifest.nameProblem(name, what: what) case final problem?) {
    throw PluginException(problem);
  }
}

/// What a plugin that does not simulate says it touches only, as a refusal
/// names it: `the view`, or `tooling`.
String _touchesOnly(PluginTouches touches) =>
    touches == PluginTouches.tooling ? 'tooling' : 'the view';

final class _ScopedLoop extends LoopRegistry {
  _ScopedLoop(this._loop, this._scope);

  final EngineLoop _loop;
  final PluginScope _scope;

  bool get _viewOnly => !_scope.manifest.touches.simulates;

  /// What the plugin says it touches only, as a refusal names it: `the
  /// view`, or `tooling`.
  String get _only => _touchesOnly(_scope.manifest.touches);

  @override
  Registration addPhase(
    LoopPhase phase, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) {
    if (_viewOnly && phase.kind == PhaseKind.step) {
      throw PluginException(
        'plugin "${_scope.manifest.id}" declares that it touches only '
        '$_only, and added the step phase "${phase.name}". Add a frame phase, '
        'or declare touches: PluginTouches.simulation',
      );
    }
    return _loop._addPhase(phase, after, before, _scope);
  }

  @override
  Registration addSystem(
    String name,
    LoopPhase phase,
    LoopSystem system, {
    SystemSettings settings = const SystemSettings(),
  }) {
    if (_viewOnly && phase.kind == PhaseKind.step) {
      throw PluginException(
        'plugin "${_scope.manifest.id}" declares that it touches only '
        '$_only, and added the system "$name" to the step phase '
        '"${phase.name}". Run it in a frame phase, or declare touches: '
        'PluginTouches.simulation',
      );
    }
    return _loop._addSystem(name, phase, system, settings, _scope);
  }

  @override
  Registration configureSet(String name, SystemSetSettings settings) =>
      _loop._configureSet(name, settings, _scope);

  @override
  Registration addAssimilation(
    String name,
    Assimilation assimilation, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) {
    if (_viewOnly) {
      throw PluginException(
        'plugin "${_scope.manifest.id}" declares that it touches only '
        '$_only, and added the assimilation "$name", which writes the world '
        'inside the step. Declare touches: PluginTouches.simulation',
      );
    }
    return _loop._addSystem(
      name,
      LoopPhase.input,
      _loop._assimilating(assimilation),
      SystemSettings(after: after, before: before),
      _scope,
    );
  }

  @override
  LoopRegistry forPlugin(PluginScope scope) => _loop.forPlugin(scope);
}

/// What an assimilation is handed: the step's numbers from the loop's own
/// context, and the external inputs from its input.
final class _Assimilating extends AssimilationContext {
  _Assimilating(this.loop);

  final EngineLoop loop;

  @override
  int get step => loop._context.step;

  /// One fixed step, in seconds.
  @override
  double get dt => loop._context.dt;

  @override
  List<ExternalStateInput> get inputs => loop.input.externalThisStep;

  @override
  EcsWorld get world => loop.world;

  @override
  SimulationProfile get profile => loop.profile;

  @override
  bool get isResimulated => loop._context.isResimulated;

  @override
  void publish(BusEvent event) => loop.events.publish(event);
}

abstract base class _Entry {
  _Entry(this.scope, this.sequence);

  final PluginScope? scope;
  final int sequence;

  int get rank => scope?.rank ?? -1;

  String get owner =>
      scope == null ? 'the application' : 'plugin "${scope!.manifest.id}"';

  static int compare(_Entry a, _Entry b) {
    final byRank = a.rank.compareTo(b.rank);
    return byRank != 0 ? byRank : a.sequence.compareTo(b.sequence);
  }
}

final class _Phase extends _Entry {
  _Phase(this.phase, this.after, this.before, super.scope, super.sequence);

  final LoopPhase phase;
  final List<String> after;
  final List<String> before;
}

/// What a checked step hands back: the step's events, and where its two runs
/// parted, or null when they agreed.
final class _CheckedStep {
  const _CheckedStep(this.summary, this.divergence);

  final StepEventSummary summary;
  final StepDivergence? divergence;
}

/// A step system with the phase it runs in.
final class _PhasedSystem {
  const _PhasedSystem(this.phase, this.system);

  final LoopPhase phase;
  final _System system;
}

final class _System extends _Entry {
  _System(
    this.name,
    this.phase,
    this.system,
    this.after,
    this.before,
    super.scope,
    super.sequence, {
    this.reads = const <String>[],
    this.writes = const <String>[],
    this.runIf,
    this.inSet = const <String>[],
  });

  final String name;
  final LoopPhase phase;
  final LoopSystem system;
  final List<String> after;
  final List<String> before;
  final List<String> reads;
  final List<String> writes;
  final RunCondition? runIf;
  final List<String> inSet;

  /// [after] and [before] with the sets read in, as the last sort worked
  /// them out: a set named becomes its members in this phase, and each set
  /// this system is in adds its configured order.
  List<String> orderedAfter = const <String>[];
  List<String> orderedBefore = const <String>[];

  /// [runIf] and the conditions of the configured sets this system is in,
  /// as the last sort gathered them; every one must answer true for it to
  /// run.
  List<RunCondition> conditions = const <RunCondition>[];

  /// Whether every one of [conditions] lets it run in [context].
  bool runsIn(LoopContext context) {
    for (final condition in conditions) {
      if (!condition(context)) return false;
    }
    return true;
  }

  /// What it threw in a frame phase, once it threw: from then on it is
  /// quarantined. State of the entry, so adding the system again runs it.
  PluginFaulted? fault;
}

/// A set configured with `configureSet`: its order and its condition.
final class _SystemSet extends _Entry {
  _SystemSet(this.name, this.settings, super.scope, super.sequence);

  final String name;
  final SystemSetSettings settings;

  /// Whether its order and condition reach members in a phase of [kind]: a
  /// set configured by a plugin that does not simulate reaches only the
  /// frame phases, which are the view's.
  bool reaches(PhaseKind kind) =>
      kind == PhaseKind.frame || (scope?.manifest.touches.simulates ?? true);
}

final class _PhaseRun {
  const _PhaseRun(this.phase, this.systems);

  final LoopPhase phase;
  final List<_System> systems;
}

final class _Context extends LoopContext {
  _Context(this.loop);

  final EngineLoop loop;

  EventBus get bus => loop.events;

  @override
  EcsWorld get world {
    if (phase.kind == PhaseKind.frame) {
      throw StateError(
        'the world was read in the frame phase "${phase.name}". A frame '
        "phase is the view's: it reads LoopContext.published, which a step "
        'builds from the published components, so it keeps working when the '
        'simulation runs elsewhere. Register what the view needs with '
        'published: true, or move the system into a step phase',
      );
    }
    return loop.world;
  }

  @override
  PublishedState get published => loop.published;

  @override
  int step = 0;

  /// Simulated seconds, as [LoopContext.dt].
  @override
  double dt = 0.0;

  /// Wall-clock seconds of the frame, as [LoopContext.realDt].
  @override
  double realDt = 0.0;

  /// The 0..1 fraction between the last two steps, as [LoopContext.alpha].
  @override
  double alpha = 0.0;

  @override
  LoopPhase phase = LoopPhase.input;

  @override
  bool isResimulated = false;

  @override
  void publish(BusEvent event) => phase.kind == PhaseKind.step
      ? bus.publish(event)
      : bus.publishFrame(event);
}

/// The floating origin, as the world's resource while it is away from the
/// world origin: what puts it back on a restore.
final class WorldOrigin {
  /// An origin standing at [at].
  const WorldOrigin(this.at);

  /// Where the floating origin is, in world units in double precision.
  final WorldPosition at;

  /// How it is written in a snapshot.
  static final ComponentCodec<WorldOrigin> codec =
      ComponentCodec<WorldOrigin>.of(
        id: 'flutter3d.origin',
        encode: (origin) => <double>[origin.at.x, origin.at.y, origin.at.z],
        decode: (context) {
          final data = context.data;
          return switch (data) {
            [final num x, final num y, final num z] => WorldOrigin(
              WorldPosition(x.toDouble(), y.toDouble(), z.toDouble()),
            ),
            _ => null,
          };
        },
      );
}
