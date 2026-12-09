import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter3d/flutter3d.dart' as engine show RenderMaterial;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

import 'editor_state.dart' show EditorAxis;

/// Diagnostic: what to draw besides the walls, the floor and the ceiling.
///
///  * `--dart-define=only=level` — nothing at all, and none of the document's
///    lights either.
///  * `--dart-define=only=lights` — the lights, and marks for the things that
///    emit them: a handle the document calls a light, and an entity the game
///    described a silhouette for.
const String _only = String.fromEnvironment('only');

/// Whether `only=level` was given: nothing drawn besides the level's
/// surfaces, and none of its lights.
const bool kLevelOnly = _only == 'level';

/// Whether `only=lights` was given: the lights, and marks for what emits
/// them.
const bool kLightsOnly = _only == 'lights';

/// Draws everything about a level that the renderer does not: the selection
/// box, a mark for anything with no geometry, and — once a model has read —
/// the model in place of the mark.
///
/// **Pulled out of `_EditorScreenState`, and belongs beside the render loop
/// rather than in `EditorCubit`.** Every method here runs off the back of a
/// scene rebuild, not off a keystroke a screen needs to show — the marker
/// moves when the selection does, but nothing in this class is text on a
/// panel. It is handed a device once and the document, the looks and the
/// hidden set every time something changes; it owns the nodes it puts into the
/// scene and nothing about why they changed.
final class SceneDressing {
  /// Dressing uploaded to [device], reading models through [decoders].
  SceneDressing(this.device, {this.decoders});

  /// What the dressing's meshes and models are uploaded to.
  final GraphicsDevice device;

  /// The decoders and asset sources the installed plugins brought; every
  /// model a mark is drawn as is read through them. Null reads with the
  /// built-in readers only.
  final ModelDecoders? decoders;

  /// The box drawn around whatever is selected.
  ///
  /// A node of its own rather than a highlight on the level's geometry —
  /// see the field this replaced in `_EditorScreenState` for why: the level
  /// is not one node per brush, and this is the one thing in the scene that
  /// is not the document.
  SceneNode? marker;

  /// The twelve bars of [marker], as boxes a ray can be traced against.
  ///
  /// **What makes the selection box something to take hold of rather than
  /// something to look at.** A pointer going down has to decide there and then
  /// whether it is dragging the thing or turning the camera, and the pixel
  /// picker cannot answer that: it replies a frame later and is allowed to
  /// refuse. A bar is a box, a click is a ray, and boxes and rays have been
  /// answering each other in `Picking` since before there was a gizmo — so the
  /// same numbers that draw the cage are kept here, and the answer is ready in
  /// the handler that asked. Empty whenever nothing is selected.
  final List<GizmoBar> bars = <GizmoBar>[];

  /// The drawn handles of the selection's gizmo, put in the scene and taken
  /// out again on each rebuild. Empty whenever nothing is selected.
  final List<SceneNode> gizmos = <SceneNode>[];

  /// Which handle each drawn mark, silhouette or model stands for.
  ///
  /// **What turns a pixel back into a piece of the document.** The renderer
  /// answers a click with the mesh it drew there, and a mesh is a box, a
  /// torch's cup or a monster's arm — none of which the document knows. This
  /// is the way back: the node a mark was built as, or the holder its parts
  /// hang under, or the root a model was instantiated at, each to the handle
  /// it was placed for. The level's own geometry is deliberately absent, since
  /// its batches belong to no single brush; [handleFor] says what happens
  /// then.
  final Map<SceneNode, Handle> owners = <SceneNode, Handle>{};

  /// The handle [node] or something above it was drawn for, or null.
  ///
  /// Up the parents rather than the node alone, because what the picking pass
  /// answers is the leaf that was rasterised — an edge of a cage, one part of
  /// a silhouette, one mesh of a glTF — and what was placed is the thing
  /// holding it. Null for the level's geometry and for the selection marker,
  /// both of which the caller resolves another way.
  Handle? handleFor(SceneNode? node) {
    for (var at = node; at != null; at = at.parent) {
      final owner = owners[at];
      if (owner != null) return owner;
    }
    return null;
  }

  /// Whether [node] is the selection marker or a bar of it.
  bool isMarker(SceneNode? node) {
    final mark = marker;
    if (mark == null) return false;
    for (var at = node; at != null; at = at.parent) {
      if (identical(at, mark)) return true;
    }
    return false;
  }

