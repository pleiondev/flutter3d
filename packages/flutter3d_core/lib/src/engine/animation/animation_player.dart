// Not a fixed step: `notARepeatableStep` in tool/structure/repository.dart
// says why for this package.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Registration;
import 'package:vector_math/vector_math.dart';

import 'animation_layer.dart';
import 'animation_target.dart';
import 'graph/animation_graph.dart' show PassedMarker;
import 'marker_listeners.dart';
import 'morph_sink.dart';

/// The key a clip's own extracted root motion sits under in
/// [AnimationClip.extras] — `anim-16`'s own `flutter3dRootMotion`.
///
/// **Matched by value to `flutter3d_model_core`'s own `rootMotionExtra`,
/// not by importing it.** This engine package cannot depend on an
/// editor-specific one, the same boundary every other cross-package
/// convention in this repository holds by agreeing on a value rather than
/// sharing a declaration — `mat-02`'s own `_VkFormat` numbers are the same
/// choice for the same reason.
const String rootMotionExtra = 'flutter3dRootMotion';

/// Plays [AnimationClip]s onto animation targets.
///
/// The player writes through `setPosition` / `setRotation` / `setScale`, which
/// is all it has to do: the version counters on a scene node make everything
/// derived from a transform — world matrices, bounds, normal matrices — refresh
/// on their own. There is no invalidation to remember and no update pass to run
/// in the right order.
///
/// One clip at a time, **crossfading between two**: `crossFadeTo` keeps the
/// clip being left over playing while the new one comes in, because cutting
/// straight to the new pose is what makes a character look as though it teleports
/// between animations.
///
/// **And [layers] over the top of that**, each one a clip on the joints its
/// mask names — an upper body that reloads while the legs keep running. A
/// crossfade moves the whole skeleton; a layer moves part of it and leaves the
/// rest alone. See [AnimationLayer], which says how a layer meets the base, and
/// [AnimationMask], which says why a mask is indices.
///
/// The base is applied first and a layer writes over it, so a player with no
/// layers poses exactly as it did before there were any — `animation_layer_test`
/// holds that, because a feature that moved every existing character by a hair
/// would have been a feature that moved every golden.
///
/// **A layer can also add rather than replace** — [AnimationBlend.additive],
/// `gfx-10n`. The layer's distance from its clip's own
/// [AnimationClip.referenceSeconds] is laid on the base: a breath over a walk, a
/// recoil over an aim. A clip with no reference time has no delta to give and
/// stays on the override path, so nothing about an existing clip changes.
///
/// What is missing above this is a state machine that decides *which* clip —
/// that belongs to the game layer, not here.
final class AnimationPlayer {
  /// A player over [clips], writing into [targets] and, where given, [morphs]
  /// and [pointers]. Nothing plays until [play] is called.
  AnimationPlayer({
    required this.clips,
    required this.targets,
    List<MorphSink?>? morphs,
    this.pointers,
  }) : morphs = morphs ?? const <MorphSink?>[];

  /// Where a `KHR_animation_pointer` track goes — the materials and lights
  /// of the instance this player drives. Null for a player that animates
  /// nodes only, and a pointer track then plays and writes nothing.
  final AnimationPointerSink? pointers;

  /// The clips this player can play, addressed by index.
  final List<AnimationClip> clips;

  /// Node for each index a track can address, null where the instance created
  /// none. Index-aligned with the model's node list, which is what an animation
  /// channel addresses.
  final List<AnimationTarget?> targets;

  /// Where a weights track goes, index-aligned with [targets].
  ///
  /// Empty for a model that morphs nothing, which is almost all of them. A
  /// second list rather than a fourth setter on [AnimationTarget]: see
  /// [MorphSink], which says why a weight is not a transform.
  final List<MorphSink?> morphs;

  int _clipIndex = -1;
  double _time = 0.0;

  // A crossfade keeps the clip being left over playing while the new one comes
  // in. Cutting straight to the new pose is what makes a monster look as though
  // it teleported between animations, and it is most obvious exactly when it
  // matters: the moment something is shot and switches from walking to
  // flinching.
  int _fadingFrom = -1;
  double _fadeFromTime = 0.0;
  double _fadeRemaining = 0.0;
  double _fadeDuration = 0.0;

  /// Tracks of the outgoing clip, by node and path, so the matching one can be
  /// found without searching the list per track per frame.
  Map<int, AnimationTrack>? _fadeFromTracks;

  Float32List _fadeSample = Float32List(4);

  /// Scratch for a layer's own sample, and the keys the base clip writes.
  ///
  /// Both are fields rather than locals for the reason every buffer in a frame
  /// here is: `apply` runs once per model per frame, and a set allocated inside
  /// it would be a set allocated per model per frame.
  Float32List _layerSample = Float32List(4);

  /// Scratch for an additive layer's reference frame — `gfx-10n`.
  ///
  /// Separate from [_layerSample] because both are wanted at once: the delta is
  /// the distance between them.
  Float32List _referenceSample = Float32List(4);
  final Set<int> _baseKeys = <int>{};

  final Quaternion _fadeQuaternion = Quaternion.identity();
  bool _playing = false;
  bool _reversing = false;

  /// Playback rate. Negative values run the clip backwards.
  /// A unitless multiplier on clip time.
  double speed = 1.0;

