import 'package:flutter3d_foundation/flutter3d_foundation.dart';

import 'changes.dart';
import 'events.dart';
import 'host.dart';
import 'loop.dart';
import 'manifest.dart';
import 'order.dart';
import 'plugin_group.dart';
import 'plugin_version.dart';
import 'registration.dart';
import 'simulation_profile.dart';
import 'version.dart';

/// Where one plugin stands.
final class PluginStatus {
  /// The standing of the plugin [manifest] describes; made by the
  /// [PluginManager], not by a plugin.
  const PluginStatus({
    required this.manifest,
    required this.enabled,
    this.reason,
    this.error,
    this.refusedBy,
  });

  /// The plugin's manifest, as it declared it.
  final PluginManifest manifest;

  /// Whether the plugin is installed and on now.
  final bool enabled;

  /// Why it is off when the engine switched it off itself — a backend it
  /// does not run on, a dependency that is off, an `install` or a `ready`
  /// that threw — or what went wrong as it was switched off: an `uninstall`
  /// that threw. Null when it is on, or when it was switched off by request
  /// and went quietly.
  final String? reason;

  /// What its `install`, `ready` or `uninstall` threw, when [reason] says
  /// so; null otherwise.
  final Object? error;

  /// The manifest key whose declaration left the plugin off — `backends`,
  /// `nativeApis`, `requires` or `conflicts` — when that is why [reason]
  /// says it is off; null otherwise.
  ///
  /// **An open word, not a closed set**: a later minor that reads another
  /// key names it here, and a tool shows the word it does not know as it
  /// shows the reason, so a plugin list can point at the line of the
  /// manifest to read without parsing a sentence.
  final String? refusedBy;

  /// The plugin's id, from its [manifest].
  String get id => manifest.id;

  @override
  String toString() =>
      '${manifest.id}: ${enabled ? 'on' : 'off'}'
      '${reason == null ? '' : ' ($reason)'}';
}

/// The plugins of one engine: checked, ordered, installed, and switched on
/// and off at step boundaries.
///
/// **The plugin host.** The loop owns one and calls [applyPending] at every
/// step boundary; nothing else installs or removes a plugin, so no plugin
/// arrives or leaves in the middle of a step.
///
/// ## What it checks before anything is installed
///
/// * every id is well formed and unique;
/// * every plugin's API version is one this engine provides
///   ([PluginApiVersion.refusalOn] says why not);
/// * every dependency is among the plugins, and the dependencies have no
///   cycle — a [ConstraintCycleException] names the plugins in it;
/// * every dependency's [PluginManifest.version] is in the range its
///   dependent names ([PluginDependency.refusalOf] says why not).
///
/// ## Order
///
/// Plugins install in dependency order, and where dependencies leave a
/// choice, in the order they were given (or last [reorder]ed into). The
/// order is also each plugin's rank, which breaks ties between registrations
/// in every registry.
///
/// ## Switching at run time
///
/// [enable], [disable] and [reorder] are checked when they are asked for —
/// a disable that would strand an enabled dependent throws then, naming it —
/// and carried out at the next step boundary, where they are journalled.
/// [schedule] hands a replay the journal of a recorded run, and the same
/// changes are made at the same steps.
final class PluginManager {
  /// A manager for one engine's plugins, registering through [loop],
  /// [events] and the rest of [registries], which a plugin finds by type.
  ///
  /// A null [backend] lets every plugin run whatever `backends` its manifest
  /// names; any other is read through [BackendId.normalize], so a device's
  /// name (`WebGL2`) is the id it stands for. [apiVersion]
  /// is the plugin API this engine provides, and every plugin is held to it;
  /// [profile] is handed to each plugin as `PluginHost.profile`. [device],
  /// when given, holds each manifest's `requires` and `nativeApis` to what
  /// the device reports; without it neither is checked.
  PluginManager({
    required this.loop,
    required this.events,
    Iterable<PluginRegistry> registries = const <PluginRegistry>[],
    String? backend,
    this.apiVersion = PluginApiVersion.current,
    this.profile = SimulationProfile.deterministic,
    this.device,
  }) : backend = backend == null ? null : BackendId.normalize(backend),
       _registries = List<PluginRegistry>.unmodifiable(registries);

