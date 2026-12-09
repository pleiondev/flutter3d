/// A HUD widget over an actor: a health bar that follows its actor across
/// the view, stays at the edge when the actor leaves it, and hides behind a
/// wall.
///
///     flutter test test/hud/actor_hud_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    as engine
    show RenderMaterial;
import 'package:flutter3d_core/flutter3d_core.dart'
    show
        BloomSettings,
        CameraNode,
        CuboidShape,
        DeviceMesh,
        MeshNode,
        RenderSettings,
        Scene,
        SceneNode;
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor, WorldPosition;
import 'package:flutter3d_game_ui/hud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const double _width = 160;
const double _height = 120;

/// The middle of the scene's box: the 160 by 120 scene sits in the middle
/// of an 800 by 600 window.
const Offset _middle = Offset(400.0, 300.0);

const Key _bar = ValueKey<String>('bar');

/// The health bar's track, where its child is painted over the view: the
/// bar's own widget sits among the 3D widgets with no size.
final Finder _track = find
    .ancestor(
      of: find.byType(FractionallySizedBox),
      matching: find.byType(DecoratedBox),
    )
    .first;

CpuDevice _device() => CpuDevice(
  width: _width.toInt(),
  height: _height.toInt(),
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

// A variable, so the presenter's parameter types come from `FramePresenter`
// and this package need not depend on the hardware package that names them.
// ignore: prefer_function_declarations_over_variables
final FramePresenter _noPresenter = (
  device,
  frame, {
  fit = BoxFit.contain,
  quality = FilterQuality.low,
}) => const SizedBox.expand();

final engine.RenderMaterial _grey = engine.RenderMaterial(
  baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0),
);

Widget _scene(CpuDevice device, List<Widget> children) => Directionality(
  textDirection: TextDirection.ltr,
  child: Center(
    child: SizedBox(
      width: _width,
      height: _height,
      child: Scene3D(
        device: DeviceSettings(device: device, presenter: _noPresenter),
        view: const ViewSettings(
          frames: FrameDemand.onRequest,
          warmUp: false,
          settings: RenderSettings(bloom: BloomSettings(enabled: false)),
        ),
        children: children,
      ),
    ),
  ),
);

/// An actor at [x] across, with its bar; a wall in front of it when [wall].
///
/// **The bar is built again with every frame, as a game's HUD is.** The
/// scene here draws only on request, and an anchor looks again for what
/// hides it when the 3D view draws or its widget is rebuilt; a const bar
/// over a scene nothing asks to draw would keep the answer it had.
Widget _actor(CpuDevice device, double x, {bool wall = false}) =>
    _scene(device, <Widget>[
      Node3D(
        key: const ValueKey<String>('actor'),
        position: Vector3(x, 0.0, 0.0),
        children: <Widget>[
          // ignore: prefer_const_constructors
          ActorHealthBar(fraction: 0.25, lift: 6.0),
        ],
      ),
      if (wall)
        Mesh3D(
          key: const ValueKey<String>('wall'),
          shape: CuboidShape(),
          material: _grey,
          position: Vector3(x, 0.0, 2.0),
        ),
    ]);

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
}

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(800.0, 600.0);
    addTearDown(view.reset);
  });

  testWidgets('a health bar stands over its actor and follows it', (
    tester,
  ) async {
    // Mutation: building the bar outside an anchor leaves it in the
    // corner of the scene whatever the actor does.
    final device = _device();
    await tester.pumpWidget(_actor(device, 0.0));
    await _settle(tester);
    final over = tester.getRect(_track);
    expect(over.bottomCenter.dx, closeTo(_middle.dx, 1e-6));
    expect(over.bottom, closeTo(_middle.dy - 6.0, 1e-6));

    await tester.pumpWidget(_actor(device, 1.0));
    await _settle(tester);
    expect(tester.getRect(_track).center.dx, greaterThan(_middle.dx + 5.0));
  });

  testWidgets('a health bar hides behind a wall', (tester) async {
    // Mutation: an anchor that does not occlude shows the bar through it.
    final device = _device();
    await tester.pumpWidget(_actor(device, 0.0, wall: true));
    await _settle(tester);
    expect(_track.hitTestable(), findsNothing);

    await tester.pumpWidget(_actor(device, 0.0));
    await _settle(tester);
    expect(_track.hitTestable(), findsOneWidget);
  });

  testWidgets('an actor off the view keeps its marker at the edge', (
    tester,
  ) async {
    // Mutation: an anchor that does not clamp drops the marker.
    await tester.pumpWidget(
      _scene(_device(), <Widget>[
        ActorHud(
          position: const WorldPosition(50.0, 0.0, 0.0),
          child: const SizedBox(key: _bar, width: 10.0, height: 10.0),
        ),
      ]),
    );
    await _settle(tester);
    final rect = tester.getRect(find.byKey(_bar));
    // The scene's box runs from 320 to 480 across.
    expect(rect.right, closeTo(480.0, 1e-6));
  });

  testWidgets('over a bare Flutter3dView, a bar follows its actor and '
      'hides behind a wall', (tester) async {
    // Mutation: an anchor that reads only a Scene3D's scope throws here;
    // one that does not occlude under the layer shows the bar through the
    // wall.
    final device = _device();
    final scene = Scene();
    final camera = CameraNode()
      ..setPosition(0.0, 0.0, 5.0)
      ..lookAt(Vector3.zero());
    final actor = SceneNode(name: 'actor');
    scene
      ..add(camera)
      ..add(actor);
    Flutter3dEngine? engine;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: _width,
            height: _height,
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                Flutter3dView(
                  scene: scene,
                  camera: camera,
                  device: DeviceSettings(
                    device: device,
                    presenter: _noPresenter,
                  ),
                  view: const ViewSettings(
                    frames: FrameDemand.onRequest,
                    warmUp: false,
                    settings: RenderSettings(
                      bloom: BloomSettings(enabled: false),
                    ),
                  ),
                  onCreated: (created) => engine = created,
                ),
                AnchorLayer3D(
                  scene: scene,
                  camera: camera,
                  children: <Widget>[
                    ActorHealthBar(node: actor, fraction: 0.25, lift: 6.0),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await _settle(tester);
    final over = tester.getRect(_track);
    expect(over.bottomCenter.dx, closeTo(_middle.dx, 1e-6));
    expect(over.bottom, closeTo(_middle.dy - 6.0, 1e-6));

    actor.setPosition(1.0, 0.0, 0.0);
    engine!.requestFrame();
    await _settle(tester);
    expect(tester.getRect(_track).center.dx, greaterThan(_middle.dx + 5.0));
    expect(_track.hitTestable(), findsOneWidget);

    scene.add(
      MeshNode(DeviceMesh.upload(device, CuboidShape().build()), _grey)
        ..setPosition(1.0, 0.0, 2.0),
    );
    engine!.requestFrame();
    await _settle(tester);
    expect(_track.hitTestable(), findsNothing);
  });

  testWidgets('the bar says how much health is left', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_actor(_device(), 0.0));
    await _settle(tester);
    expect(
      tester.getSemantics(find.bySemanticsLabel('Health')),
      matchesSemantics(label: 'Health', value: '25%'),
    );
    handle.dispose();
  });
}
