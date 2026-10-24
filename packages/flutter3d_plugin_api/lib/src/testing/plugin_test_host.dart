import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show PluginException, Registration;

import '../ecs.dart';
import '../events.dart';
import '../loop.dart';
import '../manager.dart';
import '../manifest.dart';
import '../registration.dart';
import '../simulation_profile.dart';

/// A plugin host for a test: a [PluginManager] over a [TestLoop], a
/// [TestEvents] and a [TestComponents] that write down what a plugin
/// registers, beside the engine's registries a test hands it.
///
/// **The fake the engine keeps compiling.** The registries in this package
/// are implemented by the engine: a call grows by an optional named
/// parameter in a minor, which breaks a class outside the engine that
/// extends one, as `LoopRegistry.addSystem`'s `reads:` and `writes:` did.
/// A test that needs a loop or a bus without the engine's uses these, and
/// the engine adds every parameter to them in the same release.
///
/// ```dart
/// final host = PluginTestHost(registries: [renderer.renderSteps]);
/// host.install([const GlowPlugin()]);
/// expect(host.loop.systems.keys, contains('acme_glow.fade'));
/// ```
final class PluginTestHost {
  /// A host over fresh fakes, with [registries] beside them, drawing with
  /// [backend] (none by default, as a server's) under [profile].
  factory PluginTestHost({
    Iterable<PluginRegistry> registries = const <PluginRegistry>[],
    String? backend,
    SimulationProfile profile = SimulationProfile.deterministic,
  }) {
    final loop = TestLoop();
    final events = TestEvents();
    final components = TestComponents();
    final snapshots = TestSnapshots();
    return PluginTestHost._(
      loop,
      events,
      components,
      snapshots,
      PluginManager(
        loop: loop,
        events: events,
        // The snapshot fake after the test's own: a test that hands the
        // engine's `Snapshots` gets that one from `registry<…>()`.
        registries: <PluginRegistry>[components, ...registries, snapshots],
        backend: backend,
        profile: profile,
      ),
    );
  }

  PluginTestHost._(
    this.loop,
    this.events,
    this.components,
    this.snapshots,
    this.manager,
  );

  /// The phases and systems the plugins added.
  final TestLoop loop;

  /// The events the plugins declared, subscribed to and published.
  final TestEvents events;

  /// The component codecs the plugins added.
  final TestComponents components;

  /// The snapshot parts the plugins added, which
  /// `host.registry<SnapshotRegistry>()` finds unless the test handed a
  /// registry of its own.
  final TestSnapshots snapshots;

  /// The host itself: versions, order, switching.
  final PluginManager manager;

  /// Installs [plugins], as [PluginManager.installAll] does, and answers
  /// [manager] for what a test asks of it next.
  PluginManager install(Iterable<Flutter3dPlugin> plugins) =>
      manager..installAll(plugins);
}

/// The snapshot parts a world would capture, held in memory: what
/// `host.registry<SnapshotRegistry>()` answers in a [PluginTestHost].
///
/// [capture] answers one map, part id to `{'version': n, 'data': …}`, which
/// [restore] takes back, parts marked `restoresFirst` first. It refuses what
/// the engine's `Snapshots` refuses: an id taken ([NameTakenException]), an
/// id outside the plugin's namespace through its view ([PluginException]),
/// a state written at a newer part version than the part reads, and a state
/// holding none of the parts ([StateError]). It digests what [capture]
/// writes, which is enough to tell two states apart in a test and is not
/// the engine's digest.
final class TestSnapshots extends SnapshotRegistry {
  /// An empty registry.
  TestSnapshots() : this._(null, <SnapshotPart>[]);

  TestSnapshots._(this._scope, this._parts);

  final PluginScope? _scope;
  final List<SnapshotPart> _parts;

