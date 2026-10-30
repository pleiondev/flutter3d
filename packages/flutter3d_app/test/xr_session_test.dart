/// The XR contract driven by the fake runtime: a view paced by the
/// runtime's frames, its time, poses on the tape, controls as actions,
/// layers back to the runtime, anchors kept in a level, the room's depth
/// in the frame, and every refusal by name.
///
///     flutter test test/xr_session_test.dart
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_app/xr_testing.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter_test/flutter_test.dart';

/// Shows nothing: there is no backend to present a fake's frame.
Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

/// A fake device that can feed a runtime's images.
FakeBackend _device({bool copies = true}) => FakeBackend(
  extraFeatures: <DeviceFeature>[
    if (copies) DeviceFeature.textureCopy,
    DeviceFeature.textureArrays,
    DeviceFeature.textureWrites,
  ],
);

/// A frame of [session] whose right trigger is pulled from frame 3 on.
XrFrame _triggered(FakeXrSession session, int index) {
  final frame = FakeXrSession.standardFrame(session, index);
  return XrFrame(
    index: frame.index,
    predictedDisplaySeconds: frame.predictedDisplaySeconds,
    predictedDisplayPeriodSeconds: frame.predictedDisplayPeriodSeconds,
    space: frame.space,
    views: frame.views,
    poses: frame.poses,
    inputs: <XrInputSource>[
      XrInputSource(
        hand: XrHand.right,
        profiles: const <String>['generic-trigger'],
        controls: <XrControl, XrControlReading>{
          XrControl.trigger: XrControlReading(
            pressed: index >= 3,
            value: index >= 3 ? 1.0 : 0.0,
          ),
        },
      ),
    ],
  );
}

Widget _view({
  required XrSettings xr,
  required GraphicsDevice device,
  LoopSettings loop = const LoopSettings(),
  void Function(Flutter3dEngine engine)? onCreated,
  Widget Function(BuildContext context, Flutter3dViewFailure failure)?
  errorBuilder,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: SizedBox(
    width: 64,
    height: 32,
    child: Flutter3dView(
      xr: xr,
      loop: loop,
      device: DeviceSettings(device: device, presenter: _noPresenter),
      view: ViewSettings(warmUp: false, errorBuilder: errorBuilder),
      onCreated: onCreated,
    ),
  ),
);

/// What an isolate builds for a view: a loop that keeps the source of every
/// reading fed to it from outside, asked for by name.
SimulationSetup _sensing(Object? arguments) {
  final input = InputState();
  final loop = EngineLoop(input: input);
  final sources = <String>[];
  loop.addSystem('test.sense', LoopPhase.rules, (context) {
    sources.addAll(input.externalThisStep.map((reading) => reading.source));
  });
  loop.queries.add('test.sources', (_) => List<String>.of(sources));
  return SimulationSetup(loop: loop, applyInput: (_) {});
}

/// What an isolate builds for a game held by a headset: the right trigger
/// bound to `use`, and whether it was held each step, asked for by name.
SimulationSetup _triggerable(Object? arguments) {
  final input = InputState();
  final loop = EngineLoop(input: input);
  final held = <bool>[];
  loop.addSystem(
    'test.use',
    LoopPhase.rules,
    (context) => held.add(input.held(GameAction.use)),
  );
  loop.queries.add('test.held', (_) => List<bool>.of(held));
  return SimulationSetup(
    loop: loop,
    applyInput: (_) {},
    xrActions: <String, InputAction<Object>>{
      XrActionSource.sourceId(XrHand.right, XrControl.trigger): GameAction.use,
    },
  );
}

/// Lets real time pass for an isolate's messages, and the test's clock catch
/// up, by turns, until [done] or [tries] turns are over.
Future<void> _settle(
  WidgetTester tester,
  bool Function() done, {
  int tries = 400,
}) async {
  for (var i = 0; i < tries && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(microseconds: 11111));
  }
}

Future<void> _frames(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 11111));
  }
}

