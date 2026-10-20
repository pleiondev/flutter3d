import 'dart:collection';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:vector_math/vector_math.dart';

import '../animation/animation_target.dart' show AnimationTarget;
import '../render/debug_view.dart' show DebugView;
import 'light_node.dart' show LightChannels;
import 'scene.dart';

/// A node in the scene graph: a name, a place in the hierarchy, and a transform.
///
/// Deliberately narrow. Geometry, cameras and lights are subclasses that add
/// their own payload, which keeps this base from growing into an object that
/// knows about everything.
///
/// ## Scene transforms are never stale
///
/// A scene graph that needs an explicit update pass has a bug waiting in it:
/// forget the pass and a frame lags behind. Here every node carries a globally
/// unique version stamp,
/// and [sceneMatrix] compares its parent's current stamp against the one it last
/// saw. A mismatch means recompute, walking up to resolve ancestors first.
///
/// The consequences are worth spelling out:
///
///  * There is no update pass to forget. A stale scene matrix cannot be observed.
///  * Moving a node costs O(1); it does not walk its subtree to set dirty flags.
///  * Version stamps come from one global counter, so they are unique across
///    nodes. That matters on reparenting: a per-node counter could hand the new
///    parent the same number the old one had, and the change would go unnoticed.
///  * [matrixVersion] doubles as a cheap invalidation key for anything derived
///    from the transform — scene bounds, view matrices, normal matrices.
base class SceneNode with AnimationTarget {
  /// A detached node called [name], at the origin with no rotation and unit
  /// scale.
  SceneNode({this.name});

  /// A label for lookups, logs and tools, or null; need not be unique.
  String? name;

  /// Monotonic source of version stamps, shared by every node.
  static int _versionCounter = 0;

  /// How many times anything anywhere has been *touched*.
  ///
  /// Distinct from [_versionCounter], which also advances when a matrix is
  /// recomputed. This one moves only when dirt is introduced: a transform set,
  /// a node reparented, added or removed, a visibility flipped, a mesh's own
  /// bounds invalidated. Starts at 1 so that zero is a value no node can have
  /// verified itself at.
  static int _dirtyEpoch = 1;

  static int _ancestorWalks = 0;

  /// Records that this node's local transform no longer matches its matrix.
  void _markLocalDirty() {
    _localDirty = true;
    _dirtyEpoch++;
  }

  SceneNode? _parent;
  final List<SceneNode> _children = <SceneNode>[];
  Scene? _scene;

  final Vector3 _position = Vector3.zero();
  final Quaternion _rotation = Quaternion.identity();
  final Vector3 _scale = Vector3(1.0, 1.0, 1.0);

  final Matrix4 _localMatrix = Matrix4.identity();
  final Matrix4 _sceneMatrix = Matrix4.identity();
  final Matrix4 _inverseSceneMatrix = Matrix4.identity();
  int _inverseSceneVersion = -1;

  bool _localDirty = false;
  int _matrixVersion = ++_versionCounter;

  /// The parent's version stamp at the time [_sceneMatrix] was computed. Starts
  /// at a value no stamp can equal, so the first read always computes.
  int _seenParentVersion = -1;

  /// The epoch at which [_sceneMatrix] was last confirmed current, all the way
  /// to the root. Zero is before the first epoch, so the first read walks.
  int _verifiedEpoch = 0;

  /// Whether this node and its subtree are drawn.
  bool get isVisible => _visible;

  set isVisible(bool value) {
    // Hiding a branch changes what [isVisibleInHierarchy] answers for everything
    // under it, and that answer is cached on the epoch — `gfx-65n`. Guarded on
    // the value because this is the one setter where the comparison is free and
    // the common write is `visible = visible`: `LodGroup` sets every level's
    // flag every frame to pick one.
    if (_visible == value) return;
    _visible = value;
    _dirtyEpoch++;
  }

  bool _visible = true;

  /// Bitmask filtered against a render view's mask: a node is drawn in a view
  /// when the two share a bit. Bit 0 is the default layer.
  int layerMask = 1;

  /// Which light channels this node accepts — `gfx-12n`.
  ///
  /// Met against [LightNode.channels]: a light reaches this node when the two
  /// masks share a bit. Every bit by default, so a scene that has never heard
  /// of channels is lit as it always was.
  ///
  /// **Not inherited down the graph**, unlike [isVisible]. A channel is a
  /// statement about one surface — the sky dome that the torch must not
  /// reach — and making it inherit would mean a prop parented to a lamp post
  /// silently changing what lights it. A caller who wants a subtree to share
  /// a channel sets it on the subtree, which is a loop they can read.
  int lightChannels = LightChannels.all;

  /// The debug view this node and its subtree are drawn with, in place of
  /// the frame's — `A5.21`. Null, the default, takes the nearest
  /// ancestor's, and the frame's `RenderSettings.debugView` where no
  /// ancestor sets one.
  ///
  /// **Inherited down the graph**, unlike [lightChannels]: the question it
  /// answers — "show me this character's normals", "keep the terrain lit
  /// while everything else shows its albedo" — is about a whole branch.
  /// A channel set here covers the whole frame and ignores the wipe;
  /// [DebugView.off] here excludes the subtree, which is drawn lit wherever
  /// the frame shows a channel. Like the sky, a lit surface on a side that
  /// shows a channel reaches the screen without the tone curve.
  DebugView? get debugView => _debugView;

  set debugView(DebugView? value) {
    if (identical(_debugView, value)) return;
    if (_debugView == null) _debugViewsSet++;
    if (value == null) _debugViewsSet--;
    _debugView = value;
  }

  DebugView? _debugView;

  /// How many nodes have a [debugView] of their own, so a frame where none
  /// does walks no ancestors to find out. A node dropped while it holds one
  /// keeps the count up, which costs a walk and never a wrong answer.
  static int _debugViewsSet = 0;

  /// The view this node is drawn with: its own [debugView], or the nearest
  /// ancestor's, or null when the frame's applies.
  DebugView? get debugViewInHierarchy {
    if (_debugViewsSet == 0) return null;
    for (SceneNode? node = this; node != null; node = node._parent) {
      final own = node._debugView;
      if (own != null) return own;
    }
    return null;
  }

  /// The node this one hangs under, or null for a root or a detached node.
  SceneNode? get parent => _parent;

  /// The scene this node currently belongs to, if any.
  Scene? get scene => _scene;

  /// The direct children, in the order they were added, as an unmodifiable
  /// copy made on each call; see [childrenView] for a hot loop.
  List<SceneNode> get children => List<SceneNode>.unmodifiable(_children);

  /// The direct children as a read-only view of the node's own list, made
  /// once: no copy per call, for a hot loop, and nothing added to it skips
  /// [add]'s parent, scene and cycle checks. It changes as the children do.
  List<SceneNode> get childrenView => _childrenView;
  late final List<SceneNode> _childrenView = UnmodifiableListView<SceneNode>(
    _children,
  );

  /// Changes whenever [sceneMatrix] changes. Use it as an invalidation key.
  int get matrixVersion {
    // Reading the matrix is what refreshes the stamp, so resolve it first.
    sceneMatrix;
    return _matrixVersion;
  }

  // -------------------------------------------------------------- transform

  @override
  void setPosition(double x, double y, double z) {
    _position.setValues(x, y, z);
    _markLocalDirty();
  }

  /// Sets the local position from [value], in the parent's space.
  void setPositionFrom(Vector3 value) => setPosition(value.x, value.y, value.z);

  /// Moves the local position by [dx], [dy] and [dz], in the parent's
  /// space.
  void translate(double dx, double dy, double dz) {
    _position.setValues(_position.x + dx, _position.y + dy, _position.z + dz);
    _markLocalDirty();
  }

  @override
  void setRotation(Quaternion value) {
    _rotation.setFrom(value);
    _rotation.normalize();
    _markLocalDirty();
  }

  /// Yaw about Y, then pitch about X, then roll about Z — the order that reads
  /// naturally for cameras and turntables.
  void setRotationYawPitchRoll(double yaw, double pitch, double roll) {
    _rotation.setEuler(yaw, pitch, roll);
    _markLocalDirty();
  }

  @override
  void setScale(double x, double y, double z) {
    _scale.setValues(x, y, z);
    _markLocalDirty();
  }

  /// Sets the same local scale factor, [value], on all three axes.
  void setUniformScale(double value) => setScale(value, value, value);

  /// Replaces the local transform by decomposing a matrix.
  ///
  /// Lossy for shear: the node stores TRS, so a sheared matrix cannot round
  /// trip. A glTF `matrix` node is decomposed the same way when it is loaded,
  /// and shear in authored assets is vanishingly rare.
  ///
  /// **`_invalidateScene`, not `_bumpScene`.** `_localMatrix` is already
  /// current here — [value] was written straight into it — so what is stale
  /// is [_sceneMatrix], and [sceneMatrix]'s own cache is keyed off
  /// `_seenParentVersion` rather than off [_localDirty], which this method
  /// leaves false. Calling `_bumpScene` here changed the version stamp
  /// without changing the cached matrix underneath it, and — for a node whose
  /// `sceneMatrix` had already been read once, which by the time a second
  /// call to this reaches it, it almost always has — the mismatch this
  /// creates between the version and the matrix it names never repairs
  /// itself, because nothing about the parent has moved and there is nothing
  /// else pending recomputation on the node's own account. A second move of
  /// an object already on screen stayed on screen at its first position; a
  /// third undid nothing either.
  void setLocalMatrix(Matrix4 value) {
    value.decompose(_position, _rotation, _scale);
    _localMatrix.setFrom(value);
    _localDirty = false;
    _invalidateScene();
  }

  /// Reads the local position into [out] to avoid allocating.
  Vector3 readPosition([Vector3? out]) =>
      (out ?? Vector3.zero())..setFrom(_position);

  /// Reads the local rotation into [out], or a new quaternion when it is
  /// null, and returns it.
  Quaternion readRotation([Quaternion? out]) =>
      (out ?? Quaternion.identity())..setFrom(_rotation);

  /// Reads the local scale into [out], or a new vector when it is null, and
  /// returns it.
  Vector3 readScale([Vector3? out]) => (out ?? Vector3.zero())..setFrom(_scale);

  /// Where this node is in the world, in double precision: its scene's
  /// [Scene.origin] plus the translation of [sceneMatrix].
  ///
  /// **The one world-space answer, since 1.0** (decision 3 of the API
  /// review). The node's own transforms stay float32 and relative to the
  /// scene's origin — which is what the GPU draws and what stays exact while
  /// the origin is kept near the action ([Scene.shiftOrigin]) — and this adds
  /// the origin back in doubles. A node not in a scene answers relative to
  /// [WorldPosition.origin].
  WorldPosition get worldPosition {
    final m = sceneMatrix.storage;
    final origin = _scene?.origin ?? WorldPosition.origin;
    return WorldPosition(origin.x + m[12], origin.y + m[13], origin.z + m[14]);
  }

  /// Moves this node so that [worldPosition] is [position] — what a game
  /// placing something by a simulation's double-precision position calls: the difference
  /// from the scene's origin is narrowed to float32 once, and taken through
  /// the parent's inverse when the node has one.
  void setWorldPosition(WorldPosition position) {
    final origin = _scene?.origin ?? WorldPosition.origin;
    final target = Vector3(
      position.x - origin.x,
      position.y - origin.y,
      position.z - origin.z,
    );
    final up = parent;
    if (up != null) {
      final inverse = Matrix4.copy(up.sceneMatrix)..invert();
      inverse.transform3(target);
    }
    setPositionFrom(target);
  }

  /// The translation of [sceneMatrix]: this node's position in its scene's
  /// own space, float32 and relative to [Scene.origin]. [worldPosition] is
  /// the same point in the world.
  Vector3 readScenePosition([Vector3? out]) {
    final result = out ?? Vector3.zero();
    final m = sceneMatrix.storage;
    result.setValues(m[12], m[13], m[14]);
    return result;
  }

  /// The node-to-parent transform, from its position, rotation and
  /// scale.
  ///
  /// Live: the object's own cache, read-only by contract.
  Matrix4 get localMatrix {
    if (_localDirty) _recomputeLocal();
    return _localMatrix;
  }

  /// The node-to-scene transform, always current: scene space is float32
  /// and relative to [Scene.origin] (docs/CONTRACTS.md, "Three spaces").
  ///
  /// Live: the object's own cache, read-only by contract.
  Matrix4 get sceneMatrix {
    // **The read that does not walk — `gfx-65n`.** Everything below is correct
    // and costs an ancestor walk every time, with no early-out, and a frame is
    // made of reads: the inverse, the scene bounds and the normal matrix all
    // route through this, and every drawable was paying two full walks a pass.
    //
    // `_dirtyEpoch` advances only when something is *touched* — a transform
    // set, a node reparented, a visibility flipped — and never when a matrix is
    // merely recomputed. So a node that verified itself at the current epoch
    // has an ancestor chain nobody has touched since, and the cached matrix is
    // the answer. What this cannot do is tell one subtree's change from
    // another's: move one node and every node in the scene walks once more.
    // That is the trade, and it is the right way round, because the walk is
    // per read and the change is per move.
    if (_verifiedEpoch == _dirtyEpoch) return _sceneMatrix;
    _verifiedEpoch = _dirtyEpoch;
    _ancestorWalks++;

    final parent = _parent;

    if (parent == null) {
      if (_localDirty || _seenParentVersion != 0) {
        if (_localDirty) _recomputeLocal();
        _sceneMatrix.setFrom(_localMatrix);
        // 0 marks "no parent", distinct from any real stamp.
        _seenParentVersion = 0;
        _bumpScene();
      }
      return _sceneMatrix;
    }

    // Resolving the parent first means ancestors are refreshed before we read
    // their stamp, so one access repairs the whole chain.
    final parentScene = parent.sceneMatrix;
    if (_localDirty || parent._matrixVersion != _seenParentVersion) {
      if (_localDirty) _recomputeLocal();
      _sceneMatrix.setFrom(parentScene);
      _sceneMatrix.multiply(_localMatrix);
      _seenParentVersion = parent._matrixVersion;
      _bumpScene();
    }
    return _sceneMatrix;
  }

  /// The scene-to-node transform, cached on [matrixVersion].
  ///
  /// Wanted by anything that works in a node's own space: a camera's view matrix
  /// is this exact thing, and so is the matrix that carries a picking ray into
  /// mesh space, where testing triangles is far cheaper than transforming them.
  ///
  /// Live: the object's own cache, read-only by contract.
  Matrix4 get inverseSceneMatrix {
    final version = matrixVersion;
    if (version != _inverseSceneVersion) {
      _inverseSceneMatrix.setFrom(_sceneMatrix);
      _inverseSceneMatrix.invert();
      _inverseSceneVersion = version;
    }
    return _inverseSceneMatrix;
  }

  void _recomputeLocal() {
    _localMatrix.setFromTranslationRotationScale(_position, _rotation, _scale);
    _localDirty = false;
    // **The scene matrix is built from this one, so it is stale now too.**
    // [sceneMatrix] recomputes when the local matrix is dirty or the parent
    // has moved, and a read of [localMatrix] between a move and the next
    // read of [sceneMatrix] cleared the first without the second: the node
    // moved for whoever asked its local matrix and stayed where it was on
    // screen. [sceneMatrix] sets the stamp again after it calls this.
    _seenParentVersion = -1;
  }

  void _bumpScene() {
    _matrixVersion = ++_versionCounter;
  }

  /// Forces the next [sceneMatrix] read to recompute, used on reparenting.
  void _invalidateScene() {
    _seenParentVersion = -1;
    _dirtyEpoch++;
  }

  /// Aims the node's local -Z along [direction], expressed in the parent's space.
  ///
  /// -Z is the forward axis for cameras here and in glTF, so this aims a
  /// camera, a spot light or a probe identically.
  ///
  /// Working in parent space is what makes a child of a moving rig easy: a light
  /// parented to a camera gets a fixed local direction here and then follows the
  /// camera for free, with no per-frame work.
  void setLocalForward(Vector3 direction, {Vector3? up}) {
    if (direction.length2 < 1e-12) return;
    setRotation(_rotationFacing(direction, up));
  }

  /// Points the node's local -Z at [target], given in scene space.
  ///
  /// The up reference is interpreted in **scene** space, which is the convention
  /// every engine uses: a camera aimed at something should stay level with the
  /// world, not with whatever rig it happens to hang from. That is why this is not
  /// simply [setLocalForward] applied to a rotated direction — rotating the
  /// direction into parent space while keeping world up would mix two frames.
  void lookAt(Vector3 target, {Vector3? up}) {
    final direction = target - readScenePosition();
    if (direction.length2 < 1e-12) return; // already at the target

    final worldRotation = _rotationFacing(direction, up);

    final parent = _parent;
    if (parent == null) {
      setRotation(worldRotation);
      return;
    }
    // The stored rotation is local, so strip the parent's world rotation.
    //
    // Decomposed rather than read with `getRotation`, which copies the upper
    // 3x3 scale and all. `Quaternion.fromRotation` assumes a pure rotation, and
    // normalising afterwards does not undo a scale: a parent at a hundredth —
    // the size both rigs in this repository are authored at — turned a quarter
    // turn into a couple of degrees, and a camera parented under one looked
    // nowhere near its target.
    final parentRotation = Quaternion.identity();
    parent.sceneMatrix.decompose(
      Vector3.zero(),
      parentRotation,
      Vector3.zero(),
    );
    parentRotation
      ..normalize()
      ..inverse();
    setRotation(parentRotation * worldRotation);
  }

  /// Rotation whose local -Z points along [direction].
  static Quaternion _rotationFacing(Vector3 direction, Vector3? up) {
    // The rotation's third basis column is +Z, and forward is -Z.
    final zAxis = -direction.normalized();

    var upVector = up ?? Vector3(0.0, 1.0, 0.0);
    var right = upVector.cross(zAxis);
    if (right.length2 < 1e-12) {
      // Up is parallel to forward; any perpendicular axis beats a degenerate
      // basis full of NaN.
      upVector = zAxis.z.abs() < 0.9
          ? Vector3(0.0, 0.0, 1.0)
          : Vector3(1.0, 0.0, 0.0);
      right = upVector.cross(zAxis);
    }
    right.normalize();
    final trueUp = zAxis.cross(right)..normalize();

    return Quaternion.fromRotation(Matrix3.columns(right, trueUp, zAxis))
      ..normalize();
  }

  // -------------------------------------------------------------- hierarchy

  /// Adds [child], keeping its local transform (so it moves with this node).
  void add(SceneNode child) {
    if (child == this) {
      throw ArgumentError('A node cannot be its own child.');
    }
    if (child._isAncestorOf(this)) {
      throw ArgumentError(
        'Adding "${child.name}" here would create a cycle in the graph.',
      );
    }
    if (child._parent == this) return;

    child._parent?._children.remove(child);
    child._parent = this;
    _children.add(child);
    child._invalidateScene();

    if (child._scene != _scene) child._propagateScene(_scene);
  }

  /// Adds [child] while preserving its current scene transform.
  ///
  /// The counterpart to [add]: use it when reparenting should not
  /// visibly move anything, which is almost always what a user expects when
  /// grouping existing objects.
  void attach(SceneNode child) {
    final childScene = child.sceneMatrix.clone();
    add(child);
    final parentInverse = sceneMatrix.clone()..invert();
    child.setLocalMatrix(parentInverse * childScene);
  }

  /// Detaches [child] from this node and from the scene with it. Does nothing
  /// when [child] is not a child of this node.
  void remove(SceneNode child) {
    if (child._parent != this) return;
    // The last child without a search: `Scene.clear` empties a root from the
    // back, and `List.remove` would scan to the end to find each one.
    if (identical(_children.last, child)) {
      _children.removeLast();
    } else {
      _children.remove(child);
    }
    child._parent = null;
    child._invalidateScene();
    if (child._scene != null) child._propagateScene(null);
  }

  /// Detaches this node from its parent.
  void removeFromParent() => _parent?.remove(this);

  bool _isAncestorOf(SceneNode node) {
    var current = node._parent;
    while (current != null) {
      if (current == this) return true;
      current = current._parent;
    }
    return false;
  }

  /// What this node and everything under it occupies, or null when the subtree
  /// draws nothing.
  ///
  /// **A branch rejected whole — `gfx-66n`.** A node holding a thousand meshes
  /// was a thousand frustum tests, because the only bound in the engine was a
  /// mesh's own. This is the union over the subtree, cached on
  /// [changeEpoch] like every other derived quantity here, so a scene that
  /// nobody touched computes it once and a scene that moved computes it once
  /// more.
  ///
  /// Recursive rather than iterative on purpose: the recursion reads
  /// `subtreeBounds` on each child, so every node on the way down caches its
  /// own answer and the whole tree costs one pass rather than one per node. A
  /// hierarchy deep enough to overflow a stack here is one whose transforms
  /// would have overflowed it first.
  ///
  /// The box is in scene space and it is grown by whatever
  /// [MeshNode.frustumCulled] refuses: a subtree holding a node that opted out
  /// of culling answers [isSubtreeAlwaysDrawn], and a caller that rejects on this
  /// box has to honour that or a sky dome disappears.
  ///
  /// Live: the object's own cache, read-only by contract.
  Aabb3? get subtreeBounds {
    if (_subtreeEpoch == _dirtyEpoch) return _subtreeBounds;
    _subtreeEpoch = _dirtyEpoch;
    _subtreeAlwaysDrawn = false;

    Aabb3? box = ownBounds;
    if (box != null) {
      // A fresh box rather than the node's own: the union below writes into it,
      // and a `MeshNode`'s scene bounds are the cache the whole engine reads.
      box = Aabb3.copy(box);
      _subtreeAlwaysDrawn = !hasCullableOwnBounds;
    }

    for (var i = 0; i < _children.length; i++) {
      final child = _children[i];
      final childBox = child.subtreeBounds;
      if (child._subtreeAlwaysDrawn) _subtreeAlwaysDrawn = true;
      if (childBox == null) continue;
      if (box == null) {
        box = Aabb3.copy(childBox);
      } else {
        box.hull(childBox);
      }
    }

    return _subtreeBounds = box;
  }

  /// Whether anything in this subtree has opted out of frustum culling.
  ///
  /// Reading it resolves [subtreeBounds], which is what computes it.
  bool get isSubtreeAlwaysDrawn {
    subtreeBounds;
    return _subtreeAlwaysDrawn;
  }

  /// This node's own contribution to [subtreeBounds], or null when it draws
  /// nothing.
  ///
  /// For `MeshNode` to override, and for nothing else to call: it is the one
  /// piece of "what does this node occupy" that a subclass knows and this class
  /// does not. A plain node occupies nothing — it is a transform with children
  /// under it — which is why the default is null rather than a point at the
  /// origin, a box that would drag every subtree's bound out to meet it.
  Aabb3? get ownBounds => null;

  /// Whether [ownBounds] may be culled.
  ///
  /// For `MeshNode` to override from its own `frustumCulled`, so that a subtree
  /// holding a sky dome or a held weapon cannot be rejected whole. Nothing else
  /// calls it; [isSubtreeAlwaysDrawn] is the reading a caller wants.
  bool get hasCullableOwnBounds => true;

  Aabb3? _subtreeBounds;
  int _subtreeEpoch = 0;
  bool _subtreeAlwaysDrawn = false;

  /// Walks this node and its descendants.
  ///
  /// Convenient for scene code, but the renderer never uses it: per-frame work
  /// goes through the scene's flat registries instead, so a deep hierarchy costs
  /// nothing at draw time.
  void traverse(void Function(SceneNode node) visit) {
    visit(this);
    for (var i = 0; i < _children.length; i++) {
      _children[i].traverse(visit);
    }
  }

  /// First descendant with a matching name, or null.
  SceneNode? findByName(String target) {
    if (name == target) return this;
    for (var i = 0; i < _children.length; i++) {
      final found = _children[i].findByName(target);
      if (found != null) return found;
    }
    return null;
  }

  /// True when this node and every ancestor is visible.
  bool get isVisibleInHierarchy {
    // Cached on the epoch for the reason [sceneMatrix] is — `gfx-65n`. This one
    // is read from seventeen call sites, and the cull path alone asks it once
    // per mesh per pass, so a deep hierarchy paid a second full ancestor walk
    // on top of the transform's.
    if (_visibleEpoch == _dirtyEpoch) return _visibleCached;
    _visibleEpoch = _dirtyEpoch;

    var current = this;
    while (true) {
      if (!current._visible) return _visibleCached = false;
      final parent = current._parent;
      if (parent == null) return _visibleCached = true;
      current = parent;
    }
  }

  bool _visibleCached = true;
  int _visibleEpoch = 0;

  void _propagateScene(Scene? next) {
    final previous = _scene;
    if (previous == next) return;

    if (previous != null) onDetachedFromScene(previous);
    _scene = next;
    if (next != null) onAttachedToScene(next);

    for (var i = 0; i < _children.length; i++) {
      _children[i]._propagateScene(next);
    }
  }

  /// Hook for subclasses to register themselves in the scene's flat registries.
  ///
  /// Registration happens on attach and detach rather than per frame, which is
  /// what lets the renderer iterate contiguous lists.
  void onAttachedToScene(Scene scene) {}

  /// Hook for subclasses to leave the scene's flat registries, called when
  /// the node leaves [scene]; the counterpart of [onAttachedToScene].
  void onDetachedFromScene(Scene scene) {}

  @override
  String toString() => '$runtimeType(${name ?? 'unnamed'})';
}