  /// What the engine's simulation promises about its numbers, handed to
  /// every plugin as `PluginHost.profile`.
  final SimulationProfile profile;

  /// The engine's loop: its phases, systems and assimilations, through which
  /// each plugin's view is made.
  final LoopRegistry loop;

  /// The engine's event bus, through which each plugin's view is made.
  final EventRegistry events;

  /// The engine's registries beyond the loop and the bus, found by type.
  final List<PluginRegistry> _registries;

  /// The graphics backend, matched against each manifest's backends, and
  /// what each plugin is told as `PluginHost.backend`: a [BackendId] since
  /// 1.0.0-rc.2.
  final BackendId? backend;

  /// The API this engine provides.
  final PluginApiVersion apiVersion;

  /// What the engine's device reports, by the names a manifest's
  /// `requires` and `nativeApis` use; null when the host names no device,
  /// and then neither key is checked.
  final PluginDevice? device;

  final Map<String, _Entry> _entries = <String, _Entry>{};

  /// Install order, dependencies first.
  List<String> _order = const <String>[];

  /// The order asked for, which [_order] keeps wherever dependencies allow.
  List<String> _preferred = const <String>[];

  /// What was asked for since the last boundary, as the changes it will
  /// be, at a step filled in when it is made.
  final List<PluginChange> _requests = <PluginChange>[];
  final List<PluginChange> _scheduled = <PluginChange>[];
  final List<PluginChange> _journal = <PluginChange>[];

  /// The plugins in install order.
  List<String> get order => List<String>.unmodifiable(_order);

  /// Every plugin's status, in install order.
  List<PluginStatus> get statuses => <PluginStatus>[
    for (final id in _order) _entries[id]!.status,
  ];

  /// Every enabled plugin that touches the simulation, by id, with its own
  /// simulation number: `SimulationVersion.plugins` for this engine.
  Map<String, int> get simulationVersions => <String, int>{
    for (final id in _order)
      if (_entries[id]!.enabled &&
          _entries[id]!.plugin.manifest.touches.simulates)
        id: _entries[id]!.plugin.manifest.simulationVersion,
  };

  /// Whether [id] is installed and on.
  bool isEnabled(String id) => _entries[id]?.enabled ?? false;

  /// Whether anything is waiting for the next step boundary.
  bool get hasPending => _requests.isNotEmpty || _scheduled.isNotEmpty;

  /// Every change applied since the engine started, oldest first.
  List<PluginChange> get journal => List<PluginChange>.unmodifiable(_journal);

  /// The plugins' whole state as a change at [step]: what a recording that
  /// begins mid-run writes first.
  PluginsSet stateAt(int step) => PluginsSet(
    step: step,
    order: order,
    enabled: <String>[
      for (final id in _order)
        if (_entries[id]!.enabled) id,
    ],
    affectsSimulation: _entries.values.any(
      (e) => e.plugin.manifest.touches.simulates,
    ),
  );

  /// Installs [group]'s plugins, in its order, as [installAll] does.
  void installGroup(PluginGroup group) => installAll(group.plugins);