  /// What happens when the base clip runs past its end; loops by default.
  AnimationWrap wrap = AnimationWrap.loop;

  /// Clips playing over the base, in the order they are written.
  ///
  /// A list rather than one overlay, because the order is the answer to two
  /// layers wanting the same joint: the last one wins, which is the rule a
  /// caller can hold in their head. Empty is the ordinary case and costs a
  /// length check per frame.
  ///
  /// Owned by the caller: a game adds a layer when a reload starts and removes
  /// it when the layer reports [AnimationLayer.isFinished] and its weight has
  /// been faded back to nothing. The player does not remove them, because
  /// "finished" and "wanted gone" are not the same moment — a layer held at
  /// full weight on its last pose is how a game holds a pose.
  final List<AnimationLayer> layers = <AnimationLayer>[];

  /// Adds [layer] and returns it, for the one-liner a caller usually wants.
  AnimationLayer addLayer(AnimationLayer layer) {
    layers.add(layer);
    return layer;
  }

  /// Starts [clip] over [mask] and returns the layer driving it.
  ///
  /// Fades in rather than appearing, for the reason [AnimationLayer.fadeTo]
  /// exists: a layer that arrives at full weight on one frame pops.
  AnimationLayer playLayer(
    int clip, {
    AnimationMask? mask,
    AnimationWrap wrap = AnimationWrap.once,
    Duration fade = AnimationLayer.defaultFade,
    double speed = 1.0,
    AnimationBlend blend = AnimationBlend.override,
  }) {
    final layer = AnimationLayer(
      clip: clip,
      mask: mask,
      wrap: wrap,
      speed: speed,
      blend: blend,
      weight: fade > Duration.zero ? 0.0 : 1.0,
    );
    if (fade > Duration.zero) layer.fadeTo(1.0, fade: fade);
    return addLayer(layer);
  }

  /// The first layer playing [clip], or null.
  ///
  /// What a caller asks before starting one, so a reload pressed twice does not
  /// stack two of the same layer on top of each other.
  AnimationLayer? layerOf(int clip) {
    for (final layer in layers) {
      if (layer.clip == clip) return layer;
    }
    return null;
  }

  /// Scratch big enough for any track's value, grown on demand.
  Float32List _sample = Float32List(4);

  final Quaternion _quaternion = Quaternion.identity();

  /// Whether the base clip is advancing; false before a clip is chosen and
  /// after [pause] or [stop].
  bool get isPlaying => _playing;

  /// Whether a crossfade is in progress.
  bool get isCrossFading => _fadingFrom >= 0;

  /// How far the crossfade has come, from 0 (all the old clip) to 1 (all the
  /// new one).
  /// A 0..1 fraction.
  double get fadeWeight {
    if (_fadingFrom < 0 || _fadeDuration <= 0.0) return 1.0;
    final done = 1.0 - _fadeRemaining / _fadeDuration;
    return done < 0.0 ? 0.0 : (done > 1.0 ? 1.0 : done);
  }

  /// Switches to [index], blending out of whatever is playing over [fade].
  ///
  /// A tenth to a fifth of a second is the useful range: shorter reads as a cut
  /// and longer makes a reaction feel late. Fading to the clip already playing
  /// is ignored rather than restarting it, so a state machine can ask every
  /// step without stuttering.
  void crossFadeTo(int index, {Duration fade = AnimationLayer.defaultFade}) {
    if (index < 0 || index >= clips.length) return;
    if (index == _clipIndex && _playing) return;

    final durationSeconds =
        fade.inMicroseconds / Duration.microsecondsPerSecond;
    if (durationSeconds > 0.0 && _clipIndex >= 0 && _clipIndex < clips.length) {
      _fadingFrom = _clipIndex;
      _fadeFromTime = _time;
      _fadeDuration = durationSeconds;
      _fadeRemaining = durationSeconds;
      _fadeFromTracks = <int, AnimationTrack>{
        for (final track in clips[_clipIndex].tracks) _trackKey(track): track,
      };
    } else {
      _cancelFade();
    }

    _clipIndex = index;
    _time = 0.0;
    _playing = true;
    _reversing = false;
  }

  /// Fades to the clip called [name], if there is one.
  bool crossFadeToNamed(
    String name, {
    Duration fade = AnimationLayer.defaultFade,
  }) {
    for (var i = 0; i < clips.length; i++) {
      if (clips[i].name != name) continue;
      crossFadeTo(i, fade: fade);
      return true;
    }
    return false;
  }

  void _cancelFade() {
    _fadingFrom = -1;
    _fadeFromTracks = null;
    _fadeRemaining = 0.0;
    _fadeDuration = 0.0;
  }

  static double _mix(double from, double to, double t) =>
      from + (to - from) * t;

