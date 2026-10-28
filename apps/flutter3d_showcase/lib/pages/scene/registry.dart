/// What runs on each page of the `scene` category.
///
/// A page id maps to a builder that makes a fresh demo every time the page is
/// opened, so a demo's own state never survives a visit.
library;

import 'package:flutter3d_showcase/pages/scene/cad_edges_and_clip.dart';
import 'package:flutter3d_showcase/pages/scene/culling.dart';
import 'package:flutter3d_showcase/pages/scene/debug_draw.dart';
import 'package:flutter3d_showcase/pages/scene/decals.dart';
import 'package:flutter3d_showcase/pages/scene/draw_control.dart';
import 'package:flutter3d_showcase/pages/scene/frame_capture.dart';
import 'package:flutter3d_showcase/pages/scene/frame_graph.dart';
import 'package:flutter3d_showcase/pages/scene/frame_stats.dart';
import 'package:flutter3d_showcase/pages/scene/gaussian_splats.dart';
import 'package:flutter3d_showcase/pages/scene/impostors.dart';
import 'package:flutter3d_showcase/pages/scene/instancing.dart';
import 'package:flutter3d_showcase/pages/scene/lathe_shape.dart';
import 'package:flutter3d_showcase/pages/scene/level_of_detail.dart';
import 'package:flutter3d_showcase/pages/scene/mesh_builder.dart';
import 'package:flutter3d_showcase/pages/scene/mesh_overlay.dart';
import 'package:flutter3d_showcase/pages/scene/multi_view.dart';
import 'package:flutter3d_showcase/pages/scene/occlusion_culling.dart';
import 'package:flutter3d_showcase/pages/scene/point_clouds_and_lines.dart';
import 'package:flutter3d_showcase/pages/scene/polylines.dart';
import 'package:flutter3d_showcase/pages/scene/procedural_shapes.dart';
import 'package:flutter3d_showcase/pages/scene/procedural_textures.dart';
import 'package:flutter3d_showcase/pages/scene/render_textures.dart';
import 'package:flutter3d_showcase/pages/scene/scene_graph.dart';
import 'package:flutter3d_showcase/pages/scene/splat_budget.dart';
import 'package:flutter3d_showcase/pages/scene/tangents.dart';
import 'package:flutter3d_showcase/pages/scene/text_and_billboards.dart';
import 'package:flutter3d_showcase/pages/scene/vertex_cache.dart';
import 'package:flutter3d_showcase/pages/scene/video_on_surface.dart';
import 'package:flutter3d_showcase/pages/scene/view_model.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// How to build each page of the category, by page id; joined into the app's
/// `kDemos`.
final Map<String, DemoBuilder> sceneDemos = <String, DemoBuilder>{
  'culling': CullingDemo.new,
  'debug-draw': DebugDrawDemo.new,
  'decals': DecalsDemo.new,
  'frame-capture': FrameCaptureDemo.new,
  'frame-graph': FrameGraphDemo.new,
  'frame-stats': FrameStatsDemo.new,
  'gaussian-splats': GaussianSplatsDemo.new,
  'impostors': ImpostorsDemo.new,
  'instancing': InstancingDemo.new,
  'lathe-shape': LatheShapeDemo.new,
  'level-of-detail': LevelOfDetailDemo.new,
  'mesh-overlay': MeshOverlayDemo.new,
  'mesh-builder': MeshBuilderDemo.new,
  'multi-view': MultiViewDemo.new,
  'occlusion-culling': OcclusionCullingDemo.new,
  'polylines': PolylinesDemo.new,
  'procedural-shapes': ProceduralShapesDemo.new,
  'procedural-textures': ProceduralTexturesDemo.new,
  'render-textures': RenderTexturesDemo.new,
  'scene-graph': SceneGraphDemo.new,
  'splat-budget': SplatBudgetDemo.new,
  'tangents': TangentsDemo.new,
  'vertex-cache': VertexCacheDemo.new,
  'view-model': ViewModelDemo.new,
  'draw-control': DrawControlDemo.new,
  'cad-edges-and-clip': CadEdgesAndClipDemo.new,
  'point-clouds-and-lines': PointCloudsAndLinesDemo.new,
  'video-on-surface': VideoOnSurfaceDemo.new,
  'text-and-billboards': TextAndBillboardsDemo.new,
};