  /// Every map the level named, already uploaded by the loader. What lets a
  /// door be drawn in the iron the document says it is made of.
  Map<String, TextureHandle?> textures = const <String, TextureHandle?>{};

  /// Models named by entities, loaded once each.
  ///
  /// **Keyed by the path the document wrote**, so two hundred and sixty-one
  /// coins are one file read and one upload.
  final Map<String, Future<ModelAsset?>> _models =
      <String, Future<ModelAsset?>>{};

  /// Forgets everything drawn for the previous document. Called at the start
  /// of every scene rebuild.
  void reset() {
    marker = null;
    bars.clear();
    gizmos.clear();
    owners.clear();
  }

  /// Puts the selection box around whatever is selected, or takes it away.
  ///
  /// **Two marks, because one of them is useless half the time.** The engine
  /// draws twelve lines around anything handed to `RenderSettings.highlighted`,
  /// which is right for a brush somebody is standing inside and nearly
  /// invisible for a small brush across a dark room. So the node is also
  /// drawn, in a colour nothing in a crypt is and lit by itself so a dark
  /// corridor cannot swallow it.
  void placeMarker(Scene scene, Editing editing) {
    if (kLevelOnly) return;

    final was = marker;
    if (was != null) scene.remove(was);
    marker = null;
    bars.clear();

    final at = editing.where;
    if (at == null) return;
    final size = editing.brush?.size ?? Vector3.all(gizmoSize);

    // **A cage, not a solid box.** A wall is six metres by five, and a glowing
    // slab that size over the thing somebody just selected hides both it and
    // the room. Edges show the same extent and hide nothing.
    final around = size * 1.06;
    marker = buildCage(
      scene,
      at,
      around,
      Vector3(1.0, 0.45, 0.05),
      name: 'selection',
    );
    // The same twelve bars again as boxes, so the thing that is drawn is the
    // thing that can be grabbed. Built from the cage's own numbers rather than
    // read back off the nodes, because a node knows where it is and not which
    // way it runs, and which way it runs is the whole answer a drag wants.
    bars.addAll(gizmoBarsAround(at, around));
  }

