part of 'scene_widgets.dart';

/// A Flutter widget pinned over a point of the scene: a label on a part, a
/// hotspot on a product, a name over a player's head.
///
///     Model3D(source: 'assets_src/lamp.glb', children: <Widget>[
///       Anchored3D(
///         position: WorldPosition(0.0, 0.4, 0.0),
///         alignment: Alignment.bottomCenter,
///         offset: const Offset(0.0, -12.0),
///         leader: const AnchorLeader3D(),
///         child: const Chip(label: Text('Shade')),
///       ),
///     ])
///
/// **A child of a [Scene3D], drawn over the picture.** It sits among the 3D
/// widgets, where the point it follows is, and its [child] is laid out and
/// painted over the view as any Flutter widget is: it takes taps, focus and
/// semantics of its own. Each frame the point is projected through the
/// camera drawn through, so the child follows a model turned by the orbit
/// or a node a game moves.
///
/// **Or a child of an [AnchorLayer3D]**, over a picture a [Flutter3dView]
/// or a `SceneSurface` draws without a [Scene3D]: the layer gives it the
/// scene and the camera a [Scene3D] would, and everything below holds
/// there as it does here.
///
/// **What it follows**: [position], a place in the world, when given; else
/// [node]'s origin; else the origin of the 3D widget it is built under (the
/// world's origin at the root of the scene, and under an [AnchorLayer3D],
/// which has no 3D widgets). Positions are [WorldPosition]s,
/// as every place in the world is; the point is taken into the scene's own
/// space, float32 relative to the floating origin, when it is drawn.
///
/// **Hidden when it should not show**: behind the camera, on a node that is
/// not drawn, and — while [occlude] — behind a surface of the scene, found
/// by a ray from the eye (or by [AnchorLayer3D.occluded], where the layer
/// is given one). The followed node's own meshes do not hide it, so
/// a label on a model's origin is not hidden by the model. A hidden child is
/// neither painted nor hit. With [clamp] it is kept inside the view rather
/// than leaving it, for a marker at the edge of a HUD.
///
/// **Under `SceneWidgets.mount` it shows nothing**: there is no picture to
/// draw it over.
final class Anchored3D extends StatefulWidget {
  /// [child] pinned over [position], [node] or the widget it is built
  /// under, centred on the point, hidden when occluded and not clamped,
  /// unless said otherwise.
  const Anchored3D({
    super.key,
    this.node,
    this.position,
    required this.child,
    this.offset = Offset.zero,
    this.alignment = Alignment.center,
    this.occlude = true,
    this.clamp = false,
    this.leader,
  });

  /// The node whose origin it follows when no [position] is given; null
  /// follows the 3D widget it is built under.
  final SceneNode? node;

  /// The place in the world it follows; null follows [node].
  final WorldPosition? position;

  /// What is drawn over the point.
  final Widget child;

  /// How far from the projected point [child] is placed, in logical pixels:
  /// `Offset(0, -12)` lifts a label above what it names.
  final Offset offset;

  /// Which point of [child] sits at the projected point plus [offset]:
  /// [Alignment.bottomCenter] stands a label on it, the default centres it.
  final Alignment alignment;

  /// Whether a surface of the scene between the eye and the point hides
  /// it. One ray per frame per anchored widget; a scene of hundreds that
  /// does not need it turns it off.
  final bool occlude;

  /// Whether [child] is kept inside the view when the point leaves it, at
  /// the nearest edge. A point behind the eye is hidden either way.
  final bool clamp;

  /// A line drawn from the point to [child], when given: a callout's leader.
  final AnchorLeader3D? leader;

  @override
  State<Anchored3D> createState() => _Anchored3DState();
}

/// The line an [Anchored3D] draws from the point it follows to its child.
@immutable
final class AnchorLeader3D {
  /// A white hairline, unless said otherwise.
  const AnchorLeader3D({
    this.color = const Color(0xFFFFFFFF),
    this.width = 1.0,
  });

  /// The line's colour.
  final Color color;

  /// The line's width, in logical pixels.
  final double width;

  @override
  bool operator ==(Object other) =>
      other is AnchorLeader3D && other.color == color && other.width == width;

  @override
  int get hashCode => Object.hash(color, width);
}

class _Anchored3DState extends State<Anchored3D> {
  _AnchorBoard? _board;

  /// The node of the 3D widget this one is built under.
  SceneNode? _parent;

