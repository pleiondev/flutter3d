/// An element from outside the engine, brought by its own plugin: a frost
/// that reacts to heat. It installs under its package's namespace, with
/// its phase, its switch and its event in that namespace, and gets none of
/// the engine's rights.
///
///     dart test test/outside_element_test.dart
library;

import 'package:flutter3d_elements/flutter3d_elements.dart';
import 'package:flutter3d_physics_native/flutter3d_physics_native.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// Freezes a body when it is cold enough, and says so: the reaction an
/// outside author adds to the elements.
final class _Frost extends ElementHook {
  _Frost(this.body);

  final NativeBody body;
  static const NativeEventKind frozen = NativeEventKind.plugin(
    0x10001,
    'acme_frost.frozen',
  );

  @override
  String get id => 'frost';

  @override
  List<NativeEventKind> get eventKinds => const <NativeEventKind>[frozen];

  @override
  void step(ElementStep step) {
    step.fields.setTemperature(ElementBody.of(body), 250.0);
    step.publish(frozen, ElementBody.of(body));
  }
}

final class _Context extends LoopContext {
  _Context(this.phase);

  @override
  final LoopPhase phase;
  final List<BusEvent> sent = <BusEvent>[];

  @override
  int get step => 3;

  @override
  double get dt => 1 / 60;

  @override
  double get realDt => 0.0;

  @override
  double get alpha => 0.0;

  @override
  bool get isResimulated => false;

  @override
  void publish(BusEvent event) => sent.add(event);
}

void main() {
  test('an outside element installs under its own namespace, with no engine '
      'rights', () {
    final world = NativeWorld();
    addTearDown(world.dispose);
    final body = world.addBody(position: Vector3.zero());
    final plugin = ElementPlugin(
      _Frost(body),
      id: 'acme_frost',
      world: () => world,
    );
    // Mutation: file it under `flutter3d_elements.` again — an outside
    // element gets the engine's right to bare names in every registry.
    expect(plugin.manifest.id, 'acme_frost');
    expect(plugin.manifest.isEngine, isFalse);
    expect(plugin.manifest.idProblem, isNull);

    final switches = ElementSwitches();
    final kinds = ElementEventKinds();
    // Mutation: name the phase `elements.frost` or the switch `frost` —
    // the install is refused, since both are outside `acme_frost.`.
    final loop = (PluginTestHost(
      registries: <PluginRegistry>[switches, kinds],
    )..install(<Flutter3dPlugin>[plugin])).loop;
    expect(
      loop.phases.map((added) => added.phase.name),
      <String>['acme_frost.frost'],
    );
    expect(loop.systems.keys, <String>['acme_frost.frost.step']);
    expect(switches['acme_frost.frost'], isNotNull);
    expect(kinds.named('acme_frost.frozen'), _Frost.frozen);

    // What the view half is handed answers to the same switch.
    expect(plugin.element.id, 'acme_frost.frost');
    expect(plugin.element.switchedBy.id, 'acme_frost.frost');
    expect(plugin.element.phase.name, 'acme_frost.frost');

    final context = _Context(loop.phases.single.phase);
    loop.systems['acme_frost.frost.step']!.system(context);
    final event = context.sent.single as ElementEvent;
    expect(event.kind, _Frost.frozen);
    expect(event.body, body);
  });

  test('a hook that names itself in the namespace keeps its names', () {
    final world = NativeWorld();
    addTearDown(world.dispose);
    final plugin = ElementPlugin(
      _Named(),
      id: 'acme_frost.rime',
      world: () => world,
    );
    // Mutation: qualify every id — `acme_frost.acme_frost.rime`.
    expect(plugin.element.id, 'acme_frost.rime');
    expect(plugin.element.phase.name, 'acme_frost.rime');
    expect(plugin.element.switchedBy.onByDefault, isFalse);
  });

  test('an element plugin may not take the engine\'s namespace', () {
    final world = NativeWorld();
    addTearDown(world.dispose);
    final body = world.addBody(position: Vector3.zero());
    // Mutation: drop the check — an outside element claims the engine's
    // rights by naming itself after one of its packages.
    for (final id in <String>['flutter3d_elements', 'flutter3d_effects.x']) {
      expect(
        () => ElementPlugin(_Frost(body), id: id, world: () => world),
        throwsA(isA<ArgumentError>()),
        reason: id,
      );
    }
  });
}

final class _Named extends ElementHook {
  @override
  String get id => 'acme_frost.rime';

  @override
  ElementSwitch get switchedBy => ElementSwitch(id, onByDefault: false);
}
