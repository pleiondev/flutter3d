/// The engine's rendering core, with no Flutter SDK behind it.
///
/// **mcp-03n's own split.** `flutter3d` named Flutter in five files out of
/// eighty-nine, all in `engine/assets/`, for one of three reasons:
/// `rootBundle` to read the asset bundle, `kIsWeb` to skip a background
/// isolate the web does not have, and `dart:ui` to decode a PNG or JPEG. The
/// other eighty-four already resolved without it and simply lived in a
/// package that declared the SDK anyway — a modeller's document layer, the
/// tool an agent starts with `dart run`, and a service checking an uploaded
/// asset all want a `Renderer` that draws a frame with none of that behind
/// it.
///
/// **Two libraries sit beside this one, and this one exports both.**
/// `package:flutter3d_core/geometry.dart` is the mesh vocabulary —
/// `MeshData`, `VertexLayout`, shapes, tangents, morph targets, `LocalRay` — and
/// `package:flutter3d_core/formats.dart` is what a model arrives in and leaves
/// in — `ModelDocument`, the glTF/OBJ/STL/`.f3d`/USDZ readers and writers, the
/// FBX refusal, the image and KTX2 codecs. They were two packages of their own
/// once, for callers that wanted a mesh or a `.glb` with no renderer; a plain
/// Dart package costs such a caller nothing it does not import, so a caller
/// that wants only one of them imports only that library.
///
/// `flutter3d` re-exports this package by name — what an application spells,
/// not every format table — and stays the thin shell three things could not
/// leave: `BundleAssetSource` (names `rootBundle`),
/// `assetUriResolver` (the same), and `defaultImageDecoder` (names
/// `dart:ui`) — plus `ModelAsset` and `bindMaterial`/`loadMaterial`, which
/// default to that decoder and stayed beside it so every existing caller of
/// either keeps compiling unchanged. A `dart run` caller with no Flutter SDK
/// reaches the same `uploadEncodedImage` this package exports directly,
/// handing it a decoder of its own.
library;