  /// [q] scaled by [t]: a quarter of a turn, not a quarter of four numbers.
  ///
  /// The slerp from no rotation, written out — the identity end collapses most
  /// of it. A unit quaternion is its axis at `sin θ` with `cos θ` alongside, so
  /// raising it to [t] is the same axis at `sin(tθ)`, `cos(tθ)`. Scaling the
  /// four components instead agrees with this at a half, by symmetry, and
  /// nowhere else — which is why the fixture for it uses a quarter.
  static Quaternion _scaledRotation(Quaternion q, double t) {
    // A quaternion and its negation are the same rotation, and the one with a
    // positive w is the short way round — the same choice [shortestArcSlerp]
    // makes, and for the same reason.
    final sign = q.w < 0.0 ? -1.0 : 1.0;
    final w = sign * q.w;
    if (w > 0.9995) {
      // Barely a rotation at all: the arc is shorter than the trigonometry's
      // own error, and `acos` cannot resolve it out of these four floats.
      return Quaternion(sign * q.x * t, sign * q.y * t, sign * q.z * t, 1.0)
        ..normalize();
    }

    final theta = math.acos(w);
    final scale = sign * math.sin(t * theta) / math.sin(theta);
    return Quaternion(
      q.x * scale,
      q.y * scale,
      q.z * scale,
      math.cos(t * theta),
    );
  }

  /// One copy, shared with the layers — see [animationTrackKey].
  static int _trackKey(AnimationTrack track) => animationTrackKey(track);

  /// Whether the player has any clip to play.
  bool get hasClips => clips.isNotEmpty;

  /// Index of the base clip in [clips], or -1 before one is chosen.
  int get clipIndex => _clipIndex;

  /// The base clip, or null before one is chosen.
  AnimationClip? get clip =>
      _clipIndex >= 0 && _clipIndex < clips.length ? clips[_clipIndex] : null;

  /// Current playhead position in seconds.
  double get timeSeconds => _time;

  /// The current clip's length, in seconds.
  double get durationSeconds => clip?.durationSeconds ?? 0.0;

  /// The current clip's own extracted root motion, replayed from [fromSeconds]
  /// to [toSeconds] on [rootNodeIndex] — the runtime half `anim-16`'s own
  /// `root_motion_commands.dart` names as a separate, later piece: that file
  /// flattens a root joint's translation track to its first key so the
  /// engine sees a root that stands still, saving what it overwrote under
  /// [rootMotionExtra]; this reads that back and hands a character
  /// controller the delta the clip would have moved the root by, so a walk
  /// cycle can drive the object it belongs to instead of dragging it across
  /// the level by itself.
  ///
  /// Null for a clip with nothing extracted for [rootNodeIndex] — an
  /// ordinary clip, not a malformed one — or for a track whose
  /// interpolation carries tangents this does not reconstruct: `anim-16`'s
  /// own row is linear root motion, and a cubic one would need the saved
  /// in/out tangents replayed too, not only the value in the middle of them.
  ///
  /// **[toSeconds] may be less than [fromSeconds].** That is what a clip wrapping
  /// from its own end back to its start looks like — [update]'s own `%=`
  /// against the clip's duration — and the delta then covers both legs: from
  /// [fromSeconds] to the track's own last key, and from its first key to
  /// [toSeconds]. A caller driving this every frame passes the playhead before
  /// and after [update] moved it, in that order, whether or not a wrap
  /// happened to fall in between.
  Vector3? rootMotionDelta(
    int rootNodeIndex, {
    required double fromSeconds,
    required double toSeconds,
  }) {
    final active = clip;
    if (active == null) return null;
    final extra = active.extras?[rootMotionExtra];
    if (extra is! List) return null;

    AnimationTrack? track;
    for (final candidate in active.tracks) {
      if (candidate.nodeIndex == rootNodeIndex &&
          candidate.path == AnimationPath.translation) {
        track = candidate;
        break;
      }
    }
    if (track == null) return null;
    // Cubic tangents are not saved as anything this can tell apart from a
    // plain value, so a track carrying them is refused rather than replayed
    // wrongly and silently.
    if (track.interpolation.valuesPerKey != 1) return null;
    if (extra.length != track.times.length) return null;

    final values = Float32List(track.times.length * 3);
    for (var i = 0; i < extra.length; i++) {
      final key = extra[i];
      if (key is! List || key.length != 3) return null;
      values[i * 3] = (key[0] as num).toDouble();
      values[i * 3 + 1] = (key[1] as num).toDouble();
      values[i * 3 + 2] = (key[2] as num).toDouble();
    }

    final real = AnimationTrack(
      nodeIndex: track.nodeIndex,
      path: track.path,
      interpolation: track.interpolation,
      times: track.times,
      values: values,
      componentCount: 3,
    );

    final out = Float32List(3);
    Vector3 sampleAt(double time) {
      real.sample(time, out);
      return Vector3(out[0], out[1], out[2]);
    }

    if (toSeconds >= fromSeconds) {
      return sampleAt(toSeconds) - sampleAt(fromSeconds);
    }
    return (sampleAt(track.endSeconds) - sampleAt(fromSeconds)) +
        (sampleAt(toSeconds) - sampleAt(track.startSeconds));
  }

  /// Names of the clips, for a UI that lets the user pick one.
  List<String> get clipNames => <String>[
    for (var i = 0; i < clips.length; i++) clips[i].name ?? 'clip $i',
  ];