  /// Draws a mark for everything the renderer does not.
  ///
  /// **Half a level is invisible to a level editor, and it is the half that
  /// makes it a level.** Geometry draws itself; a monster, a lift, a door, a
  /// trigger and the point the player starts at are coordinates in a document,
  /// and a light is a coordinate that changes other things and shows nothing
  /// of itself.
  ///
  /// Their colours come from the type's own name — see [tintFor] — because
  /// this application is not allowed to know what a `monster` is.
  void placeGizmos(
    Scene scene,
    Editing editing, {
    required Looks looks,
    required Set<String> hidden,
    EditorPieces? pieces,
  }) {
    if (kLevelOnly) return;

    for (final gizmo in gizmos) {
      scene.remove(gizmo);
    }
    gizmos.clear();
    owners.clear();
    marks
      ..clear()
      ..addAll(
        pieces?.marksFor(editing.level, selected: editing.selection) ??
            const <DrawnMark>[],
      );
    placeMarks(scene, editing, looks: looks);

    for (final handle in handlesOf(editing.level, looks: looks)) {
      if (handle.kind == Piece.brush) continue;
      final entity = handle.kind == Piece.entity
          ? editing.level.entities[handle.index]
          : null;
      if (kLightsOnly &&
          handle.kind != Piece.light &&
          (entity == null || looks.partsFor(entity).isEmpty)) {
        continue;
      }
      if (hidden.contains(entity?.type ?? 'light')) continue;

      // **Drawn as what it is, when the document says what it is.** A door
      // names a material the level already loaded, and a lift names the size
      // it moves at. What has neither gets the mark.
      final named = entity?.string('material');
      final isLight = handle.kind == Piece.light;
      final material = named == null ? null : editing.level.materials[named];

      // **An instance draws what its prefab stands for**, each piece the way
      // the game describes it, all owned by the instance's handle: a click on
      // any of them selects the instance, which is what moves them. Drawn
      // beside the instance's own mark, which is where it is picked from.
      // A prefab that will not expand draws only the mark; the validator
      // says why.
      if (entity != null && entity.type == EntityTypes.prefab) {
        try {
          if (PrefabInstance.of(entity) case final PrefabInstance instance) {
            for (final piece in expandPrefabInstance(
              instance,
              editing.level.prefabs,
            )) {
              final pieceParts = looks.partsFor(piece);
              if (pieceParts.isEmpty) continue;
              buildParts(
                scene,
                pieceParts,
                Handle(
                  kind: handle.kind,
                  index: handle.index,
                  center: piece.position.toVector3Relative(
                    WorldPosition.origin,
                  ),
                  size: handle.size,
                  tint: handle.tint,
                ),
                piece,
              );
            }
          }
        } on LevelFormatException {
          // The mark below is drawn regardless.
        }
      }

      // A silhouette the game described: a torch's plate, shaft, cup and
      // flame, built out of the engine's own primitives. Drawn instead of the
      // mark, not beside it.
      final parts = entity == null ? const <Part>[] : looks.partsFor(entity);
      if (parts.isNotEmpty) {
        buildParts(scene, parts, handle, entity!);
        continue;
      }

      // **A region is drawn as its edges.** A trigger four metres wide, filled
      // in, is a wall in front of whatever it was placed around.
      //
      // **A sized thing that names a material is not a region.** Both carry
      // their own size, and what tells them apart without knowing either word
      // is that one says what it is made of.
      if (handle.volume && material == null) {
        final cage = buildCage(
          scene,
          handle.center,
          handle.size,
          handle.tint.toVector3(),
        );
        gizmos.add(cage);
        owners[cage] = handle;
        continue;
      }

      final node =
          MeshNode(
              // **A light is a ball, everything else is a box.**
              isLight
                  ? SharedMeshes(device).shape(
                      'gizmo-light',
                      () => SphereShape(radius: gizmoSize * 0.45),
                    )
                  : SharedMeshes(device).box(handle.size),
              material == null
                  ? engine.RenderMaterial(
                      name: 'gizmo',
                      baseColor: LinearColor.fromSrgb(
                        handle.tint.r,
                        handle.tint.g,
                        handle.tint.b,
                        1.0,
                      ),
                      // Lit by itself, or a mark in an unlit corner is a mark
                      // nobody can find.
                      emissive: handle.tint.scaled(0.9),
                    )
                  : LevelLoader.materialFrom(material, textures, name: named),
              name: 'gizmo',
            )
            ..setPosition(handle.center.x, handle.center.y, handle.center.z)
            ..castsShadow = false;
      if (entity != null && entity.yaw != 0.0) {
        node.setRotation(
          Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), entity.yaw),
        );
      }
      scene.add(node);
      gizmos.add(node);
      owners[node] = handle;
    }
  }

  /// What the plugins' gizmos drew over the level the last time
  /// [placeGizmos] ran: what a press is tested against for a handle.
  final List<DrawnMark> marks = <DrawnMark>[];

  /// Draws [marks]: a box, a cage, a ball or a line each, in the mark's own
  /// colour or the colour of the thing it marks, owned by that thing's
  /// handle so a click on one selects it.
  void placeMarks(Scene scene, Editing editing, {required Looks looks}) {
    final handles = handlesOf(editing.level, looks: looks);
    final meshes = SharedMeshes(device);
    for (final drawn in marks) {
      final owner = handles
          .where((Handle h) => h.kind == drawn.kind && h.index == drawn.index)
          .firstOrNull;
      final mark = drawn.mark;
      final tint = mark.tint ?? owner?.tint ?? LinearColor.white;
      final material = engine.RenderMaterial(
        name: 'gizmo',
        baseColor: LinearColor.fromSrgb(tint.r, tint.g, tint.b, 1.0),
        emissive: tint.scaled(0.9).withAlpha(1.0),
      );
      final SceneNode node = switch (mark.shape) {
        GizmoShape.box => MeshNode(
          meshes.box(mark.size),
          material,
          name: 'mark',
        )..setPosition(mark.from.x, mark.from.y, mark.from.z),
        GizmoShape.ball => MeshNode(
          meshes.shape(
            'gizmo-ball-${mark.size.x}',
            () => SphereShape(radius: mark.size.x * 0.5),
          ),
          material,
          name: 'mark',
        )..setPosition(mark.from.x, mark.from.y, mark.from.z),
        GizmoShape.line => _line(meshes, mark, material),
        // A cage, and the outline of a shape this build does not draw.
        _ => buildCage(
          scene,
          mark.center,
          mark.size,
          tint.toVector3(),
          name: 'mark',
        ),
      };
      if (node is MeshNode) {
        node.castsShadow = false;
        scene.add(node);
      }
      gizmos.add(node);
      if (owner != null) owners[node] = owner;
    }
  }

  /// A line mark as a thin bar from one end to the other, turned to lie
  /// along it.
  MeshNode _line(
    SharedMeshes meshes,
    GizmoMark mark,
    engine.RenderMaterial material,
  ) {
    final along = mark.to - mark.from;
    final length = along.length;
    final node = MeshNode(
      meshes.box(Vector3(mark.size.x, mark.size.y, math.max(length, 1e-3))),
      material,
      name: 'mark',
    );
    final middle = mark.center;
    node.setPosition(middle.x, middle.y, middle.z);
    if (length > 1e-6) {
      node.setRotation(
        Quaternion.fromTwoVectors(Vector3(0.0, 0.0, 1.0), along / length),
      );
    }
    return node;
  }

  /// The twelve edges of a region, as thin bars.
  ///
  /// Thin in proportion to the region rather than a fixed thickness: a
  /// trigger is metres across and a small volume is centimetres, and one
  /// width cannot be visible on the first and slender on the second.
  SceneNode buildCage(
    Scene scene,
    Vector3 center,
    Vector3 size,
    Vector3 tint, {
    String name = 'gizmo',
  }) {
    final holder = SceneNode(name: name)
      ..setPosition(center.x, center.y, center.z);
    scene.add(holder);
    final meshes = SharedMeshes(device);
    final material = engine.RenderMaterial(
      name: name,
      baseColor: LinearColor.fromSrgb(tint.x, tint.y, tint.z, 1.0),
      emissive: (tint * 0.9).toLinearColor(),
    );

    for (final edge in edgesOf(size)) {
      holder.add(
        MeshNode(meshes.box(edge.extent), material, name: 'edge')
          ..setPosition(edge.at.x, edge.at.y, edge.at.z)
          ..castsShadow = false,
      );
    }
    return holder;
  }

  /// Puts one described silhouette into the scene.
  ///
  /// Under a holder at the entity's place, turned by its yaw, so a part's
  /// position is written the way the game writes it: local +Z into the wall.
  void buildParts(
    Scene scene,
    List<Part> parts,
    Handle handle,
    EntityDef entity,
  ) {
    final holder = SceneNode(name: 'gizmo')
      ..setPosition(handle.center.x, handle.center.y, handle.center.z)
      ..setRotation(Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), entity.yaw));
    scene.add(holder);
    gizmos.add(holder);
    owners[holder] = handle;

    final meshes = SharedMeshes(device);
    for (final part in parts) {
      final node = MeshNode(
        _meshFor(meshes, part),
        engine.RenderMaterial(
          name: part.glows ? 'flame' : 'part',
          baseColor: LinearColor.fromSrgb(
            part.color.r,
            part.color.g,
            part.color.b,
            1.0,
          ),
          // A flame is the light rather than the thing holding it, and a dark
          // corridor would otherwise swallow the one part that is the point.
          emissive: part.glows ? part.color.scaled(1.4) : LinearColor.black,
        ),
        name: part.shape,
      )..setPosition(part.at.x, part.at.y, part.at.z);
      if (part.pitch != 0.0) {
        node.setRotation(
          Quaternion.axisAngle(Vector3(1.0, 0.0, 0.0), part.pitch),
        );
      }
      node.castsShadow = false;
      holder.add(node);
    }
  }

  static DeviceMesh _meshFor(SharedMeshes meshes, Part part) =>
      switch (part.shape) {
        'cylinder' => meshes.shape(
          'part-cyl-${part.radius}-${part.height}',
          () => CylinderShape(
            radiusTop: part.radius,
            radiusBottom: part.radius,
            height: part.height,
          ),
        ),
        'cone' => meshes.shape(
          'part-cone-${part.radius}-${part.height}',
          () => ConeShape(radius: part.radius, height: part.height),
        ),
        'sphere' => meshes.shape(
          'part-ball-${part.radius}',
          () => SphereShape(radius: part.radius),
        ),
        _ => meshes.box(part.size),
      };

  /// Replaces the marks of everything that names a model with the model.
  ///
  /// **After the boxes rather than instead of them**, because a glTF takes
  /// long enough to read that a level would appear empty while it happened.
  /// The box goes down first, the model replaces it when it arrives, and a
  /// model that will not read leaves the box.
  ///
  /// [stillCurrent] answers whether the scene this was called for is still the
  /// one on screen — a keypress is faster than a glTF, and putting a model
  /// into a scene nobody draws any more is the platformer's own bug, written
  /// down in its `_dressRunner`.
  Future<void> dressGizmos(
    Scene scene,
    Editing editing, {
    required Looks looks,
    required Set<String> hidden,
    required String? assetRoot,
    required bool Function() stillCurrent,
  }) async {
    if (kLevelOnly || kLightsOnly) return;
    final root = assetRoot;
    if (root == null) return;

    for (final handle in handlesOf(editing.level, looks: looks)) {
      if (handle.kind != Piece.entity) continue;
      final entity = editing.level.entities[handle.index];
      // What the entity says, else what the game says this type is.
      if (hidden.contains(entity.type)) continue;
      final path = looks.modelFor(entity);
      if (path == null) continue;

      final asset = await _models.putIfAbsent(
        path,
        () => _loadModel(device, root, path, decoders),
      );
      if (!stillCurrent()) return;
      // **One model that will not read is one mark left as a box**, and it
      // used to be every mark after it: this was a `return`, so the first
      // missing file ended the loop and everything later in the level stayed
      // a coloured cube with no clue as to why.
      if (asset == null) continue;

      final instance = asset.instantiate(scene, name: 'model');

      // Diagnostic: `--dart-define=skinned=off` leaves anything with a rig as
      // its mark, and `--dart-define=skip=a,b` leaves those types as theirs.
      if (const String.fromEnvironment('skinned') == 'off' &&
          asset.skins.isNotEmpty) {
        continue;
      }
      if (const String.fromEnvironment('skip')
          .split(',')
          .contains(entity.type)) {
        continue;
      }

      // **Posed, or it stands there like a scarecrow.** A skinned model in a
      // file is in its bind pose, because that is the shape a rig is authored
      // in and no exporter saves a "resting" one.
      //
      // So does this, once, and never again: nothing here animates, and a
      // model frozen on the first frame of a resting clip is what somebody
      // placing it wants to see.
      //
      // "Idle" is not a word about any genre — it is what an animator calls
      // the clip a character plays when it is doing nothing. Anything without
      // one takes its first clip, which is still a pose somebody authored
      // rather than the rig's.
      final player = instance.player;
      final clips = player?.clipNames ?? const <String>[];
      if (player != null && clips.isNotEmpty) {
        final resting = clips.indexWhere(
          (String name) => name.toLowerCase().contains('idle'),
        );
        player.play(index: resting < 0 ? 0 : resting);
      }

      instance.root
        ..setPosition(handle.center.x, handle.center.y, handle.center.z)
        ..setRotation(Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), entity.yaw));
      gizmos.add(instance.root);
      owners[instance.root] = handle;
      // The mark it stands in for. Found by where it is, because that is what
      // the two have in common and the list is short.
      for (final gizmo in gizmos) {
        if (gizmo.name != 'gizmo') continue;
        final at = gizmo.localMatrix.getTranslation();
        if ((at - handle.center).length2 < 1e-6) {
          gizmo.isVisible = false;
          break;
        }
      }
    }
  }

  /// [path] under [root], or — a path with a scheme a plugin registered,
  /// `pak:models/crate.glb` — through that plugin's source, as a game reads
  /// it.
  static Future<ModelAsset?> _loadModel(
    GraphicsDevice device,
    String root,
    String relative,
    ModelDecoders? decoders,
  ) async {
    final path = '$root/$relative';
    try {
      final request = ModelLoadRequest(
        source:
            decoders?.sourceFor(
              relative,
              fallback: (String _) => FileAssetSource(path),
            ) ??
            FileAssetSource(path),
      );
      final document = await decodeModelInIsolate(
        decoders?.withDecoders(request) ?? request,
      );
      return await ModelAsset.fromDocument(
        document,
        device: device,
        name: path,
      );
    } catch (error) {
      debugPrint('editor: could not read the model "$path" ($error)');
      return null;
    }
  }
}

