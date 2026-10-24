/// A scene written as widgets — `P10`.
///
///     Scene3D(
///       children: <Widget>[
///         const Camera3D(position: ..., target: ...),
///         const Light3D.directional(direction: ...),
///         Mesh3D(
///           key: const ValueKey<String>('crate'),
///           shape: const CuboidShape(),
///           material: crate,
///           position: Vector3(0.0, 0.5, 0.0),
///         ),
///         Model3D(source: 'assets_src/robot.glb', animation: 'Walk'),
///       ],
///     )
///
/// **Over the imperative graph, not beside it.** Every widget here owns one
/// node of an ordinary [Scene] — a [SceneNode], a [MeshNode], a [LightNode],
/// a [CameraNode] — made when the widget is first built, given the widget's
/// properties on every rebuild, and taken out of the scene when the widget
/// goes. Flutter's own reconciliation decides which is which, so a widget
/// that keeps its key across a rebuild keeps its node: its transform, its
/// animation's place, everything a game set on it imperatively. A game that
/// wants the graph itself reaches it through [Scene3DController] and keeps
/// every imperative call it had; nothing here is a second engine.
///
/// **Three layers, one engine.** [Scene3D] is sugar: a [Flutter3dView] —
/// the widget that owns a device, a renderer, a loop, focus and the
/// lifecycle — with these widgets built into its scene. Anything the view
/// can do, a scene of widgets does through [Scene3DController.engine], and a
/// game that outgrows the widgets moves to the view without moving engines.
/// Under both is `SceneSurface`, which only hands a frame a caller rendered
/// to Flutter, for a caller that owns everything else itself.
///
/// **The reconciliation contract**, held by
/// `test/scene3d_reconciliation_test.dart`:
///
/// * **Identity is the key.** A widget that keeps its key — moved among its
///   siblings, or under another parent with a `GlobalKey` — keeps its node.
/// * **A rebuild loads nothing.** A rebuild hands the node the widget's
///   properties; a [Model3D] is not loaded again and a [Mesh3D] whose shape
///   builds the same vertices is not uploaded again.
/// * **Gone is released.** A widget gone takes its node out of the scene,
///   and what it made on the device — a [Mesh3D]'s upload, a [Model3D]'s
///   asset — goes back to it. What the caller handed in (a geometry, a
///   material) stays the caller's.
///
/// **Named with a `3D` suffix.** The plan called them `SceneNode` and
/// `SceneMesh`; `SceneNode` is the engine's own class, exported beside these
/// from the same import, and two classes of one name there is a compile
/// error in every file that uses both.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        PointerScrollEvent,
        PointerSignalEvent,
        kPrimaryButton;
import 'package:flutter/rendering.dart' show RenderPositionedBox;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show LocalSimulation, SimulationHandle, TimeSource;

import '../model/model3d_controller.dart';
import '../model/model_animator.dart';
import '../model/root_motion.dart';
import '../view/flutter3d_view.dart';
import '../view/frame_info.dart';
import '../view/view_settings.dart';
import '../xr/xr_driver.dart' show XrSettings;

part 'scene_widgets_bindings.dart';
part 'scene_widgets_features.dart';
part 'scene_widgets_input.dart';
part 'scene_widgets_mount.dart';

/// What the widgets of one scene share, whoever is drawing it: a [Scene3D],
/// or a [SceneWidgetsMount] over a scene a game draws itself.
abstract interface class _SceneHost {
  Scene get scene;
  Renderer get renderer;

  /// What the engine's plugins read files with — their formats, schemes and
  /// image codecs: the view's under a [Scene3D], null under a mount.
  ModelDecoders? get decoders;

  /// The [Camera3D]s built, in order; the last is the one drawn through.
  List<CameraNode> get cameras;

  /// What advances between frames: models' animations, particles.
  Set<_Animated> get animated;

  /// The meshes a tap reaches, and what each does with the hit: a
  /// [Mesh3D.onTap], a [Model3D.onTap] for each of its parts.
  Map<MeshNode, void Function(Tap3D tap)> get tappable;

  /// The [OrbitCamera3D]s built, in order; the last is the one gestures
  /// turn.
  List<_Orbit> get orbits;

  /// The simulation the scene shows, for a [Binding3D] that names none:
  /// the view's, under a [Scene3D]; null under a mount, which has no loop.
  SimulationHandle? get simulation;

  /// How far the frame is between the last two steps of [simulation],
  /// nought to one: the loop's own under a [Scene3D] whose simulation runs
  /// inline, and one (the newest step, unblended) where it is elsewhere.
  double get alpha;

  /// Where a widget reports what nobody else would hear (a model that
  /// would not load, with no `onError`): the view's log under a [Scene3D],
  /// null under a mount, which reports to Flutter's error handler.
  EngineLog? get log;

  /// The engine drawing the scene: what a widget whose motion goes on by
  /// itself holds ([Flutter3dEngine.keepDrawing]) and what a change made
  /// once asks for a frame ([Flutter3dEngine.requestFrame]). The view's
  /// under a [Scene3D]; null under a mount, whose game draws when it likes.
  Flutter3dEngine? get engine;

  /// Told when [tappable] or [orbits] gained their first entry or lost
  /// their last: a [Scene3D] listens for gestures only while something
  /// answers them, so a scene with none never takes a drag from a list it
  /// sits in.
  void gesturesChanged();
}

/// What a [Scene3D] has made, for a game that wants the graph underneath.
final class Scene3DController {
  Scene3DController._(this.engine, this._owner);

  /// The engine the scene is drawn by — its device, renderer and loop — as
  /// the [Flutter3dView] underneath made it.
  final Flutter3dEngine engine;

  final _Scene3DState _owner;

  /// The device the scene's meshes are uploaded to. After a device loss it
  /// is the one the scene was rebuilt on; read it where it is used.
  GraphicsDevice get device => engine.device;

  /// The renderer; see [device] on keeping it.
  Renderer get renderer => engine.renderer;

  /// The scene the widgets build.
  Scene get scene => _owner._scene;

  /// The camera the frame is drawn through: the [Camera3D] built last, or a
  /// default one five metres back looking at the origin when there is none.
  CameraNode get camera => _owner._camera;
}

