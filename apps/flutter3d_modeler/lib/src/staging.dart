// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The one place a modeller's world is assembled.
///
/// **A file with this name in every application here, and the reason is a
/// rule.** `no test builds its own world` in `tool/structure.dart` refuses a
/// test that stands up its own scene: a harness that is not the application
/// agrees with any bug the application has, and the pictures it takes are
/// pictures of the harness. So the scene, the light and the camera are built
/// once, here, and the tests ask for the same thing the window does.
///
/// What is deliberately *not* here: the device, the renderer and the frame
/// clock. Those belong to whatever is driving — a window, or a test with a
/// software rasteriser — and handing one in is what lets a test draw the real
/// frame with no GPU anywhere.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
import 'package:flutter3d_model_core/flutter3d_model_core.dart';

import 'material_pool.dart';
import 'scene_sync.dart';

/// The world the modeller draws, and everything that can be asked about it.
final class ModelerStage {
  ModelerStage._(
    this.scene,
    this.camera,
    this.orbit,
    this.subject,
    this.editMesh,
    this.sync,
    this.materials,
    this.lighting,
  );

  /// A stage whose contents follow [project].
  ///
  /// **The one door a document comes through.** Everything else here builds a
  /// scene directly, which is what the measurement stands and the phase-zero
  /// spike need; this is what the application uses, and the difference is that
  /// the objects are a value somebody can undo rather than nodes somebody has
  /// mutated.
  factory ModelerStage.fromProject({
    required GraphicsDevice device,
    required ModelProject project,
  }) {
    final scene = Scene();
    final root = SceneNode(name: 'objects');
    scene.add(root);
    // The fixed key/fill pair every stage starts from — see [_light]'s own
    // doc comment. [lighting] then adds whatever the project's own
    // `SceneLighting` carries on top, never replacing this baseline: a
    // project that has never added a light of its own looks exactly as it
    // always did.
    _light(scene);

    final camera = CameraNode(name: 'viewport');
    scene.add(camera);
    final orbit = OrbitController(camera, distance: 3.2, yaw: 0.6, pitch: 0.45);

    final materials = MaterialPool(device: device);
    final sync = SceneSync(
      device: device,
      scene: scene,
      root: root,
      materials: materials,
    )..apply(project);
    final lighting = LightingSync()..sync(scene, project.lighting);
    return ModelerStage._(
      scene,
      camera,
      orbit,
      root,
      null,
      sync,
      materials,
      lighting,
    );
  }

  /// A stage with one object in it.
  ///
  /// [asset] is a model that has been opened and uploaded; with none, the
  /// subject is the cube `flutter3d_mesh` builds — which is also what a new
  /// project starts as, so the empty case and the first primitive are one path
  /// rather than two.
  /// [stressTriangles] replaces the subject with a mesh of about that many
  /// triangles, split across [stressObjects] draws — the stand `p0-01` asks
  /// for. Zero, which is the default, builds the cube.
  factory ModelerStage.build({
    required GraphicsDevice device,
    ModelAsset? asset,
    int stressTriangles = 0,
    int stressObjects = 1,
  }) {
    final scene = Scene();

    final SceneNode subject;
    EditMesh? edit;
    if (stressTriangles > 0) {
      subject = _stress(
        device,
        scene,
        triangles: stressTriangles,
        objects: stressObjects < 1 ? 1 : stressObjects,
      );
    } else if (asset != null) {
      subject = asset.instantiate(scene).root;
    } else {
      edit = EditMesh.cuboid();
      subject = MeshNode(
        DeviceMesh.upload(device, edit.toMeshData()),
        RenderMaterial(
          name: 'clay',
          lighting: LightingModel.pbr,
          // The colour of unpainted clay, which is what an object with no
          // material yet should look like: a shape being judged by its form.
          baseColor: LinearColor.fromSrgb(0.72, 0.70, 0.67, 1.0),
          roughness: 0.65,
        ),
        name: 'cube',
      );
      scene.add(subject);
    }

    _light(scene);

    final camera = CameraNode(name: 'viewport');
    scene.add(camera);
    final orbit = OrbitController(camera, distance: 3.2, yaw: 0.6, pitch: 0.45);

    return ModelerStage._(
      scene,
      camera,
      orbit,
      subject,
      edit,
      null,
      null,
      null,
    );
  }