/// One bar of a cage: how long it is, where it sits inside the cage, and which
/// way it runs.
typedef CageEdge = ({EditorAxis axis, Vector3 extent, Vector3 at});

/// The twelve bars of a cage [size] across, about its own centre.
///
/// **The one description of the cage**, read twice: once to build the mesh
/// nodes that get drawn and once to build the boxes a click is traced against.
/// Written out separately they would agree until the day one of them was
/// tidied, and the failure that day is a selection box drawn in one place and
/// grabbable in another — which reads as the mouse being broken.
///
/// Thin in proportion to the region rather than a fixed thickness: a trigger is
/// metres across and a small volume is centimetres, and one width cannot be
/// visible on the first and slender on the second.
List<CageEdge> edgesOf(Vector3 size) {
  final bar = math.max(0.02, math.min(size.x, math.min(size.y, size.z)) * 0.05);
  final half = Vector3(size.x / 2.0, size.y / 2.0, size.z / 2.0);
  // **The bars meet, they do not overlap.** Twelve full-length bars share a
  // small cube at each corner, and two coplanar faces of the same colour fight
  // for those pixels. The four along X keep their length and the other eight
  // give up a bar's width at each end, so the corner belongs to one of them.
  return <CageEdge>[
    for (final y in <double>[-half.y, half.y])
      for (final z in <double>[-half.z, half.z])
        (
          axis: EditorAxis.x,
          extent: Vector3(size.x, bar, bar),
          at: Vector3(0.0, y, z),
        ),
    for (final x in <double>[-half.x, half.x])
      for (final z in <double>[-half.z, half.z])
        (
          axis: EditorAxis.y,
          extent: Vector3(bar, math.max(size.y - bar * 2, bar), bar),
          at: Vector3(x, 0.0, z),
        ),
    for (final x in <double>[-half.x, half.x])
      for (final y in <double>[-half.y, half.y])
        (
          axis: EditorAxis.z,
          extent: Vector3(bar, bar, math.max(size.z - bar * 2, bar)),
          at: Vector3(x, y, 0.0),
        ),
  ];
}

