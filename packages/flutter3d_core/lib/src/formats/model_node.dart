import 'package:flutter3d_core/geometry.dart';
import 'package:vector_math/vector_math.dart';

import 'splat/splat_cloud.dart';

export 'splat/splat_cloud.dart' show SplatColorSpace;

/// One drawable piece of a decoded model.
final class ModelSurface {
  /// A surface drawing [mesh]; a null [transform] is the identity, and
  /// [authoredAttributes] defaults to every attribute of the mesh's layout.
  ModelSurface({
    required this.mesh,
    Matrix4? transform,
    this.materialIndex,
    this.skinIndex,
    this.flipWinding = false,
    this.name,
    this.meshName,
    List<double>? morphWeights,
    Set<String>? authoredAttributes,
    Map<int, int>? variantMaterials,
    this.extensionData = const <String, Object?>{},
    this.meshExtensionData = const <String, Object?>{},
  }) : transform = transform ?? Matrix4.identity(),
       morphWeights = morphWeights ?? const <double>[],
       variantMaterials = variantMaterials ?? const <int, int>{},
       authoredAttributes =
           authoredAttributes ??
           <String>{for (final a in mesh.layout.attributes) a.name};

  /// The geometry drawn, in the surface's own space.
  final MeshData mesh;

  /// Placement relative to the model's own origin.
  final Matrix4 transform;

  /// Index into `ModelDocument.materials`; null when the file gave the
  /// surface no material.
  final int? materialIndex;

  /// The material this surface wears in each variant it takes part in, from
  /// an index into `ModelDocument.variants` to one into
  /// `ModelDocument.materials` — `KHR_materials_variants`' own per-primitive
  /// `mappings`, turned the right way round for a lookup.
  ///
  /// A variant missing here leaves the surface in [materialIndex], which is
  /// what the extension says: a primitive a variant does not mention keeps
  /// its default look. Empty for almost every surface.
  final Map<int, int> variantMaterials;

  /// Index into `ModelDocument.skins`, when this surface is skinned.
  ///
  /// On the surface rather than the node because that is where glTF puts it and
  /// where it belongs: two nodes can draw the same mesh with different skins.
  final int? skinIndex;

  /// True when [transform] mirrors, i.e. has a negative determinant.
  ///
  /// Mirroring reverses on-screen triangle orientation, so the renderer must flip
  /// its front-face winding or backface culling discards exactly the faces meant
  /// to be visible.
  final bool flipWinding;

  /// The surface's name, from the node that places it; null when it has
  /// none.
  final String? name;

  /// The name of the mesh asset [mesh] was built from, distinct from [name].
  ///
  /// glTF separates a node's own name from the mesh it draws — two nodes can
  /// share one mesh under two different names — and [name] here already
  /// prefers the node's, which is what an outliner wants to show. This is the
  /// other one, kept for a writer that wants to say "this surface came from
  /// the asset called X" rather than "the node that draws it is called Y".
  /// Null for a format with no such distinction — OBJ's groups are already
  /// the only name a surface has.
  final String? meshName;

  /// The rest weights of [mesh]'s morph targets: the expression the model wears
  /// before anything animates it.
  ///
  /// On the surface and not on the mesh because a node overrides them — glTF
  /// puts a default on the mesh and lets each node that draws it disagree, so
  /// two copies of one face can start in different moods. Empty for the models
  /// that morph nothing, which is nearly all of them.
  final List<double> morphWeights;

  /// Which of [mesh.layout]'s attribute names the source file actually
  /// declared, as opposed to a value a decoder filled in to satisfy a
  /// requested [VertexLayout].
  ///
  /// **Both decoders in this package fill in slots the file never had.** A
  /// glTF primitive with no `NORMAL` gets a flat one computed from its faces
  /// when the requested layout wants one; one with no `TEXCOORD_0` gets a
  /// vertex zeroed at that slot rather than an attribute the layout does not
  /// have room to omit. OBJ has no tangent record at all, so a requested
  /// tangent is *always* generated. A writer re-exporting the surface reads
  /// this to decide what to write back rather than re-declaring a value that
  /// was never really there.
  ///
  /// Defaults to every name [mesh.layout] has, so a document built by hand —
  /// every test in this repository before `fmt-03`, and any future one that
  /// does not care — behaves as if the whole layout was authored, which is
  /// also what a `.f3d` written before this field existed means when it is
  /// read back.
  final Set<String> authoredAttributes;

