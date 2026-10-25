import 'dart:typed_data';

import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:vector_math/vector_math.dart';

import '../render/material.dart';
import 'draw_range.dart';
import 'morph_state.dart';
import 'scene.dart';
import 'scene_node.dart';
import 'skeleton.dart';

export 'draw_range.dart';

/// How a mesh takes part in the shadow passes.
///
/// **Two states were one too few in both directions.** A boolean says a mesh
/// casts or does not, and two ordinary situations fit neither: a single-sided
/// wall recorded from its light-facing side only leaks light along its seam,
/// and a proxy occluder — a coarse box standing in for a detailed tree, or the
/// unseen half of a level — should cast without being drawn. Both were
/// expressible only by building a second scene.
///
/// A `final class` with const instances rather than an enum, so a mode added
/// later does not break a `switch` outside. [name] is its wire name.
final class ShadowCastingMode {
  const ShadowCastingMode._(this.name);

  /// The stable name, as a file or a tool writes it.
  final String name;

  /// Drawn into the shadow maps and into the colour image. The default.
  static const ShadowCastingMode on = ShadowCastingMode._('on');

  /// Drawn into the colour image and into no shadow map.
  ///
  /// What a ground plane wants: it receives a shadow and casts none. What
  /// anything following the camera wants too — a weapon view model has no
  /// business in a light's view.
  static const ShadowCastingMode off = ShadowCastingMode._('off');

  /// Cast from every face, whatever `ShadowSettings.casterFaces` (the lamps)
  /// or `ShadowSettings.directionalCasterFaces` (the sun) says.
  ///
  /// For geometry that is a surface rather than a body: a single-sided wall, a
  /// fence, an open shell. Recording only the light-facing side of one leaves
  /// the shadow with nothing behind it and light leaks through the seam; this
  /// records both sides at the cost of the acne the biases are there to hold
  /// off.
  ///
  /// A node whose material is `doubleSided` casts this way already, without
  /// being set to it — see [MeshNode.castsShadowFromEveryFace]. This mode is
  /// for a surface whose material is not: a wall drawn from one side only.
  static const ShadowCastingMode doubleSided = ShadowCastingMode._(
    'doubleSided',
  );

  /// Drawn into the shadow maps and never into the colour image.
  ///
  /// A proxy occluder. The cheap box that casts the expensive tree's shadow,
  /// or the geometry off the edge of the frame that has to keep the sun off
  /// what is in it.
  static const ShadowCastingMode shadowsOnly = ShadowCastingMode._(
    'shadowsOnly',
  );

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static ShadowCastingMode? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Every mode.
  static const List<ShadowCastingMode> values = <ShadowCastingMode>[
    on,
    off,
    doubleSided,
    shadowsOnly,
  ];

  @override
  String toString() => 'ShadowCastingMode.$name';

  /// Whether a shadow pass draws this.
  bool get casts => this != off;

  /// Whether the colour pass draws this.
  bool get drawsColor => this != shadowsOnly;

  /// Whether this ignores `ShadowSettings.casterFaces` and
  /// `ShadowSettings.directionalCasterFaces` and records every face.
  bool get castsFromEveryFace => this == doubleSided;
}

