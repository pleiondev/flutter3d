import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import '../ecs/ecs_world.dart';
import '../level/entity_kind.dart';
import '../level/entity_kinds.dart';
import '../save/snapshot.dart';
import 'engine_loop.dart' show declareSimulationEvents;
import 'headless_run.dart';
import 'published_worlds.dart';

/// A genre installed into an engine: its step as one named system, its
/// events on the bus, its entity kinds in the level format, and the run it
/// steps — [S], set by the game as levels come and go.
///
/// ```dart
/// final platformer = PlatformerPlugin();
/// final loop = EngineLoop(
///   input: input,
///   registries: <PluginRegistry>[EntityKinds()],
///   plugins: <Flutter3dPlugin>[platformer],
/// );
/// platformer.simulation = staged.sim; // and again for every level
/// ```
///
/// **One shape for every genre**, so a game and a tool hold them alike:
///
/// * [kinds] go into the engine's `EntityKinds` when it has one. A kind
///   another genre already added is shared when it is the same kind (the
///   format's `const DoorKind()`), refused when it is a different one — unless
///   [replaceKinds] is set, when this genre's stands over the other's while it
///   is installed. Two genres in one engine install side by side either way
///   as long as they do not mean different things by one word.
/// * [systemName] is the genre's step, one system in [stepPhase] (the
///   `physics` phase unless a genre says otherwise), named `<genre>.step`
///   and also a genre's `static const stepSystem`. A game orders its own
///   systems against it by that name — `before: [platformer.stepSystem]` for
///   a rule that runs ahead of the genre's step, `after:` for one that reads
///   what it did — through the loop's `addSystem`, with the `LoopContext`
///   every system is handed. The order inside the step — its movers, its
///   sweeps, its rules — is what a recorded tape replays. A genre that has
///   moments of its own a game may hang rules between ("after the weapons
///   fired") adds its step as several systems in [stepPhase], each named
///   `<genre>.<moment>` and ordered after the one before, and a game's rule
///   names the two it runs between.
/// * [simulation] is the run being stepped, or null to step nothing. Setting
///   it points the new run's events at the bus ([publishEvents]) and the old
///   run's away from it.
/// * The genre's events are declared with their codecs ([declareEvents]),
///   and the ones every genre shares with them ([declareSimulationEvents]),
///   so a run's event digest folds in what each event carries and the view
///   reads them encoded.
/// * **The run is part of the loop's snapshots.** Installed, a genre adds a
///   `SnapshotPart` under its plugin id that captures [simulation] through
///   [captureSimulation] and puts it back through [restoreSimulation] — the
///   genre's own `save` and `restore`. So `EngineLoop.rewindTo`, a rollback,
///   the double-step check, a rewind buffer and a replay's checkpoints cover
///   the run with nothing more said; before this they covered the loop's
///   world, which held none of it, and restored nothing.
/// * **The run's world is published.** The world the run's actors and
///   rockets live in ([publishedWorldOf]) is added to the loop's
///   `PublishedWorlds` while the run is this genre's, so the view reads
///   where they are from `PublishedState` — the actor components are
///   registered published — rather than from the run.
/// * [headless] is the genre as a tool that plays it blind sees it, handed
///   in through the constructor like [kinds], and null when the host gave
///   none (see there for why it may be).
/// * [uninstall] points the run's events away from the bus; the host cancels
///   the registrations.
///
/// **Nothing global.** The run is this object's; two engines with a genre
/// each have two of these.
abstract base class GenrePlugin<S extends Object> extends Flutter3dPlugin {
  /// A genre adding [kinds] on install, over another genre's when
  /// [replaceKinds] is set, played blind through [headless].
  GenrePlugin({
    Iterable<EntityKind> kinds = const <EntityKind>[],
    this.replaceKinds = false,
    this.headless,
  }) : kinds = List<EntityKind>.unmodifiable(kinds);

  /// The entity kinds installed with the genre.
  final List<EntityKind> kinds;

  /// Whether [kinds] stand over kinds of the same type another genre or the
  /// application already added, rather than being refused for them. What they
  /// replaced is back when this genre is uninstalled.
  final bool replaceKinds;

  /// The genre played blind, or null when the host gave none: what a tool,
  /// a telemetry server or a replay checker steps a run of this genre
  /// through.
  ///
  /// **One shape for every genre: a constructor input, nullable.** Each
  /// genre takes it as `headless:` and none narrows the type, so code
  /// holding any [GenrePlugin] asks the same question of all of them
  /// ([headlessGamesOf] does it for a list). A genre whose own package can
  /// play itself (the platformer, the strategy game) defaults it to that
  /// game; one whose blind game needs what only its host has (a racing
  /// circuit's measured track, a shooter's roster and physics core) is
  /// handed it by the host, and is null when it was not, so a server
  /// refuses that genre's runs with a reason rather than a guess.
  final HeadlessGame? headless;

  /// The name of the genre's step system, `<genre>.step`: the genre's
  /// `static const stepSystem`, here for code that holds any genre.
  String get systemName;

  /// The phase the step runs in.
  LoopPhase get stepPhase => LoopPhase.physics;

  /// The state the step writes, as `LoopRegistry.addSystem`'s `writes:`
  /// names it: `<genre>.simulation`, the run this genre steps. A system
  /// of the game's own in [stepPhase] that reads or moves the run declares
  /// the same name and orders itself against [systemName]; unordered, the
  /// engine's loop names the pair (`EngineLoop.unorderedAccess`).
  String get simulationState => switch (systemName.lastIndexOf('.')) {
    -1 => '$systemName.simulation',
    final dot => '${systemName.substring(0, dot)}.simulation',
  };

  /// The run, held as `Object?` and read through [simulation].
  ///
  /// **Not `S?`, because dart2js at `-O3` and above miscompiles that.** A
  /// field typed with a nullable type variable, once assigned a value
  /// anywhere in the program, was taken to be never null, and every
  /// `run == null` below was folded away — so a genre installed before its
  /// run (which is how every game builds its loop) threw from its install
  /// and was switched off, silently, in every shipped web build: the race
  /// held at its countdown and the platformer's clock at nought. `flutter
  /// build web` compiles at `-O4`; the browser tests at the runner's `-O1`
  /// passed throughout. test/genre_before_run_test.dart runs at `-O4` in
  /// tool/ci.sh for this reason.
  Object? _simulation;
  EventRegistry? _bus;
  Registration? _forward;
  PublishedWorlds? _publishedWorlds;
  Registration? _publishing;

  /// The run this genre steps, or null to step nothing — between levels,
  /// before the first. Set again for every level; the old run's events stop
  /// reaching the bus and the new one's start.
  S? get simulation => _simulation as S?;
  set simulation(S? value) {
    if (identical(value, _simulation)) return;
    _simulation = value;
    _reforward();
  }

  /// Steps the step's [GenreStepContext.simulation] by the loop's step.
  /// Called once a step, in [stepPhase], while there is a simulation.
  void stepSimulation(GenreStepContext<S> step);

  /// Has the run publish its events onto [GenrePublishContext.bus] until
  /// the returned registration is cancelled — the run's own `publishTo`.
  /// Null for a genre that publishes from [stepSimulation] itself, through
  /// its `LoopContext`.
  Registration? publishEvents(GenrePublishContext<S> publish) => null;

  /// Declares the genre's own events, under names prefixed with the genre,
  /// each with its codec and a description a tool shows.
  void declareEvents(EventRegistry events) {}

  /// The world [simulation]'s entities live in — its actors, its rockets —
  /// whose published components the view reads, or null for a run that keeps
  /// none. Null by default.
  EcsWorld? publishedWorldOf(S simulation) => null;

  /// [simulation]'s whole state, as its own `save` writes it: what the
  /// genre's snapshot part holds.
  Snapshot captureSimulation(S simulation);

  /// Puts [GenreRestoreContext.state], one [captureSimulation] wrote, back
  /// into the run: the run's own `restore`.
  void restoreSimulation(GenreRestoreContext<S> restore);

  /// A number that differs when [simulation]'s state does, or null to digest
  /// what [captureSimulation] writes, which is always right and sometimes
  /// slow.
  int? digestSimulation(S simulation) => null;

  /// The shape [captureSimulation] writes now: grows when it changes
  /// meaning, as a codec's version does.
  int get snapshotVersion => 1;

  /// [runState] — a run's own snapshot, as [captureSimulation] writes it: a
  /// recorded tape's start, a save file — as a snapshot of the loop holding
  /// this genre's part alone, for `EngineLoop.rewindTo(step, state: …)`.
  ///
  /// **How a run's own file goes through the one path.** A `.f3drun`'s start
  /// and its checkpoints are the run's own snapshot, which is what keeps every
  /// tape recorded since 0.6 replaying; the loop restores it as its genre
  /// part, and the parts the file does not hold — the world, a plugin's —
  /// are left as the freshly staged level has them.
  ///
  /// [Snapshot.requires] goes with it: a run state that holds a plugin's
  /// state is refused by the restore when that plugin is missing, where it
  /// would otherwise come back without it.
  Snapshot loopStateOf(Snapshot runState) => Snapshot(<String, Object?>{
    manifest.id: <String, Object?>{
      'version': snapshotVersion,
      'data': runState.data,
    },
  }, requires: runState.requires);

  /// This genre's part of [loopState], a loop's capture, as the run's own
  /// snapshot — what a checkpoint is digested from and a tape starts from;
  /// null when [loopState] holds none (absent).
  ///
  /// **It requires nothing**, and that is what it holds: one part's data,
  /// this genre's, which [loopStateOf] puts back through this genre. The
  /// other parts' state and their plugins stay in [loopState], whose
  /// [Snapshot.requires] names them; a save that must keep a plugin's state
  /// keeps the loop's capture. Carrying [loopState]'s list here would also
  /// move every checkpoint digest a tape was recorded with, since a run
  /// state is digested whole.
  Snapshot? runStateOf(Snapshot loopState) =>
      switch (loopState.data[manifest.id]) {
        {'data': final Map<Object?, Object?> data} => Snapshot(
          data.cast<String, Object?>(),
        ),
        _ => null,
      };

  void _reforward() {
    _forward?.cancel();
    _forward = null;
    _publishing?.cancel();
    _publishing = null;
    final bus = _bus;
    final run = simulation;
    if (bus == null || run == null) return;
    _forward = publishEvents(GenrePublishContext<S>(run, bus: bus));
    final world = publishedWorldOf(run);
    if (world != null) _publishing = _publishedWorlds?.add(world);
  }

  @override
  void install(PluginHost host) {
    _bus = host.events;
    GenreStepContext<S>? step;
    host.loop.addSystem(systemName, stepPhase, (LoopContext context) {
      final run = simulation;
      if (run == null) return;
      stepSimulation(
        (step ??= GenreStepContext<S>(run, context: context))
          ..simulation = run
          ..context = context,
      );
    }, settings: SystemSettings(writes: <String>[simulationState]));
    host.maybeRegistry<SnapshotRegistry>()?.add(_GenrePart<S>(this));
    _publishedWorlds = host.maybeRegistry<PublishedWorlds>();
    declareSimulationEvents(host.events);
    declareEvents(host.events);
    final entityKinds = host.maybeRegistry<EntityKinds>();
    if (entityKinds != null && kinds.isNotEmpty) {
      if (replaceKinds) {
        entityKinds.replaceAll(kinds);
      } else {
        entityKinds.addAll(kinds);
      }
    }
    _reforward();
  }

  @override
  void uninstall(PluginHost host) {
    _forward?.cancel();
    _forward = null;
    _publishing?.cancel();
    _publishing = null;
    _publishedWorlds = null;
    _bus = null;
  }
}