void main() {
  testWidgets('the runtime paces the view and is handed every frame back', (
    tester,
  ) async {
    final session = FakeXrSession();
    final steps = <int>[];
    final recorder = InputTapeRecorder(seed: 1);
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          swapchain: const XrSwapchainRequest(width: 32, height: 32),
        ),
        device: _device(),
        onCreated: (engine) {
          engine.loop.recorders.add(recorder);
          XrPoses.install(engine.loop);
          engine.loop.addSystem(
            'test.count',
            LoopPhase.rules,
            (context) => steps.add(context.step),
          );
        },
      ),
    );
    await tester.pump();
    await _frames(tester, 45);
    expect(session.state, XrSessionState.focused);
    expect(session.request!.mode, XrCapability.immersiveVr);
    // Mutation: step by the vsync gaps and 45 refreshes of 11 ms bring
    // thirty steps; by the runtime's frames, 1/90 s each, they bring
    // about the same here — so the steps are checked against the display
    // times the frames carried, not against the refreshes.
    final ended = session.ended;
    expect(ended, isNotEmpty);
    final shown =
        ended.last.frame.predictedDisplaySeconds -
        ended.first.frame.predictedDisplaySeconds;
    expect(steps.length, closeTo(shown * 60, 2));
    // Each frame ended with its projection layer: both eyes, one image.
    for (final end in ended) {
      final layer = end.layers.single as XrProjectionLayer;
      expect(layer.views, hasLength(2));
      expect(layer.image.depthOrArrayLayers, 2);
    }
    expect(session.framesWaited, greaterThanOrEqualTo(ended.length));
    final swapchain = session.swapchains.single;
    expect(swapchain.acquired, swapchain.released);
    expect(swapchain.acquired, ended.length);
    // The head is on the tape, predicted for its frame's display time.
    final heads = <ExternalStateInput>[
      for (final frame in recorder.tape.frames)
        for (final input in frame.external)
          if (input.source == XrPoseSources.head) input,
    ];
    expect(heads, isNotEmpty);
    expect(heads.first.kind, ReadingKind.predicted);
    expect(
      heads.first.sourceSeconds,
      greaterThanOrEqualTo(session.startSeconds),
    );

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(session.state, XrSessionState.ended);
  });

  testWidgets('the frame is as large as the swapchain, not the widget', (
    tester,
  ) async {
    final session = FakeXrSession();
    final device = _device();
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          swapchain: const XrSwapchainRequest(width: 40, height: 24),
        ),
        device: device,
      ),
    );
    await tester.pump();
    await _frames(tester, 6);
    expect(session.ended, isNotEmpty);
    // Mutation: draw at the widget's 64 x 32 times the pixel ratio and each
    // eye's half is cropped or padded against its 40 x 24 layer.
    final frames = <(int, int)>{
      for (final made in device.createdTextures) (made.width, made.height),
    };
    expect(frames, contains((80, 24)), reason: 'two 40 x 24 views abreast');
    final ratio = tester.view.devicePixelRatio;
    expect(
      frames,
      isNot(contains(((64 * ratio).round(), (32 * ratio).round()))),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  testWidgets('a simulation in an isolate is handed the head', (tester) async {
    // Mutation: feed the frame's poses to the view's own loop alone. The
    // world placed in the isolate, the one that steps, never sees the head.
    final session = FakeXrSession();
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          swapchain: const XrSwapchainRequest(width: 16, height: 16),
        ),
        device: _device(),
        loop: const LoopSettings(
          simulation: SimulationPlacement.isolate(_sensing),
        ),
        onCreated: (e) => engine = e,
      ),
    );
    await _settle(tester, () => session.ended.length >= 4);
    expect(engine!.simulation, isA<IsolateSimulation>());
    Object? sources;
    unawaited(engine!.simulation.ask('test.sources').then((s) => sources = s));
    await _settle(tester, () => sources != null);
    expect(sources, contains(XrPoseSources.head));
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, () => false, tries: 5);
  });

  testWidgets('a trigger reaches a game whose world is in an isolate', (
    tester,
  ) async {
    // Mutation: hand the isolate the frame's poses alone. The trigger is
    // written into the view's own loop, which steps no game, and the world
    // that steps never sees it held.
    final session = FakeXrSession(frameAt: _triggered);
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          swapchain: const XrSwapchainRequest(width: 16, height: 16),
        ),
        device: _device(),
        loop: const LoopSettings(
          simulation: SimulationPlacement.isolate(_triggerable),
        ),
        onCreated: (e) => engine = e,
      ),
    );
    await _settle(tester, () => session.ended.length >= 8);
    expect(engine!.simulation, isA<IsolateSimulation>());
    Object? held;
    unawaited(engine!.simulation.ask('test.held').then((h) => held = h));
    await _settle(tester, () => held != null);
    expect(held, contains(true));
    expect((held! as List<Object?>).first, isFalse);
    await tester.pumpWidget(const SizedBox());
    await _settle(tester, () => false, tries: 5);
  });

  testWidgets('a trigger reaches the game as its bound action', (tester) async {
    final session = FakeXrSession(frameAt: _triggered);
    final used = <bool>[];
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          swapchain: const XrSwapchainRequest(width: 32, height: 32),
          actions: <String, InputAction<Object>>{
            XrActionSource.sourceId(XrHand.right, XrControl.trigger):
                GameAction.use,
          },
        ),
        device: _device(),
        onCreated: (engine) => engine.loop.addSystem(
          'test.use',
          LoopPhase.rules,
          (context) => used.add(engine.loop.input.held(GameAction.use)),
        ),
      ),
    );
    await tester.pump();
    await _frames(tester, 20);
    // Mutation: drop `_actions?.apply` in `beginFrame` and nothing is held.
    expect(used, contains(true));
    expect(used.first, isFalse);
  });

  testWidgets('a session missing what it is asked for does not start', (
    tester,
  ) async {
    final session = FakeXrSession(
      capabilities: <XrCapability>{XrCapability.immersiveVr},
    );
    Object? failed;
    await tester.pumpWidget(
      _view(
        xr: XrSettings(
          session: session,
          request: const XrSessionRequest(
            mode: XrCapability.immersiveAr,
            required: <XrCapability>{XrCapability.planes},
          ),
        ),
        device: _device(),
        errorBuilder: (context, failure) {
          failed = failure.error;
          return const SizedBox();
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      failed,
      isA<UnsupportedCapabilityException>().having(
        (e) => e.feature,
        'feature',
        XrCapability.immersiveAr,
      ),
    );
    expect(session.state, XrSessionState.idle);
  });

  testWidgets('a device that cannot feed the runtime is refused by name', (
    tester,
  ) async {
    final session = FakeXrSession();
    Object? failed;
    StackTrace? trace;
    TextDirection? directionality;
    await tester.pumpWidget(
      _view(
        xr: XrSettings(session: session),
        device: _device(copies: false),
        errorBuilder: (context, failure) {
          failed = failure.error;
          // Mutation: hand the builder the error alone, and the stack that
          // says where the view gave up is lost, as is the context a themed
          // failure screen reads.
          trace = failure.stackTrace;
          directionality = Directionality.maybeOf(context);
          return const SizedBox();
        },
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      failed,
      isA<UnsupportedCapabilityException>().having(
        (e) => e.feature,
        'feature',
        DeviceFeature.textureCopy,
      ),
    );
    expect(trace, isNotNull);
    expect(directionality, TextDirection.ltr);
    expect(session.state, XrSessionState.ended);
  });

  group('the driver', () {
    Future<void> settle() => Future<void>.delayed(Duration.zero);

    test(
      'panels are layers of their own, and the room is in the frame',
      () async {
        final device = _device();
        final scene = Scene();
        final origin = SceneNode(name: 'stage');
        final sun = LightNode();
        scene
          ..add(origin)
          ..add(sun);
        final renderer = Renderer.create(device: device);
        final depth = EnvironmentDepth(
          width: 2,
          height: 1,
          distances: Float32List.fromList(<double>[1.5, 2.5]),
        );
        final session = FakeXrSession(
          frameAt: (session, index) {
            final frame = FakeXrSession.standardFrame(session, index);
            return XrFrame(
              index: index,
              predictedDisplaySeconds: frame.predictedDisplaySeconds,
              space: frame.space,
              views: frame.views,
              depth: depth,
              planes: <XrPlane>[
                XrPlane(
                  id: 'floor',
                  pose: RigidPose.identity(),
                  width: 4,
                  depth: 4,
                ),
              ],
              light: XrLightEstimate(
                ambient: const LinearColor(1.0, 0.8, 0.6),
                ambientIntensity: 120.0,
                direction: Vector3(0.0, 1.0, 0.0),
                intensity: 20000.0,
              ),
            );
          },
        );
        final panel = XrPanel(
          child: const SizedBox(),
          pose: RigidPose.identity(),
          shape: XrPanelShape.cylinder,
        );
        var drawn = 0;
        final driver = XrDriver(
          settings: XrSettings(
            session: session,
            panels: <XrPanel>[panel],
            request: const XrSessionRequest(
              mode: XrCapability.immersiveAr,
              optional: <XrCapability>{XrCapability.depthOcclusion},
            ),
            swapchain: const XrSwapchainRequest(width: 16, height: 16),
            mainLight: sun,
          ),
          renderer: renderer,
          origin: origin,
          drawPanel: (XrPanelRequest panel) async {
            drawn++;
            return device.createTexture(
              RenderTargetDescriptor(
                width: panel.width,
                height: panel.height,
                format: TextureFormat.r8g8b8a8UNormInt,
              ),
            );
          },
        );
        final input = InputState();
        await driver.start(input: input);
        await settle();
        for (var i = 0; i < 3; i++) {
          final frame = driver.beginFrame(input)!;
          expect(input.externalThisStep.map((e) => e.source), <String>[
            XrPlane.sourceOf('floor'),
          ]);
          expect(driver.environmentDepth.depth, same(depth));
          expect(driver.views, hasLength(frame.views.length));
          // Mutation: leave the eye off the views and a pipeline's
          // `when: {eye: [...]}` holds for neither.
          expect(driver.views.map((view) => view.settings.eye), <String>[
            'left',
            'right',
          ]);
          expect(driver.frameSize, const CanvasSize.fixed(32, 16));
          input.endStep();
          await driver.endFrame();
          await settle();
        }
        // Mutation: hand the panel's layer before its texture exists and the
        // first frame ends with a null image.
        expect(session.ended.first.layers, hasLength(1));
        final last = session.ended.last.layers;
        expect(last.first, isA<XrProjectionLayer>());
        final band = last.last as XrCylinderLayer;
        expect(band.centralAngle, closeTo(panel.width / panel.radius, 1e-12));
        expect(drawn, 1, reason: 'drawn once, not every frame');
        // The room's light: the ambient follows it, and the sun shines
        // down from where the runtime says the light is.
        expect(scene.ambientIntensity, 120.0);
        expect(scene.ambientColor, const LinearColor(1.0, 0.8, 0.6));
        expect(sun.intensity, 20000.0);
        final shines = sun.sceneMatrix.storage;
        expect(-shines[9], closeTo(-1.0, 1e-6), reason: 'down, along -y');
        panel.invalidate();
        driver.beginFrame(input);
        await driver.endFrame();
        await settle();
        expect(drawn, 2);
        expect(driver.projection.target, isNull, reason: 'handed back');
        expect(driver.framesEnded, 4);
        expect(EnvironmentDepthNode.id.name, 'f3d.environment_depth');
        await driver.close();
        expect(session.state, XrSessionState.ended);
        expect(origin.children, isEmpty, reason: 'the eyes are taken away');
      },
    );

    test('depth occlusion asked for hides the scene behind the room', () async {
      // Mutation: add the depth node alone, and the room's depth reaches
      // the frame with nothing in it that hides a thing behind it.
      Future<List<String>> passes({required bool asked}) async {
        final device = _device();
        final scene = Scene();
        final origin = SceneNode(name: 'stage');
        scene.add(origin);
        final renderer = Renderer.create(device: device);
        final driver = XrDriver(
          settings: XrSettings(
            session: FakeXrSession(),
            request: XrSessionRequest(
              mode: XrCapability.immersiveAr,
              optional: <XrCapability>{if (asked) XrCapability.depthOcclusion},
            ),
            swapchain: const XrSwapchainRequest(width: 16, height: 16),
          ),
          renderer: renderer,
          origin: origin,
        );
        final input = InputState();
        await driver.start(input: input);
        await settle();
        driver.beginFrame(input);
        final result = renderer.render(
          width: 32,
          height: 16,
          scene: scene,
          views: driver.views,
        );
        await driver.endFrame();
        await driver.close();
        return <String>[for (final pass in result.passes) pass.name];
      }

      expect(
        await passes(asked: true),
        containsAll(<String>['environment depth', 'environment occlusion']),
      );
      expect(
        await passes(asked: false),
        isNot(contains('environment occlusion')),
      );
    });

    test('a depth for each eye reaches the frame, each for its view', () async {
      EnvironmentDepth eye(int view) => EnvironmentDepth(
        width: 1,
        height: 1,
        distances: Float32List.fromList(<double>[1.0 + view]),
        view: view,
      );
      final eyes = <EnvironmentDepth>[eye(0), eye(1)];
      final frame = XrFrame(
        index: 0,
        predictedDisplaySeconds: 1.0,
        space: XrSpace.local,
        views: const <XrView>[],
        depths: eyes,
      );
      // The single depth a reader of one image takes is the first eye's.
      expect(frame.depth, same(eyes.first));
      expect(() => frame.depths.add(eye(2)), throwsUnsupportedError);
      final device = _device();
      final origin = SceneNode(name: 'stage');
      Scene().add(origin);
      final driver = XrDriver(
        settings: XrSettings(
          session: FakeXrSession(
            frameAt: (session, index) {
              final standard = FakeXrSession.standardFrame(session, index);
              return XrFrame(
                index: index,
                predictedDisplaySeconds: standard.predictedDisplaySeconds,
                space: standard.space,
                views: standard.views,
                depths: eyes,
              );
            },
          ),
          request: const XrSessionRequest(
            mode: XrCapability.immersiveAr,
            optional: <XrCapability>{XrCapability.depthOcclusion},
          ),
          swapchain: const XrSwapchainRequest(width: 16, height: 16),
        ),
        renderer: Renderer.create(device: device),
        origin: origin,
      );
      final input = InputState();
      await driver.start(input: input);
      await settle();
      driver.beginFrame(input);
      // Mutation: hand the node the frame's single depth alone, and the
      // right eye is drawn as if nothing of the room were in front of it.
      expect(driver.environmentDepth.depths, eyes);
      expect(driver.environmentDepth.depth, same(eyes.first));
      await driver.endFrame();
      await driver.close();
    });

    test('a panel is sent only as a layer kind the session composes', () async {
      final device = _device();
      final origin = SceneNode(name: 'stage');
      final session = FakeXrSession(
        capabilities: <XrCapability>{
          XrCapability.immersiveVr,
          XrCapability.quadLayers,
        },
      );
      final quad = XrPanel(child: const SizedBox(), pose: RigidPose.identity());
      final band = XrPanel(
        child: const SizedBox(),
        pose: RigidPose.identity(),
        shape: XrPanelShape.cylinder,
      );
      final drawn = <int>[];
      final driver = XrDriver(
        settings: XrSettings(
          session: session,
          panels: <XrPanel>[quad, band],
          swapchain: const XrSwapchainRequest(width: 16, height: 16),
        ),
        renderer: Renderer.create(device: device),
        origin: origin,
        drawPanel: (XrPanelRequest panel) async {
          drawn.add(panel.width);
          return device.createTexture(
            RenderTargetDescriptor(
              width: panel.width,
              height: panel.height,
              format: TextureFormat.r8g8b8a8UNormInt,
            ),
          );
        },
      );
      final input = InputState();
      await driver.start(input: input);
      await settle();
      for (var i = 0; i < 3; i++) {
        driver.beginFrame(input);
        input.endStep();
        await driver.endFrame();
        await settle();
      }
      // Mutation: send every panel whatever the session reports and the
      // cylinder this runtime cannot compose is in the frame.
      final last = session.ended.last.layers;
      expect(last.whereType<XrCylinderLayer>(), isEmpty);
      expect(last.whereType<XrQuadLayer>(), hasLength(1));
      expect(drawn, hasLength(1), reason: 'a panel never sent is not drawn');
      await driver.close();
    });
  });

  group('anchors', () {
    test('an anchor is kept in a level and found again next session', () async {
      final store = <String, XrAnchor>{};
      final first = FakeXrSession(anchorStore: store);
      await first.start(const XrSessionRequest());
      final anchor = await first.placeAnchor(
        XrAnchorRequest(
          pose: RigidPose(
            position: Vector3(0.4, 0.9, -1.2),
            orientation: Quaternion(0.0, 0.38268343236, 0.0, 0.92387953251),
          ),
          geo: GeoOrigin(latitude: 0.9, longitude: 0.5, altitude: 120.0),
        ),
      );
      final level = Level(entities: <EntityDef>[anchor.toEntity()]);
      final read = Level.fromJson(level.toJson());
      final kept = XrAnchor.fromEntity(
        read.entities.singleWhere((e) => e.type == XrAnchor.entityType),
      );
      // Mutation: write the anchor's position only and the turn is lost.
      expect(kept.id, anchor.id);
      expect(kept.pose, anchor.pose);
      expect(kept.geo, anchor.geo);

      final second = FakeXrSession(anchorStore: store);
      await second.start(const XrSessionRequest());
      final restored = await second.restoreAnchor(kept.id);
      expect(restored!.pose, kept.pose);
      expect(await second.restoreAnchor('nobody'), isNull);
    });

    test('an outdoor anchor stands where its place is in the world', () {
      // Mutation: answer the anchor's own pose, or the origin's place, and
      // a bench placed by latitude stands a hundred metres off.
      // Radians: 52° north, and about a hundred metres further north.
      final site = GeoOrigin(latitude: 0.9076, longitude: 0.2269, altitude: 40);
      final north = GeoOrigin(
        latitude: 0.9076 + 1.566e-5,
        longitude: 0.2269,
        altitude: 40.0,
      );
      final anchor = XrAnchor(
        id: 'bench',
        pose: RigidPose.identity(),
        geo: north,
      );
      final world = WorldProperties(geoOrigin: site);

      final at = anchor.placeIn(world)!;
      expect(at, site.positionOf(north));
      expect(at.z, closeTo(-100.0, 1.5), reason: 'north is −z');
      expect(at.x.abs(), lessThan(0.01));

      // Nowhere to stand: a world nowhere in particular, an anchor placed by
      // no place on the Earth.
      expect(anchor.placeIn(WorldProperties()), isNull);
      expect(
        XrAnchor(id: 'indoor', pose: RigidPose.identity()).placeIn(world),
        isNull,
      );
    });

    test('a runtime without anchors or haptics refuses them by name', () async {
      final session = FakeXrSession(
        capabilities: <XrCapability>{XrCapability.immersiveVr},
      );
      await session.start(const XrSessionRequest());
      await expectLater(
        session.placeAnchor(XrAnchorRequest(pose: RigidPose.identity())),
        throwsA(
          isA<UnsupportedCapabilityException>().having(
            (e) => e.feature,
            'feature',
            XrCapability.anchors,
          ),
        ),
      );
      expect(
        () => session.vibrate(const XrHaptic(hand: XrHand.left)),
        throwsA(isA<UnsupportedCapabilityException>()),
      );
      final buzzing = FakeXrSession()
        ..vibrate(const XrHaptic(hand: XrHand.right));
      expect(buzzing.pulses.single.hand, XrHand.right);
      expect(XrCapability.byName('anchors'), XrCapability.anchors);
      expect(XrCapability.values, hasLength(15));
    });
  });

  test('a session written against the contract alone gets every default', () {
    final bare = _Bare();
    expect(
      () => bare.createSwapchain(const XrSwapchainRequest(width: 1, height: 1)),
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    expect(
      bare.restoreAnchor('a'),
      throwsA(isA<UnsupportedCapabilityException>()),
    );
    final settings = XrSettings(
      session: bare,
      mainLight: LightNode(),
    ).copyWith(clearMainLight: true, near: 0.1);
    expect(settings.mainLight, isNull);
    expect(settings.near, 0.1);
    unawaited(bare.end());
  });
}

/// A runtime that implements only what it must.
final class _Bare extends XrSession {
  @override
  String get runtimeName => 'bare';

  @override
  Set<XrCapability> get capabilities => const <XrCapability>{
    XrCapability.inline,
  };

  @override
  XrSessionState get state => XrSessionState.idle;

  @override
  Stream<XrSessionState> get states => const Stream<XrSessionState>.empty();

  @override
  Future<void> start(XrSessionRequest request) async =>
      requireCapabilities(request);

  @override
  Future<XrFrame> waitFrame() => Completer<XrFrame>().future;

  @override
  void endFrame(XrFrameEnd end) {}

  @override
  Future<void> end() async {}
}