  Scene? _scene;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final _AnchorBoard? board;
    if (context.dependOnInheritedWidgetOfExactType<_AnchorLayerScope>()
        case final layer?) {
      _parent = layer.scene.root;
      _scene = layer.scene;
      board = layer.board;
    } else {
      final scope = context.dependOnInheritedWidgetOfExactType<_Scene3DScope>();
      if (scope == null) {
        throw FlutterError(
          'An Anchored3D was built outside a Scene3D and an AnchorLayer3D. '
          'It belongs in Scene3D.children or below one, or in the children '
          'of an AnchorLayer3D over a Flutter3dView.',
        );
      }
      _parent = scope.parent;
      _scene = scope.host.scene;
      board = scope.host.anchors;
    }
    if (!identical(board, _board)) {
      _board?.leave(this);
      _board = board?..join(this);
    }
  }

  @override
  void didUpdateWidget(Anchored3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    _board?.changed();
  }

  @override
  void dispose() {
    _board?.leave(this);
    super.dispose();
  }

  /// The node it follows, when it follows one.
  SceneNode? get _followed =>
      widget.position == null ? widget.node ?? _parent : null;

  /// Where the point is in the scene's space, or null when it should not
  /// show: its node is not drawn.
  Vector3? _point() {
    if (widget.position case final position?) {
      return _scene?.toScene(position);
    }
    final node = _followed;
    if (node == null || !node.isVisibleInHierarchy) return null;
    return node.readScenePosition();
  }

  /// Whether a surface of the scene stands between [eye] and [point], the
  /// followed node's own meshes aside: the layer's own test where it has
  /// one, else a ray through [scene].
  bool _occluded(Scene scene, Vector3 eye, Vector3 point) {
    if (_board?.occluded case final ask?) {
      final followed = _followed;
      return ask(
        AnchorOcclusionProbe._(
          scene: scene,
          eye: eye,
          point: point.clone(),
          node: identical(followed, scene.root) ? null : followed,
        ),
      );
    }
    final toPoint = point - eye;
    final distance = toPoint.length;
    if (distance < 1e-6) return false;
    final caster = Raycaster()
      ..maxDistance = distance - math.max(distance * 1e-3, 1e-3);
    caster.ray.setFrom(eye, toPoint..scale(1.0 / distance));
    final hit = caster.intersectScene(scene);
    final hitNode = hit?.node;
    if (hitNode == null) return false;
    final followed = _followed;
    if (followed == null || identical(followed, scene.root)) return true;
    for (SceneNode? at = hitNode; at != null; at = at.parent) {
      if (identical(at, followed)) return false;
    }
    return true;
  }

  /// Where [child] of [childSize] goes in a view of [size] seen through
  /// [camera], or null when it is hidden.
  _AnchorPlace? _place(Size size, Size childSize, CameraNode camera) {
    final scene = _scene;
    final point = _point();
    if (scene == null || point == null || size.isEmpty) return null;
    final at = projectPoint(
      camera.viewProjection(size.width / size.height),
      point,
      width: size.width,
      height: size.height,
    );
    if (at == null) return null;
    if (widget.occlude && _occluded(scene, camera.readScenePosition(), point)) {
      return null;
    }
    final anchor = Offset(at.x, at.y);
    final wanted =
        anchor + widget.offset - widget.alignment.alongSize(childSize);
    final inView = Rect.fromLTWH(
      0.0,
      0.0,
      size.width,
      size.height,
    ).overlaps(wanted & childSize);
    if (!widget.clamp && !inView) return null;
    final topLeft = widget.clamp
        ? Offset(
            wanted.dx.clamp(0.0, math.max(0.0, size.width - childSize.width)),
            wanted.dy.clamp(0.0, math.max(0.0, size.height - childSize.height)),
          )
        : wanted;
    return _AnchorPlace(
      anchor: anchor,
      topLeft: topLeft,
      attach: topLeft + widget.alignment.alongSize(childSize),
    );
  }

  // Nothing among the 3D widgets: the child is built over the view, by
  // the board's overlay.
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// [Anchored3D]s over a picture drawn without a [Scene3D]: a
/// [Flutter3dView] a game drives itself, or a `SceneSurface`.
///
///     Stack(fit: StackFit.expand, children: <Widget>[
///       Flutter3dView(scene: scene, camera: camera),
///       AnchorLayer3D(
///         scene: scene,
///         camera: camera,
///         children: <Widget>[
///           Anchored3D(node: door, child: const Text('Locked')),
///         ],
///       ),
///     ])
///
/// **Laid over the picture, at the picture's size.** It fills the box it is
/// given and projects every point through [camera] at that box's aspect,
/// so it belongs over the view in the same [Stack], or in a box the view's
/// size. The children it draws take their own taps, as under a [Scene3D];
/// a tap beside them goes on to what is under the layer.
///
/// **The anchoring is [Anchored3D]'s**, not a second one: what a child
/// follows, when it hides, how it is clamped and how its leader is drawn
/// are as [Anchored3D] says, and so are the widgets made of it (a game's
/// HUD over its actors). One given neither a node nor a position follows
/// the world's origin, since there are no 3D widgets here to be built
/// under; a 3D widget (a `Node3D`, a `Mesh3D`) in [children] is an error,
/// as it is anywhere outside a [Scene3D].
///
/// **What hides a point** is a ray through [scene], as under a [Scene3D],
/// unless [occluded] is given: a game whose walls are its collision world,
/// or whose level is one mesh without the CPU-side triangles a ray meets,
/// answers there instead.
final class AnchorLayer3D extends StatefulWidget {
  /// [children] over the picture of [scene] seen through [camera], hidden
  /// by a ray through [scene] unless [occluded] says otherwise.
  const AnchorLayer3D({
    super.key,
    required this.scene,
    required this.camera,
    this.children = const <Widget>[],
    this.occluded,
  });