  /// A second view of the same stage — `ux-38`.
  ///
  /// **One scene, two cameras.** Everything a stage holds besides the camera
  /// belongs to the document: the scene graph, the [SceneSync] keeping it in
  /// step, the material pool, the lighting. A second view that rebuilt any
  /// of those would be a second document, drifting from the first the moment
  /// anybody edited either — so this adds exactly the two things a view
  /// needs of its own, a [CameraNode] and the orbit that drives it, and
  /// shares the rest by reference.
  ///
  /// It starts a quarter turn round from [of], because two views of one
  /// model from the same angle are one view drawn twice.
  factory ModelerStage.secondViewOf(ModelerStage of) {
    final camera = CameraNode(name: 'viewport-2');
    of.scene.add(camera);
    final orbit = OrbitController(
      camera,
      distance: of.orbit.distance,
      yaw: of.orbit.yaw + math.pi / 2,
      pitch: of.orbit.pitch,
    );
    return ModelerStage._(
      of.scene,
      camera,
      orbit,
      of.subject,
      of.editMesh,
      of.sync,
      of.materials,
      of.lighting,
    );
  }

  /// What is in front of the camera: a model that was opened, or the cube a
  /// project starts as.
  ///
  /// Held so a test can say the picture followed the document rather than
  /// finding a node by walking the scene, which is the shape of assertion that
  /// passes after somebody stops adding the node at all.
  final SceneNode subject;

  /// The half-edge mesh behind [subject], when there is one.
  ///
  /// **Null for anything that was opened, and that is a statement about where
  /// the document is rather than about this class.** A project that starts as
  /// the cube has an `EditMesh` because `flutter3d_mesh` built the cube; a
  /// model read out of a glTF has vertex buffers and no topology, and building
  /// one for it is `importMeshData` against a document that does not exist yet
  /// — `doc-03`. Until then the overlay draws the wireframe of what it can and
  /// nothing of what it cannot, which is honest, and the alternative — an
  /// `EditMesh` imported here per model with nowhere to put the result — would
  /// be a second document with no undo, no version and no owner.
  final EditMesh? editMesh;

  /// Everything drawn: the objects under [subject] or the sync's root, the
  /// lights, and [camera].
  final Scene scene;

  /// The camera the viewport draws through; [orbit] is what moves it.
  final CameraNode camera;

  /// Turns, pans and zooms [camera] about a target, from the gestures, the
  /// keys and the named views.
  final OrbitController orbit;

  /// What keeps [scene] in step with the project, when the stage was built from
  /// one. Null for the measurement stands, which have a lattice and no
  /// document — `p0-01` is about triangles on a screen and putting a project
  /// behind it would be measuring the document instead.
  final SceneSync? sync;

  /// The project's materials, uploaded. Null for the measurement stands, which
  /// have no document to take a table from.
  ///
  /// Filling it is asynchronous, so a stage arrives with it empty and whatever
  /// opened the project fills it — see `openDocument`. Until then [sync] paints
  /// in clay.
  final MaterialPool? materials;

  /// `ux-49`: keeps [scene]'s own environment cube in step with
  /// [SceneLighting.panorama]. Its own object rather than a call, because it
  /// remembers which image is on the scene so an ordinary edit costs a
  /// comparison rather than a convolution.
  final PanoramaSync panorama = PanoramaSync();

  /// Keeps [scene]'s own lights in step with [ModelProject.lighting] —
  /// `tut-07`'s own fix. Null for the measurement stands, the same reason
  /// [sync] is: they have no document, only the fixed key/fill pair [_light]
  /// always builds, and nothing on a lattice to light differently.
  final LightingSync? lighting;

  /// The colour behind everything, and a decision rather than a default.
  ///
  /// Flat, not a sky. A modeller is looked at for hours and every judgement
  /// made in it — is that face dark because it is unlit or because its normal
  /// is inverted — is a judgement against the background. A gradient makes the
  /// same surface read as two different values depending on where in the
  /// viewport it happens to be. `#0E1112` is the design's own, and it is dark
  /// enough that an unlit face is still visibly a face.
  static Vector4 get background => Vector4(0.055, 0.067, 0.071, 1.0);

