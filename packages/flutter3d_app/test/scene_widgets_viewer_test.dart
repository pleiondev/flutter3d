// A test, not a fixed step: it may time itself and check a result with
// the machine's own math.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A product viewer written as widgets: a button frames the model through
/// the orbit's controller and auto-rotate stops on a drag; a variant and a
/// hidden part change on a rebuild; the pointer hovers and presses parts;
/// something under the finger takes a drag before the orbit.
///
///     flutter test test/scene_widgets_viewer_test.dart
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart'
    show NavCubeRegion, ViewBookmark;
import 'package:flutter_test/flutter_test.dart';

const double _width = 160;
const double _height = 120;

CpuDevice _device() => CpuDevice(
  width: _width.toInt(),
  height: _height.toInt(),
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

/// The frames a scene drew and the steps it took, counted.
final class _Frames {
  int drawn = 0;
  int stepped = 0;

  Widget present(
    GraphicsDevice device,
    TextureHandle frame, {
    BoxFit fit = BoxFit.contain,
    FilterQuality quality = FilterQuality.low,
  }) {
    drawn++;
    return const SizedBox.expand();
  }
}

final engine.RenderMaterial _grey = engine.RenderMaterial(
  baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0),
);

Widget _scene(
  CpuDevice device,
  List<Widget> children, {
  required _Frames count,
  void Function(Scene3DController)? onCreated,
  Scene3DGestures gestures = const Scene3DGestures(),
  EngineLog? log,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: _width,
      height: _height,
      child: Scene3D(
        device: DeviceSettings(device: device, presenter: count.present),
        view: const ViewSettings(
          frames: FrameDemand.onRequest,
          warmUp: false,
          settings: RenderSettings(bloom: BloomSettings(enabled: false)),
        ),
        gestures: gestures,
        log: log,
        onCreated: onCreated,
        onFrame: (EngineFrame _) => count.stepped++,
        children: children,
      ),
    ),
  ),
);

