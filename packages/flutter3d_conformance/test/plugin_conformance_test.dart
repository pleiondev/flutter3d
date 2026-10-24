/// The plugin suite, held to plugins whose faults are known: one that does
/// everything right, and one for each way a plugin goes wrong.
///
///     dart test test/plugin_conformance_test.dart
///
/// Each fixture is a plugin of a few lines over a world of two counters, so
/// a failing outcome names a fault the fixture was written to have. Each
/// test was written by breaking what it covers in the suite first; the
/// mutation that would defeat it is named in the test.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_conformance/plugins.dart';
import 'package:flutter3d_matter/flutter3d_matter.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// Two counters: one the application steps, one the plugin does — kept
/// outside the loop and put into its snapshots as a part, the way a game's
/// own state is.
final class _World {
  List<int> values = <int>[0, 0];

  /// The counters as one part of a loop's snapshots.
  SnapshotPart get part => SnapshotPart.of(
    id: 'test.world',
    capture: () => List<int>.of(values),
    restore: (context) {
      final data = context.data;
      values = <int>[for (final value in data! as List) (value as num).toInt()];
    },
  );

  PluginHarness harness({
    int steps = 20,
    List<Flutter3dPlugin> Function()? dependencies,
    void Function(EngineLoop loop)? setUp,
  }) => PluginHarness(
    steps: steps,
    dependencies: dependencies,
    setUp: (loop) {
      loop
        ..snapshots.add(part)
        ..addSystem('world.advance', LoopPhase.physics, (_) => values[1]++);
      setUp?.call(loop);
    },
  );
}

final class _Tick extends BusEvent {
  const _Tick(this.name, this.value);

  @override
  final String name;
  final int value;

  @override
  void digestInto(EventDigestSink sink) => sink.add(value);
}

/// Counts in the rules phase and says so: what a plugin should be.
final class _Good extends Flutter3dPlugin {
  _Good(
    this.world, {
    this.backends = const <BackendId>{},
    this.budget = const <String, Object?>{
      'stepMicroseconds': 1000000,
      'eventsPerStep': 4,
    },
    this.eventsPerStep = 1,
  });

  final _World world;
  final String id = 'good';
  final Set<BackendId> backends;
  final Map<String, Object?>? budget;
  final int eventsPerStep;

  @override
  PluginManifest get manifest => PluginManifest(
    id: id,
    apiVersion: PluginApiVersion.current,
    backends: backends,
    extra: <String, Object?>{'budget': ?budget},
  );

  @override
  void install(PluginHost host) {
    host.events.declare<_Tick>(
      '$id.tick',
      codec: EventCodec<_Tick>.of(
        encode: (tick) => tick.value,
        decode: (context) {
          final data = context.data;
          return data is num ? _Tick('$id.tick', data.toInt()) : null;
        },
      ),
    );
    host.loop.addSystem('$id.count', LoopPhase.rules, (context) {
      world.values[0]++;
      for (var i = 0; i < eventsPerStep; i++) {
        context.publish(_Tick('$id.tick', world.values[0]));
      }
    });
  }
}

/// Everything [_Good] does, and a frame-phase overlay that throws every
/// time it runs: quarantined on the first frame, which stops no loop.
final class _Overlay extends _Good {
  _Overlay(super.world);

  @override
  void install(PluginHost host) {
    super.install(host);
    host.loop.addSystem('$id.overlay', LoopPhase.ui, (_) {
      throw StateError('the overlay broke');
    });
  }
}

/// Reads a counter kept outside the world, the way a plugin reads a clock:
/// the same step gives another answer each time it runs.
final class _Clocked extends Flutter3dPlugin {
  _Clocked(this.world);

  final _World world;
  static int _ticks = 0;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'clocked', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) {
    host.loop.addSystem(
      'clocked.read',
      LoopPhase.rules,
      (_) => world.values[0] = _ticks++,
    );
  }
}

