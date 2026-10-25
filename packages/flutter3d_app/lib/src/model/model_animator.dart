import 'package:flutter3d/flutter3d.dart';

import 'root_motion.dart';

/// What moves a `Model3D`'s instance with time: its clip through the
/// instance's player, or an [AnimationGraph] over the same clips; the
/// markers either passes, to whoever listens; and the root's travel, by the
/// widget's [RootMotion].
///
/// **Not exported.** It is the widget's machinery, kept out of the widget's
/// file so the clip, the graph and the root motion are read in one place;
/// what an application reaches is `Model3DController`.
final class ModelAnimator {
  /// Drives [instance], whose asset has [nodes]; with [machine], through a
  /// graph built over the instance's clips. Throws an [ArgumentError] for a
  /// machine over a model with no clips, or one its clips cannot run.
  ModelAnimator(
    this.instance, {
    required List<ModelNode> nodes,
    AnimationStateMachine? machine,
  }) : _nodes = nodes,
       graph = machine == null ? null : _graphOf(instance, nodes, machine);

  static AnimationGraph _graphOf(
    ModelInstance instance,
    List<ModelNode> nodes,
    AnimationStateMachine machine,
  ) {
    final player = instance.player;
    if (player == null) {
      throw ArgumentError.value(
        machine,
        'animationGraph',
        'the model has no clips for a graph to play',
      );
    }
    return AnimationGraph(
      machine: machine,
      clips: player.clips,
      pose: AnimationPose.fromNodes(nodes),
    );
  }

  /// The instance moved.
  final ModelInstance instance;

  /// The graph deciding which clip plays, or null for a model whose clip is
  /// named.
  final AnimationGraph? graph;

  final List<ModelNode> _nodes;

  /// The instance's player: what plays a named clip, and what a graph's
  /// pose is written through.
  AnimationPlayer? get player => instance.player;

  /// What the root's travel does; read on every [advance].
  RootMotion rootMotion = RootMotion.off;

  /// Told of each marker [advance] passes; null listens to none, and a
  /// player with no listener collects none.
  set onMarker(void Function(PassedMarker marker)? listener) {
    _onMarker = listener;
    if (listener == null) {
      _markers?.cancel();
      _markers = null;
      return;
    }
    if (_markers != null) return;
    void heard(PassedMarker marker) => _onMarker?.call(marker);
    _markers = switch (graph) {
      final graph? => graph.onMarker(heard),
      null => player?.onMarker(heard),
    };
  }

  void Function(PassedMarker marker)? _onMarker;
  Registration? _markers;

  /// Moves on by [seconds] of the frame at [speed]: the graph stepped and
  /// its pose written, or the player advanced; then the root's travel taken
  /// by [rootMotion].
  void advance(double seconds, {required double speed}) {
    final Vector3? delta;
    if (graph case final graph?) {
      final player = this.player!;
      graph.rootNode = rootMotion.isOn ? _root() : null;
      graph.evaluate(seconds * speed);
      graph.pose.writeTo(player.targets);
      delta = graph.rootNode == null ? null : graph.rootDelta;
    } else {
      final player = this.player;
      if (player == null) return;
      final from = player.timeSeconds;
      final clip = player.clipIndex;
      player.advance(seconds);
      delta = rootMotion.isOn && player.clipIndex == clip
          ? _clipTravel(player, from)
          : null;
    }
    if (delta != null && delta.length2 > 0.0) _travel(delta, seconds);
  }

  /// The clip's own extracted travel from [from] to where the playhead is
  /// now: forwards across the loop's turn, or backwards for a clip played
  /// at a negative speed. Nothing for a ping-pong, whose turn the player
  /// keeps to itself, or for a clip with nothing extracted.
  Vector3? _clipTravel(AnimationPlayer player, double from) {
    final root = _root();
    final to = player.timeSeconds;
    if (root == null || to == from || player.wrap == AnimationWrap.pingPong) {
      return null;
    }
    if (player.speed >= 0.0) {
      return player.rootMotionDelta(root, fromSeconds: from, toSeconds: to);
    }
    // Backwards is forwards from where it landed to where it was, negated —
    // across the turn too: [rootMotionDelta] reads `to < from` as a wrap.
    return player.rootMotionDelta(root, fromSeconds: to, toSeconds: from)
      ?..negate();
  }

  /// The root's travel [delta] over [seconds] of the frame, in the pose's
  /// space, given to the model or to the callback.
  void _travel(Vector3 delta, double seconds) {
    final root = instance.root;
    // The pose's space is the instance root's own; the model's node holds
    // the root, and the widget's position is in the node's parent.
    final inNode = root.localMatrix.rotate3(delta.clone());
    if (rootMotion.moves) {
      root.translate(inNode.x, inNode.y, inNode.z);
    }
    if (rootMotion.onDelta case final onDelta?) {
      final node = root.parent;
      onDelta(
        RootMotionDelta(
          translation: node == null ? inNode : node.localMatrix.rotate3(inNode),
          seconds: seconds,
        ),
      );
    }
  }

  /// Seeks the player's clip to [seconds], passing no markers and taking no
  /// travel: a scrubber's playhead. A graph has no one playhead to seek.
  void seek(double seconds) {
    if (graph == null) player?.seek(seconds);
  }

  /// The root's node index for [rootMotion], found once per joint asked for.
  int? _root() {
    final joint = rootMotion.joint;
    if (_rootFound && joint == _rootJoint) return _rootIndex;
    _rootJoint = joint;
    _rootFound = true;
    return _rootIndex = _findRoot(joint);
  }

  bool _rootFound = false;
  String? _rootJoint;
  int? _rootIndex;

  /// [joint]'s index; for none, the shallowest node a clip translates — by
  /// a clip that saved its travel, when a player and not a graph plays.
  int? _findRoot(String? joint) {
    if (joint != null) {
      final at = _nodes.indexWhere((ModelNode n) => n.name == joint);
      if (at < 0) {
        throw ArgumentError.value(
          joint,
          'rootMotion',
          'the model has no node of that name',
        );
      }
      return at;
    }
    final clips = player?.clips ?? const <AnimationClip>[];
    final depth = List<int>.filled(_nodes.length, 0);
    void deepen(int node, int at) {
      depth[node] = at;
      for (final child in _nodes[node].children) {
        if (child >= 0 && child < depth.length) deepen(child, at + 1);
      }
    }

    final children = <int>{for (final n in _nodes) ...n.children};
    for (var i = 0; i < _nodes.length; i++) {
      if (!children.contains(i)) deepen(i, 0);
    }
    int? best;
    for (final clip in clips) {
      if (graph == null && clip.extras?[rootMotionExtra] is! List) continue;
      for (final track in clip.tracks) {
        final node = track.nodeIndex;
        if (track.path != AnimationPath.translation ||
            track.pointer != null ||
            node < 0 ||
            node >= _nodes.length) {
          continue;
        }
        if (best == null ||
            depth[node] < depth[best] ||
            depth[node] == depth[best] && node < best) {
          best = node;
        }
      }
    }
    return best;
  }

  /// Lets go of the listeners this animator put on the player or the graph.
  void dispose() => onMarker = null;
}
