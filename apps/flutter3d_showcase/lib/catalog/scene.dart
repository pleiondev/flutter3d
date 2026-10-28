/// The pages of the `scene` category.
///
/// **One file a category, and only this category's worker writes it**, so the
/// pages of nine categories can be written at once without meeting in a shared
/// list. `lib/src/catalog/catalog.dart` joins them.
library;

import 'package:flutter3d_showcase/src/catalog/feature.dart';

/// The `scene` category's pages, what a frame is built from: nodes, meshes, instances, culling and splats, in the order the tree
/// lists them; `kCatalog` joins this list with the other twelve.
const List<Feature> sceneFeatures = <Feature>[
  Feature(
    id: 'scene-graph',
    title: 'The scene graph',
    category: Category.scene,
    summary: 'Arrange an orbiting planet and moon with inherited transforms.',
    since: '0.1.0',
    evidence:
        'A scene graph whose transforms are held by version counters rather '
        'than dirty flags',
    keywords: <String>['scene graph', 'version counters'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/scene.dart',
      'packages/flutter3d_core/lib/src/engine/scene/scene_node.dart',
    ],
  ),
  Feature(
    id: 'tangents',
    title: 'Generate tangent frames',
    category: Category.scene,
    summary:
        'Derive render-ready tangents and handedness from positions, normals, and UVs.',
    since: '0.7.0',
    evidence: 'They are `package:flutter3d_core/geometry.dart`',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['withGeneratedTangents'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/mesh_tangents.dart',
      'packages/flutter3d_core/lib/src/geometry/vertex_layout.dart',
    ],
  ),
  Feature(
    id: 'vertex-cache',
    title: 'Vertex cache ordering',
    category: Category.scene,
    summary: 'Reorder triangles and vertices so the GPU can reuse recent work.',
    since: '0.7.0',
    evidence: 'vertex cache reordering and `EXT_meshopt_compression`',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['vertex cache reordering'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/vertex_cache_optimizer.dart',
    ],
  ),
  Feature(
    id: 'culling',
    title: 'BVH and frustum culling',
    category: Category.scene,
    summary:
        'Skip hundreds of meshes whose world-space boxes miss the current view.',
    since: '0.7.0',
    evidence:
        'The render list culls by the mesh\'s world box where it used the '
        'sphere around it',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['world box', 'SceneBvh'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/bvh.dart',
      'packages/flutter3d_core/lib/src/engine/render/render_list.dart',
    ],
  ),
  Feature(
    id: 'impostors',
    title: 'Impostors',
    category: Category.scene,
    summary:
        'Draw a far tree as one card that turns to the eye and shows views baked in advance.',
    since: '0.8.0',
    evidence: 'Impostors.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['ModelImpostor', 'ImpostorNode'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/impostor_node.dart',
      'packages/flutter3d_core/lib/src/formats/model_node.dart',
      'packages/flutter3d/lib/src/engine/assets/model_instance.dart',
    ],
  ),
  Feature(
    id: 'occlusion-culling',
    title: 'Occlusion culling',
    category: Category.scene,
    summary:
        'Leave out meshes hidden behind a wall marked as an occluder, before they are drawn.',
    since: '0.8.0',
    evidence: 'Occlusion culling.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['OcclusionMode', 'SoftwareOcclusion'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/occlusion/software_occlusion.dart',
      'packages/flutter3d_core/lib/src/engine/scene/occlusion/occlusion_buffer.dart',
      'packages/flutter3d_core/lib/src/engine/scene/occlusion/hi_z_occlusion.dart',
    ],
  ),
  Feature(
    id: 'debug-draw',
    title: 'Debug drawing',
    category: Category.scene,
    summary:
        'Inspect bounds, normals, axes, lights, and a skeleton over the scene.',
    since: '0.7.0',
    evidence: '`DebugDrawOptions.skeletons` draws every skinned mesh\'s joints',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['DebugDrawOptions.skeletons'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/debug_draw.dart',
      'packages/flutter3d_core/lib/src/engine/render/debug_draw_gizmos.dart',
    ],
  ),
  Feature(
    id: 'instancing',
    title: 'Many copies in one draw',
    category: Category.scene,
    summary:
        'Draw a field of coloured meshes from one instanced vertex buffer.',
    since: '0.2.0',
    evidence: 'Instancing and CPU-built mip chains',
    keywords: <String>['Instancing'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/instanced_mesh_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_scene_pass.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'One copy of a batch can be outlined as selected through highlightedInstances; the page outlines the copy its slider picks.',
        evidence: 'A selected copy is outlined, not its batch.',
      ),
    ],
  ),
  Feature(
    id: 'level-of-detail',
    title: 'Levels of detail',
    category: Category.scene,
    summary:
        'Choose a finer or coarser mesh from how much of the view it covers.',
    since: '0.7.0',
    evidence: 'A model\'s levels of detail pick themselves',
    keywords: <String>['levels of detail', 'LodGroup'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/lod_group.dart',
      'packages/flutter3d/lib/src/engine/assets/model_instance.dart',
    ],
  ),
  Feature(
    id: 'mesh-overlay',
    title: 'Mesh editing overlays',
    category: Category.scene,
    summary:
        'Draw edges, vertex handles, a face wash, and a through-mesh gizmo.',
    since: '0.7.0',
    evidence:
        '`MeshOverlay` draws edges, vertex handles and a face wash in three batches',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['MeshOverlay'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/mesh_overlay.dart',
    ],
  ),
  Feature(
    id: 'mesh-builder',
    title: 'Build a mesh in code',
    category: Category.scene,
    summary:
        'Write a coloured pyramid as vertices and indexed triangles in Dart.',
    since: '0.7.0',
    evidence: 'They are `package:flutter3d_core/geometry.dart`',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['MeshBuilder'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/mesh_builder.dart',
      'packages/flutter3d_core/lib/src/geometry/mesh_data.dart',
      'packages/flutter3d_core/lib/src/geometry/vertex_layout.dart',
    ],
  ),
  Feature(
    id: 'polylines',
    title: 'Polylines in screen pixels',
    category: Category.scene,
    summary: 'Draw joined routes whose width stays steady as the camera moves.',
    since: '0.7.0',
    evidence: '`buildPolyline` writes each point twice with its neighbours',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['buildPolyline', 'Material.polyline', 'PolylineShape'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/polyline_shape.dart',
      'packages/flutter3d_core/lib/src/engine/render/material.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A polyline can be dashed in metres along it and the dashes can flow towards its end; the page dashes its last route.',
        evidence: 'A patterned line.',
      ),
    ],
  ),
  Feature(
    id: 'gaussian-splats',
    title: 'Gaussian splats',
    category: Category.scene,
    summary:
        'Decode a binary PLY cloud and draw its translucent ellipses back to front.',
    since: '0.7.0',
    evidence: 'A captured cloud of Gaussians loads, sorts and draws',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['parseSplatPly', 'SplatCloud', 'SplatContributor'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/splat/splat_ply.dart',
      'packages/flutter3d_core/lib/src/formats/splat/splat_cloud.dart',
      'packages/flutter3d_core/lib/src/engine/render/splat_contributor.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.1',
        note:
            'On WebGPU the cloud is sorted on the GPU, in two radix passes that write the draw\'s indices; every other device keeps the CPU sort, which gives the same picture to the byte.',
        evidence:
            'A sorted splat cloud is ordered on the GPU where the device computes',
      ),
    ],
  ),
  Feature(
    id: 'splat-budget',
    title: 'Splats under a budget',
    category: Category.scene,
    summary:
        'Cut a cloud of Gaussians into a tree and draw only as many splats as a budget allows.',
    since: '0.8.0',
    evidence: 'Large captures by budget.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['buildSplatOctree', 'SplatLod'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/formats/splat/splat_octree.dart',
      'packages/flutter3d_core/lib/src/engine/render/splat_lod.dart',
      'packages/flutter3d_core/lib/src/engine/render/splat_contributor.dart',
    ],
  ),
  Feature(
    id: 'procedural-shapes',
    title: 'Procedural shapes',
    category: Category.scene,
    summary:
        'Build a cuboid, sphere, torus, capsule, and disc directly in Dart.',
    since: '0.1.0',
    evidence:
        'surfaces of revolution generate the sphere, cylinder, cone, torus, '
        'capsule and disc',
    keywords: <String>['surfaces of revolution', 'sphere', 'torus', 'capsule'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/box_shapes.dart',
      'packages/flutter3d_core/lib/src/geometry/revolved_shapes.dart',
    ],
  ),
  Feature(
    id: 'lathe-shape',
    title: 'Surfaces of revolution',
    category: Category.scene,
    summary: 'Sweep a two-dimensional profile around an axis to make a vessel.',
    since: '0.1.0',
    evidence:
        'surfaces of revolution generate the sphere, cylinder, cone, torus, '
        'capsule and disc',
    keywords: <String>['surfaces of revolution'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/lathe_shape.dart',
    ],
  ),
  Feature(
    id: 'procedural-textures',
    title: 'Procedural textures',
    category: Category.scene,
    summary: 'Generate a solid colour and checkerboard as RGBA pixels in code.',
    since: '0.5.0',
    evidence: 'Eleven shapes and two procedural textures become `final`',
    keywords: <String>['procedural textures'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/procedural_texture.dart',
    ],
  ),
  Feature(
    id: 'frame-stats',
    title: 'What a frame reports',
    category: Category.scene,
    summary:
        'Read draw, triangle, instance, culling, and per-pass counts after a frame.',
    since: '0.7.0',
    evidence:
        '`FrameResult.passes` is one `FramePass` per node the compiled graph '
        'ran',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['FrameResult.passes', 'FramePass'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/frame_result.dart',
    ],
  ),
  Feature(
    id: 'frame-graph',
    title: 'Plan a frame before drawing',
    category: Category.scene,
    summary:
        'Compile the render graph without drawing and compare it with the frame.',
    since: '0.7.0',
    evidence:
        '`Renderer.planFrame` compiles the graph for a frame without drawing it',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['Renderer.planFrame'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/frame_graph.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer.dart',
    ],
  ),
  Feature(
    id: 'view-model',
    title: 'The held item\'s own pass',
    category: Category.scene,
    summary: 'Draw a held item over the finished world, with its own depth.',
    since: '0.4.0',
    evidence:
        'a view-model studio\'s two lights were never uploaded, every held '
        'weapon drew near-black',
    keywords: <String>['view-model', 'held weapon'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/view_model_node.dart',
    ],
  ),
  Feature(
    id: 'multi-view',
    title: 'Several views in one frame',
    category: Category.scene,
    summary:
        'Crop a view to a rectangle and combine two of them in one render call.',
    since: '0.7.0',
    evidence: 'RenderSettings.forStereo()',
    keywords: <String>['forStereo'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_view.dart',
    ],
  ),
  Feature(
    id: 'frame-capture',
    title: 'Capturing a frame',
    category: Category.scene,
    summary: 'Record every pass of one frame, with the pixels each pass wrote.',
    since: '0.7.0',
    evidence:
        '`Renderer.captureNextFrame()` is a one-shot that answers a '
        '`FrameCapture`',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['captureNextFrame'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/frame_capture.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer.dart',
    ],
    changes: <Change>[
      Change(
        version: '1.0.0-rc.3',
        note:
            'A ValueTracer names the first pass that left a NaN, an infinity or a value out of range, and traces a capture too; the page traces its own.',
        evidence: 'The pass that wrote the NaN is named.',
      ),
    ],
  ),
  Feature(
    id: 'decals',
    title: 'Decals',
    category: Category.scene,
    summary:
        'A box that paints a colour onto whatever stands inside it, a stain '
        'on a floor or a sign on a wall, under the light already there.',
    since: '1.0.0-rc.1',
    evidence: 'Projected box decals.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['DecalNode'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/decal_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_decal_pass.dart',
    ],
  ),
  Feature(
    id: 'render-textures',
    title: 'A camera into a texture',
    category: Category.scene,
    summary:
        'A second camera draws the room into a texture, and a monitor in the '
        'room shows it in the same frame.',
    since: '1.0.0-rc.1',
    evidence: 'A public camera into a texture',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['RenderTexture'],
    packages: <String>['flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_view.dart',
      'packages/flutter3d_core/lib/src/engine/render/renderer_frame_nodes.dart',
    ],
  ),
  Feature(
    id: 'draw-control',
    title: 'Draw order, alpha to coverage and index windows',
    category: Category.scene,
    summary:
        'Which of two meshes in one place is drawn first, a masked edge smoothed by coverage, and a draw of part of an index buffer.',
    since: '1.0.0-rc.1',
    evidence:
        '**`MeshNode.drawOrder`** puts nodes that share a material in an order',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>[
      'MeshNode.drawOrder',
      'Material.alphaToCoverage',
      'alphaToCoverageDeclined',
      'indexWindow',
    ],
    packages: <String>['flutter3d_core', 'flutter3d_hardware'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/render/render_list.dart',
      'packages/flutter3d_core/lib/src/engine/render/material.dart',
      'packages/flutter3d_hardware/lib/src/command_encoder.dart',
    ],
  ),
  Feature(
    id: 'cad-edges-and-clip',
    title: 'CAD edges and a section',
    category: Category.scene,
    summary:
        'A machined part inked along its creases, cut open by a section plane, and a ray that passes through the cut to the shaft inside.',
    since: '1.0.0-rc.3',
    evidence: "A part's edges inked over any look.",
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['edgesettings', 'findfeatureedges', 'clippingsettings'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/geometry/feature_edges.dart',
      'packages/flutter3d_core/lib/src/engine/render/feature_edge_draws.dart',
      'packages/flutter3d_core/lib/src/engine/render/clipping.dart',
    ],
  ),
  Feature(
    id: 'point-clouds-and-lines',
    title: 'Point clouds and lines',
    category: Category.scene,
    summary:
        'A scanned dune drawn as points under a budget and coloured by height through a colour map, a point found by a ray, the octree drawn as lines a window at a time, and a dashed route flowing over it.',
    since: '1.0.0-rc.3',
    evidence: 'Point clouds, from a file or a sensor.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['pointcloudnode', 'linesetnode', 'intersectpoints'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/point_cloud_node.dart',
      'packages/flutter3d_core/lib/src/engine/render/point_cloud_pass.dart',
      'packages/flutter3d_core/lib/src/engine/scene/line_set_node.dart',
      'packages/flutter3d_core/lib/src/engine/scene/draw_range.dart',
      'packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart',
    ],
  ),
  Feature(
    id: 'video-on-surface',
    title: 'Video and camera on a surface',
    category: Category.scene,
    summary:
        'A video\'s or a phone camera\'s frames shown on a surface through '
        'one texture that every frame overwrites, YUV converted on the way.',
    since: '1.0.0-rc.3',
    evidence: 'A video or a camera on a surface.',
    evidenceFile: 'packages/flutter3d_app/CHANGELOG.md',
    keywords: <String>['videotexture', 'videoframe'],
    packages: <String>['flutter3d_app', 'flutter3d_core'],
    engineFiles: <String>[
      'packages/flutter3d_app/lib/src/video/video_texture.dart',
      'packages/flutter3d_app/lib/src/video/video_frame.dart',
      'packages/flutter3d_core/lib/src/engine/assets/texture_color_space.dart',
    ],
  ),
  Feature(
    id: 'text-and-billboards',
    title: 'Text and billboards',
    category: Category.scene,
    summary:
        'Labels, sprites and tree cards that turn to the camera, a label '
        'that keeps its size in pixels, and a sprite sheet that plays.',
    since: '1.0.0-rc.3',
    evidence: 'Cards turn to the eye, and text stands in the scene.',
    evidenceFile: 'packages/flutter3d_core/CHANGELOG.md',
    keywords: <String>['textnode', 'billboardnode', 'spritenode'],
    packages: <String>['flutter3d_core', 'flutter3d_app'],
    engineFiles: <String>[
      'packages/flutter3d_core/lib/src/engine/scene/billboard_node.dart',
      'packages/flutter3d_core/lib/src/engine/scene/text_node.dart',
      'packages/flutter3d_core/lib/src/engine/scene/text_atlas.dart',
      'packages/flutter3d_app/lib/src/text/flutter_text_rasterizer.dart',
    ],
  ),
];
