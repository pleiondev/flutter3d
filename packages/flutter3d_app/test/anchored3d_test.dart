/// A Flutter widget pinned over a point of the scene: a label follows a
/// node in a bare `Scene3D` and hides behind a wall.
///
///     flutter test test/anchored3d_test.dart
library;

import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart' hide Matrix4;
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter_test/flutter_test.dart';

const double _width = 160;
const double _height = 120;

CpuDevice _device() => CpuDevice(
  width: _width.toInt(),
  height: _height.toInt(),
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.contain,
  FilterQuality quality = FilterQuality.low,
}) => const SizedBox.expand();

final engine.RenderMaterial _grey = engine.RenderMaterial(
  baseColor: LinearColor.fromSrgb(0.6, 0.6, 0.6, 1.0),
);

const Key _label = ValueKey<String>('label');

Widget _scene(
  CpuDevice device,
  List<Widget> children, {
  void Function(Scene3DController)? onCreated,
}) => Directionality(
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
        onCreated: onCreated,
        children: children,
      ),
    ),
  ),
);

Future<Scene3DController> _pump(
  WidgetTester tester,
  CpuDevice device,
  List<Widget> children,
) async {
  Scene3DController? controller;
  await tester.pumpWidget(
    _scene(device, children, onCreated: (c) => controller = c),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump();
  }
  return controller!;
}

/// A ten-pixel square that counts its taps.
Widget _square(List<int> taps) => GestureDetector(
  key: _label,
  behavior: HitTestBehavior.opaque,
  onTap: () => taps.add(1),
  child: const SizedBox(width: 10.0, height: 10.0),
);

/// A ten-pixel square that tells assistive technology its label.
Widget _labelled(String label) => Semantics(
  label: label,
  container: true,
  child: const SizedBox(width: 10.0, height: 10.0),
);

/// Every labelled node in the live semantics tree, with its rect in the
/// window, walked from the root rather than read off a render object,
/// which keeps its last node after it leaves the tree.
Map<String, Rect> _semantics(WidgetTester tester) {
  final found = <String, Rect>{};
  void visit(SemanticsNode node, Matrix4 toWindow) {
    final transform = node.transform == null
        ? toWindow
        : (toWindow.clone()..multiply(node.transform!));
    if (node.label.isNotEmpty) {
      found[node.label] = MatrixUtils.transformRect(transform, node.rect);
    }
    node.visitChildren((child) {
      visit(child, transform);
      return true;
    });
  }

  final root = tester
      .binding
      .renderViews
      .first
      .owner!
      .semanticsOwner!
      .rootSemanticsNode!;
  visit(root, Matrix4.identity());
  return found;
}

/// The middle of the scene's box: the 160 by 120 scene sits in the middle
/// of an 800 by 600 window.
const Offset _middle = Offset(400.0, 300.0);

