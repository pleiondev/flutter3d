/// A system that throws: quarantined in a frame phase while the rest of the
/// frame goes on, failing the step loudly in a step phase, and reported as
/// a `PluginFaulted` on the frame channel either way — with a renderer's
/// quarantined node, heard through `PluginFaultSource`, beside them.
///
///     dart test test/system_faults_test.dart
///
/// Mutation: drop the catch in `_runFrame` and the first test loses the
/// frame; drop `fault != null` there and the overlay throws every frame;
/// drop `_abortStep` from `_stepFailed` and the second test's later event
/// lands on a step that never ended; drop `_hearFaults` and the third hears
/// nothing.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

final class _Overlay extends Flutter3dPlugin {
  _Overlay();

  int ran = 0;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {
    host.loop.addSystem('acme.overlay', LoopPhase.ui, (_) {
      ran++;
      throw StateError('the overlay broke');
    });
  }
}

/// A registry that reports a fault when told to, as a renderer's render
/// steps do when a node is quarantined.
final class _Faulty extends PluginRegistry with PluginFaultSource {
  final List<void Function(PluginFaulted fault)> _listeners =
      <void Function(PluginFaulted fault)>[];

  void fault(PluginFaulted fault) {
    for (final listener in List.of(_listeners)) {
      listener(fault);
    }
  }

  @override
  Registration onFault(void Function(PluginFaulted fault) listener) {
    _listeners.add(listener);
    return Registration(() => _listeners.remove(listener));
  }

  @override
  PluginRegistry forPlugin(PluginScope scope) => this;
}

void main() {
  test('a frame-phase system that throws is quarantined, its plugin named, '
      'and the frame goes on', () {
    final overlay = _Overlay();
    final loop = EngineLoop(
      input: InputState(),
      plugins: <Flutter3dPlugin>[overlay],
    );
    var after = 0;
    loop.addSystem('camera_follow', LoopPhase.ui, (_) => after++);
    final heard = <PluginFaulted>[];
    loop.events.onFrame<PluginFaulted>('test', (d) => heard.add(d.event));
    // A plugin is switched in at a step boundary.
    loop.runSteps(1);

    loop.frame(0.0);
    expect(overlay.ran, 1);
    expect(after, 1, reason: 'the systems after it in the frame still ran');
    final fault = loop.quarantinedSystems.single;
    expect(fault.subject, 'acme.overlay');
    expect(fault.plugin, 'acme');
    expect(fault.kind, PluginFaultKind.system);
    expect(fault.quarantined, isTrue);
    expect(fault.error, isA<StateError>());

    loop.frame(0.0);
    expect(overlay.ran, 1, reason: 'left out of the frames after');
    expect(after, 2);
    expect(heard, <PluginFaulted>[fault]);

    // Switched off and on, it runs again.
    loop.plugins.disable('acme');
    loop.plugins.enable('acme');
    loop
      ..runSteps(1)
      ..frame(0.0);
    expect(overlay.ran, 2);
  });

  test('a step-phase system that throws fails the step loudly, and the loop '
      'is left at a boundary', () {
    final loop = EngineLoop(input: InputState());
    var broken = true;
    loop.addSystem('rules', LoopPhase.rules, (_) {
      if (broken) throw StateError('the rule broke');
    });
    final heard = <PluginFaulted>[];
    loop.events.onFrame<PluginFaulted>('test', (d) => heard.add(d.event));

    expect(() => loop.runSteps(1), throwsA(isA<StateError>()));
    expect(loop.step, 0, reason: 'the step did not end');
    expect(loop.quarantinedSystems, isEmpty);

    // What is published now is not filed under the step that threw: it
    // reaches a frame subscriber at the next frame.
    final lost = <TimeLost>[];
    loop.events.onFrame<TimeLost>('test', (d) => lost.add(d.event));
    loop.events.publish(
      const TimeLost(seconds: 1, steps: 0, reason: TimeLostReason.longFrame),
    );
    broken = false;
    loop.frame(0.0);
    expect(lost, hasLength(1));
    final fault = heard.single;
    expect(fault.subject, 'rules');
    expect(fault.plugin, isNull);
    expect(fault.quarantined, isFalse);

    loop.runSteps(1);
    expect(loop.step, 1, reason: 'the system runs on the next step');
  });

  test('a fault a registry reports reaches the frame channel', () {
    final faulty = _Faulty();
    final loop = EngineLoop(
      input: InputState(),
      registries: <PluginRegistry>[faulty],
    );
    final heard = <PluginFaulted>[];
    loop.events.onFrame<PluginFaulted>('test', (d) => heard.add(d.event));
    final fault = PluginFaulted(
      plugin: 'acme',
      subject: 'acme.glow',
      kind: PluginFaultKind.node,
      error: StateError('the glow broke'),
    );
    faulty.fault(fault);
    loop.frame(0.0);
    expect(heard, <PluginFaulted>[fault]);
  });
}