/// What [GenrePlugin.stepSimulation] is handed: the run and the loop's
/// step.
///
/// **One object, so a minor can hand a genre more** without breaking a
/// genre written against 1.0. **Reused**: the genre's system owns one and
/// sets it before every step, so a step allocates nothing for it; a genre
/// reads it during the step and does not keep it.
final class GenreStepContext<S extends Object> {
  /// A context for [simulation] at the loop's step [context]; both are
  /// reset before each step.
  GenreStepContext(this.simulation, {required this.context});

  /// The run being stepped.
  S simulation;

  /// The loop's step: its number, its length, the bus.
  LoopContext context;
}

/// What [GenrePlugin.publishEvents] is handed: the run and the bus its
/// events go to.
///
/// One object, for the reason [GenreStepContext] gives.
final class GenrePublishContext<S extends Object> {
  /// A context publishing [simulation]'s events onto [bus].
  const GenrePublishContext(this.simulation, {required this.bus});

  /// The run whose events are published.
  final S simulation;

  /// Where they go.
  final EventRegistry bus;
}

/// What [GenrePlugin.restoreSimulation] is handed: the run and the state to
/// put back into it.
///
/// One object, for the reason [GenreStepContext] gives.
final class GenreRestoreContext<S extends Object> {
  /// A context putting [state] back into [simulation].
  const GenreRestoreContext(this.simulation, {required this.state});

