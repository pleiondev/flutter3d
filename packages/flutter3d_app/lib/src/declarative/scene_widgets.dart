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
import 'dart:typed_data' show Uint8List;

import 'package:flutter/foundation.dart' show compute, listEquals, mapEquals;
import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        PointerDownEvent,
        PointerExitEvent,
        PointerHoverEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        kPrimaryButton;
import 'package:flutter/rendering.dart'
    show
        BoxHitTestResult,
        ContainerBoxParentData,
        ContainerRenderObjectMixin,
        PaintingContext,
        PipelineOwner,
        RenderBoxContainerDefaultsMixin,
        RenderObjectVisitor,
        RenderPositionedBox;
import 'package:flutter/services.dart' show AssetBundle, rootBundle;
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show LocalSimulation, SimulationHandle, TimeSource;

import '../model/model3d_controller.dart';
import '../model/model_animator.dart';
import '../model/root_motion.dart';
import '../surface/scene_semantics.dart';
import '../view/flutter3d_view.dart';
import '../view/frame_info.dart';
import '../view/view_settings.dart';
import '../xr/xr_driver.dart' show XrSettings;

part 'anchored.dart';
part 'orbit_controller.dart';
part 'scene_widgets_bindings.dart';
part 'scene_widgets_environment.dart';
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
  Map<MeshNode, _Answer<Tap3D>> get tappable;

  /// The meshes a hovering pointer reaches: [Mesh3D.onHover],
  /// [Model3D.onHover].
  Map<MeshNode, _Answer<Hover3D>> get hoverable;

  /// The meshes a long press reaches: [Mesh3D.onLongPress],
  /// [Model3D.onLongPress].
  Map<MeshNode, _Answer<Tap3D>> get longPressable;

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

  /// The size the scene is drawn at, in logical pixels, once it is laid
  /// out: the [Scene3D]'s own box. Null before that and under a mount,
  /// which is drawn nowhere a widget can see.
  Size? get viewSize;

  /// Says what [owner]'s node is called to a screen reader, or no longer
  /// when [announcement] is null ([Spatial3D.semanticsLabel]).
  void announce(Object owner, SceneAnnouncement? announcement);

  /// Where an [Anchored3D] puts its child over the picture: the
  /// [Scene3D]'s board; null under a mount, which has no picture.
  _AnchorBoard? get anchors;

  /// Told when [tappable], [hoverable], [longPressable] or [orbits] gained
  /// their first entry or lost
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
    this.gestures = const Scene3DGestures(),
    this.semantics = false,
  });

  /// Whether the scene's children reach a screen reader: each 3D widget
  /// with a `semanticsLabel` is announced at the rectangle it covers on the
  /// glass, refreshed as the camera moves, and the view's own picture is
  /// left out of the semantics tree, since it is what the announcements
  /// stand for (`SceneSemantics`). False, the default, announces nothing,
  /// as before.
  final bool semantics;

  /// The scene's contents: [Node3D], [Mesh3D], [Model3D], [Light3D] and
  /// [Camera3D], nested as the graph is.
  final List<Widget> children;

  /// What the scene does with a drag beyond turning the [OrbitCamera3D]:
  /// [Scene3DGestures.claimDrag] lets something under the finger take it
  /// first. The default changes nothing.
  final Scene3DGestures gestures;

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

  @override
  late final _AnchorBoard anchors = _AnchorBoard(() => _camera);

  /// What the 3D widgets announce, by the widget's state; the semantics
  /// layer listens.
  final Map<Object, SceneAnnouncement> _announcements =
      <Object, SceneAnnouncement>{};
  final ValueNotifier<int> _announced = ValueNotifier<int>(0);

  @override
  void announce(Object owner, SceneAnnouncement? announcement) {
    final before = _announcements[owner];
    if (announcement == null) {
      if (_announcements.remove(owner) == null) return;
    } else {
      _announcements[owner] = announcement;
      if (before != null &&
          before.label == announcement.label &&
          identical(before.node, announcement.node)) {
        return;
      }
    }
    _announced.value++;
  }

  @override
  Size? get viewSize => switch (mounted ? context.findRenderObject() : null) {
    final RenderBox box when box.hasSize => box.size,
    _ => null,
  };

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
    anchors.dispose();
    _announced.dispose();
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
        // The picture is what the announcements stand for: with them on,
        // a screen reader meets the objects, not one window-sized image.
        ExcludeSemantics(
          excluding: widget.semantics,
          child: Flutter3dView(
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
        ),
        // Over the picture, under the gestures: an anchored child takes its
        // own taps, and a tap beside it still reaches the scene.
        _AnchorOverlay(anchors),
        if (widget.semantics && controller != null) _SceneSemanticsLayer(this),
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
    this.semanticsLabel,
  });

  /// What a screen reader calls this node, under a [Scene3D] whose
  /// `semantics` is on: "left wheel", not "3D object". Announced at the
  /// rectangle its subtree covers on the glass, refreshed as the camera
  /// moves; null announces nothing.
  final String? semanticsLabel;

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
    _scope!.host.announce(this, switch (widget.semanticsLabel) {
      final label? => SceneAnnouncement(id: this, label: label, node: node),
      null => null,
    });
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
    _scope?.host.announce(this, null);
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
    super.semanticsLabel,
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
    super.semanticsLabel,
    this.castsShadow = true,
    this.drawOrder = 0,
    this.name,
    this.onTap,
    this.onHover,
    this.onLongPress,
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

  /// Told as a mouse or a stylus comes onto this mesh, moves over it and
  /// leaves it ([Hover3D]); the nearest surface under the pointer answers,
  /// as a tap's does. A hover never reaches [onTap]. Null listens for
  /// nothing, and a scene where nothing listens tracks no hover.
  final void Function(Hover3D hover)? onHover;

  /// Called when a press held on the [Scene3D] lands on this mesh first,
  /// with the same [Tap3D] a tap is handed; the press is not also a tap.
  final void Function(Tap3D press)? onLongPress;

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
        _answerPointer(scope.host, this, <MeshNode>[node]);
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
    _answerPointer(
      scope.host,
      this,
      <MeshNode>[node],
      onTap: widget.onTap == null ? null : (tap) => widget.onTap?.call(tap),
      onHover: widget.onHover == null
          ? null
          : (hover) => widget.onHover?.call(hover),
      onLongPress: widget.onLongPress == null
          ? null
          : (press) => widget.onLongPress?.call(press),
    );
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
    this.areaShape,
    this.radius,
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
       areaShape = null,
       radius = null,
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
    this.radius,
  }) : type = LightType.point,
       direction = null,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null,
       areaShape = null;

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
       height = null,
       areaShape = null,
       radius = null;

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
       areaShape = null,
       radius = null,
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
    this.radius,
  }) : type = LightType.point,
       direction = null,
       innerConeAngle = null,
       outerConeAngle = null,
       width = null,
       height = null,
       areaShape = null;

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
  ///
  /// [areaShape] makes it a tube [width] long and [height] across, shining
  /// all round (a strip light, a neon bar), or a disc [width] by [height]
  /// (a round softbox, a downlight); null is the rectangle.
  const Light3D.area({
    super.key,
    required super.position,
    this.direction,
    double this.width = 1.0,
    double this.height = 1.0,
    this.areaShape,
    this.color,
    this.intensity,
    this.range = 0.0,
    this.castsShadow,
    this.shadow,
  }) : type = LightType.area,
       innerConeAngle = null,
       outerConeAngle = null,
       radius = null;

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

  /// An area light's shape: `AreaLightShape.rectangle`, `.tube` or `.disc`
  /// (`LightNode.areaShape`); null is the rectangle. Ignored by the other
  /// kinds — since 1.0.0-rc.3.
  final AreaLightShape? areaShape;

  /// A point light's bulb as a sphere of this radius in metres, which a
  /// glossy surface shows as a round highlight (`LightNode.radius`); null
  /// leaves the engine's nought, a point. Ignored by the other kinds — since
  /// 1.0.0-rc.3.
  final double? radius;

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
      ..height = widget.height ?? 1.0
      ..areaShape = widget.areaShape ?? AreaLightShape.rectangle
      ..radius = widget.radius ?? 0.0;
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

