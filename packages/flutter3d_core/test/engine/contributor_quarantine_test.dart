/// A pass contributor that throws is quarantined, named, and the frame goes
/// on without it; the other contributors keep drawing.
///
///     dart test test/engine/contributor_quarantine_test.dart
///
/// Mutation: call `plugin.encode` directly in the scene pass instead of
/// through `ContributorRegistry.ask` and the first test loses the frame to
/// the throw; drop the quarantine check at the top of `ask` and the broken
/// contributor is asked, and throws, every frame; leave the failure in
/// place on `remove` and the last test finds it never draws again.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_core/src/engine/render/contributor_registry.dart'
    show ContributorRegistry;
import 'package:flutter3d_hardware/testing.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show
        Flutter3dPlugin,
        PluginApiVersion,
        PluginFaultKind,
        PluginFaulted,
        PluginHost,
        PluginManifest,
        PluginRegistry,
        PluginTouches;
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';

/// Counts what it is asked and, while [throwsIn] names a member, throws
/// there.
final class _Counting extends PassContributor {
  _Counting(this._name, {this.throwsIn});

  final String _name;
  String? throwsIn;
  int encoded = 0;
  int asked = 0;

  @override
  String get contributorName => _name;

  @override
  bool get isActive {
    asked++;
    if (throwsIn == 'isActive') throw StateError('$_name: active broke');
    return true;
  }

  @override
  void encode(ContributorFrame frame) {
    encoded++;
    if (throwsIn == 'encode') throw StateError('$_name: encode broke');
  }
}

final class _Splats extends Flutter3dPlugin {
  _Splats(this.contributor);

  final PassContributor contributor;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) =>
      host.registry<RendererSteps>().addContributor(contributor);
}

final class _Stage {
  _Stage() {
    scene
      ..add(
        MeshNode(
          DeviceMesh.upload(device, CuboidShape().build()),
          RenderMaterial(),
        ),
      )
      ..add(camera);
  }

  final device = FakeBackend();
  late final renderer = Renderer.create(device: device);
  final scene = Scene();
  final camera = CameraNode()..setPosition(0.0, 0.0, 3.0);

  FrameResult draw() => renderer.render(
    width: 32,
    height: 24,
    scene: scene,
    views: <CameraView>[CameraView(camera: camera)],
  );
}

void main() {
  test('a plugin\'s contributor that throws in encode is quarantined, its '
      'plugin named, and the frame and the other contributors go on', () {
    final it = _Stage();
    final broken = _Counting('acme.splats', throwsIn: 'encode');
    final fine = _Counting('app.grid');
    final heard = <PluginFaulted>[];
    it.renderer.renderSteps.onFault(heard.add);
    PluginTestHost(
      registries: <PluginRegistry>[it.renderer.renderSteps],
    ).install(<Flutter3dPlugin>[_Splats(broken)]);
    it.renderer.renderSteps.addContributor(fine);

    final first = it.draw();
    expect(broken.encoded, 1);
    expect(fine.encoded, 1, reason: 'the next contributor still drew');
    expect(first.passes.map((pass) => pass.name), contains('composite'));
    final failure = first.contributorFailures.single;
    expect(failure.contributor, 'acme.splats');
    expect(failure.member, 'encode');
    expect(failure.plugin, 'acme');
    expect(failure.owner, 'plugin "acme"');
    expect(failure.error, isA<StateError>());
    final fault = heard.single;
    expect(fault.kind, PluginFaultKind.contributor);
    expect(fault.subject, 'acme.splats');
    expect(fault.plugin, 'acme');
    expect(fault.quarantined, isTrue);

    // Told once; from the next frame on it is not asked at all.
    final second = it.draw();
    expect(second.contributorFailures, isEmpty);
    expect(heard, hasLength(1));
    expect(broken.encoded, 1);
    expect(fine.encoded, 2);
    expect(
      it.renderer.renderSteps.contributors,
      contains(broken),
      reason: 'quarantined, not unregistered: its owner still holds it',
    );
  });

  test('a contributor that throws in isActive is quarantined the same way, '
      'and adding it again lets it draw', () {
    final it = _Stage();
    final broken = _Counting('app.fog', throwsIn: 'isActive');
    final added = it.renderer.renderSteps.addContributor(broken);

    final failure = it.draw().contributorFailures.single;
    expect(failure.member, 'isActive');
    expect(failure.owner, 'the application');
    expect(failure.plugin, isNull);
    expect(broken.encoded, 0);
    final asked = broken.asked;
    it.draw();
    expect(broken.asked, asked, reason: 'a quarantined one is not asked');

    broken.throwsIn = null;
    added.cancel();
    it.renderer.renderSteps.addContributor(broken);
    expect(it.draw().contributorFailures, isEmpty);
    expect(broken.encoded, 1);
  });

  test('the registry asks through ask and quarantines on the first throw', () {
    final failures = <ContributorFailure>[];
    final registry = ContributorRegistry(onQuarantine: failures.add);
    final one = registry.add(_Counting('one'), pluginId: 'p', owner: 'P');
    expect(registry.ask(one, 'hitTest', () => 7), 7);
    expect(
      registry.ask<int>(one, 'hitTest', () => throw StateError('x')),
      isNull,
    );
    expect(registry.isQuarantined(one), isTrue);
    expect(registry.failureOf(one)!.member, 'hitTest');
    expect(registry.ask(one, 'hitTest', () => 7), isNull);
    expect(registry.active, isEmpty);
    expect(failures.single.plugin, 'p');
    expect(registry.takeFailures().single.owner, 'P');
    expect(registry.takeFailures(), isEmpty);
  });
}