  /// Starts a clip by index, or resumes the current one when [index] is null.
  ///
  /// Selecting a clip applies its first pose immediately rather than waiting for
  /// the next tick, so a paused player still shows the right thing.
  void play({int? index}) {
    if (clips.isEmpty) return;
    if (index != null) {
      if (index < 0 || index >= clips.length) {
        throw RangeError.index(index, clips, 'index');
      }
      if (index != _clipIndex) {
        _clipIndex = index;
        _time = 0.0;
        _reversing = false;
      }
    } else if (_clipIndex < 0) {
      _clipIndex = 0;
      _time = 0.0;
    }
    _playing = true;
    apply();
  }

  /// Starts the first clip whose name matches, returning false when there is
  /// none.
  bool playNamed(String name) {
    for (var i = 0; i < clips.length; i++) {
      if (clips[i].name == name) {
        play(index: i);
        return true;
      }
    }
    return false;
  }

  /// Stops the clock where it is, leaving the current pose applied.
  void pause() => _playing = false;

  /// Stops and rewinds, leaving the first pose applied.
  void stop() {
    _playing = false;
    _reversing = false;
    seek(0.0);
  }

  /// Moves the playhead, clamped to the clip, and applies the pose.
  void seek(double seconds) {
    final length = durationSeconds;
    _time = length <= 0.0 ? 0.0 : seconds.clamp(0.0, length);
    apply();
  }

  /// Advances by [deltaSeconds] and applies the resulting pose.
  ///
  /// Takes a delta rather than an absolute time so the caller can drive it from
  /// a `Ticker`, a fixed step, or a scrubber without the player caring which.
  void advance(double deltaSeconds) {
    if (_fadingFrom >= 0) {
      // The clip being left keeps playing while it fades, which is the whole
      // difference between a crossfade and a dissolve to a frozen pose.
      _fadeFromTime += deltaSeconds * speed;
      final outgoing = clips[_fadingFrom].durationSeconds;
      if (outgoing > 0.0) _fadeFromTime %= outgoing;

      _fadeRemaining -= deltaSeconds;
      if (_fadeRemaining <= 0.0) _cancelFade();
    }

    // Layers run whether or not the base does: a player paused on a pose with
    // a flinch over it should still finish the flinch.
    _advanceLayers(deltaSeconds);

    if (!_playing || clip == null) {
      if (layers.isNotEmpty) apply();
      return;
    }

    final length = durationSeconds;
    if (length <= 0.0) {
      apply();
      return;
    }

    final from = _time;
    final wasReversing = _reversing;
    final advanced = advanceTime(
      seconds: _time,
      deltaSeconds: deltaSeconds * speed,
      length: length,
      wrap: wrap,
      reversing: _reversing,
    );
    _time = advanced.timeSeconds;
    _reversing = advanced.reversing;
    if (advanced.stopped) _playing = false;

    apply();
    if (!_markerListeners.isEmpty) {
      final travel = deltaSeconds * speed * (wasReversing ? -1.0 : 1.0);
      _markerListeners.fire(_markersPassed(from, travel, length));
    }
  }

  /// Tells [listener] of each marker of the base clip ([AnimationClip.markers])
  /// that [advance] passes, until the registration is cancelled — a
  /// footstep, a blow landing, heard where the clip was drawn to land it.
  ///
  /// **In clip order, once per pass.** A step that crosses two markers tells
  /// both, earliest first along the way the playhead went; a looping clip
  /// tells a marker again each time round, the one at nought as the loop
  /// wraps onto it; a ping-pong tells it going and coming back; a clip
  /// played once tells a marker at its very end as it stops there. A marker
  /// the playhead starts a step on is passed by that step and not by the one
  /// that landed on it, so one on a step's boundary is told once.
  ///
  /// The [PassedMarker]'s state is the clip's name as [clipNames] spells it,
  /// and its `clip` the clip's index. **The base clip's alone**, as
  /// `AnimationGraph.passed` is the entered state's: during a crossfade the
  /// clip being left is quiet, and layers pass none. [seek], [play] and
  /// [apply] move the playhead without passing anything — a scrubber is not
  /// footsteps.
  Registration onMarker(void Function(PassedMarker marker) listener) =>
      _markerListeners.add(listener);
  final MarkerListeners _markerListeners = MarkerListeners();

  /// The base clip's markers the playhead passed going [travel] seconds
  /// (negative backwards) from [from] seconds, by [wrap]'s rule: the same
  /// segments [advanceTime] walked, each one half open at its far end.
  List<PassedMarker> _markersPassed(double from, double travel, double length) {
    final active = clip;
    if (active == null || travel == 0.0 || !travel.isFinite) {
      return const <PassedMarker>[];
    }
    final markers = active.markers;
    if (markers.isEmpty) return const <PassedMarker>[];
    final state = clipNames[_clipIndex];
    final passed = <PassedMarker>[];

    // Markers in [a, b) going forward, (b, a] going back; [closed] also
    // takes the far end, where a clip played once stops on it.
    void segment(double a, double b, {bool closed = false, bool seam = false}) {
      final forward = b >= a;
      final ordered = forward ? markers : markers.reversed;
      for (final marker in ordered) {
        // A loop's seam is one point: a marker at nought going back is the
        // one at its end.
        final at = seam && marker.at == 0.0 ? length : marker.at;
        final inside = forward
            ? at >= a && (at < b || closed && at == b)
            : at <= a && (at > b || closed && at == b);
        if (inside) {
          passed.add(
            PassedMarker(state: state, name: marker.name, clip: _clipIndex),
          );
        }
      }
    }

    var at = from;
    var left = travel.abs();
    var forward = travel > 0.0;
    switch (wrap) {
      case AnimationWrap.once:
        final end = (from + travel).clamp(0.0, length);
        segment(from, end, closed: end == 0.0 || end == length);
      case AnimationWrap.loop:
        while (left > 0.0) {
          final room = forward ? length - at : at;
          final span = left < room ? left : room;
          segment(at, forward ? at + span : at - span, seam: !forward);
          left -= span;
          at = forward ? at + span : at - span;
          if (left > 0.0) at = forward ? 0.0 : length;
        }
      case AnimationWrap.pingPong:
        while (left > 0.0) {
          final room = forward ? length - at : at;
          final span = left < room ? left : room;
          segment(at, forward ? at + span : at - span);
          left -= span;
          at = forward ? at + span : at - span;
          if (left > 0.0) forward = !forward;
        }
      default:
        break;
    }
    return passed;
  }

