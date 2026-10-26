/// An engine as a widget: what it does when its device goes, and what it
/// moves when the origin does.
///
///     flutter test test/flutter3d_view_test.dart
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeShaders;
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: there is no backend to present a fake's frame.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

Widget _view(
  FakeBackend device, {
  void Function(Flutter3dEngine engine)? onCreated,
  void Function(DeviceLostEvent event)? onDeviceLost,
  void Function(Flutter3dEngine engine)? onDeviceRestored,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(
    width: 32,
    height: 24,
    child: Flutter3dView(
      device: DeviceSettings(
        device: device,
        presenter: _noPresenter,
        onDeviceLost: onDeviceLost,
        onDeviceRestored: onDeviceRestored,
      ),
      view: const ViewSettings(frames: FrameDemand.onRequest),
      onCreated: onCreated,
    ),
  ),
);

/// A view that counts the frames it draws into [frames], on a ticker held to
/// [cap] frames a second while it draws on every refresh ([demand]).
Widget _capped(
  FakeBackend device, {
  required FrameDemand demand,
  required double? cap,
  required List<FrameInfo> frames,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(
    width: 32,
    height: 24,
    child: Flutter3dView(
      device: DeviceSettings(device: device, presenter: _noPresenter),
      view: ViewSettings(frames: demand, frameRateCap: cap),
      onFrame: (EngineFrame f) => frames.add(f.frame),
    ),
  ),
);

/// A view drawing as [demand] says that tells [onDrawn] of every frame it
/// presents and adds every step to [steps].
Widget _counted(
  FakeBackend device, {
  required FrameDemand demand,
  required VoidCallback onDrawn,
  required List<FrameInfo> steps,
  void Function(Flutter3dEngine engine)? onCreated,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(
    width: 32,
    height: 24,
    child: Flutter3dView(
      device: DeviceSettings(
        device: device,
        presenter:
            (
              GraphicsDevice device,
              TextureHandle frame, {
              BoxFit fit = BoxFit.fill,
              FilterQuality quality = FilterQuality.none,
            }) {
              onDrawn();
              return const SizedBox.expand();
            },
      ),
      view: ViewSettings(frames: demand, warmUp: false),
      onFrame: (EngineFrame f) => steps.add(f.frame),
      onCreated: onCreated,
    ),
  ),
);

/// Pumps [count] refreshes of a 60 Hz display.
Future<void> _refreshes(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

void main() {
  testWidgets('a capped view draws again as soon as its ticker restarts', (
    tester,
  ) async {
    // Mutation: leave `_ticks = _vsync` out of `_startTicker`. The
    // restarted ticker counts from nought again, the cadence still holds the
    // last frame drawn at two seconds, and the view draws nothing until the
    // new ticker has caught up with the old one — ten minutes for a ten
    // minute pause.
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _capped(
        device,
        demand: FrameDemand.continuous,
        cap: 30.0,
        frames: frames,
      ),
    );
    await tester.pump();
    await _refreshes(tester, 120);
    expect(frames, isNotEmpty);
    await tester.pumpWidget(
      _capped(device, demand: FrameDemand.onRequest, cap: 30.0, frames: frames),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(
      _capped(
        device,
        demand: FrameDemand.continuous,
        cap: 30.0,
        frames: frames,
      ),
    );
    final before = frames.length;
    await _refreshes(tester, 12);
    expect(frames.length - before, greaterThanOrEqualTo(5));
  });

  testWidgets('a view that draws on request draws a requested frame', (
    tester,
  ) async {
    // Mutation: `requestFrame` tells the view nothing. The view drew when it
    // was built and never again, so the camera an orbit moved is shown where
    // it stood before.
    final device = FakeBackend();
    var drawn = 0;
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            device: DeviceSettings(
              device: device,
              presenter:
                  (
                    GraphicsDevice device,
                    TextureHandle frame, {
                    BoxFit fit = BoxFit.fill,
                    FilterQuality quality = FilterQuality.none,
                  }) {
                    drawn++;
                    return const SizedBox.expand();
                  },
            ),
            view: const ViewSettings(
              frames: FrameDemand.onRequest,
              warmUp: false,
            ),
            onCreated: (e) => engine = e,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final built = drawn;
    expect(built, greaterThan(0), reason: 'drawn once it was laid out');
    await _refreshes(tester, 10);
    expect(drawn, built, reason: 'nothing asked, nothing drawn');

    engine!.requestFrame();
    await tester.pump();
    expect(drawn, built + 1);
    await _refreshes(tester, 10);
    expect(drawn, built + 1, reason: 'one request, one frame');
  });

  group('a hold on a view that draws on request', () {
    testWidgets('has it draw and step every refresh, and draw once more '
        'when it goes', (tester) async {
      // Mutation: leave `_requested()` out of `_holdsChanged`. The ticker
      // stops after its last step and what that step moved is never shown.
      var drawn = 0;
      final steps = <FrameInfo>[];
      Flutter3dEngine? engine;
      await tester.pumpWidget(
        _counted(
          FakeBackend(),
          demand: FrameDemand.onRequest,
          onDrawn: () => drawn++,
          steps: steps,
          onCreated: (e) => engine = e,
        ),
      );
      await tester.pump();
      await tester.pump();
      await _refreshes(tester, 5);
      final resting = drawn;
      expect(steps, isEmpty, reason: 'nothing held, nothing stepped');

      final hold = engine!.keepDrawing();
      await _refreshes(tester, 10);
      expect(steps.length, greaterThanOrEqualTo(9));
      expect(drawn - resting, greaterThanOrEqualTo(9));

      hold.cancel();
      final stepped = steps.length;
      final held = drawn;
      await tester.pump();
      expect(drawn, held + 1, reason: 'the last state shown');
      await _refreshes(tester, 10);
      expect(drawn, held + 1, reason: 'resting again');
      expect(steps, hasLength(stepped), reason: 'nothing stepped once let go');
      hold.cancel();
      await _refreshes(tester, 3);
      expect(drawn, held + 1, reason: 'a second cancel is the first');
    });

    testWidgets('is counted: the view rests only when the last goes', (
      tester,
    ) async {
      // Mutation: keep a bool rather than a count. The first cancel stops
      // the view while the second hold still wants it drawing.
      final steps = <FrameInfo>[];
      Flutter3dEngine? engine;
      await tester.pumpWidget(
        _counted(
          FakeBackend(),
          demand: FrameDemand.onRequest,
          onDrawn: () {},
          steps: steps,
          onCreated: (e) => engine = e,
        ),
      );
      await tester.pump();
      await tester.pump();
      final first = engine!.keepDrawing();
      final second = engine!.keepDrawing();
      await _refreshes(tester, 3);
      first
        ..cancel()
        ..cancel();
      final before = steps.length;
      await _refreshes(tester, 5);
      expect(steps.length - before, greaterThanOrEqualTo(4));
      second.cancel();
      await tester.pump();
      final after = steps.length;
      await _refreshes(tester, 5);
      expect(steps, hasLength(after));
    });

    testWidgets('taken as the engine is made steps from the first frame', (
      tester,
    ) async {
      // Mutation: start the ticker at open only for `continuous`. A hold
      // taken in `onCreated` then waits for something else to wake the view.
      final steps = <FrameInfo>[];
      await tester.pumpWidget(
        _counted(
          FakeBackend(),
          demand: FrameDemand.onRequest,
          onDrawn: () {},
          steps: steps,
          onCreated: (e) => e.keepDrawing(),
        ),
      );
      await tester.pump();
      await _refreshes(tester, 5);
      expect(steps.length, greaterThanOrEqualTo(4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('changes nothing for a view drawing continuously', (
      tester,
    ) async {
      // Mutation: stop the ticker whenever the last hold goes, whatever the
      // view's demand.
      final steps = <FrameInfo>[];
      Flutter3dEngine? engine;
      await tester.pumpWidget(
        _counted(
          FakeBackend(),
          demand: FrameDemand.continuous,
          onDrawn: () {},
          steps: steps,
          onCreated: (e) => engine = e,
        ),
      );
      await tester.pump();
      engine!.keepDrawing().cancel();
      final before = steps.length;
      await _refreshes(tester, 5);
      expect(steps.length - before, greaterThanOrEqualTo(4));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('does nothing once the view has gone', (tester) async {
      // Mutation: keep `_onHoldsChanged` set in the engine's `_dispose` and
      // drop the `mounted` checks in `_holdsChanged` and `_requested`; the
      // cancel then marks a disposed view for a rebuild, which throws.
      Flutter3dEngine? engine;
      await tester.pumpWidget(
        _counted(
          FakeBackend(),
          demand: FrameDemand.onRequest,
          onDrawn: () {},
          steps: <FrameInfo>[],
          onCreated: (e) => engine = e,
        ),
      );
      await tester.pump();
      await tester.pump();
      final live = engine!.keepDrawing();
      await tester.pumpWidget(const SizedBox());
      live.cancel();
      engine!.keepDrawing().cancel();
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  test('a frame demand is read back by its name, and a later one is not '
      'known', () {
    for (final demand in FrameDemand.values) {
      expect(FrameDemand.byName(demand.name), same(demand));
    }
    expect(FrameDemand.byName('whileMoving'), isNull);
  });

  testWidgets('the frame follows the layout times the pixel ratio, under its '
      'cap, or holds the size the application fixed', (tester) async {
    // Mutation: ignore `canvasSize` in the surface — the capped frame is
    // 3200×1800 and the fixed one the layout's.
    tester.view
      ..devicePixelRatio = 2.0
      ..physicalSize = const Size(4000, 4000);
    addTearDown(tester.view.reset);
    final device = FakeBackend();
    final sizes = <(int, int)>[];
    Widget view(Size size, CanvasSize canvas) => Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox.fromSize(
          size: size,
          child: Flutter3dView(
            device: DeviceSettings(
              device: device,
              canvasSize: canvas,
              presenter:
                  (
                    GraphicsDevice device,
                    TextureHandle frame, {
                    BoxFit fit = BoxFit.fill,
                    FilterQuality quality = FilterQuality.none,
                  }) {
                    sizes.add((frame.width, frame.height));
                    return const SizedBox.expand();
                  },
            ),
            view: const ViewSettings(
              frames: FrameDemand.onRequest,
              warmUp: false,
            ),
          ),
        ),
      ),
    );

    await tester.pumpWidget(
      view(const Size(1600, 900), const CanvasSize.layout()),
    );
    await tester.pump();
    await tester.pump();
    expect(sizes.last, (3200, 1800));

    await tester.pumpWidget(
      view(const Size(800, 600), const CanvasSize.layout()),
    );
    expect(sizes.last, (1600, 1200), reason: 'a resize follows');

    await tester.pumpWidget(
      view(const Size(1600, 900), const CanvasSize.layout(maxPixels: 1440000)),
    );
    expect(sizes.last, (1600, 900), reason: 'capped');

    await tester.pumpWidget(
      view(const Size(1600, 900), const CanvasSize.fixed(960, 540)),
    );
    expect(sizes.last, (960, 540));
  });

  testWidgets('a cap of nought or less is no cap', (tester) async {
    // Mutation: hand the cadence the cap as it is. A cap of nought divides
    // the refresh rate by it and the view throws on its first refresh.
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _capped(device, demand: FrameDemand.continuous, cap: 0.0, frames: frames),
    );
    await tester.pump();
    await _refreshes(tester, 30);
    expect(tester.takeException(), isNull);
    expect(frames.length, greaterThanOrEqualTo(29));
  });

  testWidgets('a display that says nought hertz has a rate to measure', (
    tester,
  ) async {
    // Mutation: hand the cadence the display's rate as it is. Nought hertz
    // taken as known is under every cap, so the cap is off and a view held to
    // thirty draws sixty.
    tester.view.display.refreshRate = 0.0;
    addTearDown(tester.view.display.resetRefreshRate);
    final device = FakeBackend();
    final frames = <FrameInfo>[];
    await tester.pumpWidget(
      _capped(
        device,
        demand: FrameDemand.continuous,
        cap: 30.0,
        frames: frames,
      ),
    );
    await tester.pump();
    await _refreshes(tester, 60);
    expect(frames.length, inInclusiveRange(28, 33));
  });

  testWidgets('a camera five kilometres out takes the origin with it', (
    tester,
  ) async {
    // Mutation: leave the origin where it is (no `_followCamera`). The
    // camera then stands 5 km from it, where float32 has half a millimetre
    // between neighbours, and the crate a quarter of a metre away is drawn
    // from a difference of two big numbers.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    final shifts = <OriginShifted>[];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            device: DeviceSettings(device: device, presenter: _noPresenter),
            onCreated: (e) {
              engine = e;
              e.loop.onOriginShift(shifts.add);
            },
          ),
        ),
      ),
    );
    await tester.pump();
    final crate = SceneNode(name: 'crate');
    engine!.scene.add(crate);
    crate.setPosition(5000.25, 0.0, 0.0);
    engine!.camera.setPosition(5000.0, 1.0, 5.0);
    await _refreshes(tester, 2);

    final scene = engine!.scene;
    expect(scene.origin, const WorldPosition(5000.0, 1.0, 5.0));
    expect(engine!.loop.origin, scene.origin, reason: 'one origin for both');
    expect(shifts, hasLength(1));
    // Nothing moved in the world; near the camera, float32 has its
    // precision back.
    final eye = engine!.camera.worldPosition;
    expect(eye.distanceTo(const WorldPosition(5000.0, 1.0, 5.0)), 0.0);
    final local = crate.sceneMatrix.getTranslation();
    expect(local.x, 0.25);
    expect(local.y, -1.0);
    expect(local.z, -5.0);

    // A camera a few metres on is still near: no shift for every step.
    engine!.camera.setPosition(3.0, 0.0, 0.0);
    await _refreshes(tester, 2);
    expect(shifts, hasLength(1));
  });

  testWidgets('a view told not to shift the origin leaves it alone', (
    tester,
  ) async {
    // Mutation: shift whatever `originShift` says.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            device: DeviceSettings(device: device, presenter: _noPresenter),
            loop: const LoopSettings(originShift: null),
            onCreated: (e) => engine = e,
          ),
        ),
      ),
    );
    await tester.pump();
    engine!.camera.setPosition(5000.0, 1.0, 5.0);
    await _refreshes(tester, 2);
    expect(engine!.scene.origin, WorldPosition.origin);
  });

  testWidgets('a lost context that comes back has its renderer remade', (
    tester,
  ) async {
    // Mutation: leave `_recover` out of the restored branch. The view then
    // waits for ever on a loss that is over, and draws nothing again. Make
    // a new renderer instead of `recoverFromLoss`, and the renderer is not
    // the one the view had.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    final lost = <DeviceLoss>[];
    var restored = 0;
    await tester.pumpWidget(
      _view(
        device,
        onCreated: (e) => engine = e,
        onDeviceLost: (DeviceLostEvent event) => lost.add(event.loss),
        onDeviceRestored: (_) => restored++,
      ),
    );
    await tester.pump();
    final before = engine!.renderer;
    final albedo = before.fallbackAlbedo;

    device.lose(
      const DeviceLoss(reason: DeviceLossReason.unknown, isRecoverable: true),
    );
    await tester.pump();
    expect(lost, hasLength(1));
    expect(engine!.loss, isNotNull);
    expect(restored, 0);

    device.lose(
      const DeviceLoss(
        reason: DeviceLossReason.unknown,
        isRecoverable: true,
        restored: true,
      ),
    );
    await tester.pump();
    expect(restored, 1);
    expect(engine!.loss, isNull);
    // The same renderer, its resources made again on the device that came
    // back from its registry.
    expect(engine!.renderer, same(before));
    expect(engine!.renderer.renderSteps, same(before.renderSteps));
    expect(identical(engine!.renderer.fallbackAlbedo, albedo), isFalse);
  });

  testWidgets('a node the application placed is told its device came back', (
    tester,
  ) async {
    // Mutation: drop the node restore from `Renderer.recoverFromLoss`. The
    // view reinstalls its plugins, but a node the application placed itself
    // is placed by nobody again and keeps the handles the loss spent.
    final device = FakeBackend();
    final node = _Restorable();
    await tester.pumpWidget(
      _view(device, onCreated: (e) => e.renderer.renderSteps.addNode(node)),
    );
    await tester.pump();
    device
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
    await tester.pump();
    expect(node.heard, hasLength(1));
    expect(node.heard.single.device, same(device));
    expect(node.heard.single.sameDevice, isTrue);
  });

  testWidgets('a borrowed device lost for good is shown as a failure', (
    tester,
  ) async {
    // Mutation: open a device again whether or not the view owned the first.
    // A borrowed device is its owner's, and so is what replaces it.
    final device = FakeBackend();
    await tester.pumpWidget(_view(device));
    await tester.pump();
    device.lose(const DeviceLoss(reason: DeviceLossReason.unknown));
    // The loss arrives on a stream, after the frame the first pump draws;
    // the failure is built on the next.
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('could not start'), findsOneWidget);
  });

  testWidgets('a refusal the device makes late reaches the app once', (
    tester,
  ) async {
    // Mutation: leave the `errors` subscription out of `_watchDevice`. A
    // stage WebGPU refuses to compile is then reported on a stream nobody
    // hears, and a running app shows nothing at all.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    await tester.pumpWidget(_view(device, onCreated: (e) => engine = e));
    await tester.pump();
    final logged = <LogRecord>[];
    engine!.log.listen(logged.add);
    final reported = <FlutterErrorDetails>[];
    final previous = FlutterError.onError;
    FlutterError.onError = reported.add;
    DeviceError refusal(String operation) => DeviceError(
      kind: DeviceErrorKind.shaderCompile,
      operation: operation,
      message: 'expected an expression',
      exception: DeviceResourceException(
        operation: operation,
        backend: 'FakeBackend',
        reason: 'expected an expression',
      ),
    );
    device
      ..reportError(refusal('the WGSL of "Lit"'))
      ..reportError(refusal('the WGSL of "Lit"'))
      ..reportError(refusal('the WGSL of "Unlit"'));
    await tester.pump();
    FlutterError.onError = previous;
    expect(
      reported.map((FlutterErrorDetails d) => d.exception),
      hasLength(2),
      reason: 'each operation is reported once, however often it repeats',
    );
    expect(
      logged.where((LogRecord r) => r.level == LogLevel.error),
      hasLength(2),
    );
    expect(logged.first.message, contains('the WGSL of "Lit"'));
  });

  testWidgets('particles that follow the origin move with a shift', (
    tester,
  ) async {
    // Mutation: drop the particles from `_shiftOrigin`. They then stay where
    // they were in the scene's space, which is a jump in the world.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    await tester.pumpWidget(_view(device, onCreated: (e) => engine = e));
    await tester.pump();
    final effect = ParticleEffect(
      count: 1,
      emitter: const SphereEmitter(speed: Range.exact(0.0)),
      lifetime: const Range.exact(5.0),
      size: const Range.exact(1.0),
      color: LinearColor(1.0, 1.0, 1.0, 1.0),
    );
    final particles = ParticleSystem(capacity: 2)
      ..burst(effect, Vector3(1.0, 0.0, 0.0));
    double firstX() {
      final out = Float32List(2 * ParticleSystem.floatsPerInstance);
      particles.writeInstances(out);
      return out[0];
    }

    final registration = engine!.carryWithOrigin(particles);
    // Ten metres along X: what stood at x = 1 stands at x = -9 now.
    engine!.loop.shiftOrigin(const WorldPosition(10.0, 0.0, 0.0));
    expect(firstX(), closeTo(-9.0, 1e-4));
    registration.cancel();
    engine!.loop.shiftOrigin(WorldPosition.origin);
    expect(firstX(), closeTo(-9.0, 1e-4));
  });

  testWidgets('particles followed twice move once with a shift', (
    tester,
  ) async {
    // Mutation: move the engine's followers from `_shiftOrigin` beside the
    // scene's own handlers, as it did. A system the declarative `Particles3D`
    // draws and the game also hands `carryWithOrigin` then moves twice: 20 m
    // for a 10 m shift, a jump in the world.
    final device = FakeBackend();
    Flutter3dEngine? engine;
    await tester.pumpWidget(_view(device, onCreated: (e) => engine = e));
    await tester.pump();
    final effect = ParticleEffect(
      count: 1,
      emitter: const SphereEmitter(speed: Range.exact(0.0)),
      lifetime: const Range.exact(5.0),
      size: const Range.exact(1.0),
      color: LinearColor(1.0, 1.0, 1.0, 1.0),
    );
    final particles = ParticleSystem(capacity: 2)
      ..burst(effect, Vector3(1.0, 0.0, 0.0));
    double firstX() {
      final out = Float32List(2 * ParticleSystem.floatsPerInstance);
      particles.writeInstances(out);
      return out[0];
    }

    final mount = SceneWidgets.mount(
      scene: engine!.scene,
      renderer: engine!.renderer,
      device: engine!.device,
      children: <Widget>[Particles3D(effect: effect, system: particles)],
    );
    final followed = engine!.carryWithOrigin(particles);
    engine!.loop.shiftOrigin(const WorldPosition(10.0, 0.0, 0.0));
    expect(firstX(), closeTo(-9.0, 1e-4));
    // Either way of following keeps it following while the other goes.
    followed.cancel();
    engine!.loop.shiftOrigin(WorldPosition.origin);
    expect(firstX(), closeTo(1.0, 1e-4));
    mount.dispose();
  });

  testWidgets('a plugin\'s lit model draws with the stages the build '
      'compiled for it, and its image format reaches the engine\'s readers', (
    tester,
  ) async {
    // Mutation: leave `_loadPluginMaterials` out of `_open`, and the stages
    // the hook compiled into the project are never loaded, so a lit-model
    // plugin draws only if it ships a loader of its own; build the loop
    // without the view's `Decoders`, and the plugin's codec has nowhere to
    // go.
    final device = FakeBackend();
    final asked = <String>[];
    ByteData compiled(String stage) => ShaderBundle(
      name: stage,
      sdk: '',
      stages: <ShaderBundleStage>[ShaderBundleStage(stage, fragment: true)],
      sections: const <String, ByteData>{},
    ).encode();
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: SizedBox(
          width: 32,
          height: 24,
          child: Flutter3dView(
            device: DeviceSettings(device: device, presenter: _noPresenter),
            view: const ViewSettings(frames: FrameDemand.onRequest),
            plugins: PluginSettings(
              plugins: <Flutter3dPlugin>[_InkPlugin()],
              readBundle: (String asset) async {
                asked.add(asset);
                return compiled('acme_ink__Ink');
              },
            ),
            onCreated: (Flutter3dEngine created) => engine = created,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(asked, <String>[pluginMaterialAssetFor('acme_ink__Ink')]);
    expect(
      device.loadedLibraries.map((LoadedShaderLibrary l) => l.name),
      contains('acme_ink__Ink'),
    );
    expect(engine!.decoders.textureCodecs.codecs.single.name, 'acme_ink.pix');
  });

  testWidgets('a plugin is told the device\'s id, with or without the '
      'run-time shaders', (tester) async {
    // A data plugin's materials and render steps install only where the
    // host names a backend, and a manifest's `backends` is matched against
    // it. Mutation: name the backend only from a `RuntimeShaders`, as
    // before, and a view without one says it draws nothing and runs every
    // plugin whatever backends it names.
    Future<String?> told(
      List<PluginRegistry> Function(Renderer) extra, {
      Set<BackendId> backends = const <BackendId>{},
      void Function(Flutter3dEngine engine)? onCreated,
    }) async {
      final device = FakeBackend();
      final renderer = Renderer.create(device: device);
      final plugin = _BackendPlugin(backends);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 32,
            height: 24,
            child: Flutter3dView(
              key: UniqueKey(),
              device: DeviceSettings(
                device: device,
                renderer: renderer,
                presenter: _noPresenter,
              ),
              view: const ViewSettings(frames: FrameDemand.onRequest),
              plugins: PluginSettings(
                plugins: <Flutter3dPlugin>[plugin],
                registries: extra(renderer),
              ),
              onCreated: onCreated,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      return plugin.backend;
    }

    // A `FakeBackend` answers `fakebackend`.
    const fake = BackendId('fakebackend');
    expect(await told((_) => const <PluginRegistry>[]), fake);
    expect(
      await told(
        (Renderer renderer) => <PluginRegistry>[
          RuntimeShaders(
            backend: fake,
            loadShaders: renderer.device.loadShaders,
            addMaterials: renderer.renderSteps.addMaterials,
            prebuilt: readPluginStage,
          ),
        ],
      ),
      fake,
    );

    // The view enforces `backends`: a plugin for the software rasteriser
    // is installed switched off on any other device, with the reason.
    PluginManager? plugins;
    expect(
      await told(
        (_) => const <PluginRegistry>[],
        backends: const <BackendId>{BackendId.cpu},
        onCreated: (engine) => plugins = engine.loop.plugins,
      ),
      isNull,
      reason: 'never installed',
    );
    expect(plugins!.isEnabled('acme_told.view'), isFalse);
    expect(
      plugins!.statuses.single.reason,
      allOf(contains('cpu'), contains('fakebackend')),
    );
  });

  testWidgets('a bare view holds a plugin\'s requires to the device it '
      'opened', (tester) async {
    // Mutation: build the loop without `pluginDevice:`, and a plugin that
    // requires compute runs on a device without it.
    Future<PluginStatus> standing(
      FakeBackend device,
      List<PluginRequirement> requires,
    ) async {
      PluginManager? plugins;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SizedBox(
            width: 32,
            height: 24,
            child: Flutter3dView(
              key: UniqueKey(),
              device: DeviceSettings(device: device, presenter: _noPresenter),
              view: const ViewSettings(frames: FrameDemand.onRequest),
              plugins: PluginSettings(
                plugins: <Flutter3dPlugin>[_RequiresPlugin(requires)],
              ),
              onCreated: (engine) => plugins = engine.loop.plugins,
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      return plugins!.statuses.single;
    }

    const compute = <PluginRequirement>[PluginRequirement.compute];
    final without = await standing(FakeBackend(), compute);
    expect(without.enabled, isFalse);
    expect(without.refusedBy, 'requires');
    expect(
      (await standing(FakeBackend(compute: true), compute)).enabled,
      isTrue,
    );
    // A limit, by the name `DeviceLimits` writes it under.
    final four = <PluginRequirement>[PluginRequirement.colorAttachments(4)];
    expect((await standing(FakeBackend(), four)).refusedBy, 'requires');
    expect(
      (await standing(FakeBackend(maxColorAttachments: 4), four)).enabled,
      isTrue,
    );
  });

  testWidgets('a plugin stage the hook compiled is read by its stage name, '
      'and one it did not is null', (tester) async {
    // Mutation: read the stage's name as the asset key, and the hook's
    // `flutter3d_generated/shaders/acme__Pulse.f3dshaders` is never found.
    final bytes = Uint8List.fromList(<int>[1, 2, 3]);
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMessageHandler(
      'flutter/assets',
      (ByteData? message) async {
        final key = Uri.decodeFull(
          String.fromCharCodes(message!.buffer.asUint8List()),
        );
        asked.add(key);
        return key == pluginMaterialAssetFor('acme__Pulse')
            ? bytes.buffer.asByteData()
            : null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMessageHandler(
        'flutter/assets',
        null,
      ),
    );
    final found = await tester.runAsync(() => readPluginStage('acme__Pulse'));
    expect(found!.buffer.asUint8List(), bytes);
    expect(asked, <String>[
      'flutter3d_generated/shaders/acme__Pulse.f3dshaders',
    ]);
    expect(await tester.runAsync(() => readPluginStage('acme__None')), isNull);
  });
}

/// A plugin, for [backends], that writes down the backend its host names.
/// A node that writes down every restore it hears and draws nothing.
final class _Restorable extends RenderNode {
  final List<RestoredContext> heard = <RestoredContext>[];

  @override
  String get name => 'app.restorable';

  @override
  void execute(RenderFrame frame) {}

  @override
  void restored(RestoredContext context) => heard.add(context);
}

final class _BackendPlugin extends Flutter3dPlugin {
  _BackendPlugin(this.backends);

  final Set<BackendId> backends;
  String? backend;

  @override
  PluginManifest get manifest => PluginManifest(
    id: 'acme_told.view',
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
    backends: backends,
  );

  @override
  void install(PluginHost host) {
    backend = host.backend;
  }
}

/// A plugin that asks the device for [requires] and installs nothing.
final class _RequiresPlugin extends Flutter3dPlugin {
  _RequiresPlugin(this.requires);

  final List<PluginRequirement> requires;

  @override
  PluginManifest get manifest => PluginManifest(
    id: 'acme_needs.view',
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
    requires: requires,
  );

  @override
  void install(PluginHost host) {}
}

/// A plugin with a lit model and an image format of its own.
final class _InkPlugin extends Flutter3dPlugin {
  @override
  PluginManifest get manifest => const PluginManifest(
    id: 'acme_ink.view',
    apiVersion: PluginApiVersion(1, 0),
    touches: PluginTouches.view,
  );

  @override
  void install(PluginHost host) {
    host.registry<LightingModels>().add(
      const LightingModel('Ink', 'acme_ink__Ink'),
    );
    host.registry<TextureCodecs>().add(const _PixCodec());
  }
}

final class _PixCodec extends TextureCodec {
  const _PixCodec();

  @override
  String get name => 'acme_ink.pix';

  @override
  bool sniff(Uint8List head) => false;

  @override
  Future<Rgba8Image?> decode(TextureDecodeContext context) async => null;
}