  /// Checks [plugins] and installs every one that can run, in dependency
  /// order. Once, before the first step.
  ///
  /// **One plugin that throws does not stop the rest.** The checks come
  /// first and refuse the whole set — an id that is not one, an id in one of
  /// the engine's namespaces from a plugin [PluginGroup.marked] says
  /// another package marks ([PluginGroup.packageOf]), two plugins
  /// with one id (a [NameTakenException]), an API version or a dependency's
  /// version this engine cannot meet — since nothing is installed yet and
  /// the set itself is wrong. Then each plugin installs in turn; one whose
  /// `install` throws is left off, what it registered withdrawn, with
  /// `PluginStatus.reason` saying what it threw, and so is every plugin
  /// that depends on it, with a reason naming it. The others install.
  void installAll(Iterable<Flutter3dPlugin> plugins) {
    if (_entries.isNotEmpty) {
      throw StateError('installAll runs once, before the first step');
    }
    final given = List<Flutter3dPlugin>.of(plugins);
    for (final plugin in given) {
      final manifest = plugin.manifest;
      final problem = manifest.idProblem;
      if (problem != null) throw PluginException(problem);
      final package = PluginGroup.packageOf(plugin);
      if (package != null &&
          manifest.isEngine &&
          manifest.namespace != package) {
        throw PluginException(
          'plugin "${manifest.id}" takes the namespace "${manifest.namespace}", '
          'one of the engine\'s own packages, and is marked by the package '
          '$package; a plugin names itself after the package that ships it',
        );
      }
      final earlier = _entries[manifest.id];
      if (earlier != null) {
        throw NameTakenException(
          manifest.id,
          what: 'the plugin id',
          owner: '${earlier.plugin.runtimeType}',
          detail:
              '${plugin.runtimeType} asks for it too, and an id is unique '
              'among the plugins of one engine',
        );
      }
      final refusal = manifest.apiVersion.refusalOn(apiVersion);
      if (refusal != null) {
        throw PluginException(
          'plugin "${manifest.id}" cannot be installed: $refusal',
        );
      }
      _entries[manifest.id] = _Entry(this, plugin);
    }
    _preferred = <String>[for (final plugin in given) plugin.manifest.id];
    _order = _sorted(_preferred);
    for (final id in _order) {
      final manifest = _entries[id]!.plugin.manifest;
      for (final dependency in <PluginDependency>[
        ...manifest.dependencies,
        for (final optional in manifest.optionalDependencies)
          if (_entries.containsKey(optional.id)) optional,
      ]) {
        final refusal = dependency.refusalOf(
          _entries[dependency.id]!.plugin.manifest.version,
        );
        if (refusal != null) {
          throw PluginException('plugin "$id" cannot be installed: $refusal');
        }
      }
    }
    // What each plugin's own manifest refuses on this engine, before any
    // install, so a conflict is judged against the plugins that can run
    // rather than against the order they came in.
    for (final id in _order) {
      final entry = _entries[id]!;
      final manifest = entry.plugin.manifest;
      if (!manifest.runsOn(backend)) {
        entry.refuse(
          'backends',
          'it runs on ${manifest.backends.join(', ')} and this engine '
              'draws with $backend',
        );
      } else if (manifest.deviceRefusal(device) case final String why) {
        entry.refuse(_deviceKey(manifest), why);
      }
    }
    final runnable = <String>[
      for (final id in _order)
        if (_entries[id]!.refusedBy == null) id,
    ];
    for (final id in runnable) {
      final entry = _entries[id]!;
      final other = runnable.where(
        (o) =>
            o != id &&
            entry.plugin.manifest.conflictsWith(_entries[o]!.plugin.manifest),
      );
      if (other.isNotEmpty) {
        entry.refuse('conflicts', _conflictReason(id, other));
      }
    }
    for (final id in _order) {
      final entry = _entries[id]!;
      if (entry.refusedBy != null) continue;
      _installUnlessBroken(entry);
    }
  }

  /// The key of [manifest] that [PluginManifest.deviceRefusal] refuses it
  /// by: `requires` when a requirement is unmet, `nativeApis` otherwise.
  String _deviceKey(PluginManifest manifest) =>
      manifest.requires.any((r) => r.refusalOn(device!) != null)
      ? 'requires'
      : 'nativeApis';

  static String _conflictReason(String id, Iterable<String> others) =>
      'its manifest\'s "conflicts" names ${_quoted(others)}, which '
      '${others.length == 1 ? 'is' : 'are'} installed beside it';

  /// The plugins that will be on and conflict with [id], whichever of the
  /// two names the other under `conflicts`.
  List<String> _conflictsOf(String id, {required bool Function(String) on}) {
    final manifest = _entries[id]!.plugin.manifest;
    return <String>[
      for (final other in _order)
        if (other != id &&
            on(other) &&
            (manifest.conflictsWith(_entries[other]!.plugin.manifest) ||
                _entries[other]!.plugin.manifest.conflictsWith(manifest)))
          other,
    ];
  }

