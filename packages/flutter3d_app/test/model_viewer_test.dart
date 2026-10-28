/// `ModelViewer3D`, a product viewer in one widget: a GLTF read over the
/// network with nothing registered, its progress and its poster, a scheme
/// the application registered, a model that will not load, hotspots, the
/// framing, the environment, a still, and a page that scrolls under it.
///
///     flutter test test/model_viewer_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show StringCodec;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart'
    show NavCubeRegion, ViewBookmark;
import 'package:flutter_test/flutter_test.dart';

/// A triangle from (0, 0, 0) to (1, 1, 0) in a `.gltf` whose buffer is a
/// sibling file, `tri.bin`.
final Uint8List _gltf = Uint8List.fromList(
  utf8.encode(
    jsonEncode(<String, Object?>{
      'asset': <String, Object?>{'version': '2.0'},
      'buffers': <Object?>[
        <String, Object?>{'uri': 'tri.bin', 'byteLength': 36},
      ],
      'bufferViews': <Object?>[
        <String, Object?>{'buffer': 0, 'byteLength': 36},
      ],
      'accessors': <Object?>[
        <String, Object?>{
          'bufferView': 0,
          'componentType': 5126,
          'count': 3,
          'type': 'VEC3',
          'min': <double>[0, 0, 0],
          'max': <double>[1, 1, 0],
        },
      ],
      'meshes': <Object?>[
        <String, Object?>{
          'name': 'Seat',
          'primitives': <Object?>[
            <String, Object?>{
              'attributes': <String, Object?>{'POSITION': 0},
            },
          ],
        },
      ],
      'nodes': <Object?>[
        <String, Object?>{'mesh': 0, 'name': 'Seat'},
      ],
      'scenes': <Object?>[
        <String, Object?>{
          'nodes': <int>[0],
        },
      ],
      'scene': 0,
    }),
  ),
);

final Uint8List _bin = Float32List.fromList(<double>[
  0, 0, 0, //
  1, 0, 0, //
  0, 1, 0, //
]).buffer.asUint8List();

/// The files a `mem:` path names.
final Map<String, Uint8List> _memory = <String, Uint8List>{
  'tri.gltf': _gltf,
  'tri.bin': _bin,
};

/// Held, when set, before a `mem:` file is handed over: a slow read.
Completer<void>? _gate;

/// A source of the application's own, reading [_memory].
final class _MemorySource extends AssetSource {
  _MemorySource(this.path);

  final String path;

  @override
  String get key => 'mem:$path';

  @override
  Future<Uint8List> read(AssetRead request) async {
    final bytes = _memory[path];
    if (bytes == null) throw AssetNotFoundException(key);
    request.progress(bytes.length ~/ 2, total: bytes.length);
    if (_gate case final gate?) await gate.future;
    return bytes;
  }

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => _memory[request.uri]!;
}

CpuDevice _device() => CpuDevice(
  width: 64,
  height: 48,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

const ViewSettings _view = ViewSettings(
  frames: FrameDemand.onRequest,
  warmUp: false,
);

Widget _app(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(800, 600)),
    child: Center(child: SizedBox(width: 320, height: 240, child: child)),
  ),
);

ModelViewer3D _viewer(
  String src, {
  ModelViewer3DController? controller,
  CpuDevice? device,
  List<ModelDecoders> decoders = const <ModelDecoders>[],
  Widget? placeholder,
  List<Hotspot3D> hotspots = const <Hotspot3D>[],
  void Function(ModelViewerProgress)? onProgress,
  void Function(Model3DFailure)? onError,
  ViewerEnvironment environment = ViewerEnvironment.neutral,
  bool autoRotate = false,
  bool showsEnvironment = false,
  void Function(ModelViewerTap)? onTap,
  ViewSettings view = _view,
}) => ModelViewer3D(
  source: src,
  controller: controller,
  device: DeviceSettings(device: device ?? _device(), presenter: _noPresenter),
  view: view,
  plugins: PluginSettings(registries: decoders),
  placeholder: placeholder,
  hotspots: hotspots,
  onProgress: onProgress,
  onError: onError,
  onTap: onTap,
  environment: environment,
  autoRotate: autoRotate,
  showsEnvironment: showsEnvironment,
);

ModelDecoders _withMemory() =>
    ModelDecoders()..addSource('mem', _MemorySource.new);