/// Says it touches only the view, and adds a step system.
final class _ViewWithStep extends Flutter3dPlugin {
  @override
  PluginManifest get manifest => PluginManifest(
    id: 'liar',
    apiVersion: PluginApiVersion.current,
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {
    host.loop.addSystem('liar.step', LoopPhase.rules, (_) {});
  }
}

/// Where a leaky plugin finds the loop it was not handed.
final class _Root {
  EngineLoop? loop;
}

/// Registers a phase on the application's loop rather than through its
/// host, so nothing takes it back when the plugin is switched off.
final class _Leaky extends Flutter3dPlugin {
  _Leaky(this.root);

  final _Root root;
  bool _leaked = false;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'leaky', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) {
    host.loop.addSystem('leaky.step', LoopPhase.rules, (_) {
      if (_leaked) return;
      _leaked = true;
      root.loop!.addPhase(
        const LoopPhase.step('leaked'),
        after: const <String>['rules'],
        before: const <String>['publish'],
      );
    });
  }
}

/// Brings one substance to the engine's catalogue, through its host.
final class _Substances extends Flutter3dPlugin {
  _Substances(this.material);

  final PhysicalMaterial material;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'orchard', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) =>
      host.registry<MaterialCatalog>().add(material);
}

PhysicalMaterial _jam({String source = 'Orchard lab notes, 2026'}) =>
    PhysicalMaterial(
      id: 'orchard.plumJam',
      name: 'plum jam',
      phase: MaterialPhase.liquid,
      mechanical: MechanicalProperties(
        density: const ConstantLaw(1300.0),
        source: source,
      ),
      fluid: FluidProperties(
        viscosity: const ConstantLaw(30.0),
        source: source,
      ),
    );

/// An engine package's own scope, as a runtime that declares its events
/// the first time a plugin needs them uses one.
final class _EngineScope extends PluginScope {
  const _EngineScope();

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'flutter3d_plugin_runtime',
    apiVersion: PluginApiVersion.current,
  );

  @override
  int get rank => -1;

  @override
  void track(Registration registration) {}
}

/// A plugin whose install has an engine package declare that package's own
/// event, once for the engine and kept, as a Wasm system's install does for
/// the runtime's trap.
final class _NeedsEngineEvent extends _Good {
  _NeedsEngineEvent(super.world);

  @override
  void install(PluginHost host) {
    super.install(host);
    if (!host.events.declared.any((d) => d.name == 'wasm.trapped')) {
      host.events
          .forPlugin(const _EngineScope())
          .declare<_Tick>('wasm.trapped');
    }
  }
}

/// A view plugin that registers nothing and asks for [permissions], under
/// [id].
final class _Asks extends Flutter3dPlugin {
  _Asks({this.id = 'asks', this.permissions = const <PluginPermission>{}});

  final String id;
  final Set<PluginPermission> permissions;

  @override
  PluginManifest get manifest => PluginManifest(
    id: id,
    apiVersion: PluginApiVersion.current,
    touches: PluginTouches.view,
    permissions: permissions,
  );

  @override
  void install(PluginHost host) {}
}

PluginCheckOutcome _only(List<PluginCheckOutcome> outcomes, String check) =>
    outcomes.singleWhere((o) => o.check == check);

