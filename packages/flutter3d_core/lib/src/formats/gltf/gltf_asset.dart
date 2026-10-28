import '../animation/animation_clip.dart';
import '../model_document.dart';

/// The decoded result of a glTF or GLB file.
///
/// A [ModelDocument], so materials, images and surfaces use the shared
/// abstraction rather than glTF-specific types: the uploader and the OBJ decoder
/// then speak the same language, and glTF-shaped concepts stay inside the decoder.
final class GltfAsset extends ModelDocument {
  /// A decoded file; every list not given is empty and [asset] null.
  const GltfAsset({
    required this.surfaces,
    required this.materials,
    required this.images,
    required this.warnings,
    required this.nodes,
    required this.roots,
    this.animations = const <AnimationClip>[],
    this.skins = const <ModelSkin>[],
    this.lights = const <ModelLight>[],
    this.cameras = const <ModelCamera>[],
    this.splats = const <ModelSplat>[],
    this.lines = const <ModelLines>[],
    this.imageLights = const <ModelImageLight>[],
    this.sceneImageLight,
    this.rootExtensions = const <String, Object?>{},
    this.sceneExtensionData = const <String, Object?>{},
    this.asset,
    this.variants = const <String>[],
  });

  /// The default scene's `extensions` object, unmodifiable.
  @override
  final Map<String, Object?> sceneExtensionData;

  @override
  final List<String> variants;

  @override
  final List<ModelSurface> surfaces;

  @override
  final List<SurfaceMaterial> materials;

  @override
  final List<EncodedImage> images;

  @override
  final List<String> warnings;

  /// The real glTF hierarchy, not the flat default: animation targets nodes by
  /// index, and a node that moves has to take its subtree with it.
  @override
  final List<ModelNode> nodes;

  @override
  final List<int> roots;

  @override
  final List<AnimationClip> animations;

  @override
  final List<ModelSkin> skins;

  @override
  final List<ModelLight> lights;

  @override
  final List<ModelCamera> cameras;

  /// `KHR_gaussian_splatting` primitives, one per node that draws one.
  @override
  final List<ModelSplat> splats;

  /// `LINES`, `LINE_STRIP`, `LINE_LOOP` and `POINTS` primitives, one per node
  /// that draws one, strips and loops rewritten as segments.
  @override
  final List<ModelLines> lines;

  /// `EXT_lights_image_based`'s lights.
  @override
  final List<ModelImageLight> imageLights;

  /// The light the default scene names through `EXT_lights_image_based`.
  @override
  final int? sceneImageLight;

  /// The root `extensions` object, unmodifiable.
  @override
  final Map<String, Object?> rootExtensions;

  @override
  final DocumentAsset? asset;

  @override
  String toString() =>
      'GltfAsset(${surfaces.length} surfaces, $vertexCount '
      'vertices, $triangleCount triangles, ${materials.length} materials, '
      '${images.length} images, ${nodes.length} nodes, '
      '${animations.length} animations)';
}