/// The root of a scene written as widgets — `P10`.
///
/// **Sugar on [Flutter3dView], since 1.0, not a second engine.** The view
/// opens a device (unless [device] gives one), makes the renderer and the
/// loop, and owns the frame clock, focus, lifecycle and teardown as it does
/// for any engine. What this adds is the scene: [children] built into it,
/// the [Camera3D] built last drawn through, models and particles advanced
/// before each frame. The engine underneath is [Scene3DController.engine];
/// `SceneSurface` is the layer under the view, for a caller that draws the
/// frame itself. The library's documentation states how the widgets
/// reconcile with the scene.
///
/// **The view's groups, as the view takes them**: [device], [view], [loop]
/// and [plugins] are the `Flutter3dView`'s own settings, handed on whole, so
/// an option the view gains in a minor is a scene's too without a field
/// here. The placeholder while the device opens and the failure when it
/// will not are [ViewSettings.placeholder] and [ViewSettings.errorBuilder].
///
/// **One frame per vsync while [ViewSettings.frames] is
/// [FrameDemand.continuous]**, which a game needs; with
/// [FrameDemand.onRequest] a frame is drawn when this widget is built again
/// or one is requested (`Flutter3dEngine.requestFrame`), which is enough for
/// a scene that changes only when its parent's state does, and nothing is
/// advanced between — except while something in it moves by itself: an
/// [OrbitCamera3D] dragged or flung, a [Model3D] playing a clip, a
/// [Particles3D] with particles in the air hold the view
/// (`Flutter3dEngine.keepDrawing`), which steps them every refresh until
/// they come to rest.
///
/// **A device lost and recovered** (a browser's WebGL context) has the
/// children built again on the device that came back, so every mesh is
/// uploaded again; [materials] went with the old device and is the
/// application's to load again in [DeviceSettings.onDeviceRestored].
final class Scene3D extends StatefulWidget {
  /// A scene of [children]; every group of settings at its defaults and no
  /// callbacks unless given.
  const Scene3D({
    super.key,
    this.children = const <Widget>[],
    this.clearColor,
    this.materials,
    this.onCreated,
    this.onBeforeFrame,
    this.onFrame,
    this.device = const DeviceSettings(),
    this.view = const ViewSettings(),
    this.loop = const LoopSettings(),
    this.plugins = const PluginSettings(),
    this.log,
    this.focusNode,
    this.autofocus = false,
    this.onKeyEvent,
    this.restorationId,
    this.saveState,
    this.restoreState,
    this.onPausedChanged,
    this.onListenerMoved,
    this.time,
    this.xr,
  });

  /// The scene's contents: [Node3D], [Mesh3D], [Model3D], [Light3D] and
  /// [Camera3D], nested as the graph is.
  final List<Widget> children;

  /// The colour behind everything, in linear light; the view's default if
  /// null.
  ///
  /// **An alpha below one shows what is behind the view**, a product on a
  /// page or a model over a camera's picture: the frame is presented
  /// premultiplied (see `FramePresenter`), so a transparent background is a
  /// clear colour of nought throughout, `LinearColor(0, 0, 0, 0)`.
  final LinearColor? clearColor;

  /// A loaded shader library layered over the engine's, for materials whose
  /// lighting model names a stage only it has — `HotMaterials.library`.
  final ShaderLibrary? materials;

  /// Called once, when the scene exists and before its first frame, with
  /// what the scene made: the engine, the scene's graph and the camera.
  ///
  /// The name every widget of the engine's gives its creation callback, as
  /// `Flutter3dView.onCreated` does; what it is handed is the widget's own,
  /// here the scene's controller, whose [Scene3DController.engine] is the
  /// engine `Flutter3dView` hands.
  final void Function(Scene3DController scene)? onCreated;

  /// `Flutter3dView.onBeforeFrame`: every frame, before the loop steps.
  final void Function(EngineFrame frame)? onBeforeFrame;

  /// `Flutter3dView.onFrame`, after this scene's models and particles have
  /// advanced: every frame, after the loop has stepped and before the frame
  /// is drawn, with the engine and the frame — the seconds since the last
  /// one and what the renderer answered for it.
  final void Function(EngineFrame frame)? onFrame;

  /// `Flutter3dView.device`: one to borrow, where to open one, what shows
  /// its frames, what a loss does. **A device lost and recovered** has the
  /// children built again on the device that came back, before
  /// [DeviceSettings.onDeviceRestored] is told.
  final DeviceSettings device;

  /// `Flutter3dView.view`: the frame's settings, the resolution, when
  /// frames are drawn ([ViewSettings.frames]), the placeholder while the
  /// device opens and the failure when it will not.
  /// [ViewSettings.views] is the scene's own: it draws through the
  /// [Camera3D] built last.
  final ViewSettings view;

  /// `Flutter3dView.loop`: the step, the input, where the simulation runs.
  final LoopSettings loop;

  /// `Flutter3dView.plugins`: what the loop installs.
  final PluginSettings plugins;

  /// `Flutter3dView.log`.
  final EngineLog? log;

  /// `Flutter3dView.focusNode`.
  final FocusNode? focusNode;

  /// `Flutter3dView.autofocus`.
  final bool autofocus;

  /// `Flutter3dView.onKeyEvent`.
  final KeyEventResult Function(KeyEvent event)? onKeyEvent;

  /// `Flutter3dView.restorationId`.
  final String? restorationId;

  /// `Flutter3dView.saveState`.
  final Object? Function()? saveState;

  /// `Flutter3dView.restoreState`.
  final void Function(Object? saved)? restoreState;

  /// `Flutter3dView.onPausedChanged`.
  final void Function(bool paused)? onPausedChanged;

  /// `Flutter3dView.onListenerMoved`.
  final void Function(ListenerPose ears)? onListenerMoved;

  /// Where the scene's time comes from: `Flutter3dView.time`. Null is the
  /// display's own clock. The loop, the models' clips, the particles and
  /// [onFrame] all run on it, so `TimeSource.scaled(0.1)` slows the whole
  /// scene to a tenth.
  final TimeSource? time;

  /// `Flutter3dView.xr`: an XR session the view drives.
  final XrSettings? xr;

  @override
  State<Scene3D> createState() => _Scene3DState();
}

class _Scene3DState extends State<Scene3D>
    with _SceneGestures
    implements _SceneHost {
  Scene3DController? _controller;
  late final Scene _scene = Scene();
  late final CameraNode _defaultCamera = CameraNode()
    ..setPosition(0.0, 0.0, 5.0)
    ..lookAt(Vector3.zero());
  final List<CameraNode> _cameras = <CameraNode>[];
  final Set<_Animated> _animated = <_Animated>{};

  /// The view the frame is drawn through, kept across frames so the
  /// temporal history it carries is this scene's; made again when the
  /// camera or the clear colour changes.
  CameraView? _view;
  LinearColor? _viewClear;

  /// Bumped when the device comes back from a loss: the children are built
  /// again, and each uploads again to the device that is there now.
  int _generation = 0;

  CameraNode get _camera => _cameras.isEmpty ? _defaultCamera : _cameras.last;

  @override
  CameraNode get _drawnThrough => _camera;

  @override
  Scene get scene => _scene;

  @override
  Renderer get renderer => _controller!.renderer;

  @override
  ModelDecoders? get decoders => _controller?.engine.decoders;

  @override
  List<CameraNode> get cameras => _cameras;

  @override
  Set<_Animated> get animated => _animated;

  @override
  SimulationHandle? get simulation => _controller?.engine.simulation;

  @override
  EngineLog? get log => _controller?.engine.log;

  @override
  Flutter3dEngine? get engine => _controller?.engine;

  /// A fraction, nought to one: the loop's own when the simulation runs
  /// in it, one otherwise.
  @override
  double get alpha {
    final view = _controller?.engine;
    if (view == null) return 1.0;
    final inline =
        view.simulation is LocalSimulation &&
        identical((view.simulation as LocalSimulation).loop, view.loop);
    return inline ? view.loop.alpha : 1.0;
  }

  @override
  void initState() {
    super.initState();
    _scene.add(_defaultCamera);
  }

  void _created(Flutter3dEngine engine) {
    if (widget.materials case final materials?) {
      engine.renderer.renderSteps.addMaterials(materials);
    }
    final controller = Scene3DController._(engine, this);
    setState(() => _controller = controller);
    widget.onCreated?.call(controller);
  }

  /// The animations advance by what passed since the last frame, then the
  /// game's own [Scene3D.onFrame]: one place for "before the frame".
  void _beforeFrame(EngineFrame frame) {
    for (final animated in List<_Animated>.of(_animated)) {
      animated.advance(frame.seconds);
    }
    widget.onFrame?.call(frame);
  }

  /// The children built again on the device that came back, then the
  /// game's own [DeviceSettings.onDeviceRestored].
  void _restored(Flutter3dEngine engine) {
    setState(() => _generation++);
    widget.device.onDeviceRestored?.call(engine);
  }

  CameraView _viewFor(CameraNode camera) {
    final view = _view;
    final clear = widget.clearColor;
    if (view != null && identical(view.camera, camera) && _viewClear == clear) {
      return view;
    }
    view?.dispose();
    _viewClear = clear;
    return _view = CameraView(camera: camera, clearColor: clear);
  }

  @override
  void dispose() {
    _view?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final stack = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // Built first and never painted: the children's whole job is the
        // nodes they keep in the scene. The view draws in layout, after
        // every one of them has been built for this frame.
        if (controller != null)
          Offstage(
            child: KeyedSubtree(
              key: ValueKey<int>(_generation),
              child: _Scene3DScope(
                host: this,
                device: controller.device,
                parent: _scene.root,
                child: _Children(widget.children),
              ),
            ),
          ),
        Flutter3dView(
          scene: _scene,
          camera: _defaultCamera,
          device: widget.device.copyWith(onDeviceRestored: _restored),
          // The scene draws through its own camera; a failure the caller
          // did not give is the view's, in the app's language.
          view: controller == null
              ? widget.view.copyWith(clearViews: true)
              : widget.view.copyWith(views: <CameraView>[_viewFor(_camera)]),
          loop: widget.loop,
          plugins: widget.plugins,
          log: widget.log,
          focusNode: widget.focusNode,
          autofocus: widget.autofocus,
          onKeyEvent: widget.onKeyEvent,
          restorationId: widget.restorationId,
          saveState: widget.saveState,
          restoreState: widget.restoreState,
          onPausedChanged: widget.onPausedChanged,
          onListenerMoved: widget.onListenerMoved,
          onCreated: _created,
          onBeforeFrame: widget.onBeforeFrame,
          onFrame: _beforeFrame,
          time: widget.time,
          xr: widget.xr,
        ),
      ],
    );
    return _withGestures(stack);
  }
}