  /// Installs [entry] unless a dependency of it is off, and leaves it off
  /// with the reason when its `install` throws: what [installAll] and a
  /// switch at a step boundary both do, so neither takes the rest down.
  void _installUnlessBroken(_Entry entry) {
    final manifest = entry.plugin.manifest;
    final off = manifest.dependencyIds
        .where((d) => !_entries[d]!.enabled)
        .toList();
    if (off.isNotEmpty) {
      entry
        ..reason = 'it depends on ${_quoted(off)}, which is off'
        ..error = null
        ..refusedBy = null;
      return;
    }
    if (manifest.deviceRefusal(device) case final String why) {
      entry.refuse(_deviceKey(manifest), why);
      return;
    }
    final conflicting = _conflictsOf(
      manifest.id,
      on: (id) => _entries[id]!.enabled,
    );
    if (conflicting.isNotEmpty) {
      entry.refuse('conflicts', _conflictReason(manifest.id, conflicting));
      return;
    }
    try {
      entry.install();
    } on Object catch (error) {
      entry
        ..reason = 'its install threw: $error'
        ..error = error
        ..refusedBy = null;
    }
  }

  /// Completes once the `ready` of every plugin installed so far has —
  /// `Flutter3dPlugin.ready` — whether it loaded or threw. A plugin whose
  /// `ready` threw is switched off at the next step boundary, with its
  /// dependents; [statuses] says why.
  ///
  /// What a loading screen awaits before the first frame, and a test before
  /// it asserts; the loop never does.
  Future<void> whenReady() async {
    while (_readying.isNotEmpty) {
      await Future.wait(List<Future<void>>.of(_readying));
    }
  }

  /// The `ready`s still running.
  final Set<Future<void>> _readying = <Future<void>>{};

  /// Follows [entry]'s `ready` for [installation]: a throw switches the
  /// plugin off at the next boundary, with every enabled plugin that
  /// depends on it, dependents first.
  void _follow(_Entry entry, _Installation installation, Future<void> ready) {
    late final Future<void> followed;
    followed = ready
        .then<void>(
          (_) {},
          onError: (Object error, StackTrace _) {
            if (!installation.live) return;
            entry
              ..reason = 'its ready threw: $error'
              ..error = error;
            final id = entry.plugin.manifest.id;
            for (final other in _order.reversed) {
              if (other == id || !_willBeOn(other)) continue;
              if (!_dependsOn(other, id)) continue;
              _entries[other]!
                ..reason = 'it depends on "$id", whose ready threw'
                ..error = null;
              _requestOff(other);
            }
            _requestOff(id);
          },
        )
        .whenComplete(() => _readying.remove(followed));
    _readying.add(followed);
  }

  /// Whether [id] depends on [on], directly or through another plugin.
  bool _dependsOn(String id, String on) {
    final direct = _entries[id]!.plugin.manifest.dependencyIds;
    return direct.contains(on) || direct.any((d) => _dependsOn(d, on));
  }

  void _requestOff(String id) => _requests.add(
    PluginDisabled(
      step: 0,
      plugin: id,
      affectsSimulation: _touchesSimulation(<String>[id]),
    ),
  );