  @override
  Registration add(SnapshotPart part) {
    if (_scope?.manifest case final manifest? when part.id != manifest.id) {
      if (manifest.nameProblem(part.id, what: 'the snapshot part')
          case final problem?) {
        throw PluginException(problem);
      }
    }
    if (_parts.any((existing) => existing.id == part.id)) {
      throw NameTakenException(part.id, what: 'the snapshot part');
    }
    _parts.add(part);
    final registration = Registration(() => _parts.remove(part));
    _scope?.track(registration);
    return registration;
  }

  @override
  List<String> get parts => <String>[for (final part in _parts) part.id];

  @override
  Map<String, Object?> capture() => <String, Object?>{
    for (final part in _parts)
      part.id: <String, Object?>{
        'version': part.version,
        'data': part.capture(),
      },
  };

  @override
  void restore(Object state) {
    final held = state is Map ? state : const <Object?, Object?>{};
    final read = <(SnapshotPart, SnapshotRestoreContext)>[
      for (final part in _parts)
        if (held[part.id] case final Map<Object?, Object?> entry)
          (part, _contextFor(part, entry)),
    ];
    if (read.isEmpty && _parts.isNotEmpty) {
      throw StateError(
        'the snapshot restores none of the parts: it holds '
        '${held.keys.isEmpty ? 'nothing' : held.keys.join(', ')} and the '
        'parts are ${parts.join(', ')}',
      );
    }
    for (final first in <bool>[true, false]) {
      for (final (part, context) in read) {
        if (part.restoresFirst == first) part.restore(context);
      }
    }
  }

  static SnapshotRestoreContext _contextFor(
    SnapshotPart part,
    Map<Object?, Object?> entry,
  ) {
    final version = switch (entry['version']) {
      final int n => n,
      _ => 1,
    };
    if (version > part.version) {
      throw StateError(
        'the snapshot part "${part.id}" was written at version $version and '
        'reads up to ${part.version}',
      );
    }
    return SnapshotRestoreContext(entry['data'], version: version);
  }

  @override
  int digest() => Object.hashAll(<Object?>[
    for (final part in _parts) ...<Object?>[
      part.id,
      part.digest() ?? _digestOf(part.capture()),
    ],
  ]);

  static int _digestOf(Object? value) => switch (value) {
    final Map<Object?, Object?> map => Object.hashAll(<Object?>[
      for (final MapEntry(:key, value: inner) in map.entries) ...<Object?>[
        key,
        _digestOf(inner),
      ],
    ]),
    final List<Object?> list => Object.hashAll(list.map(_digestOf)),
    // A double's hash keeps its high bits, which the combiner drops: 1.5
    // and 0.25 would agree.
    final double number => number.toString().hashCode,
    _ => value.hashCode,
  };

  @override
  SnapshotRegistry forPlugin(PluginScope scope) =>
      TestSnapshots._(scope, _parts);
}

/// One phase a [TestLoop] was handed, with its constraints and who added
/// it.
final class TestPhase {
  /// [phase] as added, ordered by [after] and [before], by [owner].
  const TestPhase(this.phase, this.after, this.before, this.owner);

  /// The phase.
  final LoopPhase phase;

  /// The phases it was ordered after.
  final List<String> after;

  /// The phases it was ordered before.
  final List<String> before;

  /// The plugin id that added it, or null for the application.
  final String? owner;
}

/// One system a [TestLoop] was handed, with what it declared and who added
/// it.
final class TestSystem {
  /// [system] added as [name] to [phase], by [owner].
  const TestSystem({
    required this.name,
    required this.phase,
    required this.system,
    this.after = const <String>[],
    this.before = const <String>[],
    this.reads = const <String>[],
    this.writes = const <String>[],
    this.owner,
    this.runIf,
    this.inSet = const <String>[],
  });

  /// The name it was added under.
  final String name;

  /// The phase it runs in.
  final LoopPhase phase;

  /// The system, which a test may call with a context of its own.
  final LoopSystem system;

  /// The systems it was ordered after.
  final List<String> after;

  /// The systems it was ordered before.
  final List<String> before;

  /// The state it said it reads.
  final List<String> reads;

  /// The state it said it writes.
  final List<String> writes;