/// Children laid out nowhere: they paint nothing and take no space.
class _Children extends StatelessWidget {
  const _Children(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => switch (children.length) {
    0 => const SizedBox.shrink(),
    _ => Stack(children: children),
  };
}

/// What a widget below a [Scene3D] needs: the scene's host, the device its
/// meshes upload to, and the node it hangs its own from.
class _Scene3DScope extends InheritedWidget {
  const _Scene3DScope({
    required this.host,
    required this.device,
    required this.parent,
    required super.child,
  });

  final _SceneHost host;
  final GraphicsDevice device;
  final SceneNode parent;

  static _Scene3DScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<_Scene3DScope>();
    if (scope == null) {
      throw FlutterError(
        'A 3D widget was built outside a Scene3D. Mesh3D, Node3D, Model3D, '
        'Light3D and Camera3D belong in Scene3D.children or below one.',
      );
    }
    return scope;
  }

  @override
  bool updateShouldNotify(_Scene3DScope oldWidget) =>
      !identical(parent, oldWidget.parent) ||
      !identical(device, oldWidget.device);
}

/// A node with a transform, and children hung from it.
///
/// [position], [rotation] and [scale] are applied on every build, and a
/// property left null is left as the node has it, so a game may move a node
/// imperatively and the widget will not put it back unless it says where.
///
/// **[position] is a place in the world** for a widget directly in
/// [Scene3D.children] (or a mount's), and in its parent's space below
/// another widget. The scene's own space starts at `Scene.origin`, which a
/// view moves near its camera in a world bigger than float32 holds
/// (`LoopSettings.originShift`); every build converts a root-level
/// position through `Scene.toScene`, so a rebuild after a shift puts the
/// node where it stood in the world, not where it stood in the old space.
abstract base class Spatial3D extends StatefulWidget {
  /// A node left where, as turned and as large as it is, visible and with
  /// no children, unless said otherwise.
  const Spatial3D({
    super.key,
    this.position,
    this.rotation,
    this.scale,
    this.visible = true,
    this.children = const <Widget>[],
  });

  /// Where the node stands: in the world at the root of a scene, in the
  /// parent's space below another widget. Null leaves it where it is.
  final Vector3? position;

  /// The node's rotation in its parent's space. Null leaves it as it is.
  final Quaternion? rotation;

  /// The node's scale along each axis, a factor. Null leaves it as it is.
  final Vector3? scale;

  /// Whether the node and everything under it are drawn; applied on every
  /// build.
  final bool visible;

  /// The widgets whose nodes hang from this one.
  final List<Widget> children;
}

