/// [Flutter3dFlameWidget] builds and ticks both layers without throwing.
///
/// **These were skipped as hanging, and do not hang.** A Flame
/// `GameWidget` under `flutter_test` was said to hang in this environment,
/// and the evidence was a test runner that ran for its whole timeout with
/// no output. Run with `flutter test` directly, both finish in seconds: the
/// runner, not Flame, was what stood still. With the skip in place the
/// package's own host widget had no test at all.
library;

import 'package:flame/game.dart';
import 'package:flame_flutter3d/flame_flutter3d.dart';
import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show DeviceReading, DeviceReadings, SceneSurface, ThermalState;
import 'package:flutter3d_app/testing.dart' show ScriptedDeviceReadings;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('an empty game and an empty scene compose and tick', (
    tester,
  ) async {
    final camera = CameraNode(name: 'eye');
    var ticks = 0;

    await tester.pumpWidget(
      MaterialApp(
        home: Flutter3dFlameWidget(
          game: FlameGame(),
          camera: camera,
          buildScene: (device) => Scene(),
          onTick: (double dt) => ticks++,
          width: 32,
          height: 24,
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(GameWidget<FlameGame>), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 16));

    expect(ticks, greaterThan(0));
  });

  testWidgets('an existing device and renderer are reused, not reopened', (
    tester,
  ) async {
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final camera = CameraNode(name: 'eye');
    GraphicsDevice? seen;

    await tester.pumpWidget(
      MaterialApp(
        home: Flutter3dFlameWidget(
          game: FlameGame(),
          camera: camera,
          existing: BorrowedRenderer(device: device, renderer: renderer),
          buildScene: (d) {
            seen = d;
            return Scene();
          },
        ),
      ),
    );
    await tester.pump();

    expect(seen, same(device), reason: 'no second device should open');
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a rebuild with another camera draws through it', (tester) async {
    // A cut to a second camera, or a new sky, handed in from above: both
    // went into the view once and a rebuild changed nothing on screen.
    //
    // Mutation: build the view once, in initState.
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final first = CameraNode(name: 'first');
    final second = CameraNode(name: 'second');
    final game = FlameGame();
    final scene = Scene();

    Widget host(CameraNode camera) => MaterialApp(
      home: Flutter3dFlameWidget(
        game: game,
        camera: camera,
        existing: BorrowedRenderer(device: device, renderer: renderer),
        buildScene: (_) => scene,
      ),
    );

    await tester.pumpWidget(host(first));
    await tester.pumpWidget(host(second));
    await tester.pump();

    final surface = tester.widget<SceneSurface>(find.byType(SceneSurface));
    expect(surface.view.camera, same(second));
    expect(scene.cameras, contains(second));
  });

  testWidgets('Flame\'s overlays are shown over both layers', (tester) async {
    // A pause menu over the 3D layer needed a second Stack of the host's
    // own; the GameWidget already draws overlays, and was never given them.
    //
    // Mutation: build the GameWidget without the overlay map.
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final camera = CameraNode();
    await tester.pumpWidget(
      MaterialApp(
        home: Flutter3dFlameWidget(
          game: FlameGame(),
          camera: camera,
          existing: BorrowedRenderer(device: device, renderer: renderer),
          buildScene: (_) => Scene(),
          overlayBuilderMap: <String, OverlayWidgetBuilder<FlameGame>>{
            'pause': (context, game) => const Text('PAUSED'),
          },
          initialActiveOverlays: const <String>['pause'],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('PAUSED'), findsOneWidget);
  });

  testWidgets('new overlay builders under the same names reach the screen '
      'without a new GameWidget', (tester) async {
    // A map written inline in a parent's build is new every rebuild, and a
    // new GameWidget for it had Flame update the game again from layout.
    //
    // Mutation: pass the config's map to GameWidget directly and keep it;
    // the overlay goes on saying "score 1".
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final camera = CameraNode();
    final game = FlameGame();
    final scene = Scene();
    Widget host(int score) => MaterialApp(
      home: Flutter3dFlameWidget(
        game: game,
        camera: camera,
        existing: BorrowedRenderer(device: device, renderer: renderer),
        buildScene: (_) => scene,
        overlayBuilderMap: <String, OverlayWidgetBuilder<FlameGame>>{
          'score': (context, game) => Text('score $score'),
        },
        initialActiveOverlays: const <String>['score'],
      ),
    );

    await tester.pumpWidget(host(1));
    await tester.pump();
    final before = tester.widget(find.byType(GameWidget<FlameGame>));
    expect(find.text('score 1'), findsOneWidget);

    await tester.pumpWidget(host(2));
    await tester.pump();
    expect(find.text('score 2'), findsOneWidget);
    expect(
      tester.widget(find.byType(GameWidget<FlameGame>)),
      same(before),
      reason: 'the same names keep the same GameWidget',
    );
  });

  testWidgets('a host that did not start does not tick a game another host '
      'is showing', (tester) async {
    // Its clock went into the game from its first build, and every update
    // then called both hosts' onTick.
    //
    // Mutation: add the clock before the host is ready.
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final game = FlameGame();
    var shown = 0;
    var failed = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: <Widget>[
            Expanded(
              child: Flutter3dFlameWidget(
                game: game,
                camera: CameraNode(),
                existing: BorrowedRenderer(device: device, renderer: renderer),
                buildScene: (_) => Scene(),
                onTick: (double _) => shown++,
              ),
            ),
            Expanded(
              child: Flutter3dFlameWidget(
                game: game,
                camera: CameraNode(),
                existing: BorrowedRenderer(device: device, renderer: renderer),
                buildScene: (_) => throw StateError('no level'),
                onTick: (double _) => failed++,
              ),
            ),
          ],
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(shown, greaterThan(0));
    expect(failed, 0);
  });

  testWidgets('a host that goes lets go of the game it drew for', (
    tester,
  ) async {
    // Compared by `identical` against a fresh tear-off, which never is, the
    // game kept calling back into, and holding, the disposed host. The host
    // now holds a `Registration` and cancels it.
    //
    // Mutation: drop the host's `addRedrawer3d`, and a paused game's
    // `redraw3d` draws nothing.
    final device = CpuDevice(
      width: 32,
      height: 24,
      shaders: CpuShaderLibrary(builtinCpuShaders()),
    );
    final renderer = Renderer.create(device: device);
    final game = _Owned();
    await tester.pumpWidget(
      MaterialApp(
        home: Flutter3dFlameWidget(
          game: game,
          existing: BorrowedRenderer(device: device, renderer: renderer),
          buildScene: (_) => Scene(),
        ),
      ),
    );
    await tester.pump();
    game.redraw3d();
    expect(tester.binding.hasScheduledFrame, isTrue);
    await tester.pump();

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    game.redraw3d();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  group('a quality controller', () {
    late DeviceReadings platform;
    late ScriptedDeviceReadings readings;

    setUp(() {
      platform = DeviceReadings.instance;
      readings = ScriptedDeviceReadings();
      DeviceReadings.instance = readings;
    });

    tearDown(() => DeviceReadings.instance = platform);

    Widget host(AdaptiveQuality? quality) {
      final device = CpuDevice(
        width: 32,
        height: 24,
        shaders: CpuShaderLibrary(builtinCpuShaders()),
      );
      return MaterialApp(
        home: Flutter3dFlameWidget(
          game: FlameGame(),
          camera: CameraNode(),
          existing: BorrowedRenderer(
            device: device,
            renderer: Renderer.create(device: device),
          ),
          buildScene: (_) => Scene(),
          quality: quality,
        ),
      );
    }

    Future<void> frames(WidgetTester tester, int count) async {
      for (var i = 0; i < count; i++) {
        await tester.pump(const Duration(microseconds: 16667));
      }
    }

    testWidgets('hears every frame the 3D layer draws, with the device\'s '
        'heat', (tester) async {
      // The host timed no frames, so a Flame game's preset on auto stayed at
      // its top row however slow the device. Mutation: leave
      // `_recordQuality` out of `onFrameDrawn`, and the controller hears
      // nothing.
      final spy = _Spy();
      final quality = AdaptiveQuality(
        QualityTable.of(DeviceClass.phone),
        settings: const AdaptiveQualitySettings(enabled: true),
        policy: spy,
      );
      await tester.pumpWidget(host(quality));
      await frames(tester, 4);
      expect(spy.pressures, isNotEmpty);
      expect(spy.pressures, everyElement(isNull));

      readings.reading = const DeviceReading(thermal: ThermalState.serious);
      await frames(tester, 3);
      expect(spy.pressures.last, ThermalState.serious.headroom);
      expect(spy.micros, everyElement(greaterThanOrEqualTo(0)));
    });

    testWidgets('draws each frame at the row it chose', (tester) async {
      // Mutation: hand the surface `_settings` rather than
      // `_drawnSettings`, and the choice changes nothing on the screen.
      final table = QualityTable.of(DeviceClass.phone);
      final small = table.rows.indexWhere(
        (QualityRow row) => row.setting.renderScale <= 0.75,
      );
      expect(small, greaterThan(0));
      final quality = AdaptiveQuality(
        table,
        settings: const AdaptiveQualitySettings(enabled: true),
        policy: _Spy(pick: small),
      );
      await tester.pumpWidget(host(quality));
      await frames(tester, 4);
      expect(quality.index, small);
      final surface = tester.widget<SceneSurface>(find.byType(SceneSurface));
      expect(
        surface.settings().renderScale,
        closeTo(table.rows[small].setting.renderScale, 1e-9),
      );
    });

    testWidgets('none given, the device is never read for one', (tester) async {
      await tester.pumpWidget(host(null));
      await frames(tester, 4);
      final surface = tester.widget<SceneSurface>(find.byType(SceneSurface));
      expect(surface.settings().renderScale, 1.0);
      expect(readings.samples, 0);
    });
  });
}

final class _Owned extends FlameGame with HasFlutter3d {}

/// A policy that writes down what it was told and answers [pick].
final class _Spy extends QualityPolicy {
  _Spy({this.pick});

  final int? pick;
  final List<double?> pressures = <double?>[];
  final List<int> micros = <int>[];

  @override
  int? choose(QualityContext context) {
    pressures.add(context.thermalPressure);
    micros.add(context.micros);
    return pick;
  }
}