  /// The plugin id that added it, or null for the application.
  final String? owner;

  /// The condition it runs under, or null for every time.
  final RunCondition? runIf;

  /// The sets it said it is in.
  final List<String> inSet;
}

/// One set a [TestLoop] was asked to configure, with its settings and who
/// configured it.
final class TestSystemSet {
  /// The set [name] configured with [settings], by [owner].
  const TestSystemSet(this.name, this.settings, {this.owner});

  /// The set's name.
  final String name;

  /// Its order and condition.
  final SystemSetSettings settings;

  /// The plugin id that configured it, or null for the application.
  final String? owner;
}

/// A loop that writes down the phases, systems, sets and assimilations
/// added to it, and runs nothing.
///
/// It refuses what the engine's loop refuses by name: a name already
/// taken ([NameTakenException]) and, through a plugin's view, a name
/// outside the plugin's namespace ([PluginException]). It orders nothing
/// and checks no constraint.
final class TestLoop extends LoopRegistry {
  /// An empty loop.
  TestLoop() : this._(null, _TestLoopStore());

  TestLoop._(this._scope, this._store);

  final PluginScope? _scope;
  final _TestLoopStore _store;

  /// The phases added, in the order they were.
  List<TestPhase> get phases => List<TestPhase>.unmodifiable(_store.phases);

  /// The systems added, by name, in the order they were.
  Map<String, TestSystem> get systems =>
      Map<String, TestSystem>.unmodifiable(_store.systems);

  /// The sets configured, by name, in the order they were.
  Map<String, TestSystemSet> get sets =>
      Map<String, TestSystemSet>.unmodifiable(_store.sets);

  /// The assimilations added, by name, in the order they were.
  Map<String, Assimilation> get assimilations =>
      Map<String, Assimilation>.unmodifiable(_store.assimilations);

  String? get _owner => _scope?.manifest.id;

  void _named(String name, String what, Iterable<String> taken) {
    if (_scope?.manifest.nameProblem(name, what: what) case final problem?) {
      throw PluginException(problem);
    }
    if (taken.contains(name)) throw NameTakenException(name, what: what);
  }

  Registration _track(Registration registration) {
    _scope?.track(registration);
    return registration;
  }

  @override
  Registration addPhase(
    LoopPhase phase, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) {
    _named(phase.name, 'the phase', <String>[
      for (final added in _store.phases) added.phase.name,
    ]);
    final entry = TestPhase(phase, after, before, _owner);
    _store.phases.add(entry);
    return _track(Registration(() => _store.phases.remove(entry)));
  }

  @override
  Registration addSystem(
    String name,
    LoopPhase phase,
    LoopSystem system, {
    SystemSettings settings = const SystemSettings(),
  }) {
    _named(name, 'the system', _store.systems.keys);
    final entry = TestSystem(
      name: name,
      phase: phase,
      system: system,
      after: settings.after,
      before: settings.before,
      reads: settings.reads,
      writes: settings.writes,
      owner: _owner,
      runIf: settings.runIf,
      inSet: settings.inSet,
    );
    _store.systems[name] = entry;
    return _track(
      Registration(() {
        if (identical(_store.systems[name], entry)) _store.systems.remove(name);
      }),
    );
  }

  @override
  Registration configureSet(String name, SystemSetSettings settings) {
    _named(name, 'the system set', _store.sets.keys);
    final entry = TestSystemSet(name, settings, owner: _owner);
    _store.sets[name] = entry;
    return _track(
      Registration(() {
        if (identical(_store.sets[name], entry)) _store.sets.remove(name);
      }),
    );
  }

  @override
  Registration addAssimilation(
    String name,
    Assimilation assimilation, {
    List<String> after = const <String>[],
    List<String> before = const <String>[],
  }) {
    _named(name, 'the assimilation', _store.assimilations.keys);
    _store.assimilations[name] = assimilation;
    return _track(
      Registration(() {
        if (identical(_store.assimilations[name], assimilation)) {
          _store.assimilations.remove(name);
        }
      }),
    );
  }