  /// Switches [id] on at the next step boundary.
  ///
  /// Throws a [PluginException] now when it cannot be: an unknown id, a
  /// backend it does not run on, a device that does not meet its
  /// `requires` or `nativeApis`, a dependency that is off, a plugin that is
  /// on and that it conflicts with, either naming the other under
  /// `conflicts`. Each message names the manifest key.
  void enable(String id) {
    final entry = _entry(id);
    if (_willBeOn(id)) return;
    final manifest = entry.plugin.manifest;
    if (!manifest.runsOn(backend)) {
      throw PluginException(
        'plugin "$id" runs on ${manifest.backends.join(', ')} and this '
        'engine draws with $backend',
      );
    }
    if (manifest.deviceRefusal(device) case final String why) {
      throw PluginException('plugin "$id" cannot be switched on: $why');
    }
    final off = manifest.dependencyIds.where((d) => !_willBeOn(d)).toList();
    if (off.isNotEmpty) {
      throw PluginException(
        'plugin "$id" depends on ${_quoted(off)}, which is off; enable '
        '${off.length == 1 ? 'it' : 'them'} first',
      );
    }
    final conflicting = _conflictsOf(id, on: _willBeOn);
    if (conflicting.isNotEmpty) {
      throw PluginException(
        'plugin "$id" cannot be switched on beside ${_quoted(conflicting)}: '
        'one of them names the other under its manifest\'s "conflicts"; '
        'switch ${conflicting.length == 1 ? 'that' : 'those'} off first',
      );
    }
    _requests.add(
      PluginEnabled(
        step: 0,
        plugin: id,
        affectsSimulation: _touchesSimulation(<String>[id]),
      ),
    );
  }

  /// Switches [id] off at the next step boundary.
  ///
  /// Throws a [PluginException] now when an enabled plugin depends on it,
  /// naming every one.
  void disable(String id) {
    _entry(id);
    if (!_willBeOn(id)) return;
    final dependents = <String>[
      for (final other in _order)
        if (_willBeOn(other) &&
            _entries[other]!.plugin.manifest.dependencyIds.contains(id))
          other,
    ];
    if (dependents.isNotEmpty) {
      throw PluginException(
        'plugin "$id" cannot be switched off while ${_quoted(dependents)} '
        '${dependents.length == 1 ? 'depends' : 'depend'} on it; switch '
        '${dependents.length == 1 ? 'that' : 'those'} off first',
      );
    }
    _requests.add(
      PluginDisabled(
        step: 0,
        plugin: id,
        affectsSimulation: _touchesSimulation(<String>[id]),
      ),
    );
  }

  /// Asks for the install order [preferred] at the next step boundary.
  ///
  /// Dependencies still come first: [preferred] is the order wherever they
  /// leave a choice. Plugins it leaves out keep their places after the ones
  /// it names.
  void reorder(List<String> preferred) {
    for (final id in preferred) {
      _entry(id);
    }
    _requests.add(
      PluginsReordered(
        step: 0,
        order: List<String>.unmodifiable(preferred),
        affectsSimulation: _touchesSimulation(_entries.keys),
      ),
    );
  }

  /// Makes [changes] — a recorded run's journal — at their steps, through
  /// [applyPending], as a replay reaches them.
  ///
  /// Changes at one step are made in the order given, which is the order
  /// they were journalled in.
  void schedule(Iterable<PluginChange> changes) {
    final all = <PluginChange>[..._scheduled, ...changes];
    // `List.sort` is not stable, and two changes at one step — an enable and
    // a reorder — must stay in the order they were made.
    final order = List<int>.generate(all.length, (i) => i)
      ..sort((a, b) {
        final byStep = all[a].step.compareTo(all[b].step);
        return byStep != 0 ? byStep : a.compareTo(b);
      });
    _scheduled
      ..clear()
      ..addAll(<PluginChange>[for (final i in order) all[i]]);
  }

  /// Carries out what is due at the boundary before step [step]: scheduled
  /// changes first, in step order, then what was asked for since the last
  /// boundary, in the order it was asked. Returns what was applied, which
  /// is also added to [journal].
  ///
  /// A scheduled change whose step has already passed is applied now rather
  /// than dropped: late is a divergence the replay will report, dropped
  /// would be one nobody could explain.
  ///
  /// A plugin's `uninstall` that throws does not leave here: the plugin is
  /// switched off regardless, its [PluginStatus] says what was thrown, and
  /// the rest of the batch is applied and journalled.
  List<PluginChange> applyPending(int step) {
    if (!hasPending) return const <PluginChange>[];
    final applied = <PluginChange>[];
    while (_scheduled.isNotEmpty && _scheduled.first.step <= step) {
      applied.add(_apply(_scheduled.removeAt(0), step));
    }
    final requests = List<PluginChange>.of(_requests);
    _requests.clear();
    for (final request in requests) {
      applied.add(_apply(request, step));
    }
    _journal.addAll(applied);
    return applied;
  }