void main() {
  setUp(() {
    final view =
        TestWidgetsFlutterBinding.instance.platformDispatcher.views.first;
    view
      ..devicePixelRatio = 1.0
      ..physicalSize = const Size(800.0, 600.0);
    addTearDown(view.reset);
  });

  testWidgets('follows the node it is built under, on a rebuild and when a '
      'game moves the node', (tester) async {
    // Mutation: place the child at the overlay's origin instead of the
    // projected point, and the label sits in the corner.
    final device = _device();
    final taps = <int>[];
    Widget scene(double x) => _scene(device, <Widget>[
      Node3D(
        key: const ValueKey<String>('pivot'),
        name: 'pivot',
        position: Vector3(x, 0.0, 0.0),
        children: <Widget>[Anchored3D(child: _square(taps))],
      ),
    ]);
    Scene3DController? controller;
    await tester.pumpWidget(
      _scene(device, <Widget>[
        Node3D(
          key: const ValueKey<String>('pivot'),
          name: 'pivot',
          position: Vector3.zero(),
          children: <Widget>[Anchored3D(child: _square(taps))],
        ),
      ], onCreated: (c) => controller = c),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(tester.getCenter(find.byKey(_label)), _middle);

    await tester.pumpWidget(scene(1.0));
    await tester.pump();
    final right = tester.getCenter(find.byKey(_label));
    expect(right.dx, greaterThan(_middle.dx + 5.0));
    expect(right.dy, closeTo(_middle.dy, 1e-6));

    final pivot = controller!.scene.root.children.firstWhere(
      (n) => n.name == 'pivot',
    );
    pivot.setPosition(0.0, 1.0, 0.0);
    controller!.engine.requestFrame();
    await tester.pump();
    await tester.pump();
    final up = tester.getCenter(find.byKey(_label));
    expect(up.dx, closeTo(_middle.dx, 1e-6));
    expect(up.dy, lessThan(_middle.dy - 5.0));
  });

  testWidgets('hides behind a wall, and shows and takes taps without one', (
    tester,
  ) async {
    // Mutation: drop the occlusion ray, and the label shows through the
    // wall and takes the tap meant for it.
    final device = _device();
    final taps = <int>[];
    Widget scene({required bool wall}) => _scene(device, <Widget>[
      Anchored3D(position: WorldPosition.origin, child: _square(taps)),
      if (wall)
        Mesh3D(
          key: const ValueKey<String>('wall'),
          shape: CuboidShape(),
          material: _grey,
          position: Vector3(0.0, 0.0, 2.0),
        ),
    ]);
    await tester.pumpWidget(scene(wall: true));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    await tester.tapAt(_middle);
    expect(taps, isEmpty);

    await tester.pumpWidget(scene(wall: false));
    await tester.pump();
    await tester.pump();
    await tester.tapAt(_middle);
    expect(taps, hasLength(1));
  });

  testWidgets('occlude false shows through the wall', (tester) async {
    final taps = <int>[];
    await _pump(tester, _device(), <Widget>[
      Anchored3D(
        position: WorldPosition.origin,
        occlude: false,
        child: _square(taps),
      ),
      Mesh3D(
        shape: CuboidShape(),
        material: _grey,
        position: Vector3(0.0, 0.0, 2.0),
      ),
    ]);
    await tester.tapAt(_middle);
    expect(taps, hasLength(1));
  });

  testWidgets('is not hidden by the mesh it follows', (tester) async {
    // Mutation: let every hit occlude, and a label on a model's origin is
    // hidden by the model itself.
    final taps = <int>[];
    await _pump(tester, _device(), <Widget>[
      Mesh3D(
        shape: CuboidShape(),
        material: _grey,
        children: <Widget>[Anchored3D(child: _square(taps))],
      ),
    ]);
    await tester.tapAt(_middle);
    expect(taps, hasLength(1));
  });

  testWidgets('a point off the view is hidden, or kept at the edge with '
      'clamp', (tester) async {
    final taps = <int>[];
    await _pump(tester, _device(), <Widget>[
      Anchored3D(position: WorldPosition(50.0, 0.0, 0.0), child: _square(taps)),
      Anchored3D(
        position: WorldPosition(50.0, 0.0, 0.0),
        clamp: true,
        child: const SizedBox(
          key: ValueKey<String>('clamped'),
          width: 10.0,
          height: 10.0,
        ),
      ),
    ]);
    final clamped = tester.getRect(find.byKey(const ValueKey('clamped')));
    // The scene's box runs from 320 to 480 across.
    expect(clamped.right, closeTo(480.0, 1e-6));
    expect(clamped.center.dy, closeTo(_middle.dy, 1e-6));
    await tester.tapAt(const Offset(475.0, 300.0));
    expect(taps, isEmpty, reason: 'the unclamped one is not there');
  });

  testWidgets('a point behind the eye is hidden', (tester) async {
    final taps = <int>[];
    await _pump(tester, _device(), <Widget>[
      Anchored3D(
        position: WorldPosition(0.0, 0.0, 9.0),
        occlude: false,
        clamp: true,
        child: _square(taps),
      ),
    ]);
    for (final at in <Offset>[
      _middle,
      const Offset(325.0, 300.0),
      const Offset(475.0, 300.0),
    ]) {
      await tester.tapAt(at);
    }
    expect(taps, isEmpty);
  });

  testWidgets('a hidden child is absent from semantics, and comes back where '
      'it shows', (tester) async {
    // Mutation: visit every child for semantics, and the label behind the
    // eye and the one off the view stay in the tree where they never show.
    final device = _device();
    Widget scene(WorldPosition moving) => _scene(device, <Widget>[
      Anchored3D(position: WorldPosition.origin, child: _labelled('shown')),
      Anchored3D(
        key: const ValueKey<String>('moving'),
        position: moving,
        occlude: false,
        child: _labelled('moving'),
      ),
      Anchored3D(
        position: WorldPosition(50.0, 0.0, 0.0),
        child: _labelled('off the view'),
      ),
    ]);
    await tester.pumpWidget(scene(WorldPosition(1.0, 0.0, 0.0)));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    var labels = _semantics(tester);
    expect(labels.keys, unorderedEquals(<String>['shown', 'moving']));
    expect(labels['shown']!.center, _middle);
    expect(labels['moving']!.center.dx, greaterThan(_middle.dx + 5.0));

    // Behind the eye: gone from the tree, not left where it last was.
    await tester.pumpWidget(scene(WorldPosition(0.0, 0.0, 9.0)));
    await tester.pump();
    await tester.pump();
    expect(_semantics(tester).keys, <String>['shown']);

    await tester.pumpWidget(scene(WorldPosition(-1.0, 0.0, 0.0)));
    await tester.pump();
    await tester.pump();
    labels = _semantics(tester);
    expect(labels.keys, unorderedEquals(<String>['shown', 'moving']));
    expect(labels['moving']!.center.dx, lessThan(_middle.dx - 5.0));
  });

  testWidgets('offset and alignment place the child from the point, and a '
      'leader is drawn to it', (tester) async {
    await _pump(tester, _device(), <Widget>[
      Anchored3D(
        position: WorldPosition.origin,
        alignment: Alignment.bottomCenter,
        offset: const Offset(0.0, -12.0),
        leader: const AnchorLeader3D(),
        child: const SizedBox(key: _label, width: 20.0, height: 10.0),
      ),
    ]);
    final rect = tester.getRect(find.byKey(_label));
    expect(rect.bottomCenter, _middle - const Offset(0.0, 12.0));
  });

  group('over a Flutter3dView, in an AnchorLayer3D', () {
    testWidgets('follows a node a game moves and hides behind a wall', (
      tester,
    ) async {
      // Mutation: drop the layer's scope from `Anchored3D`, and building
      // one over a bare view throws; drop the occlusion test, and the
      // label shows through the wall and takes the tap.
      final device = _device();
      final view = _BareView(device);
      final taps = <int>[];
      final pivot = SceneNode(name: 'pivot');
      view.scene.add(pivot);
      await view.pump(tester, <Widget>[
        Anchored3D(node: pivot, child: _square(taps)),
      ]);
      expect(tester.getCenter(find.byKey(_label)), _middle);

      pivot.setPosition(1.0, 0.0, 0.0);
      await view.frame(tester);
      final right = tester.getCenter(find.byKey(_label));
      expect(right.dx, greaterThan(_middle.dx + 5.0));
      expect(right.dy, closeTo(_middle.dy, 1e-6));
      await tester.tapAt(right);
      expect(taps, hasLength(1));

      view.scene.add(
        MeshNode(DeviceMesh.upload(device, CuboidShape().build()), _grey)
          ..setPosition(1.0, 0.0, 2.0),
      );
      await view.frame(tester);
      await tester.tapAt(right);
      expect(taps, hasLength(1), reason: 'hidden behind the wall');
    });

    testWidgets('asks occluded in place of the ray', (tester) async {
      // Mutation: cast the ray whatever the layer was given, and the wall
      // hides the label the game's own test says is in sight.
      final device = _device();
      final view = _BareView(device);
      view.scene.add(
        MeshNode(DeviceMesh.upload(device, CuboidShape().build()), _grey)
          ..setPosition(0.0, 0.0, 2.0),
      );
      final taps = <int>[];
      final asked = <AnchorOcclusionProbe>[];
      var hidden = false;
      await view.pump(
        tester,
        <Widget>[
          Anchored3D(position: WorldPosition.origin, child: _square(taps)),
        ],
        occluded: (probe) {
          asked.add(probe);
          return hidden;
        },
      );
      await tester.tapAt(_middle);
      expect(taps, hasLength(1), reason: 'the game says nothing is between');
      expect(asked.last.eye.z, closeTo(5.0, 1e-6));
      expect(asked.last.point.length, closeTo(0.0, 1e-6));
      expect(asked.last.node, isNull);

      hidden = true;
      await view.frame(tester);
      await tester.tapAt(_middle);
      expect(taps, hasLength(1), reason: 'the game says a wall is between');
    });

    testWidgets('an occluded child leaves semantics and comes back', (
      tester,
    ) async {
      // Mutation: visit every child for semantics, and the label the game
      // hides stays in the tree.
      final view = _BareView(_device());
      var hidden = true;
      await view.pump(tester, <Widget>[
        Anchored3D(position: WorldPosition.origin, child: _labelled('label')),
      ], occluded: (_) => hidden);
      expect(_semantics(tester), isEmpty);

      hidden = false;
      await view.frame(tester);
      expect(_semantics(tester).keys, <String>['label']);
      expect(_semantics(tester)['label']!.center, _middle);

      hidden = true;
      await view.frame(tester);
      expect(_semantics(tester), isEmpty);
    });
  });
}

/// A scene drawn by a bare [Flutter3dView] through a camera five metres
/// back, as a [Scene3D]'s default one, with an [AnchorLayer3D] over it.
final class _BareView {
  _BareView(this.device) {
    scene.add(camera);
  }

  final CpuDevice device;
  final Scene scene = Scene();
  final CameraNode camera = CameraNode()
    ..setPosition(0.0, 0.0, 5.0)
    ..lookAt(Vector3.zero());
  Flutter3dEngine? engine;

  Future<void> pump(
    WidgetTester tester,
    List<Widget> anchors, {
    bool Function(AnchorOcclusionProbe probe)? occluded,
  }) async {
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
                  occluded: occluded,
                  children: anchors,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
  }

  /// A frame drawn after the game moved something, and the layer painted
  /// over it.
  Future<void> frame(WidgetTester tester) async {
    engine!.requestFrame();
    await tester.pump();
    await tester.pump();
  }
}