void main() {
  test('a plugin that does everything right passes and earns the badge', () {
    // Mutation: build the switch check's baseline without the harness's
    // set-up. The loop with the plugin switched off then has a
    // "world.advance" the baseline lacks, and this fails.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Good(world),
      harness: world.harness(),
    );
    for (final outcome in outcomes) {
      expect(outcome.passed, isTrue, reason: '$outcome');
      expect(outcome.declined, isFalse, reason: '$outcome');
    }
    expect(outcomes.map((o) => o.check).toSet(), pluginCheckNames.toSet());
    expect(
      outcomes.where((o) => o.check == 'plugin.backends').map((o) => o.backend),
      <String?>[null, 'cpu', 'webgl', 'webgpu', 'impeller'],
      reason: 'a plugin that names no backend is held to all of them',
    );
    expect(earnsBadge(outcomes), isTrue);
  });

  test('a plugin that reads a clock fails determinism, named with its '
      'system', () {
    // Mutation: compare only the world at the end of the run, not the
    // digest after every system. The divergence is still found, but the
    // sentence no longer names "clocked.read" or the plugin.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Clocked(world),
      harness: world.harness(),
    );
    final determinism = _only(outcomes, 'plugin.determinism');
    expect(determinism.passed, isFalse);
    expect(determinism.says, contains('clocked.read'));
    expect(determinism.says, contains('"clocked"'));
    expect(earnsBadge(outcomes), isFalse);
  });

  test('a view plugin that adds a step system fails at the manifest with '
      'the loop\'s sentence', () {
    // Mutation: swallow the PluginException the loop throws at install.
    // The manifest reads and writes back cleanly, so only installing it
    // shows the lie.
    final outcomes = checkPluginConformance(_ViewWithStep.new);
    final manifest = _only(outcomes, 'plugin.manifest');
    expect(manifest.passed, isFalse);
    expect(manifest.says, contains('touches only the view'));
    expect(_only(outcomes, 'plugin.switch').passed, isFalse);
  });

  test('every permission the engine names passes the manifest; one it does '
      'not know fails, with the list', () {
    // Mutation: go back to a hand-kept list of network, files and tools —
    // a `RenderStepAddon` that `replaces` a step asks for `replace` and can
    // never earn the badge.
    for (final permission in PluginPermission.values) {
      final outcomes = checkPluginConformance(
        () => _Asks(permissions: <PluginPermission>{permission}),
      );
      expect(
        _only(outcomes, 'plugin.manifest').passed,
        isTrue,
        reason: permission.name,
      );
    }
    final unknown = _only(
      checkPluginConformance(
        () => _Asks(
          permissions: <PluginPermission>{const PluginPermission('simulation')},
        ),
      ),
      'plugin.manifest',
    );
    expect(unknown.passed, isFalse);
    expect(unknown.says, allOf(contains('"simulation"'), contains('replace')));
  });

  test('a plugin named after another package fails the manifest when the '
      'harness names its own', () {
    // Mutation: drop the package comparison — `flutter3d_post.glow` from a
    // package called `acme_post` is taken for the engine's own.
    PluginCheckOutcome manifest(String id, String? package) => _only(
      checkPluginConformance(
        () => _Asks(id: id),
        harness: PluginHarness(package: package),
      ),
      'plugin.manifest',
    );
    final squatter = manifest('flutter3d_post.glow', 'acme_post');
    expect(squatter.passed, isFalse);
    expect(
      squatter.says,
      allOf(contains('flutter3d_post'), contains('acme_post')),
    );
    expect(manifest('acme_post.glow', 'acme_post').passed, isTrue);
    expect(manifest('acme_post.glow', null).passed, isTrue);
  });

  test('a plugin that registers around its host fails the switch', () {
    // Mutation: compare the loops' phases as sets of names without the
    // step phases' systems — or compare against the loop with the plugin
    // on. Either way the phase left behind goes unnoticed.
    final world = _World();
    final root = _Root();
    final outcomes = checkPluginConformance(
      () => _Leaky(root),
      harness: world.harness(setUp: (loop) => root.loop = loop),
    );
    final switched = _only(outcomes, 'plugin.switch');
    expect(switched.passed, isFalse);
    expect(switched.says, contains('left behind'));
    expect(switched.says, contains('leaked'));
  });

  test('a plugin that declares a backend passes there and is switched off '
      'elsewhere', () {
    // Mutation: build every backend's loop with no backend at all. The
    // plugin is then on everywhere, and the undeclared outcome fails.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Good(world, backends: const <BackendId>{BackendId.cpu}),
      harness: world.harness(),
    );
    final backends = outcomes
        .where((o) => o.check == 'plugin.backends')
        .toList();
    expect(backends.map((o) => o.backend), <String?>['cpu', 'webgl']);
    expect(backends.first.passed, isTrue, reason: '${backends.first}');
    expect(backends.last.passed, isTrue, reason: '${backends.last}');
    expect(backends.last.says, contains('switched off'));
  });

  test('no budget is declined, and a declined check keeps the badge', () {
    // Mutation: report a missing budget as passed. The plugin would then
    // earn the badge without having promised anything.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Good(world, budget: null),
      harness: world.harness(),
    );
    final budget = _only(outcomes, 'plugin.budget');
    expect(budget.declined, isTrue);
    expect(budget.says, contains('declares no budget'));
    expect(earnsBadge(outcomes), isFalse);
  });

  test('a step publishing more events than the budget allows fails it', () {
    // Mutation: count the events of the last step only. Every step here
    // publishes three, so the last one is enough to catch it — set
    // eventsPerStep to grow with the step and it is not.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Good(
        world,
        budget: const <String, Object?>{'eventsPerStep': 2},
        eventsPerStep: 3,
      ),
      harness: world.harness(),
    );
    final budget = _only(outcomes, 'plugin.budget');
    expect(budget.passed, isFalse);
    expect(budget.says, contains('published 3 events'));
  });

  test('a malformed budget fails the manifest rather than throwing', () {
    // Mutation: read the budget with casts. A string where a number goes
    // then throws out of the suite instead of failing one check.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Good(
        world,
        budget: const <String, Object?>{'stepMicroseconds': 'fast'},
      ),
      harness: world.harness(),
    );
    expect(_only(outcomes, 'plugin.manifest').passed, isFalse);
    expect(
      _only(outcomes, 'plugin.manifest').says,
      contains('stepMicroseconds'),
    );
    expect(_only(outcomes, 'plugin.budget').passed, isFalse);
  });

  test('without a world, determinism compares events and is declined', () {
    // Mutation: pass determinism outright when no world is given. A plugin
    // could then earn the badge with nothing ever compared but its events.
    final outcomes = checkPluginConformance(
      () => _Good(_World()),
      harness: const PluginHarness(steps: 20),
    );
    final determinism = _only(outcomes, 'plugin.determinism');
    expect(determinism.declined, isTrue);
    expect(determinism.says, contains('world was not compared'));
    expect(earnsBadge(outcomes), isFalse);
  });

  group('as tests', () {
    final world = _World();
    runPluginConformance(() => _Good(world), harness: world.harness());
  });

  test('the tests wrote the report, with the badge earnsBadge gives', () {
    // Mutation: drop the `tearDownAll` that writes it, and `plugin.report`
    // and the catalogue have nothing to read but a pubspec's own word.
    final file = File('flutter3d_conformance.conformance.json');
    addTearDown(() {
      if (file.existsSync()) file.deleteSync();
    });
    expect(file.existsSync(), isTrue);
    final report = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    expect(report['format'], conformanceReportFormat.id);
    expect(report['version'], conformanceReportFormat.version);
    expect(report['suite'], conformanceSuiteVersion);
    final world = _World();
    final judged = badgeFor(
      checkPluginConformance(() => _Good(world), harness: world.harness()),
    );
    expect(report['badge'], judged);
    expect(<String>{
      for (final outcome in report['outcomes']! as List<Object?>)
        (outcome! as Map<String, Object?>)['check']! as String,
    }, pluginCheckNames.toSet());
  });

  test('a plugin that brings a cited substance passes materials, and '
      'takes it away when switched off', () {
    // Mutation: drop the disable-and-look from the check. It still passes
    // here, and a plugin adding to the catalogue behind its host's back
    // would too.
    final outcomes = checkPluginConformance(() => _Substances(_jam()));
    final materials = _only(outcomes, 'plugin.materials');
    expect(materials.passed, isTrue, reason: materials.says);
    expect(materials.says, contains('1 physical material'));
  });

  test('a substance with no source fails materials, naming its group', () {
    // Mutation: take the empty-source sentence out of materialProblemsOf.
    // The catalogue accepts an empty string, so nothing else catches it.
    final outcomes = checkPluginConformance(
      () => _Substances(_jam(source: ' ')),
    );
    final materials = _only(outcomes, 'plugin.materials');
    expect(materials.passed, isFalse);
    expect(materials.says, contains('names no source'));
    expect(earnsBadge(outcomes), isFalse);
  });

  test('a substance in the wrong unit is refused at install', () {
    // Grams per cubic centimetre: the catalogue refuses it, so the plugin
    // does not install, and both checks that build it say so.
    final outcomes = checkPluginConformance(
      () => _Substances(
        const PhysicalMaterial(
          id: 'orchard.plumJam',
          name: 'plum jam',
          phase: MaterialPhase.liquid,
          mechanical: MechanicalProperties(
            density: ConstantLaw(1.3e-4),
            source: 'g/cm³',
          ),
          fluid: FluidProperties(viscosity: ConstantLaw(30.0), source: 'notes'),
        ),
      ),
    );
    expect(_only(outcomes, 'plugin.materials').passed, isFalse);
    expect(_only(outcomes, 'plugin.materials').says, contains('not plausible'));
    expect(_only(outcomes, 'plugin.manifest').passed, isFalse);
  });

  test('a system named outside the plugin\'s namespace fails names', () {
    // Mutation: compare the names with the plugin against themselves rather
    // than against the loop without it, and nothing is ever outside.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _Unspaced(world),
      harness: world.harness(),
    );
    final names = _only(outcomes, 'plugin.names');
    expect(names.passed, isFalse);
    expect(names.says, contains('the system "count"'));
    expect(names.says, contains('"unspaced.<name>"'));
  });

  test('an event an engine package declares on a plugin\'s install is the '
      'engine\'s, not the plugin\'s', () {
    // Mutation: compare every declaration on the bus, whoever made it. The
    // runtime's own event, declared the first time a plugin's Wasm system
    // is installed and kept for the engine, fails a correct plugin's names
    // and switch.
    final world = _World();
    final outcomes = checkPluginConformance(
      () => _NeedsEngineEvent(world),
      harness: world.harness(),
    );
    expect(_only(outcomes, 'plugin.names').passed, isTrue);
    expect(_only(outcomes, 'plugin.switch').passed, isTrue);
  });

  group('a plugin that draws', () {
    test('is found placing its nodes, and its badge then needs the render '
        'checks on cpu', () {
      // Mutation: leave `requires` empty on `plugin.render`. A plugin whose
      // pass never ran would earn the badge on the loop's checks alone.
      final world = _World();
      PluginHarness harness() => PluginHarness(
        steps: 20,
        registries: (backend) => <PluginRegistry>[_Steps()],
        setUp: world.harness().setUp,
      );
      final outcomes = checkPluginConformance(
        () => _Drawing(world),
        harness: harness(),
      );
      final render = _only(outcomes, 'plugin.render');
      expect(render.passed, isTrue);
      expect(render.requires, <String>['render.nodes']);
      expect(render.says, contains('drawing.glow'));
      expect(earnsBadge(outcomes), isFalse);

      const nodes = PluginCheckOutcome(
        check: 'render.nodes',
        backend: 'cpu',
        passed: true,
        says: 'ran',
      );
      expect(earnsBadge(<PluginCheckOutcome>[...outcomes, nodes]), isTrue);
      // Declined on the fake does not take it; a failure anywhere does.
      expect(
        earnsBadge(<PluginCheckOutcome>[
          ...outcomes,
          nodes,
          const PluginCheckOutcome(
            check: 'render.litModel',
            backend: 'fake',
            passed: false,
            declined: true,
            says: 'no picture',
          ),
        ]),
        isTrue,
      );
      expect(
        earnsBadge(<PluginCheckOutcome>[
          ...outcomes,
          nodes,
          const PluginCheckOutcome(
            check: 'render.decal',
            backend: 'webgl',
            passed: false,
            says: 'painted nothing',
          ),
        ]),
        isFalse,
      );
      // The required check on another backend only is not the one asked.
      expect(
        earnsBadge(<PluginCheckOutcome>[
          ...outcomes,
          const PluginCheckOutcome(
            check: 'render.nodes',
            backend: 'fake',
            passed: true,
            says: 'ran',
          ),
        ]),
        isFalse,
      );
    });

    test('a plugin that places no node needs no render check', () {
      // Mutation: require the render checks of every plugin. One that only
      // steps the simulation could never earn the badge.
      final world = _World();
      final outcomes = checkPluginConformance(
        () => _Good(world),
        harness: PluginHarness(
          steps: 20,
          registries: (backend) => <PluginRegistry>[_Steps()],
          setUp: world.harness().setUp,
        ),
      );
      expect(_only(outcomes, 'plugin.render').requires, isEmpty);
      expect(earnsBadge(outcomes), isTrue);
    });

    test('the report writes what an outcome requires, and reads it back', () {
      // Mutation: leave `requires` out of the report. The judge reading a
      // merged report would give the badge without the render checks.
      const outcome = PluginCheckOutcome(
        check: 'plugin.render',
        backend: 'cpu',
        passed: true,
        says: 'it places nodes',
        requires: <String>['render.nodes'],
      );
      final written = conformanceReport('drawing', const <PluginCheckOutcome>[
        outcome,
      ]);
      final read = PluginCheckOutcome.fromJson(
        jsonDecode(jsonEncode((written['outcomes']! as List<Object?>).single)),
      );
      expect(read.requires, <String>['render.nodes']);
      expect(read.backend, 'cpu');
      expect(read.check, 'plugin.render');
    });

    test('a plugin whose overlay throws fails lifecycle, naming the system, '
        'though every other check passes', () {
      // Mutation: drop `plugin.lifecycle` from `pluginChecks`, or listen for
      // nothing in it. A frame-phase system that throws is quarantined and
      // stops no loop, so no other check fails and the plugin keeps its
      // badge.
      final world = _World();
      final outcomes = checkPluginConformance(
        () => _Overlay(world),
        harness: world.harness(),
      );
      final lifecycle = _only(outcomes, 'plugin.lifecycle');
      expect(lifecycle.passed, isFalse);
      expect(lifecycle.says, contains('system "good.overlay"'));
      expect(lifecycle.says, contains('quarantined'));
      expect(outcomes.where((o) => !o.passed).map((o) => o.check), <String>[
        'plugin.lifecycle',
      ]);
      expect(earnsBadge(outcomes), isFalse);
    });

    test('an entry that is not an outcome is refused, saying so', () {
      // Mutation: answer null again. A reader that cannot read an entry
      // throws, and the merge is what leaves such an entry out.
      expect(
        () => PluginCheckOutcome.fromJson(<String, Object?>{'check': 1}),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('not a check outcome'),
          ),
        ),
      );
    });
  });
}