  void _advanceLayers(double deltaSeconds) {
    for (final layer in layers) {
      final index = layer.clip;
      if (index < 0 || index >= clips.length) continue;
      layer.advance(deltaSeconds, clips[index].durationSeconds);
    }
  }

  /// Writes the pose at the current time onto the target nodes.
  ///
  /// Public because seeking, seeking after a reparent, and applying a clip while
  /// paused are all the same operation.
  void apply() {
    final active = clip;
    if (active == null) {
      if (layers.isNotEmpty) _applyLayersAlone();
      return;
    }

    _baseKeys.clear();
    for (final track in active.tracks) {
      _baseKeys.add(_trackKey(track));
    }

    for (final track in active.tracks) {
      // Weights go to a sink and not to a node, so they are answered before the
      // node lookup: a mesh that morphs need not be one an animation also
      // moves, and requiring an `AnimationTarget` for it would drop the track
      // of a face that never travels.
      if (track.path == AnimationPath.weights) {
        _applyWeights(track);
        continue;
      }
      if (track.pointer case final pointer?) {
        _applyPointer(track, pointer);
        continue;
      }

      if (track.nodeIndex < 0 || track.nodeIndex >= targets.length) continue;
      final node = targets[track.nodeIndex];
      if (node == null) continue;

      if (_sample.length < track.componentCount) {
        _sample = Float32List(track.componentCount);
      }
      track.sample(_time, _sample);

      // During a crossfade, mix in the same joint's track from the clip being
      // left. A joint the outgoing clip did not animate simply arrives at its
      // new value, which is right: there is nothing to blend from.
      final weight = fadeWeight;
      // Written out rather than as a conditional expression: `a ? b?[c] : d`
      // parses as a nullable type in Dart and fails to compile.
      AnimationTrack? previous;
      if (weight < 1.0) {
        previous = _fadeFromTracks?[_trackKey(track)];
      }
      if (previous != null) {
        if (_fadeSample.length < previous.componentCount) {
          _fadeSample = Float32List(previous.componentCount);
        }
        previous.sample(_fadeFromTime, _fadeSample);
      }

      // The crossfade's blend, folded into the sample rather than done at each
      // write. That is what lets a layer blend on top of it: by the time the
      // layers are asked, `_sample` holds one pose for this joint whatever the
      // base was doing to get there.
      if (previous != null) {
        _blendInto(_sample, _fadeSample, weight, track.path);
      }

      if (layers.isNotEmpty) {
        _blendLayersInto(_sample, _trackKey(track), track.path);
      }

      _write(node, track.path, _sample);
    }

    if (layers.isNotEmpty) {
      _applyLayersWhereBaseIsSilent();
      _applyLayerWeightsWhereBaseIsSilent();
    }
  }

  /// Samples a weights track, mixes what the crossfade and the layers say, and
  /// hands the result to whatever is morphing.
  ///
  /// **A crossfade mixes weights the way it mixes a pose; a layer adds.** The
  /// two are different questions and they get different answers. Fading from
  /// one clip to another is a transition between two whole performances, and a
  /// face halfway through it should be halfway between the two expressions —
  /// the same straight line a translation takes. A layer is not a transition:
  /// it is a second thing happening at once, a blink over a line of speech or a
  /// wince over a shout, and the useful arithmetic there is the wince *on top
  /// of* the shout rather than instead of half of it.
  ///
  /// Adding is bounded at one, because a weight above it is a face pushed past
  /// the shape its author sculpted, and two layers that each ask for most of an
  /// expression should reach it rather than overshoot it. The ceiling is only
  /// applied when a layer actually added something: a file whose own track asks
  /// for 1.2 gets 1.2, which is its business.
  void _applyWeights(AnimationTrack track) {
    if (track.nodeIndex < 0 || track.nodeIndex >= morphs.length) return;
    final sink = morphs[track.nodeIndex];
    if (sink == null) return;

    final count = track.componentCount;
    if (_sample.length < count) _sample = Float32List(count);
    track.sample(_time, _sample);

    // The crossfade, on the same terms as a joint's: the outgoing clip's track
    // for this node, looked up the way the outgoing pose is.
    final fade = fadeWeight;
    if (fade < 1.0) {
      final previous = _fadeFromTracks?[_trackKey(track)];
      if (previous != null) {
        if (_fadeSample.length < previous.componentCount) {
          _fadeSample = Float32List(previous.componentCount);
        }
        previous.sample(_fadeFromTime, _fadeSample);
        final shared = count < previous.componentCount
            ? count
            : previous.componentCount;
        for (var i = 0; i < shared; i++) {
          _sample[i] = _mix(_fadeSample[i], _sample[i], fade);
        }
      }
    }

    final added = _addLayerWeights(_sample, _trackKey(track), count);
    _sendWeights(sink, _sample, count, bounded: added);
  }