  /// The scene drawn under the layer: what positions are taken into and
  /// what the occlusion ray is cast through.
  final Scene scene;

  /// The camera the picture under the layer is drawn through, read on
  /// every frame the layer paints.
  final CameraNode camera;

  /// The [Anchored3D]s, and widgets made of them, drawn over the picture.
  final List<Widget> children;

  /// Whether something stands between the eye and an anchored point, in
  /// place of the ray through [scene]; asked once per frame for each child
  /// whose `occlude` is on and whose point is in front of the eye. Null
  /// casts the ray.
  final bool Function(AnchorOcclusionProbe probe)? occluded;

  @override
  State<AnchorLayer3D> createState() => _AnchorLayer3DState();
}

/// What [AnchorLayer3D.occluded] is asked about: one anchored point seen
/// from the eye, this frame.
///
/// Positions are in the scene's own space, metres, float32 relative to
/// `Scene.origin`, as the scene's nodes hold them; `Scene.toWorld` takes
/// one into the world. They are copies, the hook's to use.
final class AnchorOcclusionProbe {
  AnchorOcclusionProbe._({
    required this.scene,
    required this.eye,
    required this.point,
    required this.node,
  });

  /// The scene the point is in.
  final Scene scene;

  /// Where the camera is, in the scene's space, metres.
  final Vector3 eye;

  /// The point the anchored child follows, in the scene's space, metres.
  final Vector3 point;

  /// The node the child follows, whose own meshes do not hide it; null
  /// when it follows a position or the world's origin.
  final SceneNode? node;
}

class _AnchorLayer3DState extends State<AnchorLayer3D> {
  late final _AnchorBoard _board = _AnchorBoard(() => widget.camera);

  @override
  void dispose() {
    _board.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _board.occluded = widget.occluded;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        // The anchored widgets build nothing where they stand: their
        // children are built over the picture, by the board's overlay.
        Offstage(
          child: _AnchorLayerScope(
            scene: widget.scene,
            board: _board,
            child: _Children(widget.children),
          ),
        ),
        _AnchorOverlay(_board),
      ],
    );
  }
}

/// What an [Anchored3D] under an [AnchorLayer3D] reads in place of a
/// [Scene3D]'s scope: the scene and the board.
class _AnchorLayerScope extends InheritedWidget {
  const _AnchorLayerScope({
    required this.scene,
    required this.board,
    required super.child,
  });

  final Scene scene;
  final _AnchorBoard board;

  @override
  bool updateShouldNotify(_AnchorLayerScope oldWidget) =>
      !identical(scene, oldWidget.scene) || !identical(board, oldWidget.board);
}

/// Where one anchored child went this frame: the projected point, the
/// child's top-left corner and where a leader meets it.
final class _AnchorPlace {
  const _AnchorPlace({
    required this.anchor,
    required this.topLeft,
    required this.attach,
  });

  final Offset anchor;
  final Offset topLeft;
  final Offset attach;
}

/// The [Anchored3D]s of one [Scene3D], which its overlay builds a child
/// for each of.
final class _AnchorBoard extends ChangeNotifier {
  _AnchorBoard(this._camera);

  final CameraNode Function() _camera;

  /// What decides that a point is hidden, in place of the ray: an
  /// [AnchorLayer3D.occluded]; null under a [Scene3D].
  bool Function(AnchorOcclusionProbe probe)? occluded;

  final List<_Anchored3DState> _members = <_Anchored3DState>[];

  bool _scheduled = false;