/// A bar of the selection cage as something to take hold of.
///
/// A box in world space and the direction it runs in, which between them are
/// the whole of what a drag needs to know: the box says whether the pointer is
/// on it, and the direction says which way the thing being dragged may go.
final class GizmoBar {
  /// A bar along [axis] filling the box from [min] to [max].
  const GizmoBar({required this.axis, required this.min, required this.max});

  /// Which way this bar runs, and so which way grabbing it moves things.
  final EditorAxis axis;

  /// The box's least corner, in the world, in metres.
  final Vector3 min;

  /// The box's greatest corner, in the world, in metres.
  final Vector3 max;
}

/// How much wider than the bar it stands for a [GizmoBar] is, in metres.
///
/// **A drawn bar is too thin to put a mouse on.** A cage around a half-metre
/// mark is two centimetres thick, which across a room is under a pixel: a
/// grab that demanded the drawn bar would be a grab nobody could make and a
/// feature nobody could find. Six centimetres of slack on each side is a
/// comfortable target and still well inside the thing's own extent, so the
/// middle of every face stays free for the camera.
const double kGrabMargin = 0.06;

/// The bars of a cage [size] across at [center], fattened to be grabbable.
List<GizmoBar> gizmoBarsAround(Vector3 center, Vector3 size) => <GizmoBar>[
  for (final edge in edgesOf(size))
    GizmoBar(
      axis: edge.axis,
      min: center + edge.at - edge.extent / 2.0 - Vector3.all(kGrabMargin),
      max: center + edge.at + edge.extent / 2.0 + Vector3.all(kGrabMargin),
    ),
];