  /// **Two lights and no shadow.** A single light leaves half of every object
  /// black, and an object half black is an object whose silhouette cannot be
  /// read — which is the one thing a modeller is for. The key is above and to
  /// the left of the camera's home, the fill is opposite and a third as
  /// bright, and neither casts: a shadow across the subject would be one more
  /// thing to mistake for a hole in the mesh.
  static void _light(Scene scene) {
    scene.add(
      LightNode(type: LightType.directional, name: 'key')
        ..intensity = 3.2 * LightNode.legacyUnit
        ..setLocalForward(Vector3(-0.5, -1.0, -0.6)),
    );
    scene.add(
      LightNode(type: LightType.directional, name: 'fill')
        ..intensity = 1.1 * LightNode.legacyUnit
        ..setLocalForward(Vector3(0.7, -0.3, 0.8)),
    );
  }

  /// A mesh of about [triangles] triangles, spread over [objects] nodes.
  ///
  /// **The stand, and what it is measuring is deliberately not a model.** What
  /// `p0-01` needs is a number of triangles on screen at a stated draw count,
  /// the same on a laptop, in a browser and on a handset — so it is a lattice
  /// of quads, generated rather than shipped, and the two knobs are the two
  /// things a viewport actually meets: one enormous mesh (a scanned asset), and
  /// many ordinary ones (a scene full of props). One `MeshData` is built and
  /// uploaded once, then instanced by node, because uploading `objects` copies
  /// of the same buffer would measure the driver's allocator instead.
  ///
  /// A sphere would have been prettier and would hide the thing worth seeing:
  /// a flat lattice fills the frame edge to edge, so every triangle is rastered
  /// rather than back-face culled, and the number on the screen is the number
  /// that was drawn.
  static SceneNode _stress(
    GraphicsDevice device,
    Scene scene, {
    required int triangles,
    required int objects,
  }) {
    // Two triangles per quad, `objects` copies: a side of n gives 2n² per copy.
    final perObject = (triangles / objects / 2).clamp(1, 1 << 30);
    final side = math.max(1, math.sqrt(perObject).round());

    final builder = MeshBuilder(
      VertexLayout.standard,
      reserveVertices: (side + 1) * (side + 1),
      reserveIndices: side * side * 6,
    );
    for (var y = 0; y <= side; y++) {
      for (var x = 0; x <= side; x++) {
        // A gentle dome rather than a plane, so normals differ across the
        // lattice and the shading cost is a real one.
        final u = x / side - 0.5;
        final v = y / side - 0.5;
        final height = 0.15 * (1 - 4 * (u * u + v * v)).clamp(0.0, 1.0);
        builder.addVertex(
          position: Vector3(u, height, v),
          normal: Vector3(0, 1, 0),
          texcoord: Vector2(x / side, y / side),
        );
      }
    }
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final a = y * (side + 1) + x;
        final b = a + 1;
        final c = a + side + 1;
        final d = c + 1;
        builder
          ..addTriangle(a, c, b)
          ..addTriangle(b, c, d);
      }
    }

    final mesh = DeviceMesh.upload(device, builder.build());
    final material = RenderMaterial(
      name: 'stress',
      lighting: LightingModel.pbr,
      baseColor: LinearColor.fromSrgb(0.62, 0.66, 0.72, 1.0),
      roughness: 0.5,
    );

    final root = SceneNode(name: 'stress');
    scene.add(root);
    // Laid out in a square, spaced by a little more than their own width so
    // nothing overlaps and every one of them is in front of the camera.
    final columns = math.max(1, math.sqrt(objects).ceil());
    for (var i = 0; i < objects; i++) {
      final column = i % columns;
      final row = i ~/ columns;
      root.add(
        MeshNode(mesh, material, name: 'stress-$i')..setPosition(
          (column - (columns - 1) / 2) * 1.1,
          0,
          (row - (columns - 1) / 2) * 1.1,
        ),
      );
    }
    return root;
  }

  /// Frames [subject] the way the F key will: close enough to fill the view,
  /// far enough that nothing is clipped.
  ///
  /// The bounds are gathered over the subtree rather than read off one node,
  /// because a model that was opened is a hierarchy — a node with no mesh on
  /// it and six children that have one — and framing the root's own box would
  /// frame a point.
  void frameSubject() {
    final bounds = subjectBounds();
    if (bounds == null) return;
    orbit.frameBounds(bounds);
  }

  /// Frames just the objects [ids] names — `ux-10`'s own "frame selected",
  /// the thing `.` does in every package in the field and nothing did here.
  ///
  /// Falls back to [frameSubject] when nothing is selected or nothing
  /// selected has a mesh: a key that does nothing at all reads as broken,
  /// and "put the camera on everything" is the nearest true answer to "put
  /// the camera on what I mean".
  void frameObjects(Iterable<int> ids) {
    Aabb3? total;
    for (final int id in ids) {
      final MeshNode? node = sync?.nodeOf(id);
      if (node == null) continue;
      final Aabb3 box = node.sceneBounds;
      if (total == null) {
        total = Aabb3.copy(box);
      } else {
        total.hull(box);
      }
    }
    if (total == null) {
      frameSubject();
      return;
    }
    orbit.frameBounds(total);
  }

  /// The box every mesh under [subject] fits in, or null when none has one.
  Aabb3? subjectBounds() {
    Aabb3? total;
    subject.traverse((SceneNode node) {
      if (node is! MeshNode) return;
      final box = node.sceneBounds;
      if (total == null) {
        total = Aabb3.copy(box);
      } else {
        total!.hull(box);
      }
    });
    return total;
  }

  /// What the overlay has to be told about the camera to size itself.
  ///
  /// **The one place the two lenses are converted into the same three
  /// numbers.** [MeshOverlay] sizes a vertex handle and a grid's fade in
  /// pixels, and to do that it needs the world size of a pixel — which is a
  /// per-unit-of-distance figure under a perspective lens and a flat one under
  /// an orthographic lens. Working it out at the call site would mean two
  /// call sites doing it, and the second one getting it wrong the day somebody
  /// adds a viewport.
  ///
  /// [viewportHeight] is in logical pixels. A viewport of no height is a panel
  /// mid-animation, and the clamp keeps the division from handing back an
  /// infinity that reaches a vertex buffer.
  ({Vector3 eye, Vector3 right, Vector3 up, double pixel, bool perspective})
  overlayView(double viewportHeight) {
    final m = camera.sceneMatrix.storage;
    final projection = camera.projection;
    final height = math.max(viewportHeight, 1.0);
    return (
      eye: Vector3(m[12], m[13], m[14]),
      right: Vector3(m[0], m[1], m[2]),
      up: Vector3(m[4], m[5], m[6]),
      pixel: switch (projection) {
        OrthographicProjection(height: final shown) => shown / height,
        PerspectiveProjection(:final fieldOfView) =>
          2.0 * math.tan(fieldOfView * 0.5) / height,
        _ => 2.0 * math.tan(math.pi / 8) / height,
      },
      perspective: projection is! OrthographicProjection,
    );
  }

  /// How far out the floor should have faded to nothing.
  ///
  /// Tied to the orbit distance rather than fixed, for the reason the grid's
  /// own fade exists: a floor drawn to a fixed radius is a floor that is a
  /// speck under a camera framing a building and a wall in front of one framing
  /// a bolt. Four times the distance puts the horizon comfortably past whatever
  /// is being looked at without drawing a hundred lines that land in one pixel.
  double get groundFadeRadius => orbit.distance * 4.0;

  /// The views a frame is drawn through.
  ///
  /// A list because the viewport is one of several — a second one arrives with
  /// the material preview and again with the LOD comparison — and because the
  /// renderer takes a list either way. One today.
  List<CameraView> views() => <CameraView>[
    CameraView(
      camera: camera,
      clearColor: LinearColor.fromSrgb(
        background.x,
        background.y,
        background.z,
      ),
    ),
  ];
}