  void join(_Anchored3DState anchor) {
    _members.add(anchor);
    changed();
  }

  void leave(_Anchored3DState anchor) {
    if (_members.remove(anchor)) changed();
  }

  /// The members or one of their widgets changed: the overlay builds again
  /// on the next frame, since this is told while the 3D widgets build.
  void changed() {
    if (_scheduled) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!_disposed) notifyListeners();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// The children of a [Scene3D]'s [Anchored3D]s, over the view.
class _AnchorOverlay extends StatefulWidget {
  const _AnchorOverlay(this.board);

  final _AnchorBoard board;

  @override
  State<_AnchorOverlay> createState() => _AnchorOverlayState();
}

class _AnchorOverlayState extends State<_AnchorOverlay> {
  @override
  void initState() {
    super.initState();
    widget.board.addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.board.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final members = List<_Anchored3DState>.of(widget.board._members);
    return _Anchors(
      board: widget.board,
      members: members,
      children: <Widget>[
        for (final member in members)
          KeyedSubtree(key: ObjectKey(member), child: member.widget.child),
      ],
    );
  }
}

class _Anchors extends MultiChildRenderObjectWidget {
  const _Anchors({
    required this.board,
    required this.members,
    required super.children,
  });

  final _AnchorBoard board;
  final List<_Anchored3DState> members;

  @override
  _RenderAnchors createRenderObject(BuildContext context) =>
      _RenderAnchors(board, members);

  @override
  void updateRenderObject(BuildContext context, _RenderAnchors renderObject) {
    renderObject
      ..board = board
      ..members = members;
  }
}

class _AnchorParentData extends ContainerBoxParentData<RenderBox> {
  _AnchorPlace? place;
}

/// Lays each anchored child out loosely in the view and paints it where
/// its point projects, with its leader; hit only where it was painted.
///
/// **Painted again on every frame Flutter draws.** A view drawing on
/// request moves its camera in frames the scene's own callbacks do not
/// hear, so the overlay does not wait to be told: after each frame it is
/// marked to paint in the next, which costs nothing until a next frame
/// comes, and then projects every point through the camera as that frame
/// left it.
class _RenderAnchors extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _AnchorParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _AnchorParentData> {
  _RenderAnchors(this._board, this._members);

  _AnchorBoard _board;
  set board(_AnchorBoard value) {
    if (identical(value, _board)) return;
    _board = value;
    markNeedsPaint();
  }

  List<_Anchored3DState> _members;
  set members(List<_Anchored3DState> value) {
    if (identical(value, _members)) return;
    _members = value;
    markNeedsPaint();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _AnchorParentData) {
      child.parentData = _AnchorParentData();
    }
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _AfterEveryFrame.add(markNeedsPaint);
  }

  @override
  void detach() {
    _AfterEveryFrame.remove(markNeedsPaint);
    super.detach();
  }

  @override
  void performLayout() {
    size = constraints.biggest;
    final loose = BoxConstraints.loose(size);
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(loose, parentUsesSize: true);
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final camera = _board._camera();
    var index = 0;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final data = child.parentData! as _AnchorParentData;
      final member = index < _members.length ? _members[index] : null;
      index++;
      final place = member == null || !member.mounted
          ? null
          : member._place(size, child.size, camera);
      // Semantics follow what is painted: a child that hid, showed or
      // moved is placed again in the tree after this paint.
      if (place?.topLeft != data.place?.topLeft) markNeedsSemanticsUpdate();
      data.place = place;
      if (place == null) continue;
      // Where the default paint transform reads it, for a child's own
      // `localToGlobal`: a tooltip, a focus ring.
      data.offset = place.topLeft;
      if (member!.widget.leader case final leader?) {
        context.canvas.drawLine(
          offset + place.anchor,
          offset + place.attach,
          Paint()
            ..color = leader.color
            ..strokeWidth = leader.width,
        );
      }
      context.paintChild(child, offset + place.topLeft);
    }
  }

  /// Only the children painted this frame: one behind the eye, behind a
  /// wall or off the view is not left in the semantics tree where it was.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if ((child.parentData! as _AnchorParentData).place != null) {
        visitor(child);
      }
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (var child = lastChild; child != null; child = childBefore(child)) {
      final place = (child.parentData! as _AnchorParentData).place;
      if (place == null) continue;
      final hit = result.addWithPaintOffset(
        offset: place.topLeft,
        position: position,
        hitTest: (BoxHitTestResult result, Offset transformed) =>
            child!.hitTest(result, position: transformed),
      );
      if (hit) return true;
    }
    return false;
  }
}