/// Pumps, letting real work (an isolate, a socket) run between frames,
/// until [done] or two seconds of it.
Future<void> _settle(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 80 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 25)),
    );
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  group('over the network, with nothing registered', () {
    late HttpServer server;
    final paths = <String>[];
    HttpOverrides? overrides;

    setUp(() {
      // The test binding answers every request with 400; this file talks
      // to a real server on the loopback.
      overrides = HttpOverrides.current;
      HttpOverrides.global = null;
    });

    tearDown(() {
      HttpOverrides.global = overrides;
    });

    Future<Uri> serve(WidgetTester tester) async {
      server = (await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      ))!;
      server.listen((HttpRequest request) async {
        paths.add(request.uri.path);
        final file = switch (request.uri.path) {
          '/models/tri.gltf' => _gltf,
          '/models/tri.bin' => _bin,
          _ => null,
        };
        if (file == null) {
          request.response.statusCode = 404;
        } else {
          request.response
            ..contentLength = file.length
            ..add(file);
        }
        await request.response.close();
      });
      addTearDown(() => tester.runAsync(() => server.close(force: true)));
      return Uri.parse('http://127.0.0.1:${server.port}/models/');
    }

    testWidgets('a GLTF loads with progress, the poster goes, and the camera '
        'is framed on it', (tester) async {
      // Mutation: read the URL as an asset path, and the viewer fails.
      final base = await serve(tester);
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      final heard = <ModelViewerProgress>[];
      await tester.pumpWidget(
        _app(
          _viewer(
            base.resolve('tri.gltf').toString(),
            controller: controller,
            placeholder: const Text('poster'),
            onProgress: heard.add,
          ),
        ),
      );
      await tester.pump();
      expect(find.text('poster'), findsOneWidget);

      await _settle(tester, () => controller.progress.isDone);
      expect(controller.progress.isDone, isTrue, reason: '${heard.last}');
      expect(controller.instance, isNotNull);
      expect(paths, contains('/models/tri.bin'), reason: 'the sibling file');
      await tester.pump();
      expect(find.text('poster'), findsNothing);

      final states = heard.map((ModelViewerProgress p) => p.state).toList();
      expect(states.first, AssetLoadState.loading);
      expect(states, contains(AssetLoadState.decoded));
      expect(states.last, AssetLoadState.uploaded);
      expect(heard.any((ModelViewerProgress p) => p.bytes != null), isTrue);
      final fractions = heard
          .map((ModelViewerProgress p) => p.fraction)
          .whereType<double>()
          .toList();
      expect(fractions, orderedEquals(List<double>.of(fractions)..sort()));

      // The middle of the triangle's box.
      await tester.pump(const Duration(milliseconds: 16));
      final target = controller.orbit.target;
      expect(target.x, closeTo(0.5, 1e-3));
      expect(target.y, closeTo(0.5, 1e-3));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a 404 is a model that would not load, said in a line', (
      tester,
    ) async {
      final base = await serve(tester);
      final failures = <Model3DFailure>[];
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(
          _viewer(
            base.resolve('missing.glb').toString(),
            controller: controller,
            onError: failures.add,
          ),
        ),
      );
      await _settle(tester, () => failures.isNotEmpty);
      expect(failures.single.error, isA<AssetNotFoundException>());
      expect(controller.progress.hasFailed, isTrue);
      await tester.pump();
      expect(find.text('This model would not load.'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('the progress is drawn while the file arrives, and goes once '
      'the model is in', (tester) async {
    // Mutation: drop the read's progress listener in `_load`, and the bar
    // never says how much has arrived.
    _gate = Completer<void>();
    addTearDown(() => _gate = null);
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        ModelViewer3D(
          source: 'mem:tri.gltf',
          controller: controller,
          device: DeviceSettings(device: _device(), presenter: _noPresenter),
          view: _view,
          plugins: PluginSettings(registries: <ModelDecoders>[_withMemory()]),
          progressBuilder: (BuildContext context, ModelViewerProgress p) =>
              Text('${p.state.name} ${p.fraction?.toStringAsFixed(2)}'),
        ),
      ),
    );
    await _settle(tester, () => controller.progress.bytes != null);
    await tester.pump();
    expect(find.text('loading 0.45'), findsOneWidget);
    _gate!.complete();
    await _settle(tester, () => controller.progress.isDone);
    await tester.pump();
    expect(find.textContaining('loading'), findsNothing);
    expect(find.textContaining('uploaded'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scheme the application registered is read by its source', (
    tester,
  ) async {
    // Mutation: ignore the view's decoders, and `mem:` is read as an asset.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[_withMemory()],
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    expect(controller.instance?.meshes, hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an https source the application registered wins over the '
      'viewer\'s own', (tester) async {
    final asked = <String>[];
    final decoders = ModelDecoders()
      ..addSource('https', (String path) {
        asked.add(path);
        return _MemorySource('tri.gltf');
      });
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _viewer(
          'https://cdn.example/tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[decoders],
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    expect(asked, <String>['//cdn.example/tri.gltf']);
    expect(controller.progress.isDone, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a saved view and a navigation cube turn the viewer\'s camera '
      'through its orbit\'s pose', (tester) async {
    // Mutation: drop `flyToPose` from the orbit's controller, and a viewer
    // has no way to put a bookmark back short of reaching under it.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[_withMemory()],
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    await tester.pump(const Duration(milliseconds: 16));
    final framed = ViewBookmark.capture(
      name: 'framed',
      pose: controller.orbit.pose,
    );

    final top = NavCubeRegion(0, 1, 0).view(currentYaw: controller.orbit.yaw);
    controller.orbit.flyToPose(
      top.poseFrom(controller.orbit.pose),
      duration: Duration.zero,
    );
    await tester.pump();
    expect(controller.orbit.pitch, greaterThan(framed.pitch));
    expect(controller.orbit.pose.target, framed.target, reason: 'same point');

    controller.orbit.flyToPose(framed.pose, duration: Duration.zero);
    await tester.pump();
    expect(controller.orbit.pose, framed.pose);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('hotspots show once the model is in', (tester) async {
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[_withMemory()],
          hotspots: <Hotspot3D>[
            Hotspot3D(
              point: Vector3(0.25, 0.25, 0.0),
              normal: Vector3(0.0, 0.0, 1.0),
              child: const Text('Seat'),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Seat'), findsNothing, reason: 'no model to pin it to');
    await _settle(tester, () => controller.progress.isDone);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Seat'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap on the model hands the surface point to pin a hotspot '
      'at', (tester) async {
    // Mutation: drop the viewer's onTap, and nothing is told.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final taps = <ModelViewerTap>[];
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[_withMemory()],
          onTap: taps.add,
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 16));
    // Where a point well inside the triangle is on the glass.
    final camera = controller.scene!.camera;
    final box = tester.getRect(find.byType(ModelViewer3D));
    final at = projectPoint(
      camera.viewProjection(box.width / box.height),
      Vector3(0.25, 0.25, 0.0),
      width: box.width,
      height: box.height,
    )!;
    await tester.tapAt(box.topLeft + Offset(at.x, at.y));
    await tester.pump();
    expect(taps, hasLength(1));
    final spot = taps.single.hotspot(const Text('here'));
    expect(spot.point.x, closeTo(0.25, 0.05));
    expect(spot.point.y, closeTo(0.25, 0.05));
    expect(spot.point.z, closeTo(0.0, 1e-4));
    expect(spot.normal!.z.abs(), closeTo(1.0, 1e-4));
    expect(taps.single.part?.name, 'Seat');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a tap on the half a section cut away passes through it, and '
      'one on the half it keeps lands', (tester) async {
    // Mutation: cast the tap without the view's clipping, and the cut-away
    // corner of the triangle still answers.
    Future<List<ModelViewerTap>> tapWith(ClipPlane plane) async {
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      final taps = <ModelViewerTap>[];
      await tester.pumpWidget(
        _app(
          _viewer(
            'mem:tri.gltf',
            controller: controller,
            decoders: <ModelDecoders>[_withMemory()],
            onTap: taps.add,
            view: _view.copyWith(
              settings: RenderSettings(
                clipping: ClippingSettings(planes: <ClipPlane>[plane]),
              ),
            ),
          ),
        ),
      );
      await _settle(tester, () => controller.progress.isDone);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      final camera = controller.scene!.camera;
      final box = tester.getRect(find.byType(ModelViewer3D));
      final at = projectPoint(
        camera.viewProjection(box.width / box.height),
        Vector3(0.25, 0.25, 0.0),
        width: box.width,
        height: box.height,
      )!;
      await tester.tapAt(box.topLeft + Offset(at.x, at.y));
      await tester.pump();
      await tester.pumpWidget(const SizedBox());
      return taps;
    }

    // Keeps x ≥ 0.5: the tapped point at x = 0.25 is cut away.
    final cut = await tapWith(
      ClipPlane(
        normal: Vector3(1, 0, 0),
        point: const WorldPosition(0.5, 0, 0),
      ),
    );
    expect(cut, isEmpty);
    // Keeps x ≥ 0: the same point stays, and the tap lands on it.
    final kept = await tapWith(ClipPlane(normal: Vector3(1, 0, 0)));
    expect(kept, hasLength(1));
    expect(kept.single.part?.name, 'Seat');
  });

  testWidgets('the environment lights the scene, and none leaves it flat', (
    tester,
  ) async {
    // Mutation: skip `_applyEnvironment`, and the scene reflects nothing.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final device = _device();
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          device: device,
          decoders: <ModelDecoders>[_withMemory()],
        ),
      ),
    );
    await _settle(tester, () => controller.scene != null);
    final scene = controller.scene!.scene;
    final cube = scene.environment;
    expect(cube, isNotNull);
    expect(scene.environmentLevels, greaterThan(0));

    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          device: device,
          decoders: <ModelDecoders>[_withMemory()],
          environment: ViewerEnvironment.none,
        ),
      ),
    );
    expect(scene.environment, isNull);

    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          device: device,
          decoders: <ModelDecoders>[_withMemory()],
          environment: ViewerEnvironment.studio,
        ),
      ),
    );
    expect(scene.environment, isNotNull);
    expect(scene.environment, isNot(same(cube)), reason: 'built anew');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('an HDR source lights the scene in floats at a reflection\'s '
      'size, turned, and a preset after it starts unturned', (tester) async {
    // Mutation: drop the `Environment3D` child, and the scene keeps no
    // environment for a source, as it did when `sky == null` meant none.
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    final device = _device();
    const w = 16;
    const h = 8;
    final studio = HdrImage(
      width: w,
      height: h,
      rgb: Float32List.fromList(<double>[
        for (var i = 0; i < w * h; i++)
          ...List<double>.filled(3, i % w == 8 ? 50.0 : 0.5),
      ]),
    );
    final hdr = ViewerEnvironment.source(
      EnvironmentSource.hdr(studio),
      rotation: 0.75,
    );
    expect(hdr.isNone, isFalse);
    expect(hdr.sky, isNull);
    expect(ViewerEnvironment.none.isNone, isTrue);
    expect(
      hdr,
      ViewerEnvironment.source(EnvironmentSource.hdr(studio), rotation: 0.75),
    );
    expect(hdr, isNot(ViewerEnvironment.source(EnvironmentSource.hdr(studio))));

    Widget viewer(ViewerEnvironment environment) => _app(
      _viewer(
        'mem:tri.gltf',
        controller: controller,
        device: device,
        decoders: <ModelDecoders>[_withMemory()],
        environment: environment,
      ),
    );
    await tester.pumpWidget(viewer(hdr));
    await _settle(tester, () => controller.scene?.scene.environment != null);
    final scene = controller.scene!.scene;
    final cube = scene.environment;
    expect(cube, isNotNull);
    expect(cube!.format, device.hdrColorFormat, reason: 'kept in floats');
    // Mutation: build at the gradient's thirty-two, and a varnish blurs.
    expect(cube.width, ViewerEnvironment.sourceSize);
    expect(scene.environmentRotation, 0.75);

    await tester.pumpWidget(viewer(ViewerEnvironment.studio));
    await tester.pump();
    expect(scene.environment, isNotNull);
    expect(scene.environment, isNot(same(cube)));
    // Mutation: leave the turn the source had on the gradient after it.
    expect(scene.environmentRotation, 0.0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the environment can stand behind the model', (tester) async {
    final device = _device();
    SkySettings sky() =>
        tester.widget<Scene3D>(find.byType(Scene3D)).view.settings.sky;
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          device: device,
          decoders: <ModelDecoders>[_withMemory()],
        ),
      ),
    );
    expect(sky().showsEnvironment, isFalse, reason: 'off by default');

    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          device: device,
          decoders: <ModelDecoders>[_withMemory()],
          showsEnvironment: true,
        ),
      ),
    );
    expect(sky().enabled, isTrue);
    expect(sky().showsEnvironment, isTrue);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a still of the view, at the size asked', (tester) async {
    final controller = ModelViewer3DController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        _viewer(
          'mem:tri.gltf',
          controller: controller,
          decoders: <ModelDecoders>[_withMemory()],
        ),
      ),
    );
    await _settle(tester, () => controller.progress.isDone);
    final image = (await tester.runAsync<ui.Image>(
      () => controller.capture(width: 16, height: 12),
    ))!;
    expect((image.width, image.height), (16, 12));
    image.dispose();
    await tester.pumpWidget(const SizedBox());
  });

  group('in a page that scrolls', () {
    Widget page(ModelViewer3DController controller) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: ListView(
          children: <Widget>[
            SizedBox(
              height: 300,
              child: _viewer(
                'mem:tri.gltf',
                controller: controller,
                decoders: <ModelDecoders>[_withMemory()],
                autoRotate: true,
              ),
            ),
            const SizedBox(height: 2000),
          ],
        ),
      ),
    );

    testWidgets('a vertical drag scrolls the page, the turntable holds while '
        'it moves and turns again after', (tester) async {
      // Mutation: drop the scroll listener, and the turntable turns under a
      // moving page.
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(page(controller));
      await _settle(tester, () => controller.progress.isDone);
      final pitch = controller.orbit.pitch;
      // A finger moves a few pixels an event: the list's drag, which needs
      // less travel than a turn, takes it first.
      final gesture = await tester.startGesture(const Offset(400, 150));
      for (var i = 0; i < 16; i++) {
        await gesture.moveBy(const Offset(0, -5));
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(controller.orbit.isAutoRotating, isFalse);
      // Held still before it lifts, so the list does not fling on.
      await tester.pump(const Duration(milliseconds: 300));
      await gesture.up();
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      final list = tester.state<ScrollableState>(find.byType(Scrollable));
      expect(list.position.pixels, greaterThan(0.0));
      expect(controller.orbit.isAutoRotating, isTrue);
      expect(
        controller.orbit.pitch,
        closeTo(pitch, 1e-9),
        reason: 'the drag did not tilt the camera',
      );
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the mouse wheel scrolls the page and leaves the camera '
        'where it is', (tester) async {
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(page(controller));
      await _settle(tester, () => controller.progress.isDone);
      await tester.pump(const Duration(milliseconds: 16));
      final distance = controller.orbit.distance;
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(mouse.hover(const Offset(400, 150)));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, 120)));
      await tester.pump(const Duration(milliseconds: 16));
      expect(controller.orbit.distance, closeTo(distance, 1e-9));
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('a page of viewers under a scope reads its model once', (
    tester,
  ) async {
    // Mutation: load each viewer's asset on its own, and the bundle is
    // asked once a viewer.
    final document = (await tester.runAsync(
      () => loadModelByPath('mem:tri.gltf', decoders: _withMemory()),
    ))!;
    final f3d = F3dWriter(document).write();
    final asked = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (ByteData? message) async {
          final key = Uri.decodeFull(
            const StringCodec().decodeMessage(message) ?? '',
          );
          asked.add(key);
          return key == 'flutter3d_generated/tri.f3d'
              ? ByteData.sublistView(f3d)
              : null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', null),
    );
    final controllers = <ModelViewer3DController>[
      ModelViewer3DController(),
      ModelViewer3DController(),
    ];
    for (final controller in controllers) {
      addTearDown(controller.dispose);
    }
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(device: _device()),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Column(
            children: <Widget>[
              for (final controller in controllers)
                SizedBox(
                  width: 160,
                  height: 120,
                  child: ModelViewer3D(
                    source: 'assets_src/tri.gltf',
                    controller: controller,
                    device: const DeviceSettings(presenter: _noPresenter),
                    view: _view,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    await _settle(tester, () => controllers.every((c) => c.progress.isDone));
    expect(controllers.map((c) => c.progress.isDone), everyElement(isTrue));
    expect(
      asked.where((String key) => key == 'flutter3d_generated/tri.f3d'),
      hasLength(1),
    );
    await tester.pumpWidget(const SizedBox());
  });

  group('AR', () {
    final glb = Uri.parse('https://example.com/chair.glb');
    final usdz = Uri.parse('https://example.com/chair.usdz');
    Future<bool> opens(ViewerArLaunch launch) async => true;

    test('the launcher is told the address, the route and the title', () async {
      // Mutation: hand the launcher the bare address, or name the route by
      // anything but the platform, and it cannot tell Quick Look from
      // Scene Viewer.
      final told = <ViewerArLaunch>[];
      final ar = ViewerAr(
        usdz: usdz,
        glb: glb,
        title: 'Chair',
        launch: (ViewerArLaunch launch) async {
          told.add(launch);
          return true;
        },
      );
      try {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        expect(await ar.open(), isTrue);
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        expect(await ar.open(), isTrue);
        debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
        expect(await ar.open(), isFalse);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      expect(told.map((l) => l.route), <ViewerArRoute>[
        ViewerArRoute.quickLook,
        ViewerArRoute.sceneViewer,
      ]);
      expect(told.first.uri, usdz);
      expect(told.last.uri.host, 'arvr.google.com');
      expect(told.map((l) => l.title), everyElement('Chair'));
      expect(ViewerArRoute.byName('webXr'), ViewerArRoute.webXr);
      expect(ViewerArRoute.byName('lens'), isNull);
    });

    testWidgets('the AR button is built from the route it opens', (
      tester,
    ) async {
      final controller = ModelViewer3DController();
      addTearDown(controller.dispose);
      final told = <ViewerArLaunch>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        await tester.pumpWidget(
          _app(
            ModelViewer3D(
              source: 'mem:tri.gltf',
              controller: controller,
              device: DeviceSettings(
                device: _device(),
                presenter: _noPresenter,
              ),
              view: _view,
              plugins: PluginSettings(
                registries: <ModelDecoders>[_withMemory()],
              ),
              ar: ViewerAr(
                usdz: usdz,
                launch: (ViewerArLaunch launch) async {
                  told.add(launch);
                  return true;
                },
              ),
              arButtonBuilder: (BuildContext context, ViewerArButton button) =>
                  GestureDetector(
                    onTap: button.press,
                    child: Text('AR ${button.route.name}'),
                  ),
            ),
          ),
        );
        await _settle(tester, () => controller.progress.isDone);
        await tester.pump(const Duration(milliseconds: 16));
        expect(find.text('AR quickLook'), findsOneWidget);
        await tester.tap(find.text('AR quickLook'));
        await tester.pump();
        expect(told.single.route, ViewerArRoute.quickLook);
        await tester.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test(
      'Quick Look on iOS, Scene Viewer on Android, nothing on a desktop',
      () {
        final ar = ViewerAr(usdz: usdz, launch: opens, title: 'Chair');
        expect(
          ar.addressFor(TargetPlatform.iOS, web: false, source: '$glb'),
          usdz,
        );
        final android = ar.addressFor(
          TargetPlatform.android,
          web: false,
          source: '$glb',
        )!;
        expect(android.host, 'arvr.google.com');
        expect(android.queryParameters['file'], '$glb');
        expect(android.queryParameters['mode'], 'ar_preferred');
        expect(android.queryParameters['title'], 'Chair');
        expect(
          ar.addressFor(TargetPlatform.macOS, web: false, source: '$glb'),
          isNull,
        );
      },
    );

    test('a browser on Android opens the intent, with the fallback', () {
      final ar = ViewerAr(glb: glb, fallback: Uri.parse('https://shop/x'));
      final intent = ar.addressFor(TargetPlatform.android, web: true)!;
      expect(intent.scheme, 'intent');
      expect(
        '$intent',
        contains('package=com.google.android.googlequicksearchbox'),
      );
      expect(
        '$intent',
        contains('S.browser_fallback_url=https%3A%2F%2Fshop%2Fx'),
      );
      expect('$intent', endsWith(';end;'));
    });

    test('an app with no launcher offers none, nor a platform with no '
        'file', () {
      expect(
        ViewerAr(usdz: usdz).addressFor(TargetPlatform.iOS, web: false),
        isNull,
      );
      expect(
        ViewerAr(
          glb: glb,
          launch: opens,
        ).addressFor(TargetPlatform.iOS, web: false),
        isNull,
      );
      expect(
        ViewerAr(launch: opens).addressFor(
          TargetPlatform.android,
          web: false,
          source: 'http://insecure/a.glb',
        ),
        isNull,
        reason: 'Scene Viewer fetches over https only',
      );
    });
  });
}