/// The scene graph's change counter as a reading: "has anything anywhere
/// changed since?" — `gfx-62n`.
///
/// A reader that holds a previous value and finds it unchanged knows no node
/// was touched: not moved, not reparented, not added, not removed, not
/// hidden, and no mesh's own bounds invalidated. It over-reports on purpose;
/// over-reporting costs a frame of redone work, under-reporting draws the
/// wrong picture.
///
/// The engine's own, and not exported by `flutter3d_core.dart` since 1.0 (it
/// was `sceneChangeEpoch`): what it counts is an implementation detail
/// of the caches that read it.
int get sceneChangeEpoch => SceneNode._dirtyEpoch;

/// Advances [sceneChangeEpoch] for a change the graph itself cannot see: the
/// callers are `MeshNode.markBoundsDirty` and a morph weight written on a
/// state a node in a scene holds.
void noteSceneChange() => SceneNode._dirtyEpoch++;

/// How many times a `SceneNode.sceneMatrix` read has had to walk to the root
/// — `gfx-65n`, for a test to hold the cache to.
int get sceneAncestorWalks => SceneNode._ancestorWalks;

/// How a [Scene] binds its own root: the package's own, left out of
/// `flutter3d_core.dart`. User code attaches nodes with [SceneNode.add].
extension SceneNodeInternals on SceneNode {
  /// Binds this node's subtree to [scene]. Called by [Scene] for its own
  /// root.
  void bindToScene(Scene? scene) => _propagateScene(scene);
}