/// A renderer's steps as far as the contract sees them: the names of the
/// nodes placed through it.
final class _Steps extends RenderStepRegistry {
  _Steps();

  final List<String> placed = <String>[];

  @override
  List<String> get nodeNames => List<String>.unmodifiable(placed);

  @override
  RenderStepRegistry forPlugin(PluginScope scope) => _ScopedSteps(this, scope);
}

final class _ScopedSteps extends RenderStepRegistry {
  _ScopedSteps(this.root, this.scope);

  final _Steps root;
  final PluginScope scope;

  /// Places [name], withdrawn with the plugin.
  void place(String name) {
    root.placed.add(name);
    scope.track(Registration(() => root.placed.remove(name)));
  }

  @override
  List<String> get nodeNames => root.nodeNames;

  @override
  RenderStepRegistry forPlugin(PluginScope scope) => root.forPlugin(scope);
}

/// `_Good`, and a node in the frame.
final class _Drawing extends _Good {
  _Drawing(super.world);

  @override
  String get id => 'drawing';

  @override
  void install(PluginHost host) {
    super.install(host);
    (host.registry<RenderStepRegistry>() as _ScopedSteps).place('drawing.glow');
  }
}

/// Counts as `_Good` does, under a system name with no namespace.
final class _Unspaced extends Flutter3dPlugin {
  _Unspaced(this.world);

  final _World world;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'unspaced', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) {
    host.loop.addSystem('count', LoopPhase.rules, (_) => world.values[0]++);
  }
}