/// Something in the document being dragged along one axis by the pointer.
///
/// **The gesture, without the window.** Everything here is a ray and a
/// document: where the drag took hold, which way it may go, where the thing
/// has got to, and the one entry it leaves in the history when the button
/// comes up. `main.dart` supplies the rays and owns nothing else about it,
/// which is what lets a drag be tested by a list of rays rather than by a
/// mouse.
///
/// **The document is moved during the drag and the history hears about it
/// once.** A pointer reports sixty times a second and every report through
/// `history.run` would be an entry, so the sixty-four steps a person has are
/// gone in a second and the change they actually wanted back went with them.
/// So [moveTo] writes straight into the document — where the thing is, right
/// now, is what the next rebuild draws — and [finish] puts it back where the
/// drag started and does the whole move again inside one
/// `EditorHistory.transaction`. The picture never changes at that moment; the
/// stack gains one step whose snapshot is the document as it stood before
/// anybody touched the mouse.
final class AxisDrag {
  AxisDrag._(this.axis, this.from, this.grabbed);

  /// Which way the bar that was grabbed runs.
  final EditorAxis axis;

  /// Where the dragged thing was when the pointer went down. A copy, because
  /// the document's own vector is about to be written to.
  final Vector3 from;

  /// The point of the bar the pointer took hold of.
  ///
  /// **The line a drag is measured along runs through here, not through the
  /// middle of the thing.** Take hold of the top corner of a six-metre wall and
  /// the wall follows the hand; measured from its centre instead it would leap
  /// three metres up and sideways on the first report, because that is where
  /// its centre would have to be for the *centre* to be under the cursor.
  final Vector3 grabbed;

