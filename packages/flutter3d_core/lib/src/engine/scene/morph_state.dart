import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../animation/morph_sink.dart';
import 'scene_node.dart';

/// What one drawn mesh is morphing towards, and by how much.
///
/// **The deltas are shared and the weights are not.** Two copies of one model
/// draw from the same delta texture and must be able to wear different
/// expressions, exactly as two copies of a rigged model share a mesh and pose
/// from their own skeletons. So this lives on the node and the texture it
/// points at lives with the geometry.
///
/// The renderer reads [weights] once per draw and writes them into the uniform
/// the vertex stage reads — see `lib/morph.glsl`. Nothing here is recomputed:
/// a weight is set by an animation clip, by a game, or by nobody, and the cost
/// of a face holding an expression is the same as the cost of one at rest.
final class MorphState with MorphSink {
  /// The state of [targetCount] morph targets packed in [texture], every
  /// weight at nought, with each target's [reaches] and [targetNames] when
  /// known.
  MorphState({
    required this.texture,
    required int targetCount,
    List<Aabb3>? reaches,
    List<String?>? targetNames,
  }) : _reaches = reaches ?? const <Aabb3>[],
       targetNames = List<String?>.unmodifiable(<String?>[
         for (var i = 0; i < targetCount; i++)
           targetNames != null && i < targetNames.length
               ? targetNames[i]
               : null,
       ]) {
    _weights = _MorphWeights(targetCount, this);
  }

  /// The packed deltas, uploaded once with the mesh.
  final TextureHandle texture;

  late final List<double> _weights;

  /// One weight per target, from nought to one, in the order the file had them.
  ///
  /// Mutable and mutable in place: this is written every frame by whatever is
  /// driving the face, and a list rebuilt per frame would be an allocation per
  /// model per frame for a value that almost never changes.
  ///
  /// A write through the index operator advances [version] like
  /// [setWeights] does. It used to be a plain list, and a slider writing
  /// `node.morphWeights[i] = v` — the example app's does — moved the face
  /// without telling the bounds, so a jaw opened past the box was culled.
  List<double> get weights => _weights;

  /// How many morph targets the mesh has, a count.
  int get targetCount => weights.length;

  /// What the file called each target, index-aligned with [weights]; null
  /// for a target it did not name.
  ///
  /// glTF keeps the names in `mesh.extras.targetNames`, a convention every
  /// exporter follows rather than part of the format, so a model may answer
  /// null throughout and still be driven by index.
  final List<String?> targetNames;

  /// The index of the target called [name], or null when none is.
  int? indexOfTarget(String name) {
    final index = targetNames.indexOf(name);
    return index < 0 ? null : index;
  }

  /// Sets the weight of the target called [name]; false, changing nothing,
  /// when the mesh has no such target.
  ///
  /// **False rather than an error**, because the common caller drives a
  /// whole table of names — a face-tracking rig's fifty-two — at heads that
  /// carry some of them.
  bool setWeight(String name, double weight) {
    final index = indexOfTarget(name);
    if (index == null) return false;
    weights[index] = weight;
    return true;
  }

  /// Copies the weight of every target of [source] this state has a target
  /// of the same name for, and answers how many it copied.
  ///
  /// **For a garment following the body it is worn over.** The two meshes
  /// are separate files with separate target lists — the body has `chest`
  /// and the shirt does not — so the weights are matched by name rather
  /// than by index. A target only one side has keeps its weight.
  int copyWeightsFrom(MorphState source) {
    var copied = 0;
    for (var i = 0; i < source.targetNames.length; i++) {
      final name = source.targetNames[i];
      if (name == null) continue;
      if (indexOfTarget(name) case final int index) {
        weights[index] = source.weights[i];
        copied++;
      }
    }
    return copied;
  }

  /// The box each target's deltas span, in the mesh's own space,
  /// index-aligned with [weights]. Empty when the caller did not say.
  final List<Aabb3> _reaches;

  /// Bumped whenever a weight changes, so a bounding box can tell whether the
  /// shape it was fitted to is still the shape being drawn.
  int get version => _version;
  int _version = 0;

