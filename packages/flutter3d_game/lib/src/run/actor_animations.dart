import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import '../visuals/actor_visuals.dart';

/// Actors' animation graphs stepped by the simulation — N1: where an
/// animation is part of the game rather than a picture of it.
///
/// Set as `ActorSystem.strides`, this steps each attached actor's graph on
/// the game's fixed step, after its brain has acted: [write] puts what the
/// brain decided into the graph's parameters, the graph moves, and
///
/// - its root motion, if it has a root node, walks the body — carried into
///   the world by the way the actor faces and [scale], and swept by the
///   body's controller, so a stride into a wall stops there;
/// - each marker the entered state passed is published onto [events] as an
///   [AnimationMarkerPassed], in order with the shots and deaths of the same
///   step, so a footstep can wake a monster and a swing can land on the
///   frame it was drawn to.
///
/// Because it is the simulation's, it is in a save: [save] and [restore]
/// carry every graph across, so a rewind or a replay steps on to the same
/// poses, strides and markers.
///
/// **Drawing is still `ActorVisuals`' business**: it may draw [graphOf] an
/// actor as it stands, rather than stepping a graph of its own on the frame.
///
/// **Made on an actor's first step, by [graphFor].** A level whose monsters
/// spawn as it goes has no moment to attach theirs, and a graph made inside
/// the step is made at the same step of every run, so a replay agrees with
/// the run it records. [attach] is for a game that makes its own.
final class ActorAnimations extends ActorStrides {
  /// [write] is asked every step for each actor with a graph, before it
  /// moves; null leaves the parameters to whoever set them.
  ActorAnimations({this.events, this.write, this.graphFor, this.scaleOf});

  /// The bus markers are published onto, or null for a game that does not
  /// listen: the game's own, as the actor system's is. A game that sets it
  /// declares [AnimationMarkerPassed] on it with its codec.
  EventRegistry? events;

  /// Puts what an actor's brain decided — and where it wished to go this
  /// step — into its graph's parameters, and where its goals look and stand.
  final void Function(ActorAnimationWrite write)? write;

  /// The graph [actor] is animated by, asked once on its first step; null
  /// for one that is not.
  final AnimationGraph? Function(Actor actor)? graphFor;

  /// How large [graphFor]'s actor's model is drawn — its stride walks that
  /// much further — or null for its own size.
  final double Function(Actor actor)? scaleOf;

  final Map<Actor, _Animated> _animated = <Actor, _Animated>{};

  /// The actors [graphFor] has answered for, with a graph or without.
  final Set<Actor> _asked = <Actor>{};

  /// Steps [graph] for [actor] from now on. [scale] is the model's size: a
  /// stride authored for a model drawn at half size walks half as far.
  void attach(Actor actor, AnimationGraph graph, {double scale = 1.0}) {
    _animated.remove(actor)?.markers.cancel();
    _animated[actor] = _Animated(graph, scale, _listen(actor, graph));
  }

  /// Stops stepping [actor]'s graph — for an actor removed from the world.
  void detach(Actor actor) {
    _animated.remove(actor)?.markers.cancel();
    _asked.remove(actor);
  }

  /// [actor]'s markers onto [events], heard through the graph's own
  /// `onMarker` as its step passes them — in order with the shots and
  /// deaths of the same step, since the graph is stepped inside it.
  Registration _listen(Actor actor, AnimationGraph graph) => graph.onMarker((
    PassedMarker passed,
  ) {
    events?.publish(AnimationMarkerPassed(actor, passed.state, passed.name));
  });

  /// The graph stepped for [actor], posed as the last step left it.
  AnimationGraph? graphOf(Actor actor) => _animated[actor]?.graph;

  @override
  Vector3? strideOf(ActorStride stride) {
    final actor = stride.actor;
    final wish = stride.wish;
    final dt = stride.dt;
    final animated = _animated[actor] ?? _made(actor);
    if (animated == null) return null;
    final graph = animated.graph;
    write?.call(ActorAnimationWrite(actor: actor, graph: graph, wish: wish));
    graph.evaluate(dt);
    if (graph.rootNode == null) return null;
    return graph.rootDeltaIn(
      animated.facing..setFromTranslationRotationScale(
        Vector3.zero(),
        Quaternion.axisAngle(
          Vector3(0.0, 1.0, 0.0),
          ActorVisuals.yawFor(actor, model: true),
        ),
        Vector3.all(animated.scale),
      ),
    );
  }

