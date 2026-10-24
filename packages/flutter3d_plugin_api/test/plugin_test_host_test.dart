/// The plugin host a test installs a plugin into, over the snapshot
/// registry a plugin's install asks for: the example API.md gives, run as
/// written.
///
///     dart test test/plugin_test_host_test.dart
///
/// Each test was written by breaking what it covers; the mutation is named.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';

// API.md "A plugin and its manifest", as written there.
final class Gust extends BusEvent {
  const Gust(this.strength);

  final double strength;

  @override
  String get name => 'wind.gust';

  @override
  void digestInto(EventDigestSink sink) => sink.add(strength);
}

final class WindPlugin extends Flutter3dPlugin {
  double _blown = 0.0;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'wind',
    apiVersion: PluginApiVersion(1, 0),
    simulationVersion: 1,
  );

  @override
  void install(PluginHost host) {
    host.events.declare<Gust>(
      'wind.gust',
      codec: EventCodec<Gust>.of(
        encode: (Gust gust) => gust.strength,
        decode: (EventDecodeContext context) =>
            Gust((context.data! as num).toDouble()),
      ),
    );
    host.loop.addSystem('wind.blow', LoopPhase.fields, (LoopContext step) {
      _blown += step.dt;
      if (_blown > 2.0) {
        _blown = 0.0;
        step.publish(const Gust(3.0));
      }
    });
    host.registry<SnapshotRegistry>().add(
      SnapshotPart.of(
        id: 'wind.blown',
        capture: () => _blown,
        restore: (SnapshotRestoreContext context) =>
            _blown = (context.data! as num).toDouble(),
      ),
    );
  }
}

void main() {
  test('the API.md example installs and registers its system', () {
    // Mutation: drop the snapshot fake from the host — the install throws
    // on `registry<SnapshotRegistry>()`, the plugin is left off and
    // `systems` is empty.
    final host = PluginTestHost();
    host.install([WindPlugin()]);
    expect(host.loop.systems.keys, contains('wind.blow'));
    expect(host.manager.isEnabled('wind'), isTrue);
    expect(host.snapshots.parts, <String>['wind.blown']);
  });

  test('a part captured is put back, versioned, and digested', () {
    final plugin = WindPlugin();
    final host = PluginTestHost()..install([plugin]);
    plugin._blown = 1.5;
    final state = host.snapshots.capture();
    final before = host.snapshots.digest();

    plugin._blown = 0.25;
    // Mutation: digest a constant — two different states agree.
    expect(host.snapshots.digest(), isNot(before));

    host.snapshots.restore(state);
    expect(plugin._blown, 1.5);
    expect(host.snapshots.digest(), before);
  });

  test('a snapshot holding none of the parts is refused', () {
    final host = PluginTestHost()..install([WindPlugin()]);
    // Mutation: skip the check — a restore that restored nothing passes.
    expect(
      () => host.snapshots.restore(<String, Object?>{'other': 1}),
      throwsStateError,
    );
  });

  test('a part outside the namespace, or taken, is refused as the engine '
      'does', () {
    final host = PluginTestHost();
    final outside = _Parts('wind', 'gale.blown');
    host.install([outside]);
    // Mutation: file the part without asking the manifest — the plugin
    // installs with a part outside its namespace.
    expect(host.manager.isEnabled('wind'), isFalse);
    expect(host.snapshots.parts, isEmpty);

    host.snapshots.add(
      SnapshotPart.of(id: 'taken', capture: () => 0, restore: (_) {}),
    );
    expect(
      () => host.snapshots.add(
        SnapshotPart.of(id: 'taken', capture: () => 1, restore: (_) {}),
      ),
      throwsA(isA<NameTakenException>()),
    );
  });

  test('switching a plugin off withdraws its part', () {
    final host = PluginTestHost()..install([WindPlugin()]);
    // Mutation: track nothing on the plugin's scope — the part outlives
    // the plugin.
    host.manager
      ..disable('wind')
      ..applyPending(1);
    expect(host.snapshots.parts, isEmpty);
  });

  test("the test loop writes down a system's condition and sets, and the "
      'sets configured', () {
    // Mutation: leave `runIf` and `inSet` out of the `TestSystem` the fake
    // writes, or `configureSet` out of `TestLoop` — the registry's default
    // throws an UnsupportedError and the plugin is left off.
    final host = PluginTestHost()..install([_Thinks()]);
    expect(host.manager.isEnabled('mind'), isTrue);
    final think = host.loop.systems['mind.think']!;
    expect(think.inSet, <String>['mind.ai']);
    expect(think.runIf, same(_Thinks.awake));
    final set = host.loop.sets['mind.ai']!;
    expect(set.owner, 'mind');
    expect(set.settings.after, <String>['mind.sense']);

    host.manager
      ..disable('mind')
      ..applyPending(1);
    expect(host.loop.sets, isEmpty);
  });

  test('a set is configured once, and a plugin configures its own', () {
    final host = PluginTestHost()..install([_Thinks()]);
    expect(
      () => host.loop.configureSet('mind.ai', const SystemSetSettings()),
      throwsA(isA<NameTakenException>()),
    );
    final strays = PluginTestHost()..install([_Strays()]);
    expect(strays.manager.isEnabled('strays'), isFalse);
    expect(strays.loop.sets, isEmpty);
  });

  test('settings are equal by their names and the very same condition', () {
    expect(
      const SystemSettings(inSet: <String>['a.b']),
      const SystemSettings(inSet: <String>['a.b']),
    );
    expect(
      const SystemSettings(runIf: _Thinks.awake),
      const SystemSettings(runIf: _Thinks.awake),
    );
    expect(
      SystemSettings(runIf: (_) => true),
      isNot(SystemSettings(runIf: (_) => true)),
    );
    expect(
      const SystemSetSettings(
        after: <String>['x'],
      ).copyWith(runIf: _Thinks.awake),
      const SystemSetSettings(after: <String>['x'], runIf: _Thinks.awake),
    );
  });
}

final class _Thinks extends Flutter3dPlugin {
  static bool awake(LoopContext context) => context.step > 0;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'mind', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) {
    host.loop
      ..addSystem(
        'mind.think',
        LoopPhase.rules,
        (_) {},
        settings: const SystemSettings(
          inSet: <String>['mind.ai'],
          runIf: awake,
        ),
      )
      ..configureSet(
        'mind.ai',
        const SystemSetSettings(after: <String>['mind.sense']),
      );
  }
}

/// Configures a set outside its namespace.
final class _Strays extends Flutter3dPlugin {
  @override
  PluginManifest get manifest =>
      PluginManifest(id: 'strays', apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) =>
      host.loop.configureSet('mind.other', const SystemSetSettings());
}

final class _Parts extends Flutter3dPlugin {
  _Parts(this.id, this.part);

  final String id;
  final String part;

  @override
  PluginManifest get manifest =>
      PluginManifest(id: id, apiVersion: PluginApiVersion.current);

  @override
  void install(PluginHost host) {
    host.registry<SnapshotRegistry>().add(
      SnapshotPart.of(id: part, capture: () => 0, restore: (_) {}),
    );
  }
}