/// A node that draws a mesh.
///
/// The geometry is a [MeshGeometry] rather than a `GpuMesh`, which is what keeps
/// this whole layer free of the graphics backend: bounds, culling, framing and picking
/// need no device, and requiring one would mean none of them could be tested
/// without a GPU. The renderer is the place that cares whether the geometry has
/// actually been uploaded.
base class MeshNode extends SceneNode {
  /// A node drawing [mesh] with [material], called [name].
  MeshNode(MeshGeometry mesh, this.material, {super.name}) : _mesh = mesh;

  /// The geometry drawn, held on the CPU side; the renderer uploads it.
  /// May be replaced, and a different one invalidates this node's bounds:
  /// nothing has to call [markBoundsDirty] after it.
  MeshGeometry get mesh => _mesh;

  set mesh(MeshGeometry value) {
    if (identical(value, _mesh)) return;
    _mesh = value;
    markBoundsDirty();
  }

  MeshGeometry _mesh;

  /// The appearance the geometry is drawn with. May be replaced.
  RenderMaterial material;

  /// Multiplies this node's colour and opacity, over whatever its material
  /// says: white is the material as it is, `(1, 0.3, 0.3, 1)` a red flash,
  /// `(1, 1, 1, 0.5)` half faded out.
  ///
  /// **Per node, over a shared material.** A hundred tankers share one
  /// material; flashing the one that was hit, or fading the one sinking,
  /// meant a material of its own made for the moment. The colour is linear,
  /// as a vertex colour and an instance colour are, and is applied on the
  /// material's base colour for this node's draw alone.
  ///
  /// **Below one alpha, the node is drawn blended**, in the transparent pass
  /// and sorted with it, whatever its material's own alpha mode. A node at
  /// any other tint than white is drawn on its own, never folded into an
  /// automatic batch.
  ///
  /// Assigned whole (`node.tint = LinearColor(1, 0.4, 0.4)`); it was a
  /// `Vector4` changed in place before 1.0.
  LinearColor tint = LinearColor.white;

  /// Whether [tint] changes anything.
  bool get isTinted =>
      tint.r != 1.0 || tint.g != 1.0 || tint.b != 1.0 || tint.a != 1.0;

  /// This node's own values for its material's parameters, over the
  /// material's: what a draw of this node binds is
  /// `material.parameters` with these on top — [parametersFor]. Null, the
  /// default, is the material as it is.
  ///
  /// **How a hundred rocks share one material and one glows**: the material
  /// is one object, its uniforms one map, and the glowing rock says its own
  /// glow here. Give it the material's schema to have its values checked:
  /// `MaterialParameters(schema: schema)` starts at the defaults and so
  /// overrides every parameter; an empty `MaterialParameters` overrides only
  /// what is set on it. A node with overrides is drawn on its own, never
  /// folded into an automatic batch.
  MaterialParameters? parameters;

  /// What a draw of this node through [material] binds as its parameters:
  /// [material]'s own map when this node overrides nothing, and otherwise
  /// that map with [parameters] on top, in a map this node keeps and fills
  /// again on each call. The material's map is never written.
  Map<String, Float32List> parametersFor(RenderMaterial material) {
    final own = parameters;
    if (own == null || own.isEmpty) return material.parameters.uniforms;
    return _mergedParameters
      ..clear()
      ..addAll(material.parameters.uniforms)
      ..addAll(own.uniforms);
  }

  final Map<String, Float32List> _mergedParameters = <String, Float32List>{};

  /// Whether [parameters] overrides anything.
  bool get overridesParameters => !(parameters?.isEmpty ?? true);

  /// How much of this node is drawn while its `LodGroup` cross-fades it
  /// with a neighbouring level — `A1.3`. One, the default, is all of it.
  ///
  /// **The share of the pixels, for an opaque surface**, and its sign says
  /// which end of one shared pattern they are taken from: positive the low
  /// end, which the finer of the two levels takes, negative the high end,
  /// which the coarser takes. Two levels at `w` and `-(1 - w)` then cover
  /// each pixel exactly once between them, and neither has to be sorted or
  /// blended — the renderer makes the cut in a depth pre-draw, so the lit
  /// stage keeps its early depth. **For a transparent one it is opacity**,
  /// its size multiplying the material's alpha.
  ///
  /// Set by the group each frame it chooses; a node that belongs to no group
  /// keeps one. A node part way through a fade is drawn on its own, never
  /// folded into an automatic batch.
  double lodFade = 1.0;

  /// Whether this draws in the transparent pass: its material blends, or
  /// [tint] fades it.
  bool get drawsTransparent => material.isTransparent || tint.a < 1.0;

  /// The colour this node is ringed in under `RenderSettings.highContrast`,
  /// or null — the default — for no ring — `N9`.
  ///
  /// **A role, not a look.** What a game marks here is what a player has to
  /// find in a grey world: the monsters, the pickups, the way out, each in the
  /// colour its role has in the game's own settings. Linear, like [tint] and
  /// every colour the engine takes (`color.toLinear()` for a Flutter
  /// `Color`); the ring is drawn on the finished picture, so it is encoded
  /// to the display there and comes out the colour the player picked from a
  /// swatch.
  ///
  /// **Null costs nothing**, and that is the shape of the feature: the pass
  /// that writes these is drawn for marked nodes alone and skipped on a frame
  /// with none, and with the look off nothing reads this at all, so a game
  /// can leave its marks set for the player who turns the look on. Per mesh,
  /// as [layerMask] is, since a render list asks the node it draws and not its
  /// parents: a model is marked by walking it.
  LinearColor? outlineColor;

  /// What this mesh writes into the node mask, `FrameResourceIds.nodeMask`,
  /// where the scene shows it, or null — the default — for nothing. Since
  /// 1.0.0-rc.3.
  ///
  /// **Data for a pass of the application's own**, read with
  /// `FullscreenEffect(readsNodeMask: true)`: the part of a configurator a
  /// shopper picked, to glow or outline; the enemies a scanner shows. The
  /// channels are written as given, clamped to nought and one, not encoded
  /// for a display, so a pass may use them as weights or as an id. Hidden
  /// parts write nothing. Per mesh, as [outlineColor] is, and as free: no
  /// node reads the mask, nothing draws it.
  LinearColor? maskColor;

  /// The skeleton deforming this mesh, when it is skinned.
  ///
  /// Null for the overwhelming majority of meshes, and the renderer branches on
  /// it to pick the skinned vertex shader — the layout and the shader are one
  /// decision, so a mesh either has both or neither.
  ///
  /// A different one invalidates this node's bounds, as [mesh] does.
  Skeleton? get skeleton => _skeleton;

  set skeleton(Skeleton? value) {
    if (identical(value, _skeleton)) return;
    _skeleton = value;
    markBoundsDirty();
  }

  Skeleton? _skeleton;

  /// The shapes this mesh blends towards, and how much of each.
  ///
  /// Null for almost every mesh. Set by whatever uploaded the geometry — see
  /// `MorphTexture` — and driven by an animation clip's weights track, or by a
  /// game writing into [morphWeights] directly, which is how a face is put into
  /// an expression that no clip carries.
  ///
  /// On the node rather than on the geometry because two copies of one model
  /// must be able to wear different expressions: the deltas are shared and the
  /// weights are not, exactly as a skeleton's matrices are per instance while
  /// its mesh is not.
  ///
  /// A different one invalidates this node's bounds, as [mesh] does, and so
  /// does a weight written on the one held while this node is in a scene.
  MorphState? get morph => _morph;

  set morph(MorphState? value) {
    final old = _morph;
    if (identical(value, old)) return;
    if (old != null) holdMorphState(old, this, held: false);
    if (value != null) holdMorphState(value, this);
    _morph = value;
    markBoundsDirty();
  }

  MorphState? _morph;

  /// What each target is worth right now, from nought to one.
  ///
  /// Empty when nothing morphs. For a game putting a face into an expression
  /// by hand — the shortcut past `morph!.weights` that also answers for a mesh
  /// with no targets, so a caller writing a HUD or a debug slider need not
  /// branch. Nothing in this repository reaches for it yet: no model here
  /// carries morph targets, and the one that will is the point of the feature.
  List<double> get morphWeights => morph?.weights ?? const <double>[];

  /// Whether this mesh's vertex colour is its place in a lightmap.
  ///
  /// The renderer branches on it to pick the lightmapped vertex shader, the
  /// way it does on [skeleton] for the skinned one: the same layout, read
  /// with `color.xy` as a coordinate and the tint held at white. A level's
  /// brush batches set it when the level came with a map; nothing else does.
  bool lightmapped = false;

  /// How far the surface reaches from its joints, **in the mesh's own units**.
  ///
  /// Used to pad the skinned bounds. Zero would cull a character by the box
  /// around its bones, clipping the mesh hanging off them; measured from the
  /// bind pose at instantiation, so it costs nothing per frame.
  ///
  /// The units are the trap, and they cost this repository an afternoon. A
  /// skinned mesh's vertex positions are in the rig's authoring space, which is
  /// a hundredth of a metre for both models here — so the radius measured off
  /// the buffer is a couple of centimetres for a body that reaches half a metre
  /// off the bone. Taken as metres it padded the bone box by nothing at all,
  /// and a monster you were standing next to blinked out whenever the camera
  /// turned. [Skeleton.skinScale] is what carries it out into the world, and
  /// [_refreshBounds] applies it.
  ///
  /// A different reach invalidates this node's bounds, as [mesh] does.
  double get skinReach => _skinReach;

  set skinReach(double value) {
    if (value == _skinReach) return;
    _skinReach = value;
    markBoundsDirty();
  }

  double _skinReach = 0.0;

  /// How this node takes part in the shadow passes.
  ///
  /// Separate from [isVisible] because the two questions differ: a ground plane
  /// should receive shadows without casting one, and anything that follows the
  /// camera has no business in a light's view at all.
  ShadowCastingMode get shadowCasting => _shadowCasting;

  set shadowCasting(ShadowCastingMode mode) {
    if (mode == _shadowCasting) return;
    _shadowCasting = mode;
    // A static caster is drawn into the static half of the cube atlas once and
    // kept for as long as the rows stay put, so changing how it casts changes
    // pixels nothing would otherwise redraw. The same trap `StaticBakeKey`
    // exists for, arriving from the node instead of from the settings.
    if (shadowIsStatic) scene?.invalidateStaticShadows();
  }

  ShadowCastingMode _shadowCasting = ShadowCastingMode.on;

  /// Hiding a static caster takes it out of a bake nothing would redraw, for
  /// the reason [shadowCasting] gives: without this its shadow stayed on the
  /// walls after the object was gone. Hiding a *parent* of one is not seen
  /// here — call `Scene.invalidateStaticShadows` for that.
  @override
  set isVisible(bool value) {
    if (value == isVisible) return;
    super.isVisible = value;
    if (shadowIsStatic) scene?.invalidateStaticShadows();
  }

  /// Whether this node is drawn into the shadow maps.
  ///
  /// A two-state view of [shadowCasting], kept because every level document,
  /// every application and every test in this repository was written against
  /// it. Reading it asks only whether the node casts at all, so a
  /// [ShadowCastingMode.shadowsOnly] proxy reads as true; writing it moves
  /// between [ShadowCastingMode.on] and [ShadowCastingMode.off] and forgets a
  /// finer mode that was set, which is why new code sets [shadowCasting].
  bool get castsShadow => shadowCasting.casts;

  set castsShadow(bool value) =>
      shadowCasting = value ? ShadowCastingMode.on : ShadowCastingMode.off;

  /// Whether the shadow passes record every face of this node rather than the
  /// side `ShadowSettings.casterFaces` names for a lamp, or
  /// `ShadowSettings.directionalCasterFaces` for the sun.
  ///
  /// The node asks for it with [ShadowCastingMode.doubleSided], or its
  /// material has no back to cull. A `doubleSided` material is a surface seen
  /// from both sides — a cloth, a leaf card, a sail — and culling one side of
  /// it in the shadow pass casts the shadow of whichever half happens to face
  /// away from the light: a sheet over a ball threw a detached crescent
  /// rather than its outline. So the shadow pass takes its cull from the
  /// material.
  bool get castsShadowFromEveryFace =>
      shadowCasting.castsFromEveryFace || material.doubleSided;

  /// Whether this node is shaded by what see-through casters let through to
  /// the sun — `ShadowSettings.translucentCasters`. True by default.
  ///
  /// The atlas keeps the colour a pane or a liquid gives the light and not
  /// where along the ray it gave it, so a surface standing *in front of* a
  /// translucent caster, between it and the sun, is shaded as if it stood
  /// behind. Most scenes never put anything there; one that does — a label
  /// wrapped round a glass, a card painted with the light under a lens —
  /// turns it off for that surface.
  bool receivesTranslucentShadows = true;

  /// Whether this caster never moves.
  ///
  /// A dungeon's walls do not, and their contribution to a point light's cube
  /// map can be rendered once at load instead of six times a frame. Everything
  /// else — a monster, a door, a pickup that spins — has to be redrawn, so the
  /// two are kept in separate maps and the shader takes whichever occluder is
  /// nearer.
  ///
  /// False by default, which is the safe way round: a mover wrongly marked
  /// static leaves its shadow behind when it moves, and that is a bug nobody
  /// looks for. A static thing wrongly left dynamic merely costs a redraw.
  bool shadowIsStatic = false;

  /// Where this node is drawn among the others, on top of its material's
  /// [RenderMaterial.drawBucket] — `P7`.
  ///
  /// **Per node, because the bucket is per material.** Two nodes sharing a
  /// material — a decal card and the wall it marks, a ghost and the player it
  /// replays — could not be put in an order without giving one a copy of the
  /// material, and a copy breaks the batching, the material's sort id and
  /// every edit made to the original afterwards. The two are added, and the
  /// sum outranks every other sort term in both halves of the list: lower
  /// first, the same within a half in the order the view's sort mode gives.
  /// The usable sum is −128 to 127 and is clamped beyond it.
  ///
  /// Nought by default, which leaves every scene drawn as it was. Nodes of
  /// different orders are never merged into one instanced draw.
  int drawOrder = 0;

  /// The run of [mesh]'s indices this node draws, or null — the default —
  /// for all of them.
  ///
  /// **A slicer's layers 1 to N of one buffer**: the mesh is uploaded once
  /// and each draw reads a window of its indices, so moving the window costs
  /// nothing but the next frame. See [DrawRange] for which passes draw which
  /// window. A node with a range is drawn on its own, never folded into an
  /// automatic batch, and a split mesh's clusters are not culled under one:
  /// the window is of the whole buffer.
  DrawRange? drawRange;

  /// Skips frustum culling for this node.
  ///
  /// Worth setting on anything that follows the camera, such as a skybox, whose
  /// bounds do not describe where it actually ends up on screen.
  bool frustumCulled = true;

  /// Whether `RenderSettings.clipping` cuts this node.
  ///
  /// True by default, so a section cut takes the whole model; false keeps a
  /// node whole through every cut — the floor the cut part stands on, a
  /// label, the handle the user drags the cut with. `Raycaster.clipping`
  /// reads the same flag, so a node kept whole is hit whole.
  bool clippable = true;

  /// Whether this mesh hides what is behind it from the software occlusion
  /// test — `C2`, `RenderSettings.occlusion` set to `OcclusionMode.software`.
  ///
  /// False by default, and meant for the few big opaque things a view is
  /// mostly made of: walls, buildings, terrain. Each one marked costs its
  /// triangles on the CPU every frame it is in view, so a scene where
  /// everything occludes pays for a second rasteriser and saves little more
  /// than one where the walls alone do. A frame draws at most
  /// `SoftwareOcclusion.triangleBudget` occluder triangles, the largest on
  /// screen first.
  ///
  /// A transparent, cut-out or depth-less material never occludes whatever
  /// this says, and neither does a skinned or morphing mesh without an
  /// [occluderMesh]: its triangles are not where its vertices say.
  bool occluder = false;

  /// The triangles to occlude with in place of [mesh]'s, in the same local
  /// space. A box standing in for a detailed building, or the walls of a
  /// room without its furniture. Null occludes with the mesh's own triangles,
  /// which have to be on the CPU (`MeshGeometry.source`) to be used at all.
  ///
  /// Must lie *inside* what the mesh draws: an occluder bigger than its mesh
  /// hides things through the gap between them.
  MeshData? occluderMesh;

  final Aabb3 _sceneBounds = Aabb3();
  final Vector3 _boundsCenter = Vector3.zero();
  double _boundsRadius = 0.0;
  bool _mirrored = false;

  final Matrix4 _normalMatrix = Matrix4.identity();
  int _normalVersion = -1;

  /// The transform version the cached bounds were computed from. Since the scene
  /// matrix is the only thing that invalidates them, its version is the whole
  /// cache key.
  int _boundsVersion = -1;

  /// `MorphState.version` the bounds were fitted to, so a changed expression
  /// refits them.
  int _boundsShape = -1;

  /// The skeleton pose the cached bounds were computed from, for skinned meshes.
  int _poseVersion = -1;
  MeshGeometry? _boundsMesh;

  /// [MeshGeometry.version] the bounds were fitted to, so a mesh overwritten
  /// in place refits them.
  int _boundsMeshVersion = -1;

  /// What this node occupies in its own space, before the scene transform.
  ///
  /// The mesh's bounds, unless a subclass draws more than the mesh — an
  /// instanced batch is the mesh at many places, and its extent is theirs.
  ///
  /// Live: the mesh's own bounds, read-only by contract.
  Aabb3 get localBounds => mesh.bounds;

  /// Says the cached bounds no longer describe the node.
  ///
  /// For bounds that change with nothing assigned: a subclass whose
  /// [localBounds] moves on its own. A mesh overwritten in place
  /// (`DeviceMesh.overwriteVertices`) needs none: its version is compared. Assigning [mesh],
  /// [skeleton], [morph] or [skinReach], and writing a weight on [morph],
  /// invalidate the bounds on their own; nobody calls this for them.
  ///
  /// Advances [sceneChangeEpoch] as well, because a reader holding an
  /// epoch is asking "is anything I derived from bounds stale?", and bounds
  /// gone stale without a transform saying so is what this reports.
  ///
  /// **Only while the node is in a scene**, which is not a nicety. Nothing
  /// derives anything from a node no scene holds, and `gfx-67n`'s batcher fills
  /// a detached node once per run per frame: advancing the epoch there would
  /// invalidate every cached scene transform in the scene halfway through
  /// encoding it, which is the whole of `gfx-65n` undone by a node that is not
  /// even being drawn as itself.
  void markBoundsDirty() {
    _boundsVersion = -1;
    _poseVersion = -1;
    if (scene != null) noteSceneChange();
  }

  /// Scene-space axis-aligned bounds, recomputed only when the transform changes.
  ///
  /// Live: the object's own cache, read-only by contract.
  Aabb3 get sceneBounds {
    _refreshBounds();
    return _sceneBounds;
  }

  /// What a subtree bound has to contain on this node's account — `gfx-66n`.
  ///
  /// Live: the object's own cache, read-only by contract.
  @override
  Aabb3? get ownBounds => sceneBounds;

  @override
  bool get hasCullableOwnBounds => frustumCulled;

  /// Center of the scene bounding sphere used for the cheap culling test.
  ///
  /// Live: the object's own cache, read-only by contract.
  Vector3 get sceneBoundsCenter {
    _refreshBounds();
    return _boundsCenter;
  }

  /// In metres.
  double get sceneBoundsRadius {
    _refreshBounds();
    return _boundsRadius;
  }

  /// Inverse-transpose of the scene matrix, for transforming normals.
  ///
  /// Cached on the node rather than recomputed per draw: an invert plus a
  /// transpose costs about 21 ns, which is 1.07 ms across 50 000 draws — pure
  /// waste for anything that did not move since last frame. Keyed on
  /// [matrixVersion], so it refreshes exactly when the transform does.
  ///
  /// mat3(model) would be enough while the scale stays uniform, but glTF nodes and
  /// user code both produce non-uniform scale, and that skews normals.
  ///
  /// Live: the object's own cache, read-only by contract.
  Matrix4 get sceneNormalMatrix {
    final version = matrixVersion;
    if (version != _normalVersion) {
      _normalMatrix.setFrom(sceneMatrix);
      _normalMatrix.invert();
      _normalMatrix.transpose();
      _normalVersion = version;
    }
    return _normalMatrix;
  }

  /// True when the scene transform mirrors, i.e. its determinant is negative.
  ///
  /// Mirroring reverses on-screen triangle orientation, so the renderer has to
  /// flip its front-face winding for this node or backface culling discards
  /// exactly the faces meant to be visible. Cached with the bounds because both
  /// are invalidated by the same thing.
  bool get isSceneMirrored {
    _refreshBounds();
    return _mirrored;
  }

  /// The longest half-extent of [box] measured from the origin, for the one
  /// caller that wants a radius where this file otherwise deals in boxes.
  static double _longestHalfExtent(Aabb3 box) {
    var worst = 0.0;
    for (final value in <double>[
      box.min.x.abs(),
      box.min.y.abs(),
      box.min.z.abs(),
      box.max.x.abs(),
      box.max.y.abs(),
      box.max.z.abs(),
    ]) {
      if (value > worst) worst = value;
    }
    return worst;
  }

  void _refreshBounds() {
    final skin = skeleton;
    if (skin != null) {
      // A skinned mesh's own bounds describe the bind pose, which is not where
      // the animation has put it. The joints are, so cull against those.
      //
      // Keyed on the expression as well as the pose: the reach below grows
      // with the morph, and a face that opened its jaw on a character standing
      // still kept the box it had with its mouth shut.
      final stamp = skin.poseVersion;
      final expression = morph?.version ?? 0;
      if (stamp == _poseVersion &&
          mesh == _boundsMesh &&
          expression == _boundsShape) {
        return;
      }
      _poseVersion = stamp;
      _boundsMesh = mesh;
      _boundsShape = expression;
      // The rigid path's cache no longer describes what is stored here, so a
      // skeleton taken away later recomputes rather than returning this box.
      _boundsVersion = -1;

      // The morph's reach rides with the skin's: a morphed vertex is moved in
      // the mesh's rest pose and then posed, so it can end up that much further
      // from every joint than the bind pose said. A skeleton's allowance is one
      // radius rather than a box — it is applied around joints that may point
      // anywhere — so the growth's longest half-extent is what it is told.
      final morphing = morph;
      final grown = morphing == null || !morphing.grows
          ? 0.0
          : _longestHalfExtent(morphing.growth);
      final bounds = skin.computeBounds(
        reach: (skinReach + grown) * skin.skinScale,
      );
      _sceneBounds.min.setFrom(bounds.min);
      _sceneBounds.max.setFrom(bounds.max);
      _boundsCenter
        ..setFrom(bounds.min)
        ..add(bounds.max)
        ..scale(0.5);
      _boundsRadius = ((bounds.max - bounds.min)..scale(0.5)).length;
      _mirrored = sceneMatrix.determinant() < 0.0;
      return;
    }

    final version = matrixVersion;
    final expression = morph?.version ?? 0;
    final meshVersion = mesh.version;
    if (version == _boundsVersion &&
        mesh == _boundsMesh &&
        meshVersion == _boundsMeshVersion &&
        expression == _boundsShape) {
      return;
    }
    _boundsShape = expression;
    _boundsMeshVersion = meshVersion;

    // Transforming the eight corners is necessary: rotating an AABB and taking
    // the extents of the result is only correct for axis-aligned rotations.
    //
    // **Grown by what the morph reaches**, in the mesh's own space and before
    // the scene transform, so a scaled node scales the allowance with it. A
    // mesh's bounds describe its base vertices, and a weighted target puts them
    // somewhere else — see `MorphState.growth`, which is where the cost of
    // getting this wrong is written down.
    final base = localBounds;
    final shape = morph;
    final local = shape == null || !shape.grows
        ? base
        : Aabb3.minMax(
            base.min + shape.growth.min,
            base.max + shape.growth.max,
          );
    final matrix = sceneMatrix;
    final corner = Vector3.zero();

    var minX = double.infinity, minY = double.infinity, minZ = double.infinity;
    var maxX = -double.infinity,
        maxY = -double.infinity,
        maxZ = -double.infinity;

    for (var i = 0; i < 8; i++) {
      corner.setValues(
        (i & 1) == 0 ? local.min.x : local.max.x,
        (i & 2) == 0 ? local.min.y : local.max.y,
        (i & 4) == 0 ? local.min.z : local.max.z,
      );
      matrix.transform3(corner);
      if (corner.x < minX) minX = corner.x;
      if (corner.y < minY) minY = corner.y;
      if (corner.z < minZ) minZ = corner.z;
      if (corner.x > maxX) maxX = corner.x;
      if (corner.y > maxY) maxY = corner.y;
      if (corner.z > maxZ) maxZ = corner.z;
    }

    _sceneBounds.min.setValues(minX, minY, minZ);
    _sceneBounds.max.setValues(maxX, maxY, maxZ);
    _boundsCenter.setValues(
      (minX + maxX) * 0.5,
      (minY + maxY) * 0.5,
      (minZ + maxZ) * 0.5,
    );
    final dx = (maxX - minX) * 0.5;
    final dy = (maxY - minY) * 0.5;
    final dz = (maxZ - minZ) * 0.5;
    // Sphere around the scene AABB: slightly loose, but a sphere test is far
    // cheaper than a box test and rejects most of what is off screen.
    _boundsRadius = Vector3(dx, dy, dz).length;

    _mirrored = matrix.determinant() < 0.0;

    _boundsVersion = version;
    _boundsMesh = mesh;
    // And the other way round: a skeleton given back later recomputes.
    _poseVersion = -1;
  }

  @override
  void onAttachedToScene(Scene scene) => scene.registerMesh(this);

  @override
  void onDetachedFromScene(Scene scene) => scene.unregisterMesh(this);
}
