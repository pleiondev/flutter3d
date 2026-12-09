/// A node placed in a renderer hears that its device is drawing again after
/// a loss (`RenderNode.restored`): on the same device come back empty, and
/// on a new device a renderer made with `replacing:` took over, so a
/// borrowed renderer, whose plugins nobody installs again, leaves no node
/// holding spent handles.
///
///     dart test test/engine/node_restored_test.dart
///
/// Mutation: drop the `_restoreNodes` call from `Renderer.recoverFromLoss`
/// and the first test finds the node's texture spent; drop it from
/// `Renderer.create` and the second does; let a throw out of the loop in
/// `RendererSteps._restoreNodes` and the third loses the recovery; report
/// nothing from `_AnchoredNode.fail` and it hears no fault. Call `relinkShaders` from
/// `Renderer._forgetDeviceObjects` and the contributor test sees a relink
/// where a loss asked it to forget.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_hardware/flutter3d_hardware.dart';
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
        PluginTouches,
        RenderAnchor;
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:test/test.dart';

/// Holds a texture of its own, made on the device it draws on, as a
/// plugin's lookup table would be.
final class _Holds extends RenderNode {
  _Holds(GraphicsDevice device, {this.name = 'acme.holds'})
    : table = SolidColorTexture.white.upload(device);

  @override
  final String name;

  TextureHandle table;
  final List<RestoredContext> heard = <RestoredContext>[];
  bool throws = false;

  @override
  List<ResourceId> get reads => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  List<ResourceId> get writes => const <ResourceId>[FrameResourceIds.hdrColor];

  @override
  void execute(RenderFrame frame) => frame.resources.provide(
    FrameResourceIds.hdrColor,
    frame.resources.texture(FrameResourceIds.hdrColor),
  );

  @override
  void restored(RestoredContext context) {
    heard.add(context);
    if (throws) throw StateError('the table would not come back');
    table = SolidColorTexture.white.upload(context.device);
  }
}

final class _Acme extends Flutter3dPlugin {
  const _Acme(this.node);

  final RenderNode node;

  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) =>
      host.registry<RendererSteps>().addNode(node, at: RenderAnchor.afterScene);
}

void _lose(FakeBackend device) => device
  ..lose(
    const DeviceLoss(reason: DeviceLossReason.unknown, isRecoverable: true),
  )
  ..lose(
    const DeviceLoss(
      reason: DeviceLossReason.unknown,
      isRecoverable: true,
      restored: true,
    ),
  );

void main() {
  _contributorTests();

  test('a plugin node of a renderer recovered on the same device is told, '
      'and makes its own again', () {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final node = _Holds(device);
    PluginTestHost(registries: <PluginRegistry>[renderer.renderSteps])
        .install(<Flutter3dPlugin>[_Acme(node)]);
    final spent = node.table;

    _lose(device);
    renderer.recoverFromLoss();

    final context = node.heard.single;
    expect(context.device, same(device));
    expect(context.sameDevice, isTrue);
    expect(context.deviceResources, same(renderer.deviceResources));
    expect(identical(node.table, spent), isFalse);
  });

  test('a node a borrowed renderer held is told when a new renderer takes '
      'it over on a new device', () {
    final lost = FakeBackend();
    final borrowed = Renderer.create(device: lost);
    final node = _Holds(lost);
    // The application's own node, placed straight on the registry: nothing
    // installs it again after a loss.
    borrowed.renderSteps.addNode(node);

    final opened = FakeBackend();
    final renderer = Renderer.create(device: opened, replacing: borrowed);

    final context = node.heard.single;
    expect(context.device, same(opened));
    expect(context.sameDevice, isFalse);
    expect(context.deviceResources, same(renderer.deviceResources));
    expect(opened.liveHandles, contains(node.table));
  });

  test('a node that throws on restore is quarantined, its plugin named, and '
      'the others are still told', () {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final broken = _Holds(device)..throws = true;
    final after = _Holds(device, name: 'acme_after.holds');
    PluginTestHost(registries: <PluginRegistry>[renderer.renderSteps])
        .install(<Flutter3dPlugin>[_Acme(broken)]);
    renderer.renderSteps.addNode(after);
    final faults = <PluginFaulted>[];
    renderer.renderSteps.onFault(faults.add);

    _lose(device);
    renderer.recoverFromLoss();
    expect(after.heard, hasLength(1));
    expect(broken.heard, hasLength(1));
    // Reported once, to whoever listens: the engine's loop publishes it.
    final fault = faults.single;
    expect(fault.subject, 'acme.holds');
    expect(fault.plugin, 'acme');
    expect(fault.kind, PluginFaultKind.node);
    expect(fault.quarantined, isTrue);

    final camera = CameraNode();
    final frame = renderer.render(
      width: 32,
      height: 24,
      scene: Scene()..add(camera),
      views: <CameraView>[CameraView(camera: camera)],
    );
    final skip = frame.skipped.singleWhere((s) => s.name == 'acme.holds');
    expect(skip.reason, PassSkip.failed);
    expect(skip.failure!.plugin, 'acme');
    expect(skip.failure!.error, isA<StateError>());

    // Quarantined, it is not asked again at the next loss.
    _lose(device);
    renderer.recoverFromLoss();
    expect(broken.heard, hasLength(1));
    expect(after.heard, hasLength(2));
    expect(faults, hasLength(1));
  });
}

/// Counts what the renderer asks of it about its pipelines.
final class _Linker extends PassContributor {
  int relinks = 0;
  int forgets = 0;

  @override
  void encode(ContributorFrame frame) {}

  @override
  void relinkShaders() => relinks++;

  @override
  void forgetDeviceObjects() => forgets++;
}

void _contributorTests() {
  test('a recovered renderer tells its contributors to forget, and a reload '
      'tells them to relink', () {
    // Mutation: call `relinkShaders` from `_forgetDeviceObjects` again, as
    // before rc.4, and a contributor that gives its pipelines back at a
    // reload hands the restored device handles it never made.
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final contributor = _Linker();
    renderer.renderSteps.addContributor(contributor);

    _lose(device);
    renderer.recoverFromLoss();
    expect((contributor.forgets, contributor.relinks), (1, 0));

    renderer.relinkShaders();
    expect((contributor.forgets, contributor.relinks), (1, 1));
  });

  test('a contributor that only forgets is told to relink on a loss, as it '
      'was before forgetDeviceObjects existed', () {
    final device = FakeBackend();
    final renderer = Renderer.create(device: device);
    final contributor = _OnlyRelinks();
    renderer.renderSteps.addContributor(contributor);

    _lose(device);
    renderer.recoverFromLoss();
    expect(contributor.relinks, 1);
  });
}

final class _OnlyRelinks extends PassContributor {
  int relinks = 0;

  @override
  void encode(ContributorFrame frame) {}

  @override
  void relinkShaders() => relinks++;
}