// This package's own two libraries, below. The foundation, the graphics
// vocabulary and the plugin API its API is written in are not re-exported:
// a caller that spells a `GraphicsDevice`, a `LinearColor` or a
// `RenderAnchor` depends on the package that declares it, or on
// `flutter3d`, whose barrel names what an application spells. The formats
// library's KTX2 reader is `Ktx2Container`, with a raw `vkFormat`; the
// engine's `Ktx2Texture`, below, carries a `TextureFormat`.
export 'formats.dart';
export 'geometry.dart';
// The formats this package writes, for an engine's `FormatRegistry`.
export 'src/core_formats.dart';
// Animation: clips, tracks, sampling, playback. A clip, a track and the mask
// a layer is filtered through are the formats library's, because a clip is
// something a `.glb` carries and a program that reads one has no scene to
// play it in; what is here is what applies a pose.
export 'src/engine/animation/animation.dart';
export 'src/engine/animation/animation_player.dart';
export 'src/engine/animation/animation_target.dart';
export 'src/engine/animation/baked_poses.dart';
// The animation graph, N1: typed parameters, a state machine over clips, and
// the fixed-step evaluation that turns them into a `Pose`.
export 'src/engine/animation/graph/animation_goals.dart';
export 'src/engine/animation/graph/animation_graph.dart';
export 'src/engine/animation/graph/animation_graph_json.dart';
export 'src/engine/animation/graph/animation_parameters.dart';
export 'src/engine/animation/graph/animation_state_machine.dart';
export 'src/engine/animation/inverse_kinematics.dart';
export 'src/engine/animation/pose.dart';
export 'src/engine/animation/skin_blend.dart';
// Assets: the isolate loader, the `dart:io` asset source, the file-relative
// glTF resolver, the KTX2 reader with its HAL formats, and
// `uploadEncodedImage` behind an injected [ImageDecoder]. Not here:
// `ModelAsset`, `bindMaterial`/`loadMaterial` and the two Flutter-named
// sources/resolvers — see this library's own doc comment for why.
export 'src/engine/assets/asset_load_state.dart';
export 'src/engine/assets/asset_source.dart';
export 'src/engine/assets/cell_streamer.dart';
export 'src/engine/assets/device_class.dart';
export 'src/engine/assets/gltf_resolvers.dart';
export 'src/engine/assets/image_decoder.dart';
export 'src/engine/assets/ktx2/ktx2.dart';
export 'src/engine/assets/memory_budget.dart';
export 'src/engine/assets/model_loader.dart';
export 'src/engine/assets/model_part.dart';
export 'src/engine/assets/model_writer.dart';
export 'src/engine/assets/packed_maps.dart';
export 'src/engine/assets/pointer_targets.dart';
export 'src/engine/assets/resource_cache.dart';
export 'src/engine/assets/texture_upload.dart';
export 'src/engine/assets/web_decode_worker.dart' show WebDecodeWorker;
// Debugging: which surfaces fight in depth, what a stage takes, and which
// pass first wrote a bad value; and the shapes a collision world is drawn
// as.
export 'src/engine/debug/collider_draw.dart';
export 'src/engine/debug/depth_conflicts.dart';
export 'src/engine/debug/shader_reflection.dart';
export 'src/engine/debug/value_trace.dart' hide ValueTracerInternals;
// `device_mesh.dart` holds the two types that have met a device —
// `DeviceMesh` and its buffers — and named `flutter3d_hardware` already, so
// nothing about it is more Flutter-shaped for living here than the render
// graph is.
export 'src/engine/geometry/device_mesh.dart';
// Rendering.
export 'src/engine/platform/files.dart' show isMissingFile;
export 'src/engine/platform/platform_feature.dart';
export 'src/engine/render/adaptive_quality.dart';
export 'src/engine/render/adaptive_scale.dart';
export 'src/engine/render/cluster_draws.dart';
export 'src/engine/render/compute_step.dart'
    hide
        inexactOperationsIn,
        kernelNeeds,
        placeComputeRequest,
        prepareForThisFrame;
export 'src/engine/render/debug_draw.dart';
export 'src/engine/render/debug_draw_gizmos.dart';
export 'src/engine/render/device_resources.dart';
export 'src/engine/render/draw_journal.dart'
    hide DrawJournalInternals, engineDrawJournal;
export 'src/engine/render/empty_frame.dart';
export 'src/engine/render/environment_map.dart';
export 'src/engine/render/field_pass.dart';
export 'src/engine/render/field_upload.dart';
export 'src/engine/render/frame_capture.dart';
export 'src/engine/render/frame_graph.dart';
export 'src/engine/render/frame_history.dart'
    hide FrameHistoryInternals, engineFrameHistory;
export 'src/engine/render/frame_plan.dart';
export 'src/engine/render/frame_resources.dart' hide FrameResourcesInternals;
export 'src/engine/render/frame_view.dart';
export 'src/engine/render/frame_work_budget.dart';
export 'src/engine/render/fullscreen_effect.dart';
export 'src/engine/render/key_sort.dart';
export 'src/engine/render/light_types.dart' hide LightTypesInternals;
export 'src/engine/render/lighting_model_addon.dart';
export 'src/engine/render/material.dart'
    hide RenderMaterialInternals, engineMaterialSortIds;
export 'src/engine/render/memory_report.dart';
export 'src/engine/render/mesh_overlay.dart';
export 'src/engine/render/mirror_view.dart';
export 'src/engine/render/pass_contribution.dart';
export 'src/engine/render/pass_contributor.dart'
    hide ContributorRegistry, FramePassState, newReactiveFrame;