  /// Samples a pointer track and hands the value to [pointers].
  ///
  /// **The base clip and its crossfade only; layers leave pointer tracks
  /// alone.** A layer is a clip over part of a skeleton, and its mask names
  /// joints: a material has no place in it, so there is no answer to whether
  /// an upper-body reload covers the gun's glow. A crossfade is a transition
  /// between two whole clips, and a colour halfway through one is halfway
  /// between the two colours — the same straight line a translation takes.
  void _applyPointer(AnimationTrack track, AnimationPointer pointer) {
    final sink = pointers;
    if (sink == null) return;

    final count = track.componentCount;
    if (_sample.length < count) _sample = Float32List(count);
    track.sample(_time, _sample);

    final fade = fadeWeight;
    if (fade < 1.0) {
      final previous = _fadeFromTracks?[_trackKey(track)];
      if (previous != null && previous.componentCount == count) {
        if (_fadeSample.length < count) _fadeSample = Float32List(count);
        previous.sample(_fadeFromTime, _fadeSample);
        for (var i = 0; i < count; i++) {
          _sample[i] = _mix(_fadeSample[i], _sample[i], fade);
        }
      }
    }

    if (_pointerScratch.length != count) {
      _pointerScratch = List<double>.filled(count, 0.0);
    }
    for (var i = 0; i < count; i++) {
      _pointerScratch[i] = _sample[i];
    }
    sink.setPointer(pointer, _pointerScratch);
  }

  /// The value handed to a pointer sink, reused for the reason
  /// [_weightScratch] is.
  List<double> _pointerScratch = const <double>[];

  /// Adds every layer's weights for [key] into [into], and says whether any
  /// layer had something to add.
  ///
  /// Scaled by the layer's own weight, so fading a layer in fades the shape it
  /// contributes rather than switching it on.
  bool _addLayerWeights(Float32List into, int key, int count) {
    var added = false;
    for (final layer in layers) {
      final index = layer.clip;
      if (index < 0 || index >= clips.length) continue;
      final weight = layer.effectiveWeight;
      if (weight <= 0.0) continue;
      final track = layer.tracksOf(clips[index])[key];
      if (track == null) continue;
      if (!layer.mask.covers(track.nodeIndex)) continue;

      if (_layerSample.length < track.componentCount) {
        _layerSample = Float32List(track.componentCount);
      }
      track.sample(layer.timeSeconds, _layerSample);
      // An additive layer contributes its distance from its own reference
      // frame here too — `gfx-10n`. A weight track is already a sum, so the
      // only thing additive changes is *what* is summed: a blink authored over
      // a half-open eye adds the change it makes, not the eyelid twice.
      final reference = _referenceOf(layer, clips[index], track);
      final shared = count < track.componentCount
          ? count
          : track.componentCount;
      for (var i = 0; i < shared; i++) {
        final value = reference == null
            ? _layerSample[i]
            : _layerSample[i] - reference[i];
        into[i] += value * weight;
      }
      added = true;
    }
    return added;
  }

  /// Copies [count] weights out of [pose] and sets them on [sink].
  void _sendWeights(
    MorphSink sink,
    Float32List pose,
    int count, {
    required bool bounded,
  }) {
    if (_weightScratch.length != count) {
      _weightScratch = List<double>.filled(count, 0.0);
    }
    for (var i = 0; i < count; i++) {
      final value = pose[i];
      _weightScratch[i] = bounded && value > 1.0 ? 1.0 : value;
    }
    sink.setWeights(_weightScratch);
  }

  /// The weights of layers whose node the base clip says nothing about.
  ///
  /// A separate pass rather than a branch inside
  /// [_applyLayersWhereBaseIsSilent], because adding is a question about all
  /// the layers at once: that method writes each layer's pose in turn and the
  /// last one wins, which is right for a joint and wrong for a sum.
  void _applyLayerWeightsWhereBaseIsSilent() {
    final done = <int>{};
    for (final layer in layers) {
      final index = layer.clip;
      if (index < 0 || index >= clips.length) continue;
      if (layer.effectiveWeight <= 0.0) continue;

      for (final track in clips[index].tracks) {
        if (track.path != AnimationPath.weights) continue;
        final key = _trackKey(track);
        if (_baseKeys.contains(key) || !done.add(key)) continue;
        if (!layer.mask.covers(track.nodeIndex)) continue;
        if (track.nodeIndex < 0 || track.nodeIndex >= morphs.length) continue;
        final sink = morphs[track.nodeIndex];
        if (sink == null) continue;

        // From nought rather than from what the sink holds: a sink cannot be
        // read back through [MorphSink], deliberately — the same reason
        // `_applyLayersWhereBaseIsSilent` gives for taking a joint outright —
        // and adding onto last frame's value would accumulate.
        final count = track.componentCount;
        if (_sample.length < count) _sample = Float32List(count);
        for (var i = 0; i < count; i++) {
          _sample[i] = 0.0;
        }
        _addLayerWeights(_sample, key, count);
        _sendWeights(sink, _sample, count, bounded: true);
      }
    }
  }

