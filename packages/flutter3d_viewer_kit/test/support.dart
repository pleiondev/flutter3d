import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:vector_math/vector_math.dart';

/// A cube of [size] on the CPU at [x], [y], [z]: nothing in these tests has a
/// device, which is the point of the package.
MeshNode cube(
  String name, {
  double x = 0,
  double y = 0,
  double z = 0,
  double size = 1,
}) => MeshNode(
  CpuMesh(CuboidShape(size: Vector3.all(size)).build()),
  RenderMaterial(),
  name: name,
)..setPosition(x, y, z);

/// A group node at [x], [y], [z] holding [children].
SceneNode assemblyOf(
  String name,
  List<SceneNode> children, {
  double x = 0,
  double y = 0,
  double z = 0,
}) {
  final node = SceneNode(name: name)..setPosition(x, y, z);
  children.forEach(node.add);
  return node;
}