export 'src/engine/render/photo_capture.dart';
export 'src/engine/render/physical_sky.dart' show PhysicalSky, PhysicalSkyRay;
export 'src/engine/render/pipeline_nodes.dart';
export 'src/engine/render/point_cloud_pass.dart';
export 'src/engine/render/probe_faces.dart';
export 'src/engine/render/procedural_texture.dart';
export 'src/engine/render/quality_table.dart';
export 'src/engine/render/render_hooks.dart' hide RenderHooksInternals;
export 'src/engine/render/render_list.dart' hide DrawItem, RenderList;
export 'src/engine/render/render_node.dart' hide FrameContextInternals;
export 'src/engine/render/render_step_addon.dart';
export 'src/engine/render/render_view.dart' hide CameraViewInternals;
export 'src/engine/render/renderer.dart'
    hide RendererInternals, RendererStepsTakeovers, RenderStepInternals;
export 'src/engine/render/shadow_slots.dart';
export 'src/engine/render/sky_settings.dart';
export 'src/engine/render/splat_contributor.dart';
export 'src/engine/render/splat_lod.dart';
export 'src/engine/render/splat_sort.dart';
export 'src/engine/render/splat_sort_gpu.dart';
export 'src/engine/render/value_range.dart';
export 'src/engine/render/view_layers.dart';
export 'src/engine/render/view_model_node.dart';
// The scene graph and everything that walks it.
export 'src/engine/scene/atmosphere.dart';
export 'src/engine/scene/billboard_node.dart';
export 'src/engine/scene/bvh.dart';
export 'src/engine/scene/camera_node.dart';
export 'src/engine/scene/decal_node.dart';
export 'src/engine/scene/fog_volume_node.dart';
export 'src/engine/scene/free_look.dart';
export 'src/engine/scene/impostor_node.dart';
export 'src/engine/scene/instanced_mesh_node.dart';
export 'src/engine/scene/irradiance_field.dart';
export 'src/engine/scene/irradiance_gather.dart';
export 'src/engine/scene/light_node.dart';
export 'src/engine/scene/line_set_node.dart';
export 'src/engine/scene/line_strip_node.dart';
export 'src/engine/scene/lod_group.dart';
export 'src/engine/scene/mesh_node.dart';
export 'src/engine/scene/morph_state.dart' hide holdMorphState;
export 'src/engine/scene/occlusion/hi_z_occlusion.dart' hide engineHiZOcclusion;
export 'src/engine/scene/occlusion/occlusion_buffer.dart';
export 'src/engine/scene/occlusion/occlusion_test.dart'
    hide OcclusionQueryInternals;
export 'src/engine/scene/occlusion/scene_depth_reading.dart'
    show SceneDepthReading, SceneDepthSample;
export 'src/engine/scene/occlusion/software_occlusion.dart';
export 'src/engine/scene/orbit_controller.dart';
export 'src/engine/scene/planar_reflector_node.dart';
export 'src/engine/scene/point_cloud_node.dart';
export 'src/engine/scene/posed_mesh.dart';
export 'src/engine/scene/projection.dart';
export 'src/engine/scene/raycaster.dart';
export 'src/engine/scene/reflection_probe_node.dart';
export 'src/engine/scene/scene.dart' hide SceneRegistry;
export 'src/engine/scene/scene_binding.dart';
export 'src/engine/scene/scene_document.dart';
export 'src/engine/scene/scene_graph.dart'
    hide LightBuffer, SceneRegistry, ShaderLightType;
export 'src/engine/scene/scene_node.dart'
    hide
        SceneNodeInternals,
        noteSceneChange,
        sceneAncestorWalks,
        sceneChangeEpoch;
export 'src/engine/scene/scene_spheres.dart';
export 'src/engine/scene/screen_bounds.dart';
export 'src/engine/scene/skeleton.dart';
export 'src/engine/scene/sky.dart';
export 'src/engine/scene/sky_gradient.dart';
export 'src/engine/scene/text_atlas.dart';
export 'src/engine/scene/text_node.dart';