  /// The weights handed to a sink, reused: a list per model per frame is an
  /// allocation for a value that usually has not moved.
  List<double> _weightScratch = const <double>[];

  /// Mixes [from] into [into] by [weight], the way the path wants mixing.
  ///
  /// [into] is the destination pose and ends up holding the result. Rotation
  /// goes through the shortest arc; everything else is a straight line.
  void _blendInto(
    Float32List into,
    Float32List from,
    double weight,
    AnimationPath path,
  ) {
    switch (path) {
      case AnimationPath.rotation:
        _quaternion.setValues(into[0], into[1], into[2], into[3]);
        _fadeQuaternion.setValues(from[0], from[1], from[2], from[3]);
        // Slerp, not a component lerp: blending quaternions linearly and
        // renormalising takes the long way round whenever the two are more than
        // a quarter turn apart, which is exactly what a hurt reaction is.
        final mixed = shortestArcSlerp(_fadeQuaternion, _quaternion, weight);
        into[0] = mixed.x;
        into[1] = mixed.y;
        into[2] = mixed.z;
        into[3] = mixed.w;

      case AnimationPath.translation:
      case AnimationPath.scale:
        for (var i = 0; i < 3; i++) {
          into[i] = _mix(from[i], into[i], weight);
        }

      case AnimationPath.weights:
      case AnimationPath.pointer:
      default:
        // Not a joint's TRS, and nor is a path a later release adds.
        break;
    }
  }

  /// [track] sampled at its clip's reference time, or null when this layer is
  /// not adding — `gfx-10n`.
  ///
  /// Null covers both halves of "not adding": an override layer, and an
  /// additive one over a clip that names no [AnimationClip.referenceSeconds].
  /// The second is the case worth being deliberate about — a caller who asks
  /// for an additive blend over an ordinary clip gets the clip, overriding,
  /// rather than a delta measured from a pose nobody declared. Guessing at
  /// frame zero would work for most exports and silently ruin the rest.
  Float32List? _referenceOf(
    AnimationLayer layer,
    AnimationClip clip,
    AnimationTrack track,
  ) {
    if (layer.blend != AnimationBlend.additive) return null;
    final at = clip.referenceSeconds;
    if (at == null) return null;
    if (_referenceSample.length < track.componentCount) {
      _referenceSample = Float32List(track.componentCount);
    }
    track.sample(at, _referenceSample);
    return _referenceSample;
  }

  /// Lays [from]'s distance from [reference] on top of [pose] — `gfx-10n`.
  ///
  /// Unlike [_blendInto], [pose] is both what is read and what is written: an
  /// additive layer modifies the base rather than replacing it, so there is
  /// nothing to copy back afterwards.
  ///
  /// Each path adds in whatever way undoes itself at a delta of nothing, which
  /// is the property that makes a clip sitting on its own reference frame
  /// invisible: a difference for a position, a ratio for a scale, and the
  /// rotation that carries one orientation to the other.
  void _addInto(
    Float32List pose,
    Float32List from,
    Float32List reference,
    double weight,
    AnimationPath path,
  ) {
    switch (path) {
      case AnimationPath.rotation:
        // The delta in the joint's own frame — reference⁻¹ · sample — applied
        // as base · delta, which is what makes a lean authored on a standing
        // chest still read as a lean when the chest is already turned.
        // Keyframes are unit quaternions, so the conjugate is the inverse and
        // costs three sign flips instead of a division.
        _quaternion
          ..setValues(reference[0], reference[1], reference[2], reference[3])
          ..conjugate();
        _fadeQuaternion.setValues(from[0], from[1], from[2], from[3]);
        // Scaled as an angle rather than component-wise: a delta at a quarter
        // weight is a quarter of the turn — see [_scaledRotation].
        final delta = _scaledRotation(_quaternion * _fadeQuaternion, weight);
        _quaternion.setValues(pose[0], pose[1], pose[2], pose[3]);
        final mixed = _quaternion * delta
          ..normalize();
        pose[0] = mixed.x;
        pose[1] = mixed.y;
        pose[2] = mixed.z;
        pose[3] = mixed.w;

      case AnimationPath.translation:
        for (var i = 0; i < 3; i++) {
          pose[i] += (from[i] - reference[i]) * weight;
        }

      case AnimationPath.scale:
        // A ratio, not a difference: a breath authored on a chest scaled to
        // one should swell a chest scaled to two by the same proportion, and
        // adding 0.05 to both would not. A reference component of nought has
        // no ratio, and leaving the base alone is the only answer that does
        // not invent one.
        for (var i = 0; i < 3; i++) {
          if (reference[i] == 0.0) continue;
          pose[i] *= _mix(1.0, from[i] / reference[i], weight);
        }

      case AnimationPath.weights:
        // Weights are summed across every layer at once rather than folded in
        // one at a time — [_addLayerWeights] is where their delta is taken.
        break;

      case AnimationPath.pointer:
      // ignore: no-equal-switch-case, kept apart from weights for its reason.
      default:
        // Layers leave pointer tracks alone — see [_applyPointer] — and a
        // path a later release adds is not one a layer knows how to fold.
        break;
    }
  }

