/// The plugin host a test installs a plugin into, without the engine's loop
/// or bus: what it writes down, and what it refuses as the engine does.
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_testing/flutter3d_testing.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Gust extends BusEvent {
  const _Gust(this.strength);

  final double strength;

  @override
  String get name => 'acme_wind.gust';
}

/// A plugin that adds a phase, a system, an event, a subscription and a
/// component, all under its namespace unless told otherwise.
final class _Wind extends Flutter3dPlugin {
  _Wind({this.system = 'acme_wind.blow', this.heard});

  final String system;
  final List<double>? heard;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'acme_wind', apiVersion: PluginApiVersion(1, 0));

  @override
  void install(PluginHost host) {
    const phase = LoopPhase.step('acme_wind.weather');
    host.loop
      ..addPhase(phase, after: const <String>['physics'])
      ..addSystem(
        system,
        phase,
        (LoopContext context) => context.publish(const _Gust(2.0)),
        settings: const SystemSettings(
          reads: <String>['acme_wind.sail'],
          writes: <String>['acme_wind.sail'],
        ),
      );
    host.events
      ..declare<_Gust>('acme_wind.gust', channel: BusChannel.frame)
      ..onFrame<_Gust>(
        'acme_wind.ears',
        (Delivered<_Gust> delivered) => heard?.add(delivered.event.strength),
      );
    host.registry<ComponentRegistry>().add(
      ComponentCodec<double>.of(
        id: 'acme_wind.sail',
        encode: (double area) => area,
        decode: (ComponentDecodeContext context) =>
            (context.data! as num).toDouble(),
      ),
    );
  }
}

void main() {
  test('a plugin installed writes down what it registered, and whose', () {
    final heard = <double>[];
    final host = PluginTestHost()
      ..install(<Flutter3dPlugin>[_Wind(heard: heard)]);

    // Mutation: file a system without its declaration — `reads` comes back
    // empty, and a plugin's determinism can no longer be read off the fake.
    final system = host.loop.systems['acme_wind.blow']!;
    expect(system.phase, const LoopPhase.step('acme_wind.weather'));
    expect(system.reads, <String>['acme_wind.sail']);
    expect(system.writes, <String>['acme_wind.sail']);
    expect(system.owner, 'acme_wind');
    expect(host.loop.phases.single.after, <String>['physics']);
    expect(host.events.declared.single.name, 'acme_wind.gust');
    expect(host.events.declared.single.declaredBy, 'acme_wind');
    expect(host.components.registered.single.id, 'acme_wind.sail');
    expect(host.components.codecOf<double>(), isNotNull);

    // Mutation: deliver to every subscriber whatever its type — the ears
    // hear a step's event they never asked for.
    host.events
      ..show(const _Gust(3.0))
      ..show(_Other());
    expect(heard, <double>[3.0]);
    // Mutation: deliver a step's event to the frame's subscribers too —
    // the ears, on the frame channel, hear what was only stepped.
    host.events.deliverStep(const _Gust(4.0), step: 5);
    expect(heard, <double>[3.0]);
  });

  test('switched off at a boundary, a plugin takes back everything', () {
    final host = PluginTestHost();
    final manager = host.install(<Flutter3dPlugin>[_Wind()]);
    // Mutation: hand the plugin's view the unscoped fake — nothing is
    // tracked, and the system outlives the plugin.
    manager
      ..disable('acme_wind')
      ..applyPending(1);
    expect(host.loop.systems, isEmpty);
    expect(host.loop.phases, isEmpty);
    expect(host.events.subscriptions, isEmpty);
    expect(host.events.declared, isEmpty);
    expect(host.components.registered, isEmpty);
  });

  test('it refuses a name outside the namespace and a name taken', () {
    // Mutation: drop the namespace check from the plugin's view of the
    // loop — `blow` installs, where the engine's loop refuses it.
    final refused = PluginTestHost().install(<Flutter3dPlugin>[
      _Wind(system: 'blow'),
    ]);
    expect(refused.statuses.single.error, isA<PluginException>());
    final loop = TestLoop();
    loop.addSystem('wind', LoopPhase.rules, (_) {});
    expect(
      () => loop.addSystem('wind', LoopPhase.rules, (_) {}),
      throwsA(isA<NameTakenException>()),
    );
  });
}

final class _Other extends BusEvent {
  @override
  String get name => 'acme_wind.other';
}
