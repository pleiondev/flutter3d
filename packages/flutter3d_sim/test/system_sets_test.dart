/// Run conditions and system sets: `SystemSettings.runIf` and `inSet`, and
/// `configureSet` with a `SystemSetSettings` — a set's order reaching each
/// member in its phase, its condition asked beside the member's own, and
/// the unordered-pair check reading both.
///
///     dart test test/system_sets_test.dart
///
/// Mutation: drop `runsIn` from `_runStepPhases` and the first test's
/// system runs every step; drop the set conditions from `_readSets` and the
/// second runs the AI while paused; read `s.after` instead of
/// `s.orderedAfter` in `_order` and the third finds registration order; do
/// the same in the `SystemAccess` and the fourth names a pair; drop
/// `reaches` and the fifth lets a view plugin reorder the step.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

/// A plugin that only touches the view, configuring [set].
final class _ViewSet extends Flutter3dPlugin {
  const _ViewSet(this.set, this.settings);

  final String set;
  final SystemSetSettings settings;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) => host.loop.configureSet(set, settings);
}

void main() {
  test('a system runs only on the steps its condition lets it', () {
    final loop = EngineLoop(input: InputState());
    final ran = <int>[];
    loop.addSystem(
      'every_other',
      LoopPhase.rules,
      (c) => ran.add(c.step),
      settings: SystemSettings(runIf: (c) => c.step.isEven),
    );
    loop.runSteps(4);
    expect(ran, <int>[0, 2]);
  });

  test("a set's condition holds back every member, in either kind of "
      'phase, beside its own', () {
    final loop = EngineLoop(input: InputState());
    var paused = true;
    final ran = <String>[];
    loop
      ..addSystem(
        'think',
        LoopPhase.rules,
        (_) => ran.add('think'),
        settings: const SystemSettings(inSet: <String>['ai']),
      )
      ..addSystem(
        'show_thought',
        LoopPhase.ui,
        (_) => ran.add('show_thought'),
        settings: const SystemSettings(inSet: <String>['ai']),
      )
      ..addSystem(
        'own_no',
        LoopPhase.rules,
        (_) => ran.add('own_no'),
        settings: SystemSettings(
          inSet: const <String>['ai'],
          runIf: (_) => false,
        ),
      )
      ..configureSet('ai', SystemSetSettings(runIf: (_) => !paused));
    loop
      ..runSteps(1)
      ..frame(0.0);
    expect(ran, isEmpty);
    paused = false;
    loop
      ..runSteps(1)
      ..frame(0.0);
    expect(ran, <String>['think', 'show_thought']);
    expect(loop.setSettings('ai')!.runIf, isNotNull);
  });

  test("a set's order reaches each member, and a system orders against a "
      'set by its name', () {
    final loop = EngineLoop(input: InputState());
    void nothing(LoopContext _) {}
    loop
      ..addSystem(
        'steer',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(inSet: <String>['ai']),
      )
      ..addSystem(
        'plan',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(inSet: <String>['ai']),
      )
      ..addSystem('sense', LoopPhase.rules, nothing)
      ..addSystem(
        'score',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(before: <String>['ai']),
      );
    expect(loop.systemsIn(LoopPhase.rules), <String>[
      'score',
      'steer',
      'plan',
      'sense',
    ]);
    final configured = loop.configureSet(
      'ai',
      const SystemSetSettings(after: <String>['sense']),
    );
    // Sense, which the set waits for, is as urgent as the set's first
    // member, and was registered before score.
    expect(loop.systemsIn(LoopPhase.rules), <String>[
      'sense',
      'score',
      'steer',
      'plan',
    ]);
    configured.cancel();
    expect(loop.systemsIn(LoopPhase.rules).first, 'score');
    expect(loop.systemsIn(LoopPhase.rules)[1], 'steer');
  });

  test('two systems a set orders are no unordered pair', () {
    final loop = EngineLoop(input: InputState());
    void nothing(LoopContext _) {}
    loop
      ..addSystem(
        'move',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(
          writes: <String>['app.pose'],
          inSet: <String>['app.motion'],
        ),
      )
      ..addSystem(
        'land',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(writes: <String>['app.pose']),
      );
    expect(loop.unorderedAccess(), hasLength(1));
    loop.configureSet(
      'app.motion',
      const SystemSetSettings(before: <String>['land']),
    );
    expect(loop.unorderedAccess(), isEmpty);
    loop.runSteps(1);
  });

  test("a plugin that touches only the view orders a set's frame members, "
      'never its step members', () {
    final loop = EngineLoop(
      input: InputState(),
      plugins: const <Flutter3dPlugin>[
        _ViewSet(
          'acme.late',
          SystemSetSettings(after: <String>['first_frame', 'first_step']),
        ),
      ],
    );
    void nothing(LoopContext _) {}
    loop
      ..addSystem(
        'step_member',
        LoopPhase.rules,
        nothing,
        settings: const SystemSettings(inSet: <String>['acme.late']),
      )
      ..addSystem('first_step', LoopPhase.rules, nothing)
      ..addSystem(
        'frame_member',
        LoopPhase.ui,
        nothing,
        settings: const SystemSettings(inSet: <String>['acme.late']),
      )
      ..addSystem('first_frame', LoopPhase.ui, nothing)
      ..runSteps(1);
    expect(loop.systemsIn(LoopPhase.rules), <String>[
      'step_member',
      'first_step',
    ]);
    expect(loop.systemsIn(LoopPhase.ui), <String>[
      'first_frame',
      'frame_member',
    ]);
  });

  test('a set is configured once, and a plugin names its own', () {
    final loop = EngineLoop(input: InputState());
    loop.configureSet('ai', const SystemSetSettings());
    expect(
      () => loop.configureSet('ai', const SystemSetSettings()),
      throwsA(isA<NameTakenException>()),
    );
    final outside = EngineLoop(
      input: InputState(),
      plugins: const <Flutter3dPlugin>[
        _ViewSet('elsewhere.set', SystemSetSettings()),
      ],
    );
    expect(outside.plugins.isEnabled('acme'), isFalse);
  });
}