/// What runs after every frame Flutter draws, for a widget over the view
/// that must follow a camera moved in frames the scene's own callbacks do
/// not hear: a view drawing on request draws them without stepping.
///
/// **Run in a phase where marking asks for no frame of its own**: a render
/// object marked here paints in the next frame, whenever one comes, and an
/// idle view stays idle.
abstract final class _AfterEveryFrame {
  static final Set<VoidCallback> _callbacks = <VoidCallback>{};

  /// The binding the one persistent callback is registered with: once,
  /// since a persistent frame callback is never taken out.
  static WidgetsBinding? _binding;

  static void add(VoidCallback callback) {
    _callbacks.add(callback);
    final binding = WidgetsBinding.instance;
    if (identical(_binding, binding)) return;
    _binding = binding;
    binding.addPersistentFrameCallback((_) {
      for (final callback in List<VoidCallback>.of(_callbacks)) {
        callback();
      }
    });
  }

  static void remove(VoidCallback callback) => _callbacks.remove(callback);
}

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
/// [load], or an [asset] already loaded, when given — and instantiated into
/// the scene.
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
/// an asset something else keeps hands it in as [asset], which stays the
/// caller's. A widget gone while its [source] is read calls the read off.
///
/// **A configurator's look, as values on every build**: [variant] dresses
/// the model in one of the file's material variants, [parts] hides, tints
/// or moves to another layer the parts it names, and [morphs] sets the
/// morph targets it names. A rebuild with other values changes the instance
/// in place; a part or a target no longer named goes back to how the file
/// had it. [shareMaterials] false gives this instance materials of its own,
/// so one lamp of a row glows on its own.
///
/// **A model that will not load is a value in the tree**, as a Flutter
/// `Image`'s is: [onError] is told, [errorBuilder] stands in where the
/// placeholder stood, and with neither the failure goes to the view's
/// `EngineLog` (Flutter's error handler under `SceneWidgets.mount`) rather
/// than to the zone, and the placeholder goes.
final class Model3D extends Spatial3D {
  /// A model from [source], [load] or [asset], playing no clip at normal
  /// speed, in its default look, unless said otherwise. Asserts that one of
  /// the three is given.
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
    super.semanticsLabel,
    this.asset,
    this.variant,
    this.parts = const <String, Part3D>{},
    this.morphs = const <String, double>{},
    this.shareMaterials = true,
    this.onHover,
    this.onLongPress,
  }) : assert(
         source != null || load != null || asset != null,
         'a Model3D loads a source path, calls a loader or is handed an asset',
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

  /// An asset already loaded on the scene's device, instantiated in place of
  /// reading [source]: one a cache hands out to every card of a page, or
  /// one the application loaded itself.
  ///
  /// **The caller's, not the widget's**: it is not disposed when the widget
  /// goes, since other widgets may draw it; the instance this widget made of
  /// it leaves the scene. Another asset object is another model: give the
  /// widget another key.
  final ModelAsset? asset;

  /// The material variant to wear (`KHR_materials_variants`), as the file
  /// names it; null wears the default look. Applied on every build where it
  /// changed, and on the instance as it arrives. A name the model does not
  /// have throws an [ArgumentError] listing the ones it has.
  final String? variant;

  /// What to change of the parts this names, by name: shown or hidden,
  /// tinted, on which layers ([Part3D]).
  ///
  /// **A name is a node's or a mesh's, as the file names it.** A node's
  /// entry reaches every mesh under it, so naming a group hides it whole; a
  /// mesh's own entry wins over its node's. Applied on every build and on
  /// the instance as it arrives; a part no longer named goes back to how the
  /// file had it. Names the model does not have are ignored, so one map can
  /// serve a family of models.
  final Map<String, Part3D> parts;

  /// Morph target weights by the target's name (`MorphState.setWeight`), on
  /// every mesh that has a target of that name.
  ///
  /// Applied on every build, after each step of a playing clip (a clip
  /// that drives weights would otherwise undo them), and on the instance as
  /// it arrives; a target no longer named goes back to the file's weight.
  /// Names no mesh has are ignored.
  final Map<String, double> morphs;

  /// Whether this instance wears the asset's materials, shared with every
  /// other instance of it, or copies of its own (`instantiate`'s
  /// `shareMaterials`).
  ///
  /// True by default, as `instantiate` has it. False is **one of many
  /// glowing on its own**: a material changed through
  /// `ModelInstance.materialNamed` changes this instance only. Read when
  /// the model is instantiated; a change after that needs another key.
  final bool shareMaterials;

  /// Told as a mouse or a stylus comes onto the model, moves over it and
  /// leaves it ([Hover3D]); moving from one part to another is a move, the
  /// part in `hover.hit.node`. A hover never reaches [onTap].
  final void Function(Hover3D hover)? onHover;

  /// Called when a press held on the [Scene3D] lands on the model first,
  /// with the part in `press.hit.node`, as [onTap] is.
  final void Function(Tap3D press)? onLongPress;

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
  ///
  /// Handed an [AssetLoadTransition] whose `key` is [source] (the asset's
  /// name for [asset], `'model'` for a [load] of the caller's own) and whose
  /// `previous` is the state before, as `ResourceCache.loadStates` hands
  /// one; what a later minor says about a load joins it as a member.
  final void Function(AssetLoadTransition<String> transition)? onLoadState;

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

  /// Where [animation]'s playhead stands, how far into the clip, clamped to
  /// it; null lets the clip play with time.
  ///
  /// **A scrubber, without a controller**: set, the clip is sought there on
  /// every build and does not advance by itself, whatever [playing] says,
  /// so a slider's value rebuilt into this is the frame shown. Seeking
  /// passes no markers and moves no root ([onMarker], [rootMotion]): a
  /// playhead dragged back is not a walk backwards. A graph has no single
  /// playhead, and ignores it.
  final Duration? time;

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

/// What a [Model3D] changes of one of its parts ([Model3D.parts]): whether
/// it is drawn, a tint over it, the layers it is on.
///
/// A value: two with the same fields are equal, so a map built fresh in
/// `build` changes nothing it did not change.
@immutable
final class Part3D {
  /// A part drawn as the file has it, unless said otherwise.
  const Part3D({this.visible = true, this.tint, this.layerMask});

  /// A part not drawn, nor hit by a tap.
  const Part3D.hidden() : visible = false, tint = null, layerMask = null;

  /// Whether the part, and what hangs below it, is drawn.
  final bool visible;

  /// A colour the part's base colour and opacity are scaled by for its
  /// draw (`MeshNode.tint`), in linear light; null leaves the file's look.
  /// It leaves the emissive colour alone: a part that should glow on its
  /// own takes `Model3D.shareMaterials` false and its material's emissive.
  final LinearColor? tint;

  /// The layers the part's meshes are on (`SceneNode.layerMask`), met
  /// against a view's mask; null leaves the file's, the default layer.
  final int? layerMask;

  @override
  bool operator ==(Object other) =>
      other is Part3D &&
      other.visible == visible &&
      other.tint == tint &&
      other.layerMask == layerMask;

  @override
  int get hashCode => Object.hash(visible, tint, layerMask);

  @override
  String toString() =>
      'Part3D(visible: $visible, tint: $tint, layerMask: $layerMask)';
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
    return SceneNode(name: widget.source ?? widget.asset?.name ?? 'model');
  }

  /// The asset this widget loaded, disposed with it; never a
  /// [Model3D.asset], which is the caller's.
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
      final given = widget.asset;
      final asset = switch (widget.load) {
        _ when given != null => given,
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

  /// Where the load stood when [Model3D.onLoadState] was last told.
  AssetLoadState? _loadState;

  void _tellLoadState(AssetLoadState state) {
    final previous = _loadState;
    _loadState = state;
    widget.onLoadState?.call(
      AssetLoadTransition<String>(
        key: widget.source ?? widget.asset?.name ?? 'model',
        state: state,
        previous: previous,
      ),
    );
  }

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
    final owned = !identical(asset, widget.asset);
    if (!mounted) {
      // Arrived for a widget that went while it loaded: nothing will draw
      // it, and nobody else holds it — unless it was handed in.
      if (owned) asset.dispose();
      return;
    }
    if (owned) _asset = asset;
    // Before the instance is made, so a graph the file does not keep fails
    // the load with nothing half placed.
    final machine = _machine(kept);
    final instance = asset.instantiate(
      scope.host.scene,
      parent: node,
      shareMaterials: widget.shareMaterials,
    );
    try {
      _animator = ModelAnimator(instance, nodes: asset.nodes, machine: machine);
    } catch (_) {
      instance.removeFromScene();
      rethrow;
    }
    _look = _ModelLook(instance);
    setState(() => _instance = instance);
    _tellLoadState(AssetLoadState.uploaded);
    _warn(scope, asset.warnings);
    _applyAnimation();
    _applyLook();
    _applyPointer(scope.host);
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
    if (widget.time case final time?) {
      _animator?.seek(time.inMicroseconds / Duration.microsecondsPerSecond);
    }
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
    // A clip that drives weights has just written over the named ones.
    if (widget.morphs.isNotEmpty) _look?.morphs(widget.morphs);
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
    _applyLook();
    _applyPointer(scope.host);
    _followClip();
  }

  /// What the file gave the instance, for a part or a target no longer
  /// named to go back to; null until the model is in.
  _ModelLook? _look;

  /// [Model3D.variant], [Model3D.parts] and [Model3D.morphs] on the
  /// instance, once it is in.
  void _applyLook() {
    final instance = _instance;
    final look = _look;
    if (instance == null || look == null) return;
    final variant = widget.variant;
    if (variant != look.askedVariant) {
      look.askedVariant = variant;
      if (!instance.selectVariant(variant)) {
        // A name from a catalogue the model lacks: the default look, and a
        // word where somebody will see it, rather than a scene that throws.
        instance.selectVariant(null);
        final has = instance.variants.isEmpty
            ? 'none'
            : instance.variants.join(', ');
        _warn(_scope!, <String>['has no variant "$variant"; it has $has']);
      }
    }
    look
      ..parts(widget.parts)
      ..morphs(widget.morphs);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce motion turned on or off.
    _followClip();
  }

  /// Every part of the instance answers a tap, a hover and a long press
  /// while [Model3D.onTap], [Model3D.onHover] and [Model3D.onLongPress] are
  /// set.
  void _applyPointer(_SceneHost host) {
    final meshes = _instance?.meshes;
    if (meshes == null) return;
    _answerPointer(
      host,
      this,
      meshes,
      onTap: widget.onTap == null ? null : (tap) => widget.onTap?.call(tap),
      onHover: widget.onHover == null
          ? null
          : (hover) => widget.onHover?.call(hover),
      onLongPress: widget.onLongPress == null
          ? null
          : (press) => widget.onLongPress?.call(press),
    );
  }

  @override
  void dispose() {
    final host = _scope?.host;
    if (host != null) {
      host.animated.remove(this);
      if (_instance?.meshes case final meshes?) {
        _answerPointer(host, this, meshes);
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

/// What the file gave one instance's parts and morph targets, kept so that
/// a [Model3D.parts] or [Model3D.morphs] entry taken away puts back what it
/// changed rather than leaving the last value it set.
final class _ModelLook {
  _ModelLook(this.instance)
    : _tints = <LinearColor>[for (final m in instance.meshes) m.tint],
      _layers = <int>[for (final m in instance.meshes) m.layerMask],
      _meshShown = <bool>[for (final m in instance.meshes) m.isVisible],
      _nodeShown = <bool>[for (final n in instance.nodes) n.isVisible],
      _weights = <List<double>?>[
        for (final m in instance.meshes)
          if (m.morph case final morph?)
            List<double>.of(morph.weights)
          else
            null,
      ];

  final ModelInstance instance;
  final List<LinearColor> _tints;
  final List<int> _layers;
  final List<bool> _meshShown;
  final List<bool> _nodeShown;
  final List<List<double>?> _weights;

  Map<String, Part3D> _parts = const <String, Part3D>{};
  Map<String, double> _morphs = const <String, double>{};

  /// The [Model3D.variant] last asked for, worn or refused, so a refused
  /// name is reported once rather than on every build.
  String? askedVariant;

  /// [parts] on the instance, from the file's look; nothing when they are
  /// the parts it has on already.
  void parts(Map<String, Part3D> parts) {
    if (mapEquals(parts, _parts)) return;
    _parts = Map<String, Part3D>.of(parts);
    final meshes = instance.meshes;
    final nodes = instance.nodes;
    for (final (i, mesh) in meshes.indexed) {
      mesh
        ..tint = _tints[i]
        ..layerMask = _layers[i]
        ..isVisible = _meshShown[i];
    }
    for (final (i, node) in nodes.indexed) {
      if (!identical(node, instance.root)) node.isVisible = _nodeShown[i];
    }
    if (parts.isEmpty) return;
    // A node named hides with everything under it; its tint and layers
    // reach the meshes below through the walk up from each mesh.
    for (final node in nodes) {
      if (identical(node, instance.root)) continue;
      if (parts[node.name] case final part?) node.isVisible = part.visible;
    }
    for (final (i, mesh) in meshes.indexed) {
      final own = parts[mesh.name];
      if (own != null) mesh.isVisible = own.visible;
      final part = own ?? _nearest(mesh);
      if (part == null) continue;
      mesh
        ..tint = part.tint ?? _tints[i]
        ..layerMask = part.layerMask ?? _layers[i];
    }
  }

  /// The entry of the nearest node above [mesh] that [_parts] names, up to
  /// the instance's root.
  Part3D? _nearest(MeshNode mesh) {
    for (var at = mesh.parent; at != null; at = at.parent) {
      if (identical(at, instance.root)) return null;
      if (_parts[at.name] case final part?) return part;
    }
    return null;
  }

  /// [morphs] on every mesh with a target of each name; the targets of a
  /// map that changed go back to the file's weights first.
  void morphs(Map<String, double> morphs) {
    if (!mapEquals(morphs, _morphs)) {
      _morphs = Map<String, double>.of(morphs);
      for (final (i, mesh) in instance.meshes.indexed) {
        final weights = _weights[i];
        final morph = mesh.morph;
        if (weights == null || morph == null) continue;
        morph.weights.setAll(0, weights);
      }
    }
    if (morphs.isEmpty) return;
    for (final mesh in instance.meshes) {
      final morph = mesh.morph;
      if (morph == null) continue;
      for (final MapEntry(key: name, value: weight) in morphs.entries) {
        morph.setWeight(name, weight);
      }
    }
  }
}

/// The announcements of a [Scene3D]'s children, projected through the
/// camera drawn through and published over the view (`SceneSemantics`).
///
/// **Refreshed as the camera moves**: after each frame Flutter draws the
/// rectangles are projected again, and the layer builds again only when
/// one of them moved by half a pixel or more, or an announcement changed,
/// so a still scene costs a projection a frame and no semantics update.
class _SceneSemanticsLayer extends StatefulWidget {
  const _SceneSemanticsLayer(this.scene);

  final _Scene3DState scene;

  @override
  State<_SceneSemanticsLayer> createState() => _SceneSemanticsLayerState();
}

class _SceneSemanticsLayerState extends State<_SceneSemanticsLayer> {
  List<SemanticObject> _objects = const <SemanticObject>[];
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _AfterEveryFrame.add(_check);
    widget.scene._announced.addListener(_schedule);
    _schedule();
  }

  @override
  void dispose() {
    _AfterEveryFrame.remove(_check);
    widget.scene._announced.removeListener(_schedule);
    super.dispose();
  }

  List<SemanticObject> _project() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return const <SemanticObject>[];
    return semanticObjectsFor(
      List<SceneAnnouncement>.of(widget.scene._announcements.values),
      camera: widget.scene._camera,
      size: box.size,
    );
  }

  /// After a frame: built again only when what a screen reader meets moved.
  void _check() {
    if (!mounted || _scheduled) return;
    if (!_same(_project(), _objects)) _schedule();
  }

  /// Builds again after this frame, outside the build an announcement is
  /// made in.
  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) setState(() => _objects = _project());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  static bool _same(List<SemanticObject> a, List<SemanticObject> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (!identical(x.id, y.id) ||
          x.label != y.label ||
          (x.bounds.left - y.bounds.left).abs() >= 0.5 ||
          (x.bounds.top - y.bounds.top).abs() >= 0.5 ||
          (x.bounds.right - y.bounds.right).abs() >= 0.5 ||
          (x.bounds.bottom - y.bounds.bottom).abs() >= 0.5) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) =>
      SceneSemantics(objects: _objects, child: const SizedBox.expand());
}