Future<Scene3DController> _pump(
  WidgetTester tester,
  CpuDevice device,
  List<Widget> children, {
  _Frames? count,
  Scene3DGestures gestures = const Scene3DGestures(),
}) async {
  Scene3DController? controller;
  await tester.pumpWidget(
    _scene(
      device,
      children,
      count: count ?? _Frames(),
      gestures: gestures,
      onCreated: (c) => controller = c,
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  return controller!;
}

/// Pumps [count] refreshes of a 60 Hz display.
Future<void> _refreshes(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

Offset get _middle => const Offset(400.0, 300.0);

/// A point in the scene's box with nothing under it.
Offset get _empty => _middle + const Offset(70.0, 50.0);

Vector3 _eye(Scene3DController scene) =>
    scene.camera.sceneMatrix.getTranslation();

final engine.RenderMaterial _paint = engine.RenderMaterial(
  name: 'paint',
  baseColor: LinearColor.fromSrgb(0.8, 0.8, 0.8, 1.0),
);
final engine.RenderMaterial _red = engine.RenderMaterial(
  name: 'paint',
  baseColor: LinearColor.fromSrgb(0.9, 0.1, 0.1, 1.0),
);

/// A car of two parts under one root node: `Body`, a cube at the origin
/// wearing `paint` (or red in the variant `red`) with two morph targets,
/// and `Wheels`, a cube off to the right.
ModelAsset _car(GraphicsDevice device) {
  final cube = CuboidShape().build();
  final morphs = device.createTextureFromPixels(
    width: 1,
    height: 2,
    format: TextureFormat.r32g32b32a32Float,
    pixels: ByteData(32),
  );
  return ModelAsset(
    name: 'car',
    parts: <ModelPart>[
      ModelPart(
        mesh: DeviceMesh.upload(device, cube),
        material: _paint,
        name: 'bodyMesh',
        variantMaterials: <int, RenderMaterial>{0: _red},
        morphTexture: morphs,
        morphTargetCount: 2,
        morphWeights: <double>[0.25, 0.0],
        morphTargetNames: <String?>['open', 'close'],
      ),
      ModelPart(
        mesh: DeviceMesh.upload(device, cube),
        material: _paint,
        name: 'wheelMesh',
      ),
    ],
    nodes: <ModelNode>[
      ModelNode(name: 'Car', children: <int>[1, 2]),
      ModelNode(name: 'Body', surfaces: <int>[0]),
      ModelNode(
        name: 'Wheels',
        translation: Vector3(3.0, 0.0, 0.0),
        surfaces: <int>[1],
      ),
    ],
    roots: <int>[0],
    variants: <String>['red'],
    localBounds: Aabb3.minMax(
      Vector3(-0.5, -0.5, -0.5),
      Vector3(3.5, 0.5, 0.5),
    ),
  );
}

MeshNode _mesh(ModelInstance car, String name) =>
    car.meshes.singleWhere((m) => m.name == name);

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(800.0, 600.0);
    addTearDown(view.reset);
  });

  group('OrbitCamera3DController', () {
    testWidgets('frames a box under a view that draws on request, eased, '
        'and lets the view rest once it has landed', (tester) async {
      // Mutation: leave `_followMotion` out of `_travel`. Nothing holds the
      // view, the turn is never stepped, and the camera stays at five.
      final orbit = OrbitCamera3DController();
      addTearDown(orbit.dispose);
      final count = _Frames();
      final scene = await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(distance: 5.0, pitch: 0.0, controller: orbit),
      ], count: count);
      expect(orbit.isAttached, isTrue);
      orbit.frame(
        Aabb3.minMax(Vector3(0.5, -0.5, -0.5), Vector3(1.5, 0.5, 0.5)),
        duration: const Duration(milliseconds: 200),
      );
      await _refreshes(tester, 3);
      expect(orbit.isMoving, isTrue);
      final halfway = orbit.distance;
      expect(halfway, inExclusiveRange(2.9, 5.0));
      await _refreshes(tester, 20);
      final radius = math.sqrt(0.75);
      expect(
        orbit.distance,
        closeTo(radius / math.sin(math.pi / 8) * 1.25, 1e-6),
      );
      expect(orbit.target.x, closeTo(1.0, 1e-6));
      expect(_eye(scene).x, closeTo(1.0, 1e-5), reason: 'looks from +Z still');
      final rest = (count.drawn, count.stepped);
      await _refreshes(tester, 10);
      expect((count.drawn, count.stepped), rest, reason: 'landed, asleep');
    });

    testWidgets('flies to a point and an angle, and resets to where the '
        'widget starts', (tester) async {
      final orbit = OrbitCamera3DController();
      addTearDown(orbit.dispose);
      final scene = await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, controller: orbit),
      ]);
      orbit.flyTo(
        target: const WorldPosition(0.0, 1.0, 0.0),
        distance: 2.0,
        yaw: math.pi / 2,
        duration: Duration.zero,
      );
      await tester.pump();
      expect(_eye(scene).x, closeTo(2.0, 1e-5));
      expect(_eye(scene).y, closeTo(1.0, 1e-5));
      expect(orbit.yaw, closeTo(math.pi / 2, 1e-9));

      // The target is a place in the world, the getter's type: under a
      // shifted origin it lands where the world says, and flying to the
      // target the controller reads holds it.
      scene.scene.shiftOrigin(const WorldPosition(10.0, 0.0, 0.0));
      orbit.flyTo(
        target: const WorldPosition(0.0, 1.0, 0.0),
        duration: Duration.zero,
      );
      await tester.pump();
      expect(_eye(scene).x, closeTo(-8.0, 1e-5), reason: 'in scene space');
      orbit.flyTo(target: orbit.target, duration: Duration.zero);
      await tester.pump();
      expect(orbit.target.x, closeTo(0.0, 1e-6));
      expect(orbit.target.y, closeTo(1.0, 1e-6));
      scene.scene.shiftOrigin(WorldPosition.origin);

      orbit.reset(duration: const Duration(milliseconds: 100));
      await _refreshes(tester, 12);
      expect(_eye(scene).x, closeTo(0.0, 1e-5));
      expect(_eye(scene).y, closeTo(0.0, 1e-5));
      expect(_eye(scene).z, closeTo(4.0, 1e-5));
    });

    testWidgets('a saved view and a navigation cube drive the orbit through '
        'its pose, eased under a view that draws on request', (tester) async {
      // Mutation: leave `_followMotion` out of `_travel`, and the eased fly
      // to the bookmark is never stepped; read the pose's target as the
      // eye, and the bookmark comes back looking at another point.
      final orbit = OrbitCamera3DController();
      addTearDown(orbit.dispose);
      final scene = await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, controller: orbit),
      ]);
      orbit.flyTo(
        target: const WorldPosition(1.0, 0.5, 0.0),
        distance: 3.0,
        yaw: 0.4,
        pitch: 0.2,
        duration: Duration.zero,
      );
      await tester.pump();
      final saved = ViewBookmark.capture(name: 'side', pose: orbit.pose);
      expect(saved.target, Vector3(1.0, 0.5, 0.0));
      expect(saved.distance, closeTo(3.0, 1e-9));

      orbit.reset(duration: Duration.zero);
      await tester.pump();
      orbit.flyToPose(saved.pose, duration: const Duration(milliseconds: 200));
      await _refreshes(tester, 20);
      expect(orbit.isMoving, isFalse);
      expect(orbit.pose, saved.pose);
      expect(_eye(scene).distanceTo(saved.eye), lessThan(1e-5));

      // The cube's right face: the same point and distance, seen from +X.
      final right = NavCubeRegion(1, 0, 0).view();
      orbit.flyToPose(right.poseFrom(orbit.pose), duration: Duration.zero);
      await tester.pump();
      expect(orbit.yaw, closeTo(math.pi / 2, 1e-9));
      expect(orbit.pitch, closeTo(0.0, 1e-9));
      expect(_eye(scene).x, closeTo(4.0, 1e-5), reason: 'target 1 + 3 m');
    });

    testWidgets('auto-rotate turns a view that draws on request, and a drag '
        'stops it and says so', (tester) async {
      // Mutation: leave `_controller?._grabbed()` out of `grab`, and the
      // turntable keeps turning under the finger.
      final orbit = OrbitCamera3DController(autoRotate: true);
      addTearDown(orbit.dispose);
      var told = 0;
      orbit.addListener(() => told++);
      final scene = await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(
          distance: 4.0,
          pitch: 0.0,
          damping: null,
          controller: orbit,
        ),
      ]);
      await _refreshes(tester, 30);
      final turned = orbit.yaw;
      expect(turned, closeTo(0.4 * 30 / 60, 0.05));
      expect(_eye(scene).x.abs(), greaterThan(0.3));

      await tester.dragFrom(_middle, const Offset(-40.0, 0.0));
      await tester.pump();
      expect(orbit.isAutoRotating, isFalse);
      expect(told, 1);
      final released = orbit.yaw;
      await _refreshes(tester, 30);
      expect(orbit.yaw, released, reason: 'the turntable stopped');
    });

    testWidgets('auto-rotate holds still while the platform asks for less '
        'motion', (tester) async {
      final orbit = OrbitCamera3DController(autoRotate: true);
      addTearDown(orbit.dispose);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: _scene(_device(), <Widget>[
            OrbitCamera3D(distance: 4.0, controller: orbit),
          ], count: _Frames()),
        ),
      );
      await _refreshes(tester, 30);
      expect(orbit.yaw, 0.0);
    });

    testWidgets('disabled, the hand moves nothing and the controller still '
        'does', (tester) async {
      final orbit = OrbitCamera3DController(enabled: false);
      addTearDown(orbit.dispose);
      final scene = await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, controller: orbit),
      ]);
      await tester.dragFrom(_middle, const Offset(-120.0, 0.0));
      await tester.pump();
      expect(_eye(scene).x, closeTo(0.0, 1e-9));
      orbit.flyTo(yaw: 1.0, duration: Duration.zero);
      await tester.pump();
      expect(_eye(scene).x, greaterThan(1.0));
    });

    testWidgets('pans the target across the view', (tester) async {
      final orbit = OrbitCamera3DController();
      addTearDown(orbit.dispose);
      await _pump(tester, _device(), <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, controller: orbit),
      ]);
      orbit.pan(const Offset(-30.0, 0.0));
      expect(orbit.target.x, greaterThan(0.1));
    });

    testWidgets('a move asked of a controller no orbit holds throws', (
      tester,
    ) async {
      final orbit = OrbitCamera3DController();
      addTearDown(orbit.dispose);
      expect(orbit.reset, throwsStateError);
    });
  });

  group('OrbitCamera3D limits', () {
    testWidgets('a drag tilts no higher than maxPitch', (tester) async {
      // Mutation: leave `maxPitch` out of `apply`, and the drag tilts the
      // camera nearly overhead.
      final scene = await _pump(tester, _device(), const <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, maxPitch: 0.2),
      ]);
      await tester.dragFrom(_middle, const Offset(0.0, 300.0));
      await tester.pump();
      expect(_eye(scene).y, closeTo(4.0 * math.sin(0.2), 1e-5));
    });

    testWidgets('a drag turns no further than maxYaw', (tester) async {
      final scene = await _pump(tester, _device(), const <Widget>[
        OrbitCamera3D(distance: 4.0, pitch: 0.0, minYaw: -0.3, maxYaw: 0.3),
      ]);
      await tester.dragFrom(_middle, const Offset(-400.0, 0.0));
      await tester.pump();
      expect(_eye(scene).x, closeTo(4.0 * math.sin(0.3), 1e-5));
    });
  });

  group('Model3D', () {
    testWidgets('a variant and a hidden part change on a rebuild, and go '
        'back when no longer asked for', (tester) async {
      // Mutation: drop `_applyLook` from `apply`. The first build's look
      // stays whatever the rebuild says.
      final device = _device();
      final asset = _car(device);
      ModelInstance? car;
      final count = _Frames();
      Widget build({String? variant, Map<String, Part3D> parts = const {}}) =>
          _scene(device, <Widget>[
            Model3D(
              key: const ValueKey<String>('car'),
              asset: asset,
              variant: variant,
              parts: parts,
              onLoaded: (instance) => car = instance,
            ),
          ], count: count);
      await tester.pumpWidget(build());
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(car, isNotNull);
      final body = _mesh(car!, 'bodyMesh');
      final wheels = car!.nodes[2];
      expect(body.material, same(_paint));

      await tester.pumpWidget(
        build(
          variant: 'red',
          parts: <String, Part3D>{
            'Wheels': const Part3D.hidden(),
            'bodyMesh': const Part3D(
              tint: LinearColor(1.0, 0.5, 0.5),
              layerMask: 4,
            ),
          },
        ),
      );
      expect(body.material, same(_red));
      expect(wheels.isVisible, isFalse);
      expect(_mesh(car!, 'wheelMesh').isVisibleInHierarchy, isFalse);
      expect(body.tint, const LinearColor(1.0, 0.5, 0.5));
      expect(body.layerMask, 4);

      await tester.pumpWidget(build());
      expect(body.material, same(_paint));
      expect(wheels.isVisible, isTrue);
      expect(body.tint, LinearColor.white);
      expect(body.layerMask, 1);
    });

    testWidgets('a node named reaches the meshes under it, and a mesh named '
        'wins over its node', (tester) async {
      final device = _device();
      ModelInstance? car;
      await _pump(tester, device, <Widget>[
        Model3D(
          asset: _car(device),
          parts: const <String, Part3D>{
            'Car': Part3D(tint: LinearColor(0.5, 0.5, 0.5)),
            'wheelMesh': Part3D(tint: LinearColor(0.0, 1.0, 0.0)),
          },
          onLoaded: (instance) => car = instance,
        ),
      ]);
      expect(_mesh(car!, 'bodyMesh').tint, const LinearColor(0.5, 0.5, 0.5));
      expect(_mesh(car!, 'wheelMesh').tint, const LinearColor(0.0, 1.0, 0.0));
    });

    testWidgets('an unknown variant wears the default look and says so '
        'once, naming the ones there are', (tester) async {
      // Mutation: throw from `_applyLook`, and a catalogue name the model
      // lacks takes the whole scene down.
      final device = _device();
      final asset = _car(device);
      final log = EngineLog();
      final records = <LogRecord>[];
      log.listen(records.add);
      ModelInstance? car;
      Widget build(String variant) => _scene(
        device,
        <Widget>[
          Model3D(
            key: const ValueKey<String>('car'),
            asset: asset,
            variant: variant,
            onLoaded: (instance) => car = instance,
          ),
        ],
        count: _Frames(),
        log: log,
      );
      await tester.pumpWidget(build('red'));
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      expect(_mesh(car!, 'bodyMesh').material, same(_red));
      await tester.pumpWidget(build('blue'));
      await tester.pumpWidget(build('blue'));
      expect(tester.takeException(), isNull);
      expect(_mesh(car!, 'bodyMesh').material, same(_paint));
      final warnings = <LogRecord>[
        for (final r in records)
          if (r.level == LogLevel.warning) r,
      ];
      expect(warnings, hasLength(1));
      expect(warnings.single.message, contains('"blue"'));
      expect(warnings.single.message, contains('red'));
    });

    testWidgets('morphs set the targets they name, and a target no longer '
        'named goes back to the file', (tester) async {
      final device = _device();
      final asset = _car(device);
      ModelInstance? car;
      Widget build(Map<String, double> morphs) => _scene(device, <Widget>[
        Model3D(
          key: const ValueKey<String>('car'),
          asset: asset,
          morphs: morphs,
          onLoaded: (instance) => car = instance,
        ),
      ], count: _Frames());
      await tester.pumpWidget(build(const <String, double>{'close': 0.75}));
      for (var i = 0; i < 4; i++) {
        await tester.pump();
      }
      final morph = _mesh(car!, 'bodyMesh').morph!;
      expect(morph.weights, <double>[0.25, 0.75]);
      await tester.pumpWidget(
        build(const <String, double>{'open': 1.0, 'nose': 1.0}),
      );
      expect(morph.weights, <double>[1.0, 0.0]);
    });

    testWidgets('an asset handed in is not disposed when the widget goes', (
      tester,
    ) async {
      // Mutation: dispose whatever was placed, and the cache's asset is
      // gone from under every other card.
      final device = _device();
      final asset = _car(device);
      await _pump(tester, device, <Widget>[Model3D(asset: asset)]);
      await tester.pumpWidget(
        _scene(device, const <Widget>[], count: _Frames()),
      );
      await tester.pump();
      expect(asset.isDisposed, isFalse);
    });

    testWidgets('shareMaterials false gives the instance materials of its '
        'own', (tester) async {
      final device = _device();
      final asset = _car(device);
      final cars = <ModelInstance>[];
      await _pump(tester, device, <Widget>[
        Model3D(asset: asset, onLoaded: cars.add),
        Model3D(asset: asset, shareMaterials: false, onLoaded: cars.add),
      ]);
      expect(cars, hasLength(2));
      expect(cars[0].materialNamed('paint'), same(_paint));
      final own = cars[1].materialNamed('paint')!;
      expect(own, isNot(same(_paint)));
      own.emissive = const LinearColor(1.0, 1.0, 0.0);
      expect(_paint.emissive, isNot(const LinearColor(1.0, 1.0, 0.0)));
    });
  });

  group('hover and long press', () {
    testWidgets('a mouse entering, moving over and leaving a mesh is told '
        'each, and never taps', (tester) async {
      // Mutation: hand every hover the phase `move`, and nobody can tell an
      // arrival from a departure.
      final hovers = <Hover3D>[];
      var taps = 0;
      await _pump(tester, _device(), <Widget>[
        Mesh3D(
          shape: CuboidShape(),
          material: _grey,
          name: 'crate',
          onHover: hovers.add,
          onTap: (_) => taps++,
        ),
      ]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _empty);
      await mouse.moveTo(_middle);
      await mouse.moveTo(_middle + const Offset(2.0, 1.0));
      await mouse.moveTo(_empty);
      expect(
        <Hover3DPhase>[for (final h in hovers) h.phase],
        <Hover3DPhase>[
          Hover3DPhase.enter,
          Hover3DPhase.move,
          Hover3DPhase.exit,
        ],
      );
      expect(hovers.first.hit.node?.name, 'crate');
      expect(hovers.first.kind, PointerDeviceKind.mouse);
      expect(hovers.last.hit.node?.name, 'crate', reason: 'what it left');
      expect(taps, 0);
    });

    testWidgets('a mouse leaving the scene is an exit', (tester) async {
      final hovers = <Hover3DPhase>[];
      await _pump(tester, _device(), <Widget>[
        Mesh3D(
          shape: CuboidShape(),
          material: _grey,
          onHover: (h) => hovers.add(h.phase),
        ),
      ]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _empty);
      await mouse.moveTo(_middle);
      await mouse.moveTo(Offset.zero);
      expect(hovers, <Hover3DPhase>[Hover3DPhase.enter, Hover3DPhase.exit]);
    });

    testWidgets('moving between two parts of one model is a move', (
      tester,
    ) async {
      final device = _device();
      final hovers = <Hover3D>[];
      await _pump(tester, device, <Widget>[
        const OrbitCamera3D(distance: 9.0, pitch: 0.0),
        Model3D(asset: _car(device), onHover: hovers.add),
      ]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: _empty + const Offset(0.0, 40.0));
      await mouse.moveTo(_middle);
      // The wheels stand three metres right, about forty-eight pixels at nine.
      await mouse.moveTo(_middle + const Offset(48.0, 0.0));
      expect(
        <String>[for (final h in hovers) '${h.phase.name} ${h.hit.node?.name}'],
        <String>['enter bodyMesh', 'move wheelMesh'],
      );
    });

    testWidgets('a long press reaches onLongPress and not onTap', (
      tester,
    ) async {
      final presses = <Tap3D>[];
      var taps = 0;
      await _pump(tester, _device(), <Widget>[
        Mesh3D(
          shape: CuboidShape(),
          material: _grey,
          onLongPress: presses.add,
          onTap: (_) => taps++,
        ),
      ]);
      await tester.longPressAt(_middle);
      expect(presses, hasLength(1));
      expect(presses.single.hit.point.z, closeTo(0.5, 1e-3));
      expect(taps, 0);
    });
  });

  group('Scene3D(gestures:)', () {
    testWidgets('a drag claimed over a handle moves the handle, not the '
        'orbit; one over empty space turns the orbit', (tester) async {
      // Mutation: ask `claimDrag` and then grab the orbit anyway, and the
      // camera swings while the handle is dragged.
      final updates = <Drag3DUpdate>[];
      final ends = <Drag3DEnd>[];
      final scene = await _pump(
        tester,
        _device(),
        <Widget>[
          const OrbitCamera3D(distance: 5.0, pitch: 0.0, damping: null),
          Mesh3D(shape: CuboidShape(), material: _grey, name: 'handle'),
        ],
        gestures: Scene3DGestures(
          claimDrag: (Tap3D start) => start.hit.node?.name == 'handle'
              ? Drag3D(onUpdate: updates.add, onEnd: ends.add)
              : null,
        ),
      );
      await tester.dragFrom(_middle, const Offset(-60.0, 0.0));
      await tester.pump();
      expect(updates, isNotEmpty);
      expect(ends, hasLength(1));
      expect(ends.single.canceled, isFalse);
      expect(ends.single.localPosition, updates.last.localPosition);
      expect(_eye(scene).x, closeTo(0.0, 1e-9));

      await tester.dragFrom(_empty, const Offset(-60.0, 0.0));
      await tester.pump();
      expect(_eye(scene).x.abs(), greaterThan(0.1));
    });

    testWidgets('a claimed drag ends with its release velocity, or as lost '
        'when the pointer is cancelled', (tester) async {
      // Mutation: hand `onEnd` a zero velocity, or never read the pointer's
      // cancel, and the fling or the loss is not told.
      final ends = <Drag3DEnd>[];
      await _pump(
        tester,
        _device(),
        <Widget>[
          const OrbitCamera3D(distance: 5.0, pitch: 0.0, damping: null),
          Mesh3D(shape: CuboidShape(), material: _grey, name: 'handle'),
        ],
        gestures: Scene3DGestures(
          claimDrag: (Tap3D start) => Drag3D(onEnd: ends.add),
        ),
      );
      await tester.flingFrom(_middle, const Offset(-80.0, 0.0), 1000.0);
      await tester.pump();
      expect(ends, hasLength(1));
      expect(ends.single.canceled, isFalse);
      expect(ends.single.velocity.dx, lessThan(-100.0));

      final gesture = await tester.startGesture(_middle);
      await gesture.moveBy(const Offset(-30.0, 0.0));
      await tester.pump();
      await gesture.moveBy(const Offset(-30.0, 0.0));
      await tester.pump();
      await gesture.cancel();
      await tester.pump();
      expect(ends, hasLength(2));
      expect(ends.last.canceled, isTrue);
      expect(ends.last.velocity, Offset.zero);
    });

    testWidgets('by default every drag turns the orbit', (tester) async {
      final scene = await _pump(tester, _device(), <Widget>[
        const OrbitCamera3D(distance: 5.0, pitch: 0.0),
        Mesh3D(shape: CuboidShape(), material: _grey),
      ]);
      await tester.dragFrom(_middle, const Offset(-60.0, 0.0));
      await tester.pump();
      expect(_eye(scene).x.abs(), greaterThan(0.1));
    });
  });
}
