import 'package:flutter/foundation.dart';
import 'package:flutter3d/flutter3d.dart';

import 'model_animator.dart';

/// What a `Model3D` has become, for an application that writes to it as it
/// plays: the instance, its player, and — for a model animated by a graph —
/// the graph and its parameters.
///
/// Handed to `Model3D(controller:)` and owned by the caller, as a
/// `TextEditingController` is: one controller follows one model at a time,
/// and everything here is null until that model has loaded. It notifies its
/// listeners when the model arrives and when it goes, so a panel of the
/// graph's parameters builds itself once there are some.
///
/// ```dart
/// final model = Model3DController();
/// Model3D(source: 'assets_src/fox.glb', animationGraph: 'locomotion',
///     controller: model);
/// // later, from a slider:
/// model.parameters?.setFloat('speed', 0.7);
/// ```
///
/// **The parameters are the graph's own**, `AnimationParameters`: a write
/// is seen on the next frame's step, a trigger waits for a transition to
/// take it, and a write the schema refuses says why (`ParameterWrite`).
final class Model3DController extends ChangeNotifier {
  /// A controller following no model yet.
  Model3DController();

  ModelAnimator? _animator;

  /// The instance the model became, or null before it has loaded.
  ModelInstance? get instance => _animator?.instance;

  /// The instance's player: what plays a clip by name, and what a graph's
  /// pose is written through. Null before the model has loaded, and for a
  /// model with no clips.
  AnimationPlayer? get player => _animator?.player;

  /// The graph animating the model (`Model3D.animationGraph` or
  /// `Model3D.animationMachine`), or null for none or before it loaded.
  AnimationGraph? get graph => _animator?.graph;

  /// [graph]'s parameters: what the application writes to steer it.
  AnimationParameters? get parameters => _animator?.graph?.parameters;

  void _attach(ModelAnimator? animator) {
    if (identical(_animator, animator)) return;
    _animator = animator;
    notifyListeners();
  }
}

/// Points [controller] at [animator], or at nothing; `Model3D`'s alone.
///
/// A function outside the class rather than a member, so the one door the
/// widget needs is not one an application sees: the package exports the
/// controller and not this.
void attachModel3DController(
  Model3DController controller,
  ModelAnimator? animator,
) {
  controller._attach(animator);
}
