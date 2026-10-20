import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:vector_math/vector_math.dart';

import '../geometry/device_mesh.dart';
import '../render/material.dart';

/// One drawable piece of a model: geometry, appearance, and where it sits
/// relative to the model's own origin.
final class ModelPart {
  /// A part drawing [mesh] with [material] at [transform], the identity when
  /// null; the morph and variant lists default to empty.
  ModelPart({
    required this.mesh,
    required this.material,
    Matrix4? transform,
    this.name,
    this.skinIndex,
    this.flipWinding = false,
    this.morphTexture,
    this.morphTargetCount = 0,
    List<double>? morphWeights,
    List<Aabb3>? morphReaches,
    List<String?>? morphTargetNames,
    Map<int, RenderMaterial>? variantMaterials,
  }) : transform = transform ?? Matrix4.identity(),
       morphWeights = morphWeights ?? const <double>[],
       morphReaches = morphReaches ?? const <Aabb3>[],
       morphTargetNames = morphTargetNames ?? const <String?>[],
       variantMaterials = variantMaterials ?? const <int, RenderMaterial>{};

  /// The geometry, uploaded once and shared by every instance.
  final DeviceMesh mesh;

  /// The appearance in the default variant, bound once at upload and shared
  /// by every instance.
  final RenderMaterial material;

  /// What this part wears in each material variant it takes part in, by
  /// index into `ModelAsset.variants`; [material] in every other one. Bound
  /// once at upload and shared by every instance, the same as [material].
  final Map<int, RenderMaterial> variantMaterials;

  /// Where the part sits relative to the model's own origin.
  final Matrix4 transform;

  /// The part's name from the source file, or null when it has none.
  final String? name;

  /// Index into [ModelAsset.skins], when this part is skinned.
  final int? skinIndex;

  /// Whether [transform] mirrors, so the renderer flips its front-face
  /// winding to keep back-face culling right.
  final bool flipWinding;

  /// This surface's morph deltas, uploaded once and shared by every instance.
  ///
  /// Null for almost every part. The *weights* are not here: they belong to the
  /// node an instance created, so that two copies of one model can wear
  /// different expressions from one upload — see `MorphState`.
  final TextureHandle? morphTexture;

  /// How many targets [morphTexture] holds, which can be fewer than the file
  /// carried when it named more shapes than the shader blends.
  final int morphTargetCount;

  /// The expression this part starts in, before anything animates it.
  final List<double> morphWeights;

  /// How far each target reaches, for the bounds of the node that draws it.
  final List<Aabb3> morphReaches;

  /// What the file called each of the [morphTargetCount] targets, null for
  /// one it did not name; handed to every instance's `MorphState`.
  final List<String?> morphTargetNames;
}