  /// The glTF primitive's own `extensions` object, every block as the file
  /// had it, by extension name; empty where it had none. A writer puts the
  /// blocks of extensions it does not write itself back on the primitive,
  /// so a vendor's extension survives a round trip unread. See
  /// [ModelNode.extensionData].
  final Map<String, Object?> extensionData;

  /// The `extensions` object of the glTF mesh this surface's primitive
  /// belongs to, as [extensionData] is the primitive's: shared by every
  /// surface drawn from that mesh, and written back on it.
  final Map<String, Object?> meshExtensionData;
}

/// One level of detail a node offers in place of its own full surface list
/// — `pro-eng-06`'s own row.
///
/// **Surfaces, not sibling nodes.** glTF's own `MSFT_lod` extension names
/// alternate *nodes* of decreasing detail rather than alternate surface
/// lists on one node, which is a real, different shape from this one — a
/// `.f3d` file round-trips [ModelNode.lods] directly; a glTF file does not
/// yet, because doing so correctly means deciding how this node's own
/// surface-level LODs become `MSFT_lod`'s sibling-node ones, and that
/// mapping is not built.
final class ModelLod {
  /// A level drawing [surfaceIndices] up to [maxScreenFraction] of the
  /// screen; [error] null where nobody measured it.
  const ModelLod({
    required this.surfaceIndices,
    required this.maxScreenFraction,
    this.impostor,
    this.error,
  });

  /// The last level a node can fall to — `C4`: a card showing [impostor]'s
  /// baked views in place of any geometry at all.
  ///
  /// **A kind of level, not a separate list**, so a chain reads the way it
  /// is used: the full mesh, the simplified ones, then a picture of it. It is
  /// always the coarsest, and a reader appends it after the surface levels.
  const ModelLod.impostor({
    required ModelImpostor this.impostor,
    required this.maxScreenFraction,
  }) : surfaceIndices = const <int>[],
       error = null;

  /// Indices into `ModelDocument.surfaces`, replacing the node's own
  /// [ModelNode.surfaces] when this level is the one in use. Empty for an
  /// [impostor] level.
  final List<int> surfaceIndices;

  /// The baked views this level draws instead of surfaces, or null for an
  /// ordinary level.
  final ModelImpostor? impostor;

  /// The largest fraction of the screen this level is meant for — a viewer
  /// switches to a coarser level once the node would cover less of the
  /// screen than the next level's own threshold.
  final double maxScreenFraction;

  /// How far this level's surfaces stray from the node's full ones, in the
  /// node's own units — the largest distance between the two surfaces, as
  /// `surfaceDeviation` in `flutter3d_mesh` measures it. Null where nobody
  /// measured: an impostor, a level made by hand, and every level of a file
  /// written before the field existed.
  ///
  /// **What a viewer switches by when it has it.** Projected to the screen it
  /// is how many pixels the level is wrong by from where the camera stands,
  /// which is the question a level of detail answers; [maxScreenFraction] is
  /// a rule of thumb about triangles per pixel and stays as the fallback.
  final double? error;

  @override
  String toString() => impostor == null
      ? 'ModelLod(${surfaceIndices.length} surfaces, '
            'maxScreenFraction: $maxScreenFraction'
            '${error == null ? '' : ', error: $error'})'
      : 'ModelLod($impostor, maxScreenFraction: $maxScreenFraction)';
}

/// A node baked into two octahedral atlases — `C4`.
///
/// [grid] × [grid] views of the node from every direction on the sphere,
/// laid out by the octahedral map (see `impostorEncode` in
/// `flutter3d_core`'s engine), each view an orthographic picture of a sphere
/// of [radius] around [center], in the node's own space.
///
/// **Two images, not one**, because they are read differently: the albedo is
/// colour and sRGB like any base colour texture, the normal-depth one is data
/// — the object-space normal in RGB as `n * 0.5 + 0.5`, and in A how far
/// along the view each texel's surface is, from 0 at the near side of the
/// sphere to 1 at the far side. The albedo's alpha is the coverage.
final class ModelImpostor {
  /// An impostor of [grid] × [grid] views in two images, framing a sphere
  /// of [radius] around a copy of [center].
  ModelImpostor({
    required this.albedoImage,
    required this.normalDepthImage,
    required this.grid,
    required Vector3 center,
    required this.radius,
  }) : center = center.clone();

  /// Index into `ModelDocument.images`.
  final int albedoImage;

  /// Index into `ModelDocument.images`.
  final int normalDepthImage;

  /// Views along each side of the atlas.
  final int grid;

  /// The middle of the sphere every view frames, in the node's own space.
  final Vector3 center;