  PluginChange _apply(PluginChange change, int step) {
    switch (change) {
      case PluginEnabled(:final plugin):
        final entry = _entry(plugin);
        if (!entry.enabled) _installUnlessBroken(entry);
      case PluginDisabled(:final plugin):
        final entry = _entry(plugin);
        if (entry.enabled) _uninstallReporting(entry);
      case PluginsReordered(:final order):
        _setOrder(order);
      case PluginsSet(:final order, :final enabled):
        _setOrder(order);
        final on = enabled.toSet();
        // Off first, dependents before what they depend on; then on, in
        // install order, so a dependency is up before what needs it.
        for (final id in _order.reversed) {
          final entry = _entries[id]!;
          if (entry.enabled && !on.contains(id)) _uninstallReporting(entry);
        }
        for (final id in _order) {
          final entry = _entries[id]!;
          if (!entry.enabled && on.contains(id)) _installUnlessBroken(entry);
        }
    }
    return change.step == step ? change : change.at(step);
  }

  /// Switches [entry] off at a boundary, and keeps what its `uninstall`
  /// threw as the plugin's [PluginStatus.reason] and [PluginStatus.error]
  /// rather than letting it leave [applyPending].
  ///
  /// **A throw does not stop the batch.** The plugin is off either way —
  /// its registrations are withdrawn after `uninstall`, thrown or not — so
  /// the change happened, and is journalled like the rest; a throw that
  /// escaped would lose the changes after it, already taken off the pending
  /// list, and the journal a replay is built from.
  void _uninstallReporting(_Entry entry) {
    try {
      entry.uninstall();
    } on Object catch (error) {
      entry
        ..reason = 'its uninstall threw: $error'
        ..error = error;
    }
  }

  void _setOrder(List<String> preferred) {
    final named = preferred.where(_entries.containsKey).toList();
    _preferred = <String>[
      ...named,
      for (final id in _preferred)
        if (!named.contains(id)) id,
    ];
    _order = _sorted(_preferred);
  }

  List<String> _sorted(List<String> preferred) => orderByConstraints<String>(
    preferred,
    nameOf: (id) => id,
    after: (id) {
      final manifest = _entries[id]!.plugin.manifest;
      return <String>[
        ...manifest.dependencyIds,
        // Present ones only: a missing optional dependency orders nothing.
        for (final optional in manifest.optionalDependencyIds)
          if (_entries.containsKey(optional)) optional,
      ];
    },
    what: 'plugins',
    onUnknown: (id, missing) => throw PluginException(
      'plugin "$id" depends on "$missing", which is not among the plugins '
      'of this engine (${_quoted(preferred)})',
    ),
  );

  bool _touchesSimulation(Iterable<String> ids) =>
      ids.any((id) => _entries[id]?.plugin.manifest.touches.simulates ?? false);

  /// Whether [id] will be on once the pending requests are carried out.
  bool _willBeOn(String id) {
    var on = _entries[id]?.enabled ?? false;
    for (final request in _requests) {
      switch (request) {
        case PluginEnabled(:final plugin) when plugin == id:
          on = true;
        case PluginDisabled(:final plugin) when plugin == id:
          on = false;
        default:
          break;
      }
    }
    return on;
  }

  _Entry _entry(String id) =>
      _entries[id] ??
      (throw PluginException(
        'no plugin is named "$id"; this engine has '
        '${_order.isEmpty ? 'none' : _quoted(_order)}',
      ));

  R? _registry<R extends PluginRegistry>(PluginScope scope) {
    Iterable<PluginRegistry> withCompanions(Iterable<PluginRegistry> of) =>
        of.expand(
          (registry) => <PluginRegistry>[
            registry,
            ...withCompanions(registry.companions),
          ],
        );
    final registry = withCompanions(_registries).whereType<R>().firstOrNull;
    if (registry == null) return null;
    final scoped = registry.forPlugin(scope);
    if (scoped is! R) {
      throw StateError(
        'the $R registry returned a ${scoped.runtimeType} from forPlugin; '
        'a registry must return its own interface type',
      );
    }
    return scoped;
  }