  /// How far past the mesh's own bounds this expression puts a vertex, per
  /// axis and in each direction.
  ///
  /// **A bounding box has to be told.** A mesh's bounds describe its base
  /// vertices, so a face that opens its jaw past that box is culled while it is
  /// on screen and its shadow leaves the cascade fitted to it — the same trap
  /// skinning has, closed there by `MeshNode.skinReach`. It cost this feature a
  /// whole model once: a cube whose target slid it twelve metres sideways drew
  /// nothing at all, because the frustum was tested against a box half a metre
  /// wide back at the origin.
  ///
  /// The sum of the targets' boxes scaled by their weights, which is the exact
  /// span of the sum — two shapes at half strength can reach where neither
  /// alone does. A negative weight swaps a box's ends rather than being taken
  /// as its size, because glTF permits one and it moves a vertex the other way.
  ///
  /// Per axis rather than a radius, for the reason `MorphTarget.displacement`
  /// gives: a radius grows the box in directions the deltas never point, and on
  /// a model whose targets are large next to itself that is the difference
  /// between a subject filling a frame and a third of one.
  ///
  /// Live: the object's own cache, read-only by contract.
  Aabb3 get growth {
    if (_reachVersion == _version) return _growth;
    _reachVersion = _version;
    _growth.min.setZero();
    _growth.max.setZero();
    for (var i = 0; i < weights.length && i < _reaches.length; i++) {
      final weight = weights[i];
      if (weight == 0.0) continue;
      final span = _reaches[i];
      // A negative weight sends the low end high and the high end low.
      final low = weight > 0.0 ? span.min : span.max;
      final high = weight > 0.0 ? span.max : span.min;
      _growth.min.addScaled(low, weight);
      _growth.max.addScaled(high, weight);
    }
    return _growth;
  }

  /// Whether this expression moves anything at all, for a caller deciding
  /// whether to widen a box.
  bool get grows => _reaches.isNotEmpty;

  final Aabb3 _growth = Aabb3();
  int _reachVersion = -1;

  /// Sets every weight from [values], ignoring any past the end.
  ///
  /// The shape an animation clip's weights track arrives in — see [MorphSink],
  /// which is how a player reaches this without the scene graph reaching back.
  /// Longer is
  /// tolerated for the reason `MorphBlend` gives — a clip authored against a
  /// model with more shapes is worth playing — and shorter leaves the rest at
  /// nought rather than at whatever they were, so a clip that stops mentioning
  /// a shape relaxes it instead of freezing it.
  @override
  void setWeights(List<double> values) {
    // The list's own setter compares and advances [version].
    for (var i = 0; i < weights.length; i++) {
      weights[i] = i < values.length ? values[i] : 0.0;
    }
  }

  @override
  String toString() => 'MorphState($targetCount targets)';

  /// The nodes whose `MeshNode.morph` is this, kept by [holdMorphState].
  final List<SceneNode> _holders = <SceneNode>[];

  /// A weight changed: the shape moved, and with it the box of every node
  /// drawing it.
  ///
  /// **The epoch too, while a holder is in a scene.** A node's own box is
  /// keyed on [version], but the subtree boxes above it and a render list's
  /// packed spheres are keyed on `sceneChangeEpoch`, and a jaw opened past a
  /// branch's box was culled with the branch. A detached holder advances
  /// nothing, for the reason `MeshNode.markBoundsDirty` gives.
  void _changed() {
    _version++;
    if (_holders.any((holder) => holder.scene != null)) noteSceneChange();
  }
}

/// Says [holder] draws [state], or no longer does when [held] is false: for
/// `MeshNode.morph` alone, so a weight written on [state] advances the epoch
/// while [holder] is in a scene. Not exported.
void holdMorphState(MorphState state, SceneNode holder, {bool held = true}) {
  if (held) {
    state._holders.add(holder);
  } else {
    state._holders.remove(holder);
  }
}

/// [MorphState.weights]: a fixed-length list whose writes advance the state's
/// [MorphState.version] when they change a value.
final class _MorphWeights extends ListBase<double> {
  _MorphWeights(int count, this._state) : _values = Float64List(count);

  final Float64List _values;
  final MorphState _state;

  @override
  int get length => _values.length;

  // `UnsupportedError`, not `UnsupportedCapabilityException`: a fixed-length list
  // refuses a resize this way everywhere in Dart, and asking is a mistake in
  // the caller, not something a platform lacks.
  @override
  set length(int value) =>
      throw UnsupportedError('A morph has as many weights as it has targets.');

  @override
  double operator [](int index) => _values[index];

  @override
  void operator []=(int index, double value) {
    if (_values[index] == value) return;
    _values[index] = value;
    _state._changed();
  }
}
