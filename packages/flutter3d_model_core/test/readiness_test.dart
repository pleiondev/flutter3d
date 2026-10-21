/// What a project refuses to export, and what it merely warns about.
///
///     dart test test/readiness_test.dart
///
/// One project per rule, built to have exactly the fault the rule is for and
/// nothing else, so a rule that fires on the wrong shape fails here rather than
/// in front of somebody who is trying to ship. The severities are tested as
/// hard as the counts: an error greys out a button and a warning does not, so a
/// rule that picks the wrong one either blocks a good export or waves a broken
/// one through.
library;

import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_core/geometry.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_mesh/flutter3d_mesh.dart';
// By path rather than through the barrel, and both of these for one reason:
// readiness is not exported yet, and a test that reached for the barrel to get
// `ModelProject` would drag in the commands and the history to check a rule
// about triangles. What it needs is the document and the rules over it.
import 'package:flutter3d_model_core/src/material.dart';
import 'package:flutter3d_model_core/src/project.dart';
import 'package:flutter3d_model_core/src/readiness.dart';
import 'package:flutter3d_model_core/src/readiness_cache.dart';
import 'package:flutter3d_model_core/src/texture_budget.dart';
import 'package:flutter3d_model_core/src/texture_info.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A minimal PNG header, the fewest bytes `imageDimensions` looks at — the
/// same fixture `image_dimensions_test.dart` and `texture_info_test.dart`
/// already build for the same reason: nothing here decodes a pixel.
Uint8List _png(int width, int height) {
  final bytes = Uint8List(33);
  final view = ByteData.sublistView(bytes);
  bytes.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
  view.setUint32(8, 13, Endian.big);
  bytes.setAll(12, <int>[0x49, 0x48, 0x44, 0x52]);
  view.setUint32(16, width, Endian.big);
  view.setUint32(20, height, Endian.big);
  bytes.setAll(24, <int>[8, 6, 0, 0, 0]);
  return bytes;
}

/// A project holding [geometries], named `a`, `b`, …
ModelProject projectOf(
  List<Geometry> geometries, {
  ProjectProfile profile = const ProjectProfile(),
}) {
  var project = ModelProject(profile: profile);
  for (var i = 0; i < geometries.length; i++) {
    final geometry = geometries[i];
    project = project.added(
      (int id) => ModelObject(
        id: id,
        name: String.fromCharCode(0x61 + i),
        geometry: geometry,
        transform: Matrix4.identity(),
      ),
    );
  }
  return project;
}

/// [points]/[faces] for [tetrahedron], kept apart from the `EditMesh` so
/// [flatTetrahedron] can build a raw, unwelded `MeshData` from the identical
/// numbers.
(List<Vector3>, List<List<int>>) _tetrahedronFaces() => (
  <Vector3>[
    Vector3(0, 0, 0),
    Vector3(1, 0, 0),
    Vector3(0, 1, 0),
    Vector3(0, 0, 1),
  ],
  <List<int>>[
    <int>[0, 2, 1],
    <int>[0, 3, 2],
    <int>[0, 1, 3],
    <int>[1, 2, 3],
  ],
);

/// A closed, manifold, outward-wound solid of four triangles and nothing else:
/// the one shape that passes every rule here, so a rule that fires on it is a
/// rule firing on nothing.
EditMesh tetrahedron() {
  final (points, faces) = _tetrahedronFaces();
  return EditMesh.fromFaces(points, faces);
}

/// [points]/[faces] for [boxesAtACorner], kept apart from the `EditMesh` so
/// [flatBoxesAtACorner] can build a raw, unwelded `MeshData` from the
/// identical numbers.
(List<Vector3>, List<List<int>>) _boxesAtACornerFaces() {
  const box = <List<int>>[
    <int>[4, 5, 6, 7],
    <int>[1, 0, 3, 2],
    <int>[5, 1, 2, 6],
    <int>[0, 4, 7, 3],
    <int>[3, 7, 6, 2],
    <int>[0, 1, 5, 4],
  ];
  const second = <int>[6, 8, 9, 10, 11, 12, 13, 14];
  return (
    <Vector3>[
      Vector3(0, 0, 0),
      Vector3(1, 0, 0),
      Vector3(1, 1, 0),
      Vector3(0, 1, 0),
      Vector3(0, 0, 1),
      Vector3(1, 0, 1),
      Vector3(1, 1, 1),
      Vector3(0, 1, 1),
      Vector3(2, 1, 1),
      Vector3(2, 2, 1),
      Vector3(1, 2, 1),
      Vector3(1, 1, 2),
      Vector3(2, 1, 2),
      Vector3(2, 2, 2),
      Vector3(1, 2, 2),
    ],
    <List<int>>[
      ...box,
      for (final List<int> face in box)
        <int>[for (final int v in face) second[v]],
    ],
  );
}

/// Two boxes sharing one corner and no edge: a surface pinched at a point.
EditMesh boxesAtACorner() {
  final (points, faces) = _boxesAtACornerFaces();
  return EditMesh.fromFaces(points, faces);
}