  /// Fires the trigger `cue:<name>` on [actor]'s graph, made now if this is
  /// before its first step, for a state machine to play the gesture from.
  ///
  /// **The machine's to answer, by its own parameters**: a graph whose
  /// schema has no such trigger gets nothing — `fire` reports rather than
  /// throws — which is what a gesture this model has no clip for should
  /// do. Fired in the step, so it is in the graph's state, which a snapshot
  /// keeps until a transition takes it.
  @override
  void gesture(ActorGesture gesture) {
    final actor = gesture.actor;
    (_animated[actor] ?? _made(actor))?.graph.parameters.fire(
      'cue:${gesture.name}',
    );
  }

  _Animated? _made(Actor actor) {
    final graphFor = this.graphFor;
    if (graphFor == null || !_asked.add(actor)) return null;
    final graph = graphFor(actor);
    if (graph == null) return null;
    return _animated[actor] = _Animated(
      graph,
      scaleOf?.call(actor) ?? 1.0,
      _listen(actor, graph),
      made: true,
    );
  }

  /// Every graph's state, by the ordinal of the actor it animates — the
  /// same actors are at the same ordinals when a level is loaded again.
  @override
  Map<String, Object?> save() => <String, Object?>{
    for (final MapEntry(key: actor, value: animated) in _animated.entries)
      '${actor.ordinal}': animated.graph.save(),
  };

  /// Back to what [save] wrote, for [actors] as they now are.
  ///
  /// An actor saved with a graph gets it back, made by [graphFor] if this
  /// run has not made it yet; one saved without had not taken its first
  /// step, and its graph is made again when it does — as it was in the run
  /// that saved. An attached graph with nothing saved is left as it stands.
  @override
  void restore(ActorStridesRestore given) {
    final from = given.from;
    final actors = given.actors;
    final saved = from is Map ? from : const <String, Object?>{};
    final present = actors.toSet();
    _animated.removeWhere((actor, animated) {
      if (present.contains(actor)) return false;
      animated.markers.cancel();
      return true;
    });
    _asked.removeWhere((actor) => !_animated.containsKey(actor));
    for (final actor in present) {
      final state = saved['${actor.ordinal}'];
      final animated = _animated[actor];
      if (state is Map<String, Object?>) {
        (animated ?? _made(actor))?.graph.restore(state);
      } else if (animated != null && animated.made) {
        _animated.remove(actor)?.markers.cancel();
        _asked.remove(actor);
      }
    }
  }
}

/// What [ActorAnimations.write] is handed each step for an actor with a
/// graph: the actor, its graph and where it wished to go.
///
/// **One object, so a minor can say more** (the step's length, the state
/// the graph is in) without breaking a game written against 1.0. Made
/// afresh for each actor each step; a writer does not keep it.
final class ActorAnimationWrite {
  /// [actor]'s [graph], with the [wish] its brain made this step.
  const ActorAnimationWrite({
    required this.actor,
    required this.graph,
    required this.wish,
  });

  /// The actor being stepped.
  final Actor actor;

  /// The graph whose parameters to write.
  final AnimationGraph graph;

  /// Where the actor wished to go this step, in metres a second.
  final Vector3 wish;
}

/// [actor]'s animation passed marker [name] in [state] this step.
final class AnimationMarkerPassed extends GameEvent {
  /// [actor] passed [marker] in [state].
  const AnimationMarkerPassed(this.actor, this.state, this.marker);

  /// The name it is declared and published under.
  static const String eventName = 'animation.markerPassed';

  /// Its codec: the actor's ordinal, the state and the marker. Reads back as
  /// null, since an actor is a live part of a world and not a value.
  static final EventCodec<AnimationMarkerPassed> codec =
      EventCodec<AnimationMarkerPassed>.of(
        encode: (AnimationMarkerPassed e) => <Object?>[
          e.actor.ordinal,
          e.state,
          e.marker,
        ],
        decode: (_) => null,
      );

  /// The actor whose animation passed the marker; recorded by its ordinal.
  final Actor actor;

  /// The state whose clip carries the marker.
  final String state;

  /// What the marker is called — `step`, `swing`.
  final String marker;

  @override
  String get name => eventName;
}

final class _Animated {
  _Animated(this.graph, this.scale, this.markers, {this.made = false});

  final AnimationGraph graph;

  /// The graph's markers heard onto the bus, cancelled when the actor goes.
  final Registration markers;

  /// The model's size, a multiplier on the authored stride.
  final double scale;

  /// Made by [ActorAnimations.graphFor] rather than attached.
  final bool made;

  /// The model's turn and size, written afresh each step.
  final Matrix4 facing = Matrix4.identity();
}