  /// The sphere's radius — half the side of the card that shows a view.
  final double radius;

  @override
  String toString() =>
      'ModelImpostor(${grid}x$grid views, radius $radius, images '
      '$albedoImage and $normalDepthImage)';
}

/// A cloud of Gaussian splats a node of a decoded model carries — `C1`.
///
/// **Beside the surfaces, not one of them.** A splat primitive is a glTF mesh
/// primitive, but nothing about it is a mesh: no triangles, no material (the
/// extension says the primitive's material is ignored), and a draw of its own
/// through `SplatContributor`. So it is listed here with the node that
/// instantiates it rather than bent into a [ModelSurface] every surface
/// consumer would then have to know to skip.
final class ModelSplat {
  /// [cloud], instantiated by [node]; a null [transform] is the identity.
  ModelSplat({
    required this.node,
    required this.cloud,
    required this.colorSpace,
    Matrix4? transform,
    this.meshIndex,
  }) : transform = transform ?? Matrix4.identity();

  /// Index into `ModelDocument.nodes` of the node that instantiates it.
  final int node;

  /// The splats, in the node's own space, with linear colours whatever
  /// [colorSpace] the file declared — see `gltf_loader_splats.dart`.
  final SplatCloud cloud;

  /// What the file declared, kept for a writer and for anyone who wants to
  /// know why the colours were decoded.
  final SplatColorSpace colorSpace;

  /// The node's placement relative to the model's origin, the same thing
  /// [ModelSurface.transform] is for a surface.
  final Matrix4 transform;

  /// The source mesh's index, when the format has meshes. Two nodes drawing
  /// one mesh share one [cloud].
  final int? meshIndex;

  @override
  String toString() =>
      'ModelSplat(node $node, ${cloud.count} splats, ${colorSpace.name})';
}

/// A node in a decoded model's hierarchy.
///
/// The hierarchy exists so animation has something to target. A flattened list
/// of surfaces with baked transforms is enough to draw a static model, but an
/// animation track says "move node 7", and a node that moves has to carry its
/// subtree with it — which is exactly the information flattening throws away.
///
/// TRS rather than a matrix, because that is what animation interpolates and
/// what `SceneNode` stores.
final class ModelNode {
  /// A node at rest: no translation, no rotation, unit scale and no
  /// children, surfaces or levels unless given.
  ModelNode({
    this.name,
    Vector3? translation,
    Quaternion? rotation,
    Vector3? scale,
    List<int>? children,
    List<int>? surfaces,
    this.extras,
    this.lightIndex,
    this.cameraIndex,
    List<ModelLod>? lods,
    this.extensionData = const <String, Object?>{},
    List<Matrix4>? instances,
  }) : instances = List<Matrix4>.unmodifiable(<Matrix4>[
         for (final m in instances ?? const <Matrix4>[]) m.clone(),
       ]),
       translation = translation ?? Vector3.zero(),
       rotation = rotation ?? Quaternion.identity(),
       scale = scale ?? Vector3(1.0, 1.0, 1.0),
       children = children ?? <int>[],
       surfaces = surfaces ?? <int>[],
       // Growable, not `const`, matching [surfaces]'s own default: glTF's
       // `MSFT_lod` decode appends to this in place as it discovers a node's
       // lower-detail siblings, the same way the scene walk appends to
       // `surfaces` as it discovers primitives.
       lods = lods ?? <ModelLod>[];

  /// The node's name in the file; null when it has none.
  final String? name;

  /// Position relative to the parent node, in metres.
  final Vector3 translation;

  /// Rotation relative to the parent node, a unit quaternion.
  final Quaternion rotation;

  /// Scale per axis relative to the parent node, a factor each.
  final Vector3 scale;

  /// Indices into `ModelDocument.nodes`.
  final List<int> children;

  /// Indices into `ModelDocument.surfaces` drawn at this node.
  final List<int> surfaces;

  /// glTF's own `extras` on this node, carried opaquely — `fmt-19`'s own
  /// row. Nothing here reads a key out of it; a decoder copies the JSON
  /// object verbatim and a writer copies it back, so whatever an authoring
  /// tool put here survives a round trip even though nothing in this engine
  /// interprets it.
  final Map<String, Object?>? extras;

  /// Index into `ModelDocument.lights`, when a `KHR_lights_punctual` light
  /// is attached to this node — `fmt-28`'s own row. Null for the ordinary
  /// node, which is nearly all of them.
  final int? lightIndex;