  static String _quoted(Iterable<String> ids) =>
      ids.map((id) => '"$id"').join(', ');
}

/// One plugin, and the installation of it that is on, if any.
final class _Entry {
  _Entry(this._manager, this.plugin);

  final PluginManager _manager;
  final Flutter3dPlugin plugin;

  bool enabled = false;
  String? reason;
  Object? error;
  String? refusedBy;
  _Installation? _installation;

  PluginStatus get status => PluginStatus(
    manifest: plugin.manifest,
    enabled: enabled,
    reason: reason,
    error: error,
    refusedBy: refusedBy,
  );

  /// Leaves the plugin off because its manifest's [key] says it cannot run
  /// here, for the reason [why].
  void refuse(String key, String why) {
    refusedBy = key;
    reason = why;
    error = null;
  }

  /// Installs the plugin, then starts its `ready`. Throws what `install`
  /// throws, with everything it registered withdrawn.
  void install() {
    final installation = _installation = _Installation(this);
    final host = installation.host = _Host(_manager, installation);
    try {
      plugin.install(host);
    } catch (_) {
      installation.end();
      _installation = null;
      rethrow;
    }
    enabled = true;
    reason = null;
    error = null;
    refusedBy = null;
    final Future<void> ready;
    try {
      ready = plugin.ready(host);
    } on Object catch (error, stack) {
      _manager._follow(this, installation, Future<void>.error(error, stack));
      return;
    }
    _manager._follow(this, installation, ready);
  }

  void uninstall() {
    final installation = _installation;
    try {
      if (installation != null) plugin.uninstall(installation.host);
    } finally {
      installation?.end();
      _installation = null;
      enabled = false;
    }
  }
}

/// One installation of a plugin: the scope its registrations are filed
/// under, from its `install` until it is switched off.
///
/// **A scope per installation, so a late registration cannot outlive
/// one.** A plugin's `ready` may register after an `await`, and a load it
/// started may finish after the plugin was switched off and on again; a
/// registration tracked by an installation that has ended is cancelled at
/// once, instead of standing in the frame of a plugin that is off or being
/// filed with the next installation's.
final class _Installation extends PluginScope {
  _Installation(this._entry);

  final _Entry _entry;
  late final _Host host;
  final List<Registration> _registrations = <Registration>[];

  /// Whether this installation is still the plugin's.
  bool live = true;

  @override
  PluginManifest get manifest => _entry.plugin.manifest;

  @override
  int get rank => _entry._manager._order.indexOf(manifest.id);

  @override
  void track(Registration registration) {
    if (live) {
      _registrations.add(registration);
    } else {
      registration.cancel();
    }
  }

  /// Withdraws everything this installation registered, newest first.
  void end() {
    live = false;
    for (final registration in _registrations.reversed) {
      registration.cancel();
    }
    _registrations.clear();
  }
}

final class _Host extends PluginHost {
  _Host(this._manager, this._entry);

  final PluginManager _manager;
  final _Installation _entry;

  @override
  PluginManifest get manifest => _entry.manifest;

  @override
  PluginApiVersion get apiVersion => _manager.apiVersion;

  @override
  BackendId? get backend => _manager.backend;

  @override
  SimulationProfile get profile => _manager.profile;

  @override
  late final LoopRegistry loop = _manager.loop.forPlugin(_entry);

  @override
  late final EventRegistry events = _manager.events.forPlugin(_entry);

  @override
  R registry<R extends PluginRegistry>() =>
      _manager._registry<R>(_entry) ??
      (throw StateError(
        'plugin "${manifest.id}" asked for a $R, and this engine has none. '
        'Install the package that provides it, or ask with maybeRegistry '
        'and run without it',
      ));

  @override
  R? maybeRegistry<R extends PluginRegistry>() => _manager._registry<R>(_entry);
}
