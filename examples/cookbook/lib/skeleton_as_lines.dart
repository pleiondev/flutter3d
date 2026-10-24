/// The skeleton as lines: a line from every joint to its parent, redrawn each
/// frame while the robot walks, with the body hidden so the bones show.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

void main() => runApp(const MaterialApp(home: SkeletonAsLines()));

/// The model; its skin is the skeleton drawn.
const String walker = 'hub:78dc9583-8811-4f31-b9de-33c49f928f92@1';

/// The scene the lines go into, once the view has opened.
Scene3DController? view;

/// Each bone: the joint, and the line from its parent joint to it.
final List<(SceneNode, LineStripNode)> bones = <(SceneNode, LineStripNode)>[];

/// A line two points long, on [d].
LineStripNode bone(GraphicsDevice d) =>
    LineStripNode(device: d, material: RenderMaterial.polyline(), capacity: 2);

/// Hides [robot]'s body and gives every joint whose parent is a joint of the
/// same skeleton a line of its own. A model loaded again in a new scene
/// starts the list afresh, so no bone is left from an old one.
void rig(ModelInstance robot) {
  final joints = robot.skeletons.first.joints, known = joints.toSet();
  bones.clear();
  // Hidden, the body still walks: the clip moves the joints all the same.
  robot.root.isVisible = false;
  for (final joint in joints.where((j) => known.contains(j.parent))) {
    bones.add((joint, bone(view!.device)));
    view!.scene.add(bones.last.$2);
  }
}

/// Puts every bone's line between its two joints where the clip has them now.
void pose() {
  for (final (joint, line) in bones) {
    line
      ..clear()
      ..append(joint.parent!.sceneMatrix.getTranslation())
      ..append(joint.sceneMatrix.getTranslation());
  }
}

/// The robot's walk, drawn as its bones.
class SkeletonAsLines extends StatelessWidget {
  /// Takes nothing: the model and the clip are fixed.
  const SkeletonAsLines({super.key});

  @override
  Widget build(BuildContext context) => Scene3D(
    onCreated: (opened) => view = opened,
    onFrame: (_) => pose(),
    children: <Widget>[
      const OrbitCamera3D(distance: 6.0),
      const Light3D.sun(),
      Model3D(source: walker, animation: 'Walking', onLoaded: rig),
    ],
  );
}