/// [points]/[faces] fan-triangulated with no vertex shared between corners —
/// the shape a flat, unwelded buffer off a scanner arrives in: every corner
/// of every triangle is its own vertex, even where two triangles touch, and
/// the only thing that can tell two corners apart from one point is
/// position. What makes this the same shape [points]/[faces] describe,
/// rather than a coincidentally similar one, is that every corner reads its
/// position from the identical `points` entry the non-flat mesh reads it
/// from — the same literal number, not a value merely close to it — so an
/// exact-match weld (`weldEpsilon: 0.0`, the one an unwelded import gets)
/// reconstructs exactly the sharing the non-flat mesh was built with.
MeshData _flattened(List<Vector3> points, List<List<int>> faces) {
  final vertices = <double>[];
  final indices = <int>[];
  for (final List<int> face in faces) {
    for (var i = 1; i + 1 < face.length; i++) {
      for (final int corner in <int>[face[0], face[i], face[i + 1]]) {
        final point = points[corner];
        vertices.addAll(<double>[point.x, point.y, point.z]);
        indices.add(indices.length);
      }
    }
  }
  return MeshData(
    layout: VertexLayout.positionOnly,
    vertices: Float32List.fromList(vertices),
    indices: Uint32List.fromList(indices),
  );
}

/// [tetrahedron], as a flat, unwelded [ImportedGeometry] — every corner its
/// own vertex, nothing shared, the way an STL loader hands a clean solid
/// back before anything welds it.
ImportedGeometry flatTetrahedron() {
  final (points, faces) = _tetrahedronFaces();
  return ImportedGeometry(_flattened(points, faces));
}

/// [boxesAtACorner], as a flat, unwelded [ImportedGeometry] — the same
/// pinched vertex, with none of the mesh's corners sharing a vertex slot yet.
ImportedGeometry flatBoxesAtACorner() {
  final (points, faces) = _boxesAtACornerFaces();
  return ImportedGeometry(_flattened(points, faces));
}

/// Buffers as they arrived, with [triangles] of them.
ImportedGeometry imported(int triangles) => ImportedGeometry(
  MeshData(
    layout: VertexLayout.positionOnly,
    vertices: Float32List(triangles * 9),
    indices: Uint32List(triangles * 3),
  ),
);