abstract class _SpatialState<W extends Spatial3D, N extends SceneNode>
    extends State<W> {
  N? _node;
  SceneNode? _parent;
  _Scene3DScope? _scope;

  N get node => _node!;

  /// Makes this widget's node, once.
  N createNode(_Scene3DScope scope);

  /// What this widget's own properties say about its node, past the
  /// transform. Called on every build.
  void apply(N node, _Scene3DScope scope) {}

  /// Told the node now hangs from another parent, after a keyed reparent.
  void reparented(N node) {}

  /// [position], a place in the world, in the scene's own space: the
  /// difference from the scene's origin, taken in doubles and narrowed once.
  /// What a camera's target is converted through, and a root-level node's
  /// position.
  Vector3 _inScene(Vector3 position) => _scope!.host.scene.toScene(
    WorldPosition(position.x, position.y, position.z),
  );

  void _applyAll() {
    final node = _node!;
    final widget = this.widget;
    if (widget.position case final p?) {
      // Below another widget a position is the parent's space and moves
      // with it; at the root it is the world's, so an origin the view
      // shifted since the last build never makes the node jump by the
      // shift.
      final atRoot = identical(_parent, _scope!.host.scene.root);
      node.setPositionFrom(atRoot ? _inScene(p) : p);
    }
    if (widget.rotation case final r?) node.setRotation(r);
    if (widget.scale case final s?) node.setScale(s.x, s.y, s.z);
    node.isVisible = widget.visible;
    apply(node, _scope!);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _Scene3DScope.of(context);
    _scope = scope;
    if (_node == null) {
      _node = createNode(scope);
      scope.parent.add(_node!);
      _parent = scope.parent;
      _applyAll();
    } else if (!identical(_parent, scope.parent)) {
      // Moved to another parent by a keyed reparent: the node follows,
      // keeping everything it had.
      _node!.removeFromParent();
      scope.parent.add(_node!);
      _parent = scope.parent;
      reparented(_node!);
    }
  }

  @override
  void didUpdateWidget(W oldWidget) {
    super.didUpdateWidget(oldWidget);
    _applyAll();
  }

  @override
  void dispose() {
    _node?.removeFromParent();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Scene3DScope(
    host: _scope!.host,
    device: _scope!.device,
    parent: node,
    child: _Children(widget.children),
  );
}

/// A node with nothing of its own to draw: a group, a pivot.
final class Node3D extends Spatial3D {
  /// A group node, unnamed unless [name] is given.
  const Node3D({
    super.key,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    super.children,
    this.name,
  });

  /// The node's name, given when it is made, for a lookup or a debugger.
  final String? name;

  @override
  State<Node3D> createState() => _Node3DState();
}

class _Node3DState extends _SpatialState<Node3D, SceneNode> {
  @override
  SceneNode createNode(_Scene3DScope scope) => SceneNode(name: widget.name);
}

/// A mesh drawn with a material.
///
/// [shape] is built and uploaded to the scene's device when the widget is
/// first built. A rebuild handed another shape object builds it again and
/// uploads it only when its vertices or indices differ, so a shape made
/// fresh in `build` costs a build, not an upload. [geometry], when given, is
/// used as it is and [shape] is not read. [material] is the engine's own, so a game that
/// keeps it may change it in place between frames; with none, the mesh is
/// drawn with the nearest [Material3D] above it — `P10`.
///
/// Directly below a [Mirror3D], the mesh is one of its reflecting surfaces.
///
/// **What it uploaded it gives back.** The mesh built from [shape] is this
/// widget's: replaced by another upload, or with the widget gone, it goes
/// back to the device once no frame in flight still draws it. A [geometry]
/// handed in is the caller's and is left alone.
final class Mesh3D extends Spatial3D {
  /// A mesh of [shape] or [geometry], casting shadows at draw order nought
  /// unless said otherwise. Asserts that one of the two is given.
  const Mesh3D({
    super.key,
    this.shape,
    this.geometry,
    this.material,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    super.children,
    this.castsShadow = true,
    this.drawOrder = 0,
    this.name,
    this.onTap,
  }) : assert(
         shape != null || geometry != null,
         'a Mesh3D draws a shape or a geometry',
       );

  /// What to build and upload; ignored when [geometry] is given.
  final Shape? shape;

  /// Geometry already on the device, drawn as it is and left to the caller
  /// to release.
  final MeshGeometry? geometry;

  /// What the mesh is drawn in; null takes the nearest [Material3D] above.
  final engine.RenderMaterial? material;

  /// Whether the mesh is drawn into the shadow maps.
  final bool castsShadow;

  /// See `MeshNode.drawOrder`.
  final int drawOrder;

  /// The mesh node's name, given when it is made.
  final String? name;

  /// Called when a tap on the [Scene3D] lands on this mesh first — the
  /// nearest surface under the finger, through the camera drawn through —
  /// with the [Tap3D]: where it landed ([Tap3D.hit]'s `point` and
  /// `normal`) and the pointer that tapped.
  ///
  /// A ray cast through the scene's `Raycaster`, so a mesh in front that
  /// does not listen still hides one behind that does. Null listens for
  /// nothing, and a scene where nothing listens takes no tap at all.
  final void Function(Tap3D tap)? onTap;

  @override
  State<Mesh3D> createState() => _Mesh3DState();
}

class _Mesh3DState extends _SpatialState<Mesh3D, MeshNode> {
  /// The shape object last built, and what it built: a rebuild handed a new
  /// object is built again and uploaded only when its vertices or its
  /// indices are not the ones on the device.
  Shape? _built;
  MeshData? _data;

  /// The mesh this widget uploaded, and the renderer it goes back through
  /// once no frame in flight still draws it: the one drawing when it was
  /// uploaded, so a mesh of a device lost since goes with that renderer
  /// rather than to the device that replaced it. A [Mesh3D.geometry] handed
  /// in is the caller's and is never here.
  DeviceMesh? _owned;
  Renderer? _ownedBy;

  DeviceMesh _upload(_Scene3DScope scope, MeshData data) {
    _release();
    final mesh = DeviceMesh.upload(scope.device, data);
    _owned = mesh;
    _ownedBy = scope.host.renderer;
    return mesh;
  }

  void _release() {
    final mesh = _owned;
    if (mesh == null) return;
    _owned = null;
    _ownedBy?.releaseMeshAfterFrame(mesh);
    _ownedBy = null;
  }

  MeshGeometry _geometry(_Scene3DScope scope) {
    final given = widget.geometry;
    if (given != null) return given;
    final shape = widget.shape!;
    final data = shape.build();
    _built = shape;
    _data = data;
    return _upload(scope, data);
  }

  /// The mirror this mesh is a surface of, while it hangs directly from one.
  PlanarReflectorNode? _reflector;

  engine.RenderMaterial _material() =>
      widget.material ??
      _MaterialScope.maybeOf(context) ??
      (throw FlutterError(
        'A Mesh3D was given no material and has no Material3D above it.',
      ));

  @override
  MeshNode createNode(_Scene3DScope scope) =>
      MeshNode(_geometry(scope), _material(), name: widget.name);

  void _joinMirror(MeshNode node) {
    final now = switch (node.parent) {
      final PlanarReflectorNode mirror => mirror,
      _ => null,
    };
    if (identical(now, _reflector)) return;
    _reflector?.surfaces.remove(node);
    now?.surfaces.add(node);
    _reflector = now;
  }

  @override
  void reparented(MeshNode node) => _joinMirror(node);

  @override
  void dispose() {
    if (_node case final node?) {
      _reflector?.surfaces.remove(node);
      if (_scope case final scope?) {
        _answerTaps(scope.host, <MeshNode>[node], null);
      }
    }
    // ignore: proper-super-calls, the node leaves the scene here before its mesh is given back.
    super.dispose();
    _release();
  }

  @override
  void apply(MeshNode node, _Scene3DScope scope) {
    if (widget.geometry case final given?) {
      if (!identical(node.mesh, given)) {
        node.mesh = given;
        _release();
      }
      _built = null;
      _data = null;
    } else if (!identical(_built, widget.shape)) {
      final shape = widget.shape!;
      final data = shape.build();
      final previous = _data;
      _built = shape;
      if (previous == null ||
          !listEquals(previous.vertices, data.vertices) ||
          !listEquals(previous.indices, data.indices)) {
        _data = data;
        node.mesh = _upload(scope, data);
      }
    }
    node
      ..material = _material()
      ..castsShadow = widget.castsShadow
      ..drawOrder = widget.drawOrder;
    _joinMirror(node);
    _answerTaps(scope.host, <MeshNode>[
      node,
    ], widget.onTap == null ? null : (Tap3D tap) => widget.onTap?.call(tap));
  }
}

/// A light: directional by default, or a point, a spot or a rectangle.
///
/// **Brightness in photometric units** (docs/CONTRACTS.md): [intensity] is
/// lux for a directional light and candela for the others. Left null, it is
/// chosen by [type], as lights the default camera (f/4, 1/60 s, ISO 100)
/// shows well: [sunIlluminance] for a directional light, [lampIntensity] —
/// an ordinary 800-lumen bulb — for a point, and the same [lampLumens]
/// poured into its cone for a spot. [Light3D.sun], [Light3D.lamp],
/// [Light3D.spot] and [Light3D.area] say which one a light is.
final class Light3D extends Spatial3D {
  /// A light of [type], directional unless said otherwise, unbounded, its
  /// colour, strength, shadow and cone left to the defaults.
  const Light3D({
    super.key,
    this.type = LightType.directional,
    this.direction,
    this.color,
    this.intensity,
    this.range = 0.0,
    this.castsShadow,
    this.innerConeAngle,
    this.outerConeAngle,
    this.shadow,
    this.width,
    this.height,
    super.position,
    super.children,
  });

  /// A light from infinitely far along [direction], the way it shines.
  const Light3D.directional({
    super.key,
    required this.direction,
    this.color,
    this.intensity,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.directional,
       range = 0.0,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null,
       super(position: null);

  /// A light at [position] reaching [range] metres; nought is unbounded.
  const Light3D.point({
    super.key,
    required super.position,
    this.color,
    this.intensity,
    this.range = 0.0,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.point,
       direction = null,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null;

  /// A spot at [position], shining along [direction] in a cone of
  /// half-angle [outerConeAngle] radians, at full strength inside
  /// [innerConeAngle] and fading to nothing between the two; reaching
  /// [range] metres, nought unbounded.
  ///
  /// [intensity] is candela on the axis. Null pours [lampLumens] into the
  /// cone (`Photometric.fromLumens` with the spot's outer cone), so a
  /// narrower cone is brighter on its axis, as a torch focused is. The
  /// cones default to the engine's: no inner cone, and an outer one of
  /// π/4.
  const Light3D.spot({
    super.key,
    required super.position,
    this.direction,
    this.color,
    this.intensity,
    this.range = 0.0,
    this.innerConeAngle,
    this.outerConeAngle,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.spot,
       width = null,
       height = null;

  /// The sun: a directional light shining along [direction] (null shines
  /// down and a little across, [sunDirection]), [intensity] lux on a
  /// surface facing it, casting shadows, slightly warm.
  ///
  /// [sunIlluminance] by default, the sun through a thin haze, which the
  /// default camera exposes as daylight. A clear noon sun is about
  /// 100 000 lux; give that and expose for it (`PhysicalCamera` at f/16,
  /// 1/125 s — the sunny-sixteen rule — or `autoExposure`).
  const Light3D.sun({
    super.key,
    this.direction,
    this.color = sunColor,
    this.intensity = sunIlluminance,
    this.castsShadow = true,
    this.shadow,
  }) : type = LightType.directional,
       range = 0.0,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null,
       super(position: null);

  /// A lamp: a point light at [position], [intensity] candela in every
  /// direction, reaching [range] metres (nought is unbounded), warm white.
  ///
  /// [lampIntensity] by default, an 800-lumen household bulb. A room lit by
  /// bulbs is about a hundredth as bright as daylight: open the camera up
  /// (`PhysicalCamera` at f/2, 1/30 s, ISO 800) or turn `autoExposure` on, as
  /// a photographer would indoors. `Photometric.fromLumens` gives the candela
  /// for what another bulb's box says.
  const Light3D.lamp({
    super.key,
    required super.position,
    this.color = lampColor,
    this.intensity = lampIntensity,
    this.range = 0.0,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.point,
       direction = null,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null;

  /// A rectangle of light at [position], [width] by [height] metres, its
  /// face turned along [direction] (null faces down), reaching [range]
  /// metres; nought is unbounded. A window, a softbox, a light panel over a
  /// product.
  ///
  /// [intensity] is candela along its axis; null pours [lampLumens] into
  /// the hemisphere it faces (`Photometric.fromLumens` for an area light,
  /// `lumens / π`). Drawn by its rectangle, so a glossy surface shows its
  /// shape in its highlight. It casts a shadow when [castsShadow] says so,
  /// from its centre, softened by its own size: a wider panel spreads its
  /// shadow faster away from the contact, with nothing else set ([shadow]'s
  /// `softness` replaces the size).
  const Light3D.area({
    super.key,
    required super.position,
    this.direction,
    double this.width = 1.0,
    double this.height = 1.0,
    this.color,
    this.intensity,
    this.range = 0.0,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.area,
       innerConeAngle = null,
       outerConeAngle = null;

  /// What [Light3D.sun] and a directional light shine with by default, in
  /// lux: 15 000, the sun through a thin haze. The same as
  /// `LightNode.sunIlluminance`, which a `LightNode` made with none takes.
  static const double sunIlluminance = 15000.0;

  /// The flux a lamp or a spot puts out by default, in lumens: an ordinary
  /// household bulb's 800. The same as `LightNode.lampLumens`.
  static const double lampLumens = 800.0;

  /// What [Light3D.lamp] and a point light shine with by default, in
  /// candela: [lampLumens] over the whole sphere, `800 / 4π`.
  static const double lampIntensity = 63.66197723675813;

  /// Which way a directional light — [Light3D.sun] among them — first
  /// shines when it is given no [direction]: down from high up, from behind
  /// and to the right of a camera looking down −Z. Left as it is after, so a
  /// game may turn the node itself.
  static Vector3 get sunDirection => Vector3(-0.4, -1.0, -0.3);

  /// The colour of [Light3D.sun]: daylight, a little warm (about 5 500 K).
  static const LinearColor sunColor = LinearColor(1.0, 0.94, 0.86);

  /// The colour of [Light3D.lamp]: a warm-white bulb (about 2 700 K).
  static const LinearColor lampColor = LinearColor(1.0, 0.72, 0.42);

  /// What kind of light: directional, point, spot or area. It picks the default
  /// [intensity] and which of the other fields apply.
  final LightType type;

  /// Which way the light shines; applied to directional and spot lights.
  final Vector3? direction;

  /// Linear RGB; white if null.
  final LinearColor? color;

  /// How bright the light is: lux for a directional light, candela for a
  /// point or spot (since 1.0). Null takes [type]'s default: [sunIlluminance]
  /// for a directional light, [lampIntensity] for a point, [lampLumens] in
  /// its cone for a spot.
  final double? intensity;

  /// How far the light reaches, in metres; nought is unbounded.
  final double range;

  /// Null leaves the engine's default: a directional light casts, others not.
  final bool? castsShadow;

  /// A spot's cone at full strength, in radians from its axis; null leaves
  /// the engine's (none: the light fades from the axis out).
  final double? innerConeAngle;

  /// A spot's cone, in radians from its axis; null leaves the engine's.
  final double? outerConeAngle;

  /// How this light's own shadow differs from the view's `ShadowSettings`,
  /// or null for none: its bias, offset, resolution, reach and softness
  /// (`LightShadow`). Read while the light casts.
  final LightShadow? shadow;

  /// An area light's width along its local +X, in metres; null leaves the
  /// engine's one metre. Ignored by the other kinds.
  final double? width;

  /// An area light's height along its local +Y, in metres; null leaves the
  /// engine's one metre. Ignored by the other kinds.
  final double? height;

  @override
  State<Light3D> createState() => _Light3DState();
}

class _Light3DState extends _SpatialState<Light3D, LightNode> {
  @override
  LightNode createNode(_Scene3DScope scope) {
    final node = LightNode(type: widget.type, castsShadow: widget.castsShadow);
    if (widget.direction == null && widget.type == LightType.directional) {
      node.setLocalForward(Light3D.sunDirection.normalized());
    }
    // A panel given no direction faces the floor, as a ceiling light does.
    if (widget.direction == null && widget.type == LightType.area) {
      node.setLocalForward(Vector3(0.0, -1.0, 0.0));
    }
    return node;
  }

  @override
  void apply(LightNode node, _Scene3DScope scope) {
    node
      ..type = widget.type
      ..range = widget.range;
    node.color = widget.color ?? LinearColor.white;
    if (widget.castsShadow case final casts?) node.castsShadow = casts;
    if (widget.innerConeAngle case final cone?) node.innerConeAngle = cone;
    if (widget.outerConeAngle case final cone?) node.outerConeAngle = cone;
    node
      ..shadow = widget.shadow
      ..width = widget.width ?? 1.0
      ..height = widget.height ?? 1.0;
    // After the cones: a spot's default pours its flux into the outer one.
    node.intensity =
        widget.intensity ??
        LightNode.defaultIntensityFor(
          widget.type,
          outerConeAngle: node.outerConeAngle,
        );
    if (widget.direction case final direction?) {
      node.setLocalForward(direction.normalized());
    }
  }
}

/// A camera the frame is drawn through.
///
/// The [Camera3D] built last is the one drawn through; with none, the scene
/// has a default five metres back looking at the origin. [target], when
/// given, is looked at after [position] is applied; it is a place in the
/// world wherever the camera hangs.
final class Camera3D extends Spatial3D {
  /// A camera with the default perspective, looking at [target] when given.
  const Camera3D({
    super.key,
    super.position,
    super.rotation,
    this.target,
    this.projection = const PerspectiveProjection(),
    super.children,
  });

  /// A place in the world to look at, in metres, after [position] is
  /// applied; null keeps the camera's own rotation.
  final Vector3? target;

  /// How the view is projected onto the frame: perspective or orthographic.
  final Projection projection;

  @override
  State<Camera3D> createState() => _Camera3DState();
}

class _Camera3DState extends _SpatialState<Camera3D, CameraNode> {
  @override
  CameraNode createNode(_Scene3DScope scope) {
    final camera = CameraNode(projection: widget.projection);
    scope.host.cameras.add(camera);
    return camera;
  }

  @override
  void apply(CameraNode node, _Scene3DScope scope) {
    node.projection = widget.projection;
    if (widget.target case final target?) node.lookAt(_inScene(target));
  }

  @override
  void dispose() {
    _scope?.host.cameras.remove(_node);
    super.dispose();
  }
}

/// Whether the platform asks for less motion where [context] is: what a
/// widget whose motion is decoration holds still for.
bool _reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Something the scene advances by the seconds between frames.
abstract interface class _Animated {
  void advance(double seconds);
}

/// A widget's hold on the view's frames ([Flutter3dEngine.keepDrawing]),
/// taken while something of its own moves with time and let go when it
/// stops, so a view drawing on request steps it to rest and then waits.
final class _FrameHold {
  Registration? _registration;

  /// Holds [engine] while [moving], and lets go once it is not; with no
  /// engine (a mount) it holds nothing.
  void follow(Flutter3dEngine? engine, {required bool moving}) {
    if (!moving) return release();
    if (_registration == null && engine != null) {
      _registration = engine.keepDrawing();
    }
  }

  /// Lets go of the hold, if one is taken.
  void release() {
    _registration?.cancel();
    _registration = null;
  }
}

/// A model loaded from where the build hook converted [source] — or from
/// [load], when given — and instantiated into the scene.
///
/// [placeholder], a 3D widget, stands in until the model has loaded, and is
/// taken out when it has; with none, nothing does. [animation] names the
/// clip to play — null plays none — at [speed], paused while [playing] is
/// false; changing either changes the clip in place, where it is.
///
/// **Reduce motion is honoured by default.** While the platform asks for
/// less motion (`MediaQuery.disableAnimations`) the clip holds where it is,
/// as decorative motion should; [respectReduceMotion] false plays it anyway,
/// for a clip whose motion carries meaning.
///
/// **Animation without the game layer.** [time] makes the clip's playhead a
/// parameter, so a scrubber seeks it by rebuilding. [animationGraph] plays
/// the state machine the file keeps instead of one clip, steered through
/// [controller]'s parameters. [onMarker] hears the markers the clip or the
/// graph passes — a footstep, a door's click — and [rootMotion] lets a walk
/// cycle move the model, or hands its travel to the application.
///
/// **Loaded once, owned, and released.** The asset is read when the widget
/// is first built; a rebuild — a new position, another clip — changes the
/// instance it became and loads nothing. A widget with another [source]
/// is another model: give it another key. The asset is the widget's, from
/// [source] or from [load] alike, and is disposed when the widget goes, or as
/// it arrives when the widget went while it loaded; a loader that hands out
/// an asset something else keeps instantiates it itself, under a [Node3D].
/// A widget gone while its [source] is read calls the read off.
///
/// **A model that will not load is a value in the tree**, as a Flutter
/// `Image`'s is: [onError] is told, [errorBuilder] stands in where the
/// placeholder stood, and with neither the failure goes to the view's
/// `EngineLog` (Flutter's error handler under `SceneWidgets.mount`) rather
/// than to the zone, and the placeholder goes.
final class Model3D extends Spatial3D {
  /// A model from [source] or [load], playing no clip at normal speed
  /// unless said otherwise. Asserts that one of the two is given.
  const Model3D({
    super.key,
    this.source,
    this.load,
    this.placeholder,
    this.animation,
    this.playing = true,
    this.speed = 1.0,
    this.respectReduceMotion = true,
    this.onLoaded,
    this.onProgress,
    this.onLoadState,
    this.onError,
    this.errorBuilder,
    this.onTap,
    this.time,
    this.animationGraph,
    this.animationMachine,
    this.controller,
    this.onMarker,
    this.rootMotion = RootMotion.off,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    super.children,
  }) : assert(
         source != null || load != null,
         'a Model3D loads a source path or calls a loader',
       ),
       assert(
         animationGraph == null || animationMachine == null,
         'a Model3D plays the graph its file keeps or the one given, not both',
       ),
       assert(
         animation == null ||
             (animationGraph == null && animationMachine == null),
         'a Model3D plays a named clip or a graph, not both',
       );

  /// A path under `assets_src/`, read as `loadModelAsset` reads it.
  final String? source;

  /// Makes the asset on the scene's device, in place of reading [source].
  final Future<ModelAsset> Function(GraphicsDevice device)? load;

  /// A 3D widget shown until the model has loaded; null shows nothing.
  final Widget? placeholder;

  /// The name of the clip to play, as the file names it; null plays none.
  final String? animation;

  /// Whether [animation] advances; false holds it where it is.
  ///
  /// While a clip advances it holds a view that draws on request
  /// (`Flutter3dEngine.keepDrawing`), which then draws every refresh until
  /// the clip stops: false here, or a clip that does not loop reaching its
  /// end, lets the view rest again.
  final bool playing;

  /// How fast the clip plays, a multiplier on its own speed.
  final double speed;

  /// Whether the clip holds while the platform asks for less motion
  /// (`MediaQuery.disableAnimations`). True by default: a model's clip is
  /// decoration unless the application says otherwise, and false says so —
  /// a clip that shows how something works, which stopped would mislead.
  final bool respectReduceMotion;

  /// Called once with the instance the model became.
  final void Function(ModelInstance instance)? onLoaded;

  /// Told as [source]'s file arrives, the bytes so far and the file's
  /// length where the source knows it, for a loading bar. A [load] of the
  /// caller's own reports nothing here.
  final void Function(AssetProgress progress)? onProgress;

  /// Told where the load stands as it moves, in the states every loader
  /// speaks: [AssetLoadState.loading] as it starts, [AssetLoadState.decoded]
  /// once [source]'s file is read and decoded, [AssetLoadState.uploaded]
  /// once the model is on the device and in the scene, or
  /// [AssetLoadState.failed]. A [load] of the caller's own goes from loading
  /// to uploaded. Why a load failed is [onError]'s, not this.
  ///
  /// With [onProgress], what a viewer's progress reads: the bytes while the
  /// file arrives, then the stages after it. A widget gone while it loads
  /// is told nothing more.
  final void Function(AssetLoadState state)? onLoadState;

  /// Told once when the model will not load: the file is missing, it is
  /// not a model, the loader threw. With this and [errorBuilder] both null
  /// the failure goes to the view's log.
  final void Function(Model3DFailure failure)? onError;

  /// A 3D widget to stand in place of a model that will not load, as
  /// [placeholder] stands in while it loads; null leaves nothing there.
  final Widget Function(BuildContext context, Model3DFailure failure)?
  errorBuilder;

  /// Called when a tap on the [Scene3D] lands on the model first, with the
  /// [Tap3D]: the part it landed on (`tap.hit.node`, one of the instance's
  /// meshes, named as the file names it), where (`tap.hit.point`) and the
  /// pointer. The same shape as [Mesh3D.onTap]; see it on what a tap
  /// reaches. A model still loading answers nothing.
  final void Function(Tap3D tap)? onTap;

  /// Where [animation]'s playhead stands, in seconds into the clip, clamped
  /// to it; null lets the clip play with time.
  ///
  /// **A scrubber, without a controller**: set, the clip is sought there on
  /// every build and does not advance by itself, whatever [playing] says,
  /// so a slider's value rebuilt into this is the frame shown. Seeking
  /// passes no markers and moves no root ([onMarker], [rootMotion]): a
  /// playhead dragged back is not a walk backwards. A graph has no single
  /// playhead, and ignores it.
  final double? time;

  /// The name of the animation graph the file keeps
  /// (`AnimationGraphJson.graphsIn`, the root `extras` of a glTF or the
  /// converted `.f3d`) to play over the model's clips instead of one
  /// [animation]; null plays none.
  ///
  /// Read from [source] as the model loads, and once: another name is
  /// another model — give it another key. A [load] of the caller's own
  /// hands over an asset with no document to read, so it names the machine
  /// itself in [animationMachine]. A name the file does not keep fails the
  /// load ([onError]), saying which graphs it does.
  ///
  /// The graph steps by the frame at [speed] while [playing], as a clip
  /// does, and [controller] reaches its parameters.
  final String? animationGraph;

  /// A state machine to play over the model's clips, for a model whose file
  /// keeps none or that comes from [load]; as [animationGraph] otherwise.
  final AnimationStateMachine? animationMachine;

  /// Follows the instance this model becomes, its player and its graph:
  /// what an application writes a graph's parameters through. The
  /// caller's, not disposed with the widget.
  final Model3DController? controller;

  /// Told of each marker the clip or the graph passes as the model plays,
  /// in clip order: `AnimationPlayer.onMarker` or `AnimationGraph.onMarker`,
  /// whichever drives it. A clip's markers come from its `extras`
  /// (`AnimationClip.markers`); a graph's states add their own.
  final void Function(PassedMarker marker)? onMarker;

  /// What the root's travel does: nothing by default, the model walked by
  /// it, or the travel handed to a callback. See [RootMotion].
  final RootMotion rootMotion;

  @override
  State<Model3D> createState() => _Model3DState();
}

/// Why a [Model3D] has no model: what its load threw, and where.
final class Model3DFailure {
  /// A failure of [source], or of a `load` when it is null.
  const Model3DFailure({
    required this.error,
    required this.stackTrace,
    this.source,
  });

  /// What the read, the decode or the caller's `load` threw:
  /// `AssetNotFoundException` for a missing file, a format exception for
  /// one that is not a model.
  final Object error;

  /// Where [error] was thrown.
  final StackTrace stackTrace;

  /// [Model3D.source], or null for a [Model3D.load].
  final String? source;

  @override
  String toString() => 'Model3DFailure(${source ?? 'load'}: $error)';
}

class _Model3DState extends _SpatialState<Model3D, SceneNode>
    implements _Animated {
  ModelInstance? _instance;
  String? _playingClip;

  @override
  SceneNode createNode(_Scene3DScope scope) {
    // Its turn taken now, in the order the models are built, rather than
    // when its file arrives — see [_loadInto].
    unawaited(_loadInto(scope, scope.host.scene.reserveTurn()));
    scope.host.animated.add(this);
    return SceneNode(name: widget.source ?? 'model');
  }

  /// The asset this widget loaded, disposed with it.
  ModelAsset? _asset;

  /// Loads the model and puts it in the scene once [turn] is ready — once
  /// everything asked of the same scene before it is in — then releases it
  /// for the next.
  ///
  /// **In the order the models were built, not the order their files
  /// arrive in** — see [Scene.reserveTurn]. The node stands in its place
  /// from the start, but the scene registers meshes as they are attached,
  /// and that registry is what the renderer works from.
  Future<void> _loadInto(_Scene3DScope scope, SceneTurn turn) async {
    _turns.add(turn);
    _tellLoadState(AssetLoadState.loading);
    try {
      // What the file says about itself, where it keeps an animation graph.
      DocumentAsset? kept;
      final asset = switch (widget.load) {
        final load? => await load(scope.device),
        null => await _fromDocument(
          scope,
          await _decoded(
            loadModelAsset(
              widget.source!,
              read: AssetRead(
                onProgress: (AssetProgress progress) {
                  if (mounted) widget.onProgress?.call(progress);
                },
                cancel: _cancel,
              ),
              decoders: scope.host.decoders,
              lightingModels: scope.host.renderer.lightingModels,
            ),
          ),
          (DocumentAsset? about) => kept = about,
        ),
      };
      await turn.ready;
      _place(scope, asset, kept);
    } catch (error, stackTrace) {
      if (mounted) _tellLoadState(AssetLoadState.failed);
      _fail(scope, error, stackTrace);
    } finally {
      _turns.remove(turn);
      turn.release();
    }
  }

  /// [document] uploaded, what it says about itself handed to [keep] first.
  Future<ModelAsset> _fromDocument(
    _Scene3DScope scope,
    ModelDocument document,
    void Function(DocumentAsset? about) keep,
  ) {
    keep(document.asset);
    return ModelAsset.fromDocument(
      document,
      device: scope.device,
      codecs: scope.host.decoders?.textureCodecs,
    );
  }

  /// Called off by [dispose]: a model nobody will see is not read on.
  final AssetCancel _cancel = AssetCancel();

  /// [document], said to [Model3D.onLoadState] as decoded once it is in.
  Future<ModelDocument> _decoded(Future<ModelDocument> document) async {
    final decoded = await document;
    if (mounted) _tellLoadState(AssetLoadState.decoded);
    return decoded;
  }

  void _tellLoadState(AssetLoadState state) => widget.onLoadState?.call(state);

  /// Why the model is not there, once its load failed.
  Model3DFailure? _failure;

  /// A load that failed: told to [Model3D.onError], stood in for by
  /// [Model3D.errorBuilder], and reported where somebody will see it when
  /// the widget has neither. Nothing for a widget gone while it loaded.
  void _fail(_Scene3DScope scope, Object error, StackTrace stackTrace) {
    if (!mounted) return;
    final failure = Model3DFailure(
      error: error,
      stackTrace: stackTrace,
      source: widget.source,
    );
    setState(() => _failure = failure);
    // The placeholder goes, and what the error builder gives stands in.
    scope.host.engine?.requestFrame();
    final onError = widget.onError;
    if (onError != null) {
      onError(failure);
    } else if (widget.errorBuilder == null) {
      final message = 'Model3D could not load ${widget.source ?? 'its model'}';
      if (scope.host.log case final log?) {
        log.error(
          message,
          source: 'Model3D',
          error: error,
          stackTrace: stackTrace,
        );
      } else {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'flutter3d_app',
            context: ErrorDescription(message),
          ),
        );
      }
    }
  }

  /// What the load had to give up — a line primitive dropped, a texture
  /// that would not upload — said in the view's log as warnings, one each,
  /// or printed under `SceneWidgets.mount`, which has no log: a model that
  /// loaded in part is not left to look whole.
  void _warn(_Scene3DScope scope, List<String> warnings) {
    final from = widget.source ?? 'Model3D';
    for (final warning in warnings) {
      if (scope.host.log case final log?) {
        log.warning('$from: $warning', source: 'Model3D');
      } else {
        debugPrint('Model3D $from: $warning');
      }
    }
  }

  /// The turns this widget's loads hold, released by [dispose]: a widget
  /// gone while its file is still loading must not keep the models built
  /// after it out of the scene until the file comes back, or for ever if it
  /// never does.
  final Set<SceneTurn> _turns = <SceneTurn>{};

  void _place(_Scene3DScope scope, ModelAsset asset, DocumentAsset? kept) {
    if (!mounted) {
      // Arrived for a widget that went while it loaded: nothing will draw
      // it, and nobody else holds it.
      asset.dispose();
      return;
    }
    _asset = asset;
    // Before the instance is made, so a graph the file does not keep fails
    // the load with nothing half placed.
    final machine = _machine(kept);
    final instance = asset.instantiate(scope.host.scene, parent: node);
    try {
      _animator = ModelAnimator(instance, nodes: asset.nodes, machine: machine);
    } catch (_) {
      instance.removeFromScene();
      rethrow;
    }
    setState(() => _instance = instance);
    _tellLoadState(AssetLoadState.uploaded);
    _warn(scope, asset.warnings);
    _applyAnimation();
    _applyTaps(scope.host);
    _followClip();
    // The model is in the scene: a view drawing on request shows it.
    scope.host.engine?.requestFrame();
    widget.onLoaded?.call(instance);
  }

  /// The model's hold on the view while its clip plays.
  final _FrameHold _hold = _FrameHold();

  /// Holds the view while the clip advances with time — playing, not held
  /// for reduce motion, not run to its end — and lets go otherwise.
  void _followClip() {
    _hold.follow(
      _scope?.host.engine,
      moving:
          mounted &&
          _advances &&
          !(widget.respectReduceMotion && _reduceMotion(context)),
    );
  }

  /// The graph [Model3D.animationMachine] gives, or the one called
  /// [Model3D.animationGraph] among those [kept] holds; null for neither.
  AnimationStateMachine? _machine(DocumentAsset? kept) {
    if (widget.animationMachine case final machine?) return machine;
    final name = widget.animationGraph;
    if (name == null) return null;
    final graphs = AnimationGraphJson.graphsIn(kept);
    return graphs[name] ??
        (throw ArgumentError.value(
          name,
          'animationGraph',
          graphs.isEmpty
              ? 'the model keeps no animation graph'
              : 'the model keeps the graphs ${graphs.keys.join(', ')}',
        ));
  }

  /// What drives the instance with time, once it has loaded.
  ModelAnimator? _animator;

  /// The controller following [_animator], as the last build named it.
  Model3DController? _following;

  /// The widget's markers, root motion and controller onto the animator.
  void _applyAnimator() {
    final animator = _animator;
    if (animator == null) return;
    animator
      ..rootMotion = widget.rootMotion
      ..onMarker = widget.onMarker == null
          ? null
          : (PassedMarker marker) => widget.onMarker?.call(marker);
    final controller = widget.controller;
    if (!identical(controller, _following)) {
      if (_following case final previous?) {
        attachModel3DController(previous, null);
      }
      _following = controller;
      if (controller != null) attachModel3DController(controller, animator);
    }
  }

  void _applyAnimation() {
    _applyAnimator();
    final player = _instance?.player;
    if (player == null || _animator?.graph != null) return;
    final clip = widget.animation;
    if (clip == null) {
      if (player.isPlaying) player.stop();
      _playingClip = null;
      return;
    }
    if (clip != _playingClip) {
      final index = player.clipNames.indexOf(clip);
      if (index < 0) {
        throw ArgumentError.value(
          clip,
          'animation',
          'the model has the clips ${player.clipNames.join(', ')}',
        );
      }
      player.play(index: index);
      _playingClip = clip;
    }
    player.speed = widget.speed;
    if (widget.time case final time?) _animator?.seek(time);
  }

  @override
  void advance(double seconds) {
    final animator = _animator;
    if (animator == null || !_advances) return;
    if (widget.respectReduceMotion && _reduceMotion(context)) return;
    // A player's speed is set on it; a graph is stepped by the frame
    // scaled.
    animator.advance(
      seconds,
      speed: animator.graph == null ? 1.0 : widget.speed,
    );
    // A clip that does not loop stops at its end, and lets the view go.
    _followClip();
  }

  /// Whether the model moves with time at all: playing, not held at a
  /// [Model3D.time], with a graph or a clip that has not stopped.
  bool get _advances {
    final animator = _animator;
    if (animator == null || !widget.playing || widget.time != null) {
      return false;
    }
    if (animator.graph != null) return true;
    final player = animator.player;
    return player != null && player.isPlaying && _playingClip != null;
  }

  @override
  void apply(SceneNode node, _Scene3DScope scope) {
    _applyAnimation();
    _applyTaps(scope.host);
    _followClip();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce motion turned on or off.
    _followClip();
  }

  /// Every part of the instance answers a tap while [Model3D.onTap] is set.
  void _applyTaps(_SceneHost host) {
    final meshes = _instance?.meshes;
    if (meshes == null) return;
    _answerTaps(
      host,
      meshes,
      widget.onTap == null ? null : (Tap3D tap) => widget.onTap?.call(tap),
    );
  }

  @override
  void dispose() {
    final host = _scope?.host;
    if (host != null) {
      host.animated.remove(this);
      if (_instance?.meshes case final meshes?) {
        _answerTaps(host, meshes, null);
      }
    }
    _hold.release();
    if (_following case final controller?) {
      attachModel3DController(controller, null);
    }
    _animator?.dispose();
    _cancel.cancel();
    for (final turn in _turns) {
      turn.release();
    }
    _turns.clear();
    // ignore: proper-super-calls, the node leaves the scene here before its asset is disposed.
    super.dispose();
    // The instance went out of the scene with the node it hangs from.
    _asset?.dispose();
    _asset = null;
  }

  /// What stands where the model will be: the placeholder while it loads,
  /// the error builder's widget once it failed.
  Widget? _standIn(BuildContext context) => switch (_failure) {
    final failure? => widget.errorBuilder?.call(context, failure),
    null => widget.placeholder,
  };

  @override
  Widget build(BuildContext context) => _Scene3DScope(
    host: _scope!.host,
    device: _scope!.device,
    parent: node,
    child: _Children(<Widget>[
      // Keyed by which it is, so the stand-in for a failure is never the
      // placeholder's node handed new properties.
      if (_instance == null)
        if (_standIn(context) case final shown?)
          KeyedSubtree(key: ValueKey<bool>(_failure != null), child: shown),
      ...widget.children,
    ]),
  );
}