  @override
  LoopRegistry forPlugin(PluginScope scope) => TestLoop._(scope, _store);
}

final class _TestLoopStore {
  final List<TestPhase> phases = <TestPhase>[];
  final Map<String, TestSystem> systems = <String, TestSystem>{};
  final Map<String, TestSystemSet> sets = <String, TestSystemSet>{};
  final Map<String, Assimilation> assimilations = <String, Assimilation>{};
}

/// One subscription a [TestEvents] was handed.
final class TestSubscription {
  const TestSubscription._(this.label, this.type, this.channel, this._deliver);

  /// The label it was made under.
  final String label;

  /// The event type it hears.
  final Type type;

  /// The channel it hears on.
  final BusChannel channel;

  final void Function(BusEvent event, int step) _deliver;
}

/// A bus that writes down what is declared, subscribed and published, and
/// delivers only what a test hands it ([show], [deliverStep]).
///
/// It refuses a declared name already taken ([NameTakenException]) and,
/// through a plugin's view, one outside the plugin's namespace
/// ([PluginException]), as the engine's bus does.
final class TestEvents extends EventRegistry {
  /// An empty bus.
  TestEvents() : this._(null, _TestEventsStore());

  TestEvents._(this._scope, this._store);

  final PluginScope? _scope;
  final _TestEventsStore _store;

  /// Everything published, in the order it was.
  List<BusEvent> get published => List<BusEvent>.unmodifiable(_store.published);

  /// Every subscription made and not cancelled, in the order it was made.
  List<TestSubscription> get subscriptions =>
      List<TestSubscription>.unmodifiable(_store.subscriptions);

  @override
  List<EventDeclaration> get declared =>
      List<EventDeclaration>.unmodifiable(_store.declared);

  Registration _track(Registration registration) {
    _scope?.track(registration);
    return registration;
  }

  @override
  Registration declare<T extends BusEvent>(
    String name, {
    BusChannel channel = BusChannel.step,
    String? description,
    EventCodec<T>? codec,
  }) {
    if (_scope?.manifest.nameProblem(name, what: 'the event')
        case final problem?) {
      throw PluginException(problem);
    }
    if (_store.declared.any((d) => d.name == name)) {
      throw NameTakenException(name, what: 'the event');
    }
    final declaration = EventDeclaration(
      name: name,
      type: T,
      channel: channel,
      declaredBy: _scope?.manifest.id ?? 'app',
      description: description,
      codec: codec as EventCodec<BusEvent>?,
    );
    _store.declared.add(declaration);
    return _track(Registration(() => _store.declared.remove(declaration)));
  }

  Registration _subscribe<T extends BusEvent>(
    String label,
    BusChannel channel,
    EventHandler<T> handler, {
    bool retracted = false,
  }) {
    final subscription = TestSubscription._(label, T, channel, (event, step) {
      if (event is! T) return;
      handler(
        Delivered<T>(
          event: event,
          channel: channel,
          step: step,
          sequence: 0,
          resimulated: retracted,
        ),
      );
    });
    (retracted ? _store.retractions : _store.subscriptions).add(subscription);
    return _track(
      Registration(() {
        _store.subscriptions.remove(subscription);
        _store.retractions.remove(subscription);
      }),
    );
  }