  /// Lets every layer covering this joint write over [pose], in order.
  ///
  /// The last layer wins where two want the same joint, which is the rule the
  /// list's own documentation states — and it falls out of blending them one
  /// after another rather than being a special case.
  void _blendLayersInto(Float32List pose, int key, AnimationPath path) {
    for (final layer in layers) {
      final index = layer.clip;
      if (index < 0 || index >= clips.length) continue;
      final weight = layer.effectiveWeight;
      if (weight <= 0.0) continue;
      final track = layer.tracksOf(clips[index])[key];
      if (track == null) continue;
      if (!layer.mask.covers(track.nodeIndex)) continue;

      if (_layerSample.length < track.componentCount) {
        _layerSample = Float32List(track.componentCount);
      }
      track.sample(layer.timeSeconds, _layerSample);

      final reference = _referenceOf(layer, clips[index], track);
      if (reference != null) {
        _addInto(pose, _layerSample, reference, weight, path);
        continue;
      }

      // The layer is what is being mixed *in*, so it is the destination and the
      // pose so far is what it comes from — the same direction the crossfade
      // uses, where a weight of one means all of the newer thing. Written the
      // other way round first, with `1 - weight`, which is a layer at full
      // weight showing the base: the half-weight test passed anyway, because
      // mixing is symmetric at a half and says nothing about which end is which.
      _blendInto(_layerSample, pose, weight, path);
      pose.setRange(0, track.componentCount, _layerSample);
    }
  }

  /// Writes the joints layers animate that the base clip does not touch.
  ///
  /// **Taken outright rather than faded**, which is the rule the crossfade
  /// above already follows for the same situation: there is nothing to blend
  /// from. The base is not posing this joint, so the alternative would be to
  /// blend against whatever the node happened to be holding — and an
  /// [AnimationTarget] cannot be read, deliberately, because reading one would
  /// mean depending on the scene graph. The cost is that a layer fading in over
  /// a joint its base ignores arrives at once; an upper-body clip over a walk
  /// that animates the arms — which is the ordinary case — never meets it.
  ///
  /// **An additive layer takes the same path, and the arithmetic agrees** —
  /// `gfx-10n`. Adding a delta needs something to add it to, and here there is
  /// nothing: the base is silent, so the joint is sitting wherever the model
  /// authored it. That is what an additive clip's reference frame *is*, and
  /// reference · delta is the sample — which is exactly what the line below
  /// writes. A joint the base does not touch is therefore the one place where
  /// adding and overriding are the same answer.
  void _applyLayersWhereBaseIsSilent() {
    for (final layer in layers) {
      final index = layer.clip;
      if (index < 0 || index >= clips.length) continue;
      if (layer.effectiveWeight <= 0.0) continue;

      for (final track in clips[index].tracks) {
        // Weights are added rather than written over, and by every layer at
        // once — see [_applyLayerWeightsWhereBaseIsSilent], which runs after
        // this and is where they go.
        // Pointer tracks are the base clip's alone — see [_applyPointer].
        if (track.path == AnimationPath.weights ||
            track.path == AnimationPath.pointer) {
          continue;
        }
        if (_baseKeys.contains(_trackKey(track))) continue;
        if (!layer.mask.covers(track.nodeIndex)) continue;
        if (track.nodeIndex < 0 || track.nodeIndex >= targets.length) continue;
        final node = targets[track.nodeIndex];
        if (node == null) continue;

        if (_layerSample.length < track.componentCount) {
          _layerSample = Float32List(track.componentCount);
        }
        track.sample(layer.timeSeconds, _layerSample);
        _write(node, track.path, _layerSample);
      }
    }
  }

  /// Poses from the layers alone, for a player with no base clip selected.
  void _applyLayersAlone() {
    _baseKeys.clear();
    _applyLayersWhereBaseIsSilent();
    _applyLayerWeightsWhereBaseIsSilent();
  }

  void _write(AnimationTarget node, AnimationPath path, Float32List pose) {
    switch (path) {
      case AnimationPath.translation:
        node.setPosition(pose[0], pose[1], pose[2]);

      case AnimationPath.rotation:
        // glTF stores quaternions xyzw, which is the order this constructor
        // takes.
        _quaternion.setValues(pose[0], pose[1], pose[2], pose[3]);
        node.setRotation(_quaternion);

      case AnimationPath.scale:
        node.setScale(pose[0], pose[1], pose[2]);

      case AnimationPath.weights:
      case AnimationPath.pointer:
        // Answered before the node lookup — see `_applyWeights` and
        // `_applyPointer`. Nothing reaches here.
        break;
      default:
        throw UnsupportedError('a node has no $path to write');
    }
  }

  @override
  String toString() =>
      'AnimationPlayer(${clips.length} clips, '
      'clip $_clipIndex at ${_time.toStringAsFixed(2)}s'
      '${_playing ? ', playing' : ''})';
}