  /// Index into `ModelDocument.cameras`, when glTF's own `camera` key
  /// names one on this node.
  final int? cameraIndex;

  /// Coarser stand-ins for [surfaces], each good up to its own
  /// [ModelLod.maxScreenFraction] — `pro-eng-06`'s own row. Empty for the
  /// ordinary node, which is nearly all of them, and for every node in a
  /// `.f3d` written before this field existed: the section is absent
  /// rather than empty, and an absent section reads as no LODs for exactly
  /// that file.
  final List<ModelLod> lods;

  /// glTF's own `extensions` object on this node, every block as the file
  /// had it, by extension name — `KHR_lights_punctual` and a vendor's alike;
  /// empty where it had none.
  ///
  /// **Raw, and kept whole.** What the engine reads out of a block it reads
  /// into its own fields ([lightIndex], [lods]), and a writer writes those
  /// blocks from the fields; every other block (an extension no reader
  /// here knows, or one a `GltfExtensionReader` read) is written back
  /// verbatim, so a file passed through the engine keeps it. Every glTF
  /// object the document keeps has one: [ModelSurface] (primitive and
  /// mesh), `SurfaceMaterial`, `TextureBinding`, `EncodedImage`,
  /// `AnimationClip`, [ModelSkin], `ModelCamera`, and
  /// `ModelDocument.sceneExtensionData` and `rootExtensions`.
  final Map<String, Object?> extensionData;

  /// The copies [surfaces] are drawn as, each a placement in the node's own
  /// space; empty for the ordinary node, which draws them once.
  ///
  /// **glTF's `EXT_mesh_gpu_instancing`.** A forest of one tree is one mesh
  /// and a list of where each tree stands, and the file says it that way so
  /// a viewer draws it in one call. A model instantiated in a scene draws
  /// such a node's surfaces as `InstancedMeshNode`s, one copy per entry, and
  /// the glTF writer writes the list back as the extension's `TRANSLATION`,
  /// `ROTATION` and `SCALE`, which is why a placement here is kept to what
  /// those three say: a shear does not survive the trip. Since 1.0.0-rc.3.
  final List<Matrix4> instances;

  /// Returns a new matrix composing [translation], [rotation] and [scale],
  /// scale applied first.
  Matrix4 toMatrix() => Matrix4.compose(translation, rotation, scale);

  @override
  String toString() =>
      'ModelNode(${name ?? 'unnamed'}, '
      '${children.length} children, ${surfaces.length} surfaces'
      '${instances.isEmpty ? '' : ', ${instances.length} instances'})';
}

/// A skeleton: which nodes are joints, and how each undoes the bind pose.
///
/// Indices into `ModelDocument.nodes`, because a joint *is* a node — glTF says
/// so, and it is what makes an animation clip drive a skeleton without the two
/// features knowing about each other. The player writes node transforms; the
/// skin reads them.
final class ModelSkin {
  /// A skin over [joints]. Throws an [ArgumentError] unless there is one
  /// inverse bind matrix per joint.
  ModelSkin({
    required List<int> joints,
    required this.inverseBindMatrices,
    this.skeletonRoot,
    this.name,
    this.extras,
    this.extensionData = const <String, Object?>{},
  }) : joints = List.unmodifiable(joints) {
    if (inverseBindMatrices.length != joints.length) {
      throw ArgumentError(
        'Skin "${name ?? 'unnamed'}" has ${joints.length} joints but '
        '${inverseBindMatrices.length} inverse bind matrices.',
      );
    }
  }

  /// The skin's name in the file; null when it has none.
  final String? name;

  /// Node indices, in the order the vertex attribute addresses them.
  final List<int> joints;

  /// One per joint: the transform that takes a vertex from model space into
  /// that joint's local space at bind time.
  ///
  /// Without it a joint's world transform would move the mesh by the joint's
  /// *absolute* placement rather than by how far it has moved since binding, so
  /// the model would fly apart the moment it was posed.
  final List<Matrix4> inverseBindMatrices;

  /// The node the skeleton hangs from, when the file names one.
  final int? skeletonRoot;

  /// glTF's own `extras` on this skin, carried opaquely — see
  /// [ModelNode.extras] for what that means and why.
  final Map<String, Object?>? extras;

  /// glTF's own `extensions` object on this skin, by extension name —
  /// see [ModelNode.extensionData].
  final Map<String, Object?> extensionData;

  /// Count of joints, and of inverse bind matrices.
  int get jointCount => joints.length;

  @override
  String toString() =>
      'ModelSkin(${name ?? 'unnamed'}, ${joints.length} joints)';
}
