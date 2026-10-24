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
/// **What it follows**: [position], a place in the world, when given; else
/// [node]'s origin; else the origin of the 3D widget it is built under (the
/// world's origin at the root of the scene). Positions are [WorldPosition]s,
/// as every place in the world is; the point is taken into the scene's own
/// space, float32 relative to the floating origin, when it is drawn.
///
/// **Hidden when it should not show**: behind the camera, on a node that is
/// not drawn, and — while [occlude] — behind a surface of the scene, found
/// by a ray from the eye. The followed node's own meshes do not hide it, so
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
    final scope = _Scene3DScope.of(context);
    _parent = scope.parent;
    _scene = scope.host.scene;
    final board = scope.host.anchors;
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
  /// followed node's own meshes aside.
  bool _occluded(Scene scene, Vector3 eye, Vector3 point) {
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

  /// The overlays attached now, marked to paint after every frame.
  static final Set<_RenderAnchors> _live = <_RenderAnchors>{};

  /// The binding the beat that marks them is registered with: once, since
  /// a persistent frame callback is never taken out.
  static WidgetsBinding? _beat;

  static void _repaintAll(Duration _) {
    for (final anchors in _live) {
      anchors.markNeedsPaint();
    }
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
    _live.add(this);
    final binding = WidgetsBinding.instance;
    if (!identical(_beat, binding)) {
      _beat = binding;
      // Run after the frame is drawn, in a phase where marking asks for no
      // frame of its own.
      binding.addPersistentFrameCallback(_repaintAll);
    }
  }

  @override
  void detach() {
    _live.remove(this);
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