  @override
  Registration onStep<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  ) => _subscribe<T>(label, BusChannel.step, handler);

  @override
  Registration onFrame<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  ) => _subscribe<T>(label, BusChannel.frame, handler);

  @override
  Registration onRetracted<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  ) => _subscribe<T>(label, BusChannel.frame, handler, retracted: true);

  @override
  void publish(BusEvent event) => _store.published.add(event);

  /// Hands [event] to every frame subscriber of its type, as shown for
  /// [step].
  void show(BusEvent event, {int step = 0}) =>
      _deliver(_store.subscriptions, BusChannel.frame, event, step);

  /// Hands [event] to every step subscriber of its type, as published in
  /// [step].
  void deliverStep(BusEvent event, {int step = 0}) =>
      _deliver(_store.subscriptions, BusChannel.step, event, step);

  /// Hands [event] to every subscriber of retractions of its type, as taken
  /// back from [step].
  void retract(BusEvent event, {int step = 0}) =>
      _deliver(_store.retractions, BusChannel.frame, event, step);

  void _deliver(
    List<TestSubscription> from,
    BusChannel channel,
    BusEvent event,
    int step,
  ) {
    for (final subscription in List<TestSubscription>.of(from)) {
      if (subscription.channel == channel) {
        subscription._deliver(event, step);
      }
    }
  }

  @override
  EventRegistry forPlugin(PluginScope scope) => TestEvents._(scope, _store);
}

final class _TestEventsStore {
  final List<EventDeclaration> declared = <EventDeclaration>[];
  final List<TestSubscription> subscriptions = <TestSubscription>[];
  final List<TestSubscription> retractions = <TestSubscription>[];
  final List<BusEvent> published = <BusEvent>[];
}

/// The component codecs a world would know, written down, with nothing
/// saved.
///
/// It refuses a codec id another type has ([NameTakenException]) and,
/// through a plugin's view, one outside the plugin's namespace
/// ([PluginException]), as the engine's world does.
final class TestComponents extends ComponentRegistry {
  /// An empty registry.
  TestComponents() : this._(null, _TestComponentsStore());

  TestComponents._(this._scope, this._store);

  final PluginScope? _scope;
  final _TestComponentsStore _store;

  String get _by => _scope?.manifest.id ?? 'app';

  @override
  Registration add<T extends Object>(
    ComponentCodec<T> codec, {
    bool published = false,
  }) {
    final id = codec.id;
    if (_scope?.manifest.nameProblem(id, what: 'the component')
        case final problem?) {
      throw PluginException(problem);
    }
    for (final MapEntry(key: type, value: info) in _store.infos.entries) {
      if (type != T && info.id == id) {
        throw NameTakenException(
          id,
          what: 'the component',
          owner: 'the type $type',
        );
      }
    }
    final info = ComponentInfo(
      type: T,
      id: id,
      version: codec.version,
      published: published,
      declaredBy: _by,
    );
    _store.infos[T] = info;
    _store.codecs[T] = codec;
    return _track(
      Registration(() {
        if (!identical(_store.infos[T], info)) return;
        _store.infos.remove(T);
        _store.codecs.remove(T);
      }),
    );
  }

  @override
  Registration exclude<T extends Object>(String because) {
    final info = ComponentInfo(
      type: T,
      id: '$T',
      version: 0,
      published: false,
      declaredBy: _by,
      excludedBecause: because,
    );
    _store.infos[T] = info;
    _store.codecs.remove(T);
    return _track(
      Registration(() {
        if (identical(_store.infos[T], info)) _store.infos.remove(T);
      }),
    );
  }

  Registration _track(Registration registration) {
    _scope?.track(registration);
    return registration;
  }

  @override
  ComponentCodec<T>? codecOf<T extends Object>() =>
      _store.codecs[T] as ComponentCodec<T>?;

  @override
  ComponentCodec<Object>? codecNamed(String id) {
    for (final MapEntry(key: type, value: info) in _store.infos.entries) {
      if (info.id == id) return _store.codecs[type];
    }
    return null;
  }

  @override
  bool isPublished<T extends Object>() => _store.infos[T]?.published ?? false;

  @override
  List<ComponentInfo> get registered =>
      List<ComponentInfo>.unmodifiable(_store.infos.values);

  @override
  ComponentRegistry forPlugin(PluginScope scope) =>
      TestComponents._(scope, _store);
}

final class _TestComponentsStore {
  final Map<Type, ComponentInfo> infos = <Type, ComponentInfo>{};
  final Map<Type, ComponentCodec<Object>> codecs =
      <Type, ComponentCodec<Object>>{};
}