void main() {
  group('a project with nothing wrong', () {
    test('has nothing to say and says so', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(tetrahedron())]),
      );

      expect(ready.issues, isEmpty);
      expect(ready.canExport, isTrue);
      expect(ready.says, 'ready to export');
    });
  });

  group('faces with more than three sides', () {
    test('a box of quads is a warning when the format holds triangles', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(EditMesh.cuboid())]),
      );

      // Mutation: ask `MeshChecks.ngons()` for this instead of counting the
      // faces here. That check wants more than *four* corners, because a quad
      // is a normal thing to have in a modeller — so a box of six quads
      // reports nothing at all, the six-quad expectation below reads `0
      // issues`, and every quad in the project goes into a glTF as whatever
      // the writer felt like cutting it into.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('6 faces'));
      expect(ready.issues.single.message, contains('"a"'));
      expect(ready.issues.single.object?.name, 'a');

      // And it loads, so it does not stop the export.
      expect(ready.canExport, isTrue);
    });

    test('counts the faces that are there and not the slots they left', () {
      // Two quads deleted, which is the ordinary state of an `EditMesh` after
      // any delete: the slots stay, `faceSlotCount` is still six, and a dead
      // slot answers `valencyOf` with the four corners it had while it was
      // alive.
      final mesh = EditMesh.cuboid();
      mesh.beginStep();
      mesh.deleteFace(0);
      mesh.deleteFace(1);
      mesh.repairVertexLinks();
      mesh.endStep();

      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(mesh)]),
      );

      // Mutation: drop `mesh.isFaceAlive(face) &&` from the comprehension in
      // `_wideFaces`, which is the line anybody writing a walk over faces
      // forgets. The stale valency of the two tombstones is counted with the
      // rest and this expectation reads `6 faces` — a warning about work
      // somebody has already done.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.message, contains('4 faces'));
    });

    test('and nothing at all when the format holds n-gons', () {
      // Mutation: drop the `trianglesOnly` argument and check the faces
      // always. An OBJ export, which can write the quad exactly as it stands,
      // then reports six problems it is about to not have — this expectation
      // sees 1 issue where it wants none.
      expect(
        ExportReadiness.check(
          projectOf(<Geometry>[EditedGeometry(EditMesh.cuboid())]),
          trianglesOnly: false,
        ).issues,
        isEmpty,
      );
    });

    test('a profile that does not require triangles is the same as passing '
        'false, with no argument at all', () {
      // Mutation: read the hard-coded `true` instead of
      // `ProjectProfile.requireTriangles` when `trianglesOnly` is not given.
      // A profile built for OBJ, which holds n-gons, would then report the
      // same six-quad warning `ExportReadiness.check(..., trianglesOnly:
      // false)` above proves is wrong for that format.
      const objProfile = ProjectProfile(requireTriangles: false);
      expect(
        ExportReadiness.check(
          projectOf(<Geometry>[
            EditedGeometry(EditMesh.cuboid()),
          ], profile: objProfile),
        ).issues,
        isEmpty,
      );
    });

    test('an explicit trianglesOnly overrides the profile either way', () {
      const objProfile = ProjectProfile(requireTriangles: false);
      // The profile says n-gons are fine; the call insists on triangles
      // anyway, and the call is what wins.
      expect(
        ExportReadiness.check(
          projectOf(<Geometry>[
            EditedGeometry(EditMesh.cuboid()),
          ], profile: objProfile),
          trianglesOnly: true,
        ).issues,
        hasLength(1),
      );
    });
  });

  group('geometry with nothing in it', () {
    test('an edited mesh with no faces stops the export', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(EditMesh.empty())]),
      );

      // Mutation: make this a warning rather than an error — it is only an
      // empty object, after all — and `canExport` comes back true, so the
      // panel writes a file with a primitive some loaders reject outright and
      // the rest draw as nothing.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.error);
      expect(ready.issues.single.object?.name, 'a');
      expect(ready.canExport, isFalse);
      expect(ready.says, startsWith('will not export'));
    });

    test('and so does an imported mesh with no triangles', () {
      // The same rule reaching a geometry with no topology behind it, which is
      // why it is asked of the triangle count rather than of the faces: an
      // `ImportedGeometry` has no faces to count.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[imported(0), imported(2)]),
      );

      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.object?.name, 'a');
      expect(ready.canExport, isFalse);
    });

    test('but a socket, which has no faces on purpose, is not one', () {
      // Mutation: drop the `is! SocketGeometry` exemption in `_issuesWith`
      // and a project holding nothing but a socket refuses to export at
      // all, for geometry nobody meant to add in the first place.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[const SocketGeometry(), imported(2)]),
      );

      expect(ready.issues, isEmpty);
      expect(ready.canExport, isTrue);
      expect(ready.says, 'ready to export');
    });
  });

  group('morph targets past the profile\'s texture size', () {
    /// One triangle, morphing, with [vertexCount] vertices in its base mesh —
    /// always at least 3, so it is still a real triangle underneath.
    ImportedGeometry morphing(int vertexCount) => ImportedGeometry(
      MeshData(
        layout: VertexLayout.positionOnly,
        vertices: Float32List(vertexCount * 3),
        indices: Uint32List.fromList(<int>[0, 1, 2]),
        morphTargets: <MorphTarget>[
          MorphTarget(
            vertexCount: vertexCount,
            positions: Float32List(vertexCount * 3),
          ),
        ],
      ),
    );

    test('fewer vertices than the profile allows says nothing', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          morphing(100),
        ], profile: const ProjectProfile(maxTextureSize: 2048)),
      );

      expect(ready.issues, isEmpty);
    });

    test('more vertices than one row holds wrap, and say nothing', () {
      // 3000 vertices at a 2048 limit are two rows a stream: a texture of
      // 2048 by 6. Mutation: compare the vertex count with the limit, as the
      // rule did while the texture was one column a vertex — a mesh that
      // morphs fine reads as one that will not.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          morphing(3000),
        ], profile: const ProjectProfile(maxTextureSize: 2048)),
      );

      expect(ready.issues, isEmpty);
    });

    test(
      'more rows than the profile allows is a warning, not a refusal',
      () {
        // 3000 vertices at a 64 limit are 47 rows a stream and 141 rows in
        // all, past 64.
        final ready = ExportReadiness.check(
          projectOf(<Geometry>[
            morphing(3000),
          ], profile: const ProjectProfile(maxTextureSize: 64)),
        );

        // A warning: the base shape still uploads and draws. Only its morphing
        // is what a device with this limit cannot build a texture for.
        // Mutation: make this an error. `canExport` would come back false for a
        // shape whose triangles are perfectly fine geometry.
        expect(ready.issues, hasLength(1));
        expect(ready.issues.single.severity, Severity.warning);
        expect(ready.issues.single.message, contains('141 rows'));
        expect(ready.issues.single.object?.name, 'a');
        expect(ready.canExport, isTrue);
      },
    );

    test(
      'an imported mesh with no morph targets is never flagged for this',
      () {
        // Mutation: drop the `morphTargets.isEmpty` guard and compare
        // `vertexCount` alone. A plain imported prop bigger than the texture
        // limit — nothing unusual for a dense mesh — would warn about morphing
        // it does not have.
        final ready = ExportReadiness.check(
          projectOf(<Geometry>[
            imported(2000),
          ], profile: const ProjectProfile(maxTextureSize: 2048)),
        );

        expect(ready.issues, isEmpty);
      },
    );

    test('ReadinessCache reports the same warning as a fresh check, at the '
        'project\'s own texture limit', () {
      // `ReadinessCache` checks one object against a synthetic profile with
      // the triangle budget lifted — the exact case a `maxTextureSize` that
      // profile does not carry through would silently fall back to the
      // synthetic profile's own default instead of this one.
      final cache = ReadinessCache();
      final project = projectOf(<Geometry>[
        morphing(3000),
      ], profile: const ProjectProfile(maxTextureSize: 64));

      final cached = cache.of(project);
      final fresh = ExportReadiness.check(project);

      expect(
        cached.issues.map((i) => i.severity),
        fresh.issues.map((i) => i.severity),
      );
      expect(cached.issues, hasLength(1));
    });
  });

  group('the triangle budget', () {
    test('is spent by the whole project, not by one object', () {
      // Four triangles each, against a budget of six: neither object is over
      // it and together they are.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          EditedGeometry(tetrahedron()),
          EditedGeometry(tetrahedron()),
        ], profile: const ProjectProfile(name: 'tiny', maxTriangles: 6)),
      );

      // Mutation: measure each object against the budget instead of the
      // project — the loop is right there and it is the easy mistake — and a
      // scene of two hundred props inside the budget apiece and four times
      // over it together reports nothing. This expectation sees 0 issues.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.message, contains('8 triangles'));
      expect(ready.issues.single.message, contains('tiny'));

      // No object to blame, because they are all spending it.
      expect(ready.issues.single.object, isNull);

      // Mutation: call it an error. A model over budget loads on every engine
      // there is, and blocking the export over it is refusing to write a file
      // that works.
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.canExport, isTrue);
    });

    test('leads the warnings, ahead of the objects it was spent by', () {
      // A box of quads, over a budget of one triangle: two warnings, one about
      // the project and one about the object.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          EditedGeometry(EditMesh.cuboid()),
        ], profile: const ProjectProfile(name: 'tiny', maxTriangles: 1)),
      );

      // Mutation: move `?_budget(project)` from the head of `found` to the
      // foot of it. Both warnings are still there and both still say what they
      // say, so everything else here stays green — what changes is the line
      // the status bar leads with, which becomes a quad in one object while
      // the project as a whole is twelve times its budget. The project-wide
      // fault goes first because it is the one that is true of every object at
      // once.
      expect(ready.issues, hasLength(2));
      expect(
        ready.says,
        startsWith('exports with a warning: the project draws 12 triangles'),
      );
      expect(ready.says, endsWith('(and 1 more)'));
    });

    test('and a project inside it is not mentioned', () {
      expect(
        ExportReadiness.check(
          projectOf(<Geometry>[
            EditedGeometry(tetrahedron()),
          ], profile: const ProjectProfile(name: 'tiny', maxTriangles: 4)),
        ).issues,
        isEmpty,
      );
    });
  });

  group('materials, which are project-level like the budget', () {
    ModelProject withMaterial(SurfaceMaterial surface) => ModelProject(
      materials: <ProjectMaterial>[ProjectMaterial(surface: surface)],
    );

    test('a blend material with no transparency of its own is a warning', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            name: 'glass',
            alphaMode: SurfaceAlphaMode.blend,
            baseColor: LinearColor.fromSrgb(1, 1, 1, 1),
          ),
        ),
      );

      // Mutation: check `baseColor.w > 1.0` instead of `>= 1.0` — a colour
      // read straight back from `Vector4(1,1,1,1)` is exactly 1.0, and a
      // strict `>` misses precisely the case a person would actually author.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('blend'));
      expect(ready.issues.single.message, contains('glass'));
      // No object to blame — same reasoning as the budget.
      expect(ready.issues.single.object, isNull);
    });

    test('blend with a real alpha texture is not flagged', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            alphaMode: SurfaceAlphaMode.blend,
            baseColor: LinearColor.fromSrgb(1, 1, 1, 1),
            baseColorTexture: const TextureBinding(imageIndex: 0),
          ),
        ),
      );

      // Mutation: fire the warning whenever `baseColor.w >= 1.0`, ignoring
      // whether a texture is bound — the texture's own alpha is exactly
      // what this rule cannot see, and warning anyway would be wrong most
      // of the time a texture is actually doing the work.
      expect(ready.issues, isEmpty);
    });

    test('blend with genuine translucency of its own is not flagged', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            alphaMode: SurfaceAlphaMode.blend,
            baseColor: LinearColor.fromSrgb(1, 1, 1, 0.4),
          ),
        ),
      );
      expect(ready.issues, isEmpty);
    });

    test('opaque is never flagged, however its own alpha reads', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(baseColor: LinearColor.fromSrgb(1, 1, 1, 1)),
        ),
      );
      expect(ready.issues, isEmpty);
    });

    test('a texture coordinate set other than 0 is a warning', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            name: 'floor',
            baseColorTexture: const TextureBinding(
              imageIndex: 0,
              texCoordSet: 1,
            ),
          ),
        ),
      );

      // Mutation: check only `baseColorTexture` for this instead of every
      // slot — a normal map or an occlusion map on set 1 would then go
      // unwarned, and the doc comment this rule reads
      // (`TextureBinding.texCoordSet`) says plainly that only set 0
      // decodes, whichever slot it is on.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('texture coordinate'));
      expect(ready.issues.single.message, contains('floor'));
    });

    test('the same warning fires for a slot other than baseColorTexture', () {
      // A separate case from the one above on purpose: a rule that only
      // read `baseColorTexture` would pass every assertion up there and
      // still leave a normal or occlusion map on the wrong set unwarned.
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            normalTexture: const TextureBinding(imageIndex: 0, texCoordSet: 2),
          ),
        ),
      );
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.message, contains('texture coordinate'));
    });

    test('every slot on set 0 is not flagged', () {
      final ready = ExportReadiness.check(
        withMaterial(
          SurfaceMaterial(
            baseColorTexture: const TextureBinding(imageIndex: 0),
            normalTexture: const TextureBinding(imageIndex: 1),
          ),
        ),
      );
      expect(ready.issues, isEmpty);
    });

    test(
      'materialIssues answers the same list ExportReadiness.check finds',
      () {
        final project = withMaterial(
          SurfaceMaterial(
            alphaMode: SurfaceAlphaMode.blend,
            baseColor: LinearColor.fromSrgb(1, 1, 1, 1),
          ),
        );
        expect(
          materialIssues(project).map((ExportIssue i) => i.message),
          ExportReadiness.check(
            project,
          ).issues.map((ExportIssue i) => i.message),
        );
      },
    );

    test('a material deferring to an external .fmat is a warning, mat-22\'s '
        '".fmat без копии"', () {
      final project = ModelProject(
        materials: <ProjectMaterial>[
          ProjectMaterial(
            surface: SurfaceMaterial(name: 'hull'),
            fmat: 'materials/hull.fmat',
          ),
        ],
      );
      // Mutation: read `material.surface.name` instead of `material.fmat`
      // for the guard, or drop the check entirely — either leaves a
      // project whose glTF export silently drops whatever the `.fmat`
      // defines beyond base PBR with nothing to say so.
      final ready = ExportReadiness.check(project);
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('hull.fmat'));
    });

    test('a material with no .fmat is not flagged for it', () {
      final project = withMaterial(SurfaceMaterial(name: 'hull'));
      expect(ExportReadiness.check(project).issues, isEmpty);
    });
  });

  group('the texture budget, mat-22', () {
    ExportIssue? overSideIssue(List<ExportIssue> issues) => issues
        .where((ExportIssue i) => i.message.contains('px a side'))
        .firstOrNull;

    test('an image wider than the profile\'s budget is a warning naming '
        'both sizes', () {
      final project = ModelProject(
        // Desktop's own preset (`TextureBudget.desktop`), 2048px a side —
        // the profile default, named explicitly so this test does not go
        // quiet the day that default changes.
        profile: const ProjectProfile(textures: TextureBudget.desktop),
        images: <EncodedImage>[EncodedImage(bytes: _png(4096, 4096))],
      );
      // Mutation: compare against `budget.maxBytesOnDevice` instead of
      // `maxSide`, or drop the per-image loop and keep only the aggregate
      // check below — either misses an image that is oversized on its own
      // dimension while the project's total bytes still happen to fit.
      final ready = ExportReadiness.check(project);
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.message, contains('4096'));
      expect(ready.issues.single.message, contains('2048'));
    });

    test('an image within the budget is not flagged', () {
      final project = ModelProject(
        profile: const ProjectProfile(textures: TextureBudget.desktop),
        images: <EncodedImage>[EncodedImage(bytes: _png(1024, 1024))],
      );
      expect(ExportReadiness.check(project).issues, isEmpty);
    });

    test('total bytes over the device budget is a separate warning from '
        'the per-image one', () {
      // A tiny device budget on purpose — one image well inside `maxSide`
      // still costs more than a 100-byte device could ever hold.
      final project = ModelProject(
        profile: const ProjectProfile(
          textures: TextureBudget(
            maxSide: 2048,
            maxBytesOnDevice: 100,
            targetFormat: TextureFileFormat.rgba8,
          ),
        ),
        images: <EncodedImage>[EncodedImage(bytes: _png(64, 64))],
      );
      final ready = ExportReadiness.check(project);
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.message, contains('bytes'));
      // Mutation: report the per-image `overSideIssue` sentence here
      // instead — the two are different faults and this project's one
      // image is not individually over `maxSide` at all.
      expect(overSideIssue(ready.issues), isNull);
    });

    test('ReadinessCache finds the same warning the direct check does', () {
      final project = ModelProject(
        profile: const ProjectProfile(textures: TextureBudget.desktop),
        images: <EncodedImage>[EncodedImage(bytes: _png(4096, 4096))],
      );
      final cache = ReadinessCache();
      expect(cache.of(project).issues, hasLength(1));
    });
  });

  group('texel density, doc-35n', () {
    // A minimal PNG header, the fewest bytes `imageDimensions` looks at —
    // the same fixture `image_dimensions_test.dart` and `texture_info_test.dart`
    // already build for the same reason: nothing here decodes a pixel.
    Uint8List png(int width, int height) {
      final bytes = Uint8List(33);
      final view = ByteData.sublistView(bytes);
      bytes.setAll(0, <int>[0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
      view.setUint32(8, 13, Endian.big);
      bytes.setAll(12, <int>[0x49, 0x48, 0x44, 0x52]);
      view.setUint32(16, width, Endian.big);
      view.setUint32(20, height, Endian.big);
      bytes.setAll(24, <int>[8, 6, 0, 0, 0]);
      return bytes;
    }

    /// A single 1×1 quad in the XY plane — world area exactly 1 — with the
    /// UV set to cover the whole 0–1 square, so its UV area is exactly 1
    /// too and a texture's own resolution is the texel density verbatim.
    EditMesh unitQuad({bool withUv = true}) {
      final mesh = EditMesh.fromFaces(
        <Vector3>[
          Vector3(0, 0, 0),
          Vector3(1, 0, 0),
          Vector3(1, 1, 0),
          Vector3(0, 1, 0),
        ],
        <List<int>>[
          <int>[0, 1, 2, 3],
        ],
      );
      if (withUv) {
        final uvs = <Vector2>[
          Vector2(0, 0),
          Vector2(1, 0),
          Vector2(1, 1),
          Vector2(0, 1),
        ];
        var i = 0;
        mesh.beginStep();
        mesh.forEachHalfEdge(0, (int half) => mesh.setUv(half, uvs[i++]));
        mesh.endStep();
      }
      return mesh;
    }

    ModelProject withTexturedQuad({
      required bool withUv,
      required int side,
      required double? texelsPerMeter,
    }) {
      var project = ModelProject(
        // `requireTriangles: false`, so this quad's own four sides do not
        // also trip `_wideFaces` — a different rule this group is not
        // about.
        profile: ProjectProfile(
          texelsPerMeter: texelsPerMeter,
          requireTriangles: false,
        ),
        materials: <ProjectMaterial>[
          ProjectMaterial(
            surface: SurfaceMaterial(
              baseColorTexture: const TextureBinding(imageIndex: 0),
            ),
          ),
        ],
        images: <EncodedImage>[EncodedImage(bytes: png(side, side))],
      );
      project = project.added(
        (int id) => ModelObject(
          id: id,
          name: 'panel',
          geometry: EditedGeometry(unitQuad(withUv: withUv)),
          transform: Matrix4.identity(),
          materialSlots: const <int>[0],
        ),
      );
      return project;
    }

    test('a texture twice as dense as the profile target is a warning with '
        'both numbers', () {
      // 1024 px over a 1 m² UV island is 1024 texels/m; a 512 target makes
      // that exactly 2× — the acceptance line's own number, and the ratio
      // boundary the rule itself treats as "over" rather than "under".
      final ready = ExportReadiness.check(
        withTexturedQuad(withUv: true, side: 1024, texelsPerMeter: 512),
      );

      // Mutation: compare `actual` to `texelsPerMeter` with `==` (or drop
      // the threshold and fire on any difference) — either would fire on
      // every textured object at all, including ones already on target.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.object?.name, 'panel');
      expect(ready.issues.single.message, contains('1024'));
      expect(ready.issues.single.message, contains('512'));
    });

    test('a texture on target is not flagged', () {
      final ready = ExportReadiness.check(
        withTexturedQuad(withUv: true, side: 512, texelsPerMeter: 512),
      );
      expect(ready.issues, isEmpty);
    });

    test('an object with no UV stays silent even with a target set', () {
      // Mutation: treat an all-zero UV loop as a valid degenerate island of
      // area zero and divide by it anyway — this is exactly the input that
      // would produce a NaN or an infinite density rather than silence.
      final ready = ExportReadiness.check(
        withTexturedQuad(withUv: false, side: 1024, texelsPerMeter: 512),
      );
      expect(ready.issues, isEmpty);
    });

    test('no profile target set stays silent even on a wildly mismatched '
        'texture', () {
      // 1024, not something wider than the desktop profile's own texture
      // budget (2048px a side) — this group is about `texelsPerMeter`
      // specifically, and a side chosen to also trip `mat-22`'s "texture
      // outside budget" would make this test pass for the wrong reason.
      final ready = ExportReadiness.check(
        withTexturedQuad(withUv: true, side: 1024, texelsPerMeter: null),
      );
      expect(ready.issues, isEmpty);
    });

    test('ReadinessCache finds the same warning the direct check does', () {
      // The per-object cache builds its own single-object `ModelProject`
      // internally — `readiness_cache.dart`'s own `materials`/`images`
      // wiring is what this exercises, not `ExportReadiness.check` again.
      final project = withTexturedQuad(
        withUv: true,
        side: 1024,
        texelsPerMeter: 512,
      );
      final cache = ReadinessCache();
      final cached = cache.of(project);
      expect(cached.issues, hasLength(1));
      expect(cached.issues.single.message, contains('1024'));
    });

    group('texelDensityOf, mat-33d', () {
      // `mat-33d`'s own line: the number used to live only inside the
      // warning above — this is the same computation, public now for a
      // status line to read with no profile target of its own to compare
      // it against.
      test('reads the same number the warning above quotes', () {
        final project = withTexturedQuad(
          withUv: true,
          side: 1024,
          texelsPerMeter: 512,
        );
        expect(
          texelDensityOf(project, project.objects.single),
          closeTo(1024, 1e-6),
        );
      });

      test(
        'null for an object with no UV, the same silence the warning keeps',
        () {
          final project = withTexturedQuad(
            withUv: false,
            side: 1024,
            texelsPerMeter: 512,
          );
          expect(texelDensityOf(project, project.objects.single), isNull);
        },
      );

      test('null for a target with no texture of its own', () {
        final project = ModelProject().added(
          (int id) => ModelObject(
            id: id,
            name: 'ghost',
            geometry: EditedGeometry(unitQuad()),
            transform: Matrix4.identity(),
          ),
        );
        expect(texelDensityOf(project, project.objects.single), isNull);
      });

      test('null for geometry with no topology to walk faces over', () {
        final project = ModelProject().added(
          (int id) => ModelObject(
            id: id,
            name: 'socket',
            geometry: const SocketGeometry(),
            transform: Matrix4.identity(),
          ),
        );
        expect(texelDensityOf(project, project.objects.single), isNull);
      });
    });
  });

  group('topology, which is MeshChecks and not this', () {
    test('a surface pinched at a point is a warning naming the object', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(boxesAtACorner())]),
        // Quads are not what this test is about; the two boxes are made of
        // them and would otherwise report as well.
        trianglesOnly: false,
      );

      // Mutation: drop `nonManifoldVertices` from the list. Nothing else in
      // the readiness looks at how faces meet, so this is 0 issues, and a
      // model that cannot be thickened, subdivided or printed exports without
      // a word.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('1 vertex where'));
      expect(ready.issues.single.message, contains('"a"'));

      // Mutation: drop `object: object` from the issue. The name is still in
      // the sentence, so a test reading only the message stays green while a
      // panel that highlights `issues.object` stops highlighting — and a null
      // there means something else again, which is that the project as a whole
      // is to blame the way the budget is.
      expect(ready.issues.single.object?.name, 'a');

      // It draws, so it does not stop the export.
      expect(ready.canExport, isTrue);
    });

    test('a profile that requires a manifold turns the same pinch into an '
        'error', () {
      // Mutation: keep `Severity.warning` regardless of
      // `requireManifold`. A profile built for a target that must be
      // watertight — 3D printing, physics baked from the mesh — would then
      // let a model with a pinched vertex through as a warning nobody has to
      // act on, which is the one thing that profile asked never to happen.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          EditedGeometry(boxesAtACorner()),
        ], profile: const ProjectProfile(requireManifold: true)),
        trianglesOnly: false,
      );

      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.error);
      expect(ready.canExport, isFalse);
    });

    test('a shell wound inside out is a warning', () {
      final mesh = EditMesh.cuboid();
      mesh.beginStep();
      mesh.flipNormals();
      mesh.endStep();

      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(mesh)]),
        trianglesOnly: false,
      );

      // Mutation: drop `invertedShells`, and a box you can see straight
      // through into the far wall of goes out with nothing said — 0 issues
      // here.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('6 faces'));
      expect(ready.issues.single.message, contains('inside out'));
      expect(ready.issues.single.object?.name, 'a');
    });

    test('a face with no area stops the export', () {
      // Three points in a line, and a second face beside it that is fine.
      final mesh = EditMesh.fromFaces(
        <Vector3>[
          Vector3(0, 0, 0),
          Vector3(1, 0, 0),
          Vector3(2, 0, 0),
          Vector3(0, 1, 0),
        ],
        <List<int>>[
          <int>[0, 1, 2],
          <int>[0, 2, 3],
        ],
      );

      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(mesh)]),
      );

      // Mutation: lift this as a warning like the other two. A face with no
      // area has no normal, so what gets written for it is a division by zero
      // in a vertex buffer, and `canExport` saying true here is the panel
      // handing somebody a file that disappears on half the drivers that open
      // it.
      // The next word is asserted with the count, and that is the plural rule
      // being tested as well: `contains('1 face')` is satisfied by "1 faces",
      // so a `_count` that had lost its singular branch would read as covered
      // here while the panel said "1 faces".
      expect(ready.issues.first.severity, Severity.error);
      expect(ready.issues.first.message, contains('1 face with no area'));
      expect(ready.issues.first.object?.name, 'a');
      expect(ready.canExport, isFalse);
    });
  });

  group('the same topology questions asked of an imported, unwelded mesh', () {
    test('a real defect is caught before anything welds or edits the mesh', () {
      // `flatBoxesAtACorner` has never been an `EditMesh` — every corner of
      // every triangle is still its own vertex, the way a file straight off
      // a loader arrives — so this is `tut-01`'s own case: an imported mesh
      // reads its readiness before the weld checkbox, or any mesh command,
      // has turned it into `EditedGeometry`.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[flatBoxesAtACorner()]),
      );

      // Mutation: revert `_issuesWith`'s `ImportedGeometry` case to only
      // `_morphTargetIssues`, and this reads 0 issues — "ready to export"
      // for a mesh that cannot be thickened, subdivided or printed, exactly
      // the false "ready" `tut-01`'s own gap-journal row named.
      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.warning);
      expect(ready.issues.single.message, contains('1 vertex where'));
      expect(ready.issues.single.object?.name, 'a');
      expect(ready.canExport, isTrue);
    });

    test('the same defect is an error once the profile requires a manifold, '
        'unwelded or not', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          flatBoxesAtACorner(),
        ], profile: const ProjectProfile(requireManifold: true)),
      );

      expect(ready.issues, hasLength(1));
      expect(ready.issues.single.severity, Severity.error);
      expect(ready.canExport, isFalse);
    });

    test('a genuinely clean imported mesh still reads no issues', () {
      // The false positive this fix must not introduce: a flat, unwelded
      // buffer with nothing wrong with it once welded back together reads
      // exactly as clean as the `EditedGeometry` case at the top of this
      // file does.
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[flatTetrahedron()]),
      );

      expect(ready.issues, isEmpty);
      expect(ready.canExport, isTrue);
      expect(ready.says, 'ready to export');
    });

    test('an EditedGeometry object built from the same shape reports the '
        'identical issue', () {
      // Not a new rule for imported meshes — the same `MeshChecks` question,
      // asked of a mesh already welded into real topology, so the two forms
      // of the same object cannot silently disagree about what is wrong
      // with it.
      final imported = ExportReadiness.check(
        projectOf(<Geometry>[flatBoxesAtACorner()]),
      );
      final edited = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(boxesAtACorner())]),
        trianglesOnly: false,
      );

      expect(imported.issues.single.severity, edited.issues.single.severity);
      expect(imported.issues.single.message, edited.issues.single.message);
    });
  });

  group('a shape that still knows its own parameters', () {
    test('is not an issue, because it is built on the way out', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[ParametricGeometry(ParametricCuboid())]),
      );

      // Mutation: report anything at all about a `ParametricGeometry` — that
      // it has no topology to check, that it should be converted first — and
      // this is 1 issue. The shape builds itself into triangles on the way
      // out, so the only thing such an issue could tell somebody is to throw
      // away the parameters that let them change the segment count.
      expect(ready.issues, isEmpty);
      expect(ready.canExport, isTrue);
    });
  });

  group('the line for the status bar', () {
    test('is the worst of it, with the rest counted', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[
          EditedGeometry(EditMesh.cuboid()),
          EditedGeometry(EditMesh.empty()),
        ]),
      );

      // Mutation: put the warnings first — the order the objects are in, which
      // is the order they were found. The bar then leads with a quad while the
      // export is blocked by an empty mesh one object further down, and this
      // reads `exports with a warning`.
      //
      // What is *not* tested is the order of two warnings about two different
      // objects. Where the budget sits among the warnings is pinned above, in
      // the budget group; this is the rest of it. The two passes in `check`
      // hold that order because they do not sort at all, and a `List.sort` on
      // the severity would pass everything here while being free to swap two
      // warnings between runs. Catching that wants a project large enough for
      // the sort to reorder, which is a test about Dart rather than about
      // this.
      expect(ready.issues.first.severity, Severity.error);
      expect(ready.says, startsWith('will not export: "b" has no faces'));

      // Mutation: leave the count of the rest off the line, which is the line
      // anybody would write first. Somebody then fixes the empty object,
      // presses Export and meets the next problem, one at a time for as long
      // as the list is.
      expect(ready.says, endsWith('(and 1 more)'));
    });

    test('and stops at the problem when the problem is the only one', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(EditMesh.empty())]),
      );

      // Mutation: drop the `rest.isEmpty ? '' :` guard and always append the
      // tail. Every project with one thing wrong then ends its status bar with
      // `(and 0 more)`, which reads as a bar that has lost count. Asserted as
      // the whole line rather than as `isNot(contains('0 more'))`, because the
      // line is short enough to write down and a line nobody has written down
      // is a line that grows a stray space where two pieces meet.
      expect(
        ready.says,
        'will not export: "a" has no faces; it would be written as an empty '
        'mesh, which some loaders refuse and the rest draw as nothing',
      );
    });
  });

  group('what a failure prints', () {
    test('an issue leads with the severity, then the whole sentence', () {
      final ready = ExportReadiness.check(
        projectOf(<Geometry>[EditedGeometry(EditMesh.empty())]),
      );

      // `ExportIssue.toString` is what every expectation in this file prints
      // when it fails, so it is asserted here rather than left to be read off
      // a red run: a `toString` that dropped the severity would take the one
      // thing that says whether the export is blocked out of every diagnostic
      // in the suite, and nothing would go red to say so.
      expect(
        ready.issues.single.toString(),
        startsWith('error: "a" has no faces;'),
      );
      expect(ready.toString(), 'ExportReadiness(1 issues)');
    });
  });
}
