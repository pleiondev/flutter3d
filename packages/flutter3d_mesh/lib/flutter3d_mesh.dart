/// An editable mesh: half-edge topology over persistent typed arrays.
///
/// **What this is for, and what it is not.** `flutter3d_geometry` describes a
/// mesh that is finished — vertices in the order a GPU wants them, indices into
/// them, nothing to say which edges met at a corner. That is the right shape
/// for drawing and the wrong one for editing: extruding a face, cutting a loop
/// or dissolving an edge are all questions about what is next to what, and the
/// answer has been thrown away by the time a `MeshData` exists.
///
/// So this package holds the other representation — faces of any valency,
/// half-edges that know their twin, attributes on vertices, corners, edges and
/// faces — and converts in both directions. A modeller edits this and hands the
/// engine the result.
///
/// Plain Dart, deliberately: the document an agent's tool opens, a bench
/// compiles ahead of time, and a test of a loop cut has nothing to draw.
library;

export 'src/attributes.dart';
export 'src/bake.dart';
export 'src/bevel.dart';
export 'src/bridge.dart';
export 'src/bsp.dart';
export 'src/checks.dart';
export 'src/cluster_mesh.dart';
export 'src/collision_shapes.dart';
export 'src/cut.dart';
export 'src/edge_slide.dart';
export 'src/edit_mesh.dart';
export 'src/extrude.dart';
export 'src/import_mesh.dart';
export 'src/inset.dart';
export 'src/isolate.dart';
export 'src/isotropic_remesh.dart';
export 'src/journal.dart';
export 'src/layout_plan.dart';
export 'src/lscm.dart';
export 'src/merge.dart';
export 'src/mesh_bvh.dart';
export 'src/mesh_repair.dart';
export 'src/mesh_work_progress.dart';
export 'src/mirror.dart';
export 'src/modifier.dart';
export 'src/multires.dart';
export 'src/normals.dart';
export 'src/operations.dart';
export 'src/paint_project.dart';
export 'src/parametric.dart';
export 'src/parts.dart';
export 'src/picker.dart';
export 'src/qem_simplify.dart';
export 'src/recipes.dart';
export 'src/retopologize.dart';
export 'src/sculpt_brush.dart';
export 'src/sculpt_mesh.dart';
export 'src/sculpt_mesh_bvh.dart';
export 'src/selection.dart';
export 'src/shape_key.dart';
export 'src/simplify_error.dart';
export 'src/skin/vertex_weights.dart';
export 'src/smooth.dart';
export 'src/subdivide.dart';
export 'src/surface_query.dart';
export 'src/triangulate.dart';
export 'src/uv_pack.dart';
export 'src/uv_project.dart';
export 'src/uv_stretch.dart';
export 'src/weight_ops.dart';