  /// Takes hold of whatever [bars] the ray from [eye] along [along] hits, or
  /// answers null when it hits none.
  ///
  /// **Synchronously, which is the whole reason this is a ray.** The decision
  /// between dragging a thing and turning the camera has to be made in the
  /// handler for the press: the pixel picker answers a frame later and may
  /// refuse, and a press that waited for it would be a press that turns the
  /// camera and then jumps.
  static AxisDrag? start(
    List<GizmoBar> bars,
    Editing editing,
    Vector3 eye,
    Vector3 along,
  ) {
    final at = editing.where;
    if (at == null) return null;

    GizmoBar? nearest;
    var nearestAt = double.infinity;
    for (final bar in bars) {
      final distance = Picking.hit(bar.min, bar.max, eye, along);
      if (distance == null || distance >= nearestAt) continue;
      nearestAt = distance;
      nearest = bar;
    }
    if (nearest == null) return null;

    return AxisDrag._(nearest.axis, at.clone(), eye + along * nearestAt);
  }

  /// Moves what is selected to where the ray from [eye] along [along] now
  /// points, snapped to the grid. Answers whether the document changed.
  ///
  /// The pointer is on a screen and the thing is on a line, so what is asked
  /// is where the two come closest — the point of the axis the pointer is
  /// nearest to pointing at. A ray that runs nearly along the axis has no such
  /// point worth having (a pixel of movement would be metres of travel), and
  /// that is the one case this refuses: the thing stays where it is until the
  /// camera is somewhere the drag can be aimed from.
  bool moveTo(Editing editing, Vector3 eye, Vector3 along) {
    final at = editing.where;
    if (at == null) return false;

    final line = _directionOf(axis);
    final facing = line.dot(along);
    final spread = 1.0 - facing * facing;
    if (spread < 1e-3) return false;

    final between = grabbed - eye;
    final travelled =
        (facing * along.dot(between) - line.dot(between)) / spread;

    final wanted = _snapped(from + line * travelled, editing.grid);
    if ((wanted - at).length2 < 1e-12) return false;
    editing.moveSelectedTo(wanted);
    return true;
  }

  /// Ends the gesture, leaving one step in the history for all of it.
  ///
  /// Answers whether anything was recorded: a drag that never left the grid
  /// square it started on is not a change, and an undo that has to be pressed
  /// twice because one press does nothing visible is an undo nobody trusts.
  bool finish(Editing editing) {
    final at = editing.where;
    if (at == null) return false;
    final total = at - from;
    if (total.length2 < 1e-12) return false;

    // Back where it started, so the snapshot the transaction takes on its way
    // in is the document as it was before the drag rather than after it. The
    // move is then made once, through the same command the arrow keys use.
    editing.moveSelectedTo(from);
    return editing.history.transaction(
      'drag by ${_meters(total)}',
      () => MoveSelectionBy(total).apply(editing),
    );
  }

  static Vector3 _directionOf(EditorAxis axis) => switch (axis) {
    EditorAxis.x => Vector3(1.0, 0.0, 0.0),
    EditorAxis.y => Vector3(0.0, 1.0, 0.0),
    EditorAxis.z => Vector3(0.0, 0.0, 1.0),
  };

  /// [at], rounded onto a grid [step] metres across — the same rounding
  /// `Editing.nudge` does, so the move [finish] makes lands exactly where the
  /// drag left the thing rather than a fraction of a millimetre off it.
  static Vector3 _snapped(Vector3 at, double step) => step <= 0.0
      ? at
      : Vector3(
          (at.x / step).roundToDouble() * step,
          (at.y / step).roundToDouble() * step,
          (at.z / step).roundToDouble() * step,
        );

  static String _meters(Vector3 v) =>
      '${v.x.toStringAsFixed(2)}, '
      '${v.y.toStringAsFixed(2)}, ${v.z.toStringAsFixed(2)}';
}