  /// The run being restored.
  final S simulation;

  /// What [GenrePlugin.captureSimulation] wrote.
  final Snapshot state;
}

/// The blind games [genres] carry, by [HeadlessGame.name]: what a telemetry
/// or replay server is handed to step a run of any of them.
///
/// A genre with no [GenrePlugin.headless] is left out, and the server
/// answers a run of it with why it took none; a server never has to know
/// which genres those are.
Map<String, HeadlessGame> headlessGamesOf(Iterable<GenrePlugin> genres) =>
    <String, HeadlessGame>{
      for (final game in genres.map((genre) => genre.headless).nonNulls)
        game.name: game,
    };

/// A genre's run as one part of the loop's snapshots, under the genre's
/// plugin id: what [GenrePlugin.install] adds.
///
/// The part holds `null` while the genre steps nothing, and restoring `null`
/// leaves whatever run is set alone; a run restored into another level's run
/// is the caller's mistake, as it is for the run's own `restore`.
final class _GenrePart<S extends Object> extends SnapshotPart {
  const _GenrePart(this.genre);

  final GenrePlugin<S> genre;

  @override
  String get id => genre.manifest.id;

  @override
  int get version => genre.snapshotVersion;

  @override
  Object? capture() {
    final run = genre.simulation;
    return run == null ? null : genre.captureSimulation(run).data;
  }

  @override
  void restore(SnapshotRestoreContext context) {
    final data = context.data;
    final run = genre.simulation;
    if (run == null || data is! Map) return;
    genre.restoreSimulation(
      GenreRestoreContext<S>(
        run,
        state: Snapshot(data.cast<String, Object?>()),
      ),
    );
  }

  @override
  int? digest() {
    final run = genre.simulation;
    return run == null ? 0 : genre.digestSimulation(run);
  }
}
