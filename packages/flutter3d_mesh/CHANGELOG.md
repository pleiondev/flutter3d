## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

**Nothing in this package changed since 1.0.0-rc.2.** This version
goes up with the rest of the engine.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, the records are classes and a concept has
one spelling.** `BakeSample`, `DisplacementMap`, `UvSpan` and the other
results that were records are final classes, and `PlacedMesh.turn` is
`rotation`. `dart fix` and `migrate` rewrite every use.

- **Breaking: `VertexFrames.into` names its vector `point`.** It was
  `world`, for a vector in the mesh's own frame. Only a positional name
  changed: a call reads as before.
- **Breaking: a long mesh operation reports a `MeshWorkProgress` and is
  called off with an `AssetCancel`.** `simplifyMesh`,
  `simplifyMeshWithAttributes`, `simplifyMeshWithAttributesMeasured` and
  `unwrapMesh` handed `onProgress` two integers named differently by each,
  and polled an `isCanceled` function. `onProgress` takes one
  `MeshWorkProgress` (`done`, `total`), which a minor can grow, and
  `cancel:` takes the engine's one cancellation signal. `migrate` wraps an
  `onProgress` closure; a polled `isCanceled` is by hand, with a TODO.
- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `MeshBvh.raycast`, `SculptMeshBvh.raycast`. The same values
  under the one name; serialized keys are unchanged, and `dart fix` renames
  the calls, the arguments and the overrides.
- **Breaking: `PlacedMesh.turn` is `PlacedMesh.rotation`**, as a scene node
  names the angles it is turned by; the same angles in radians. `dart fix`
  renames the argument and the field.
- **Breaking: results that were records are final classes.** `ConvexHull`,
  `EditMesh`, `StaticMeshShape`, `closestPointOn`, `importMeshData`,
  `isotropicRemesh`, `mergeAt`, `mergeByDistance`, `separateComponents` and
  `subMesh` answered or held a record, which can never gain a field. Each
  answers a final class now, with the record's field names (a positional
  `$1` has a name of its own), `==` and `hashCode`. A field read compiles as
  before; a destructuring pattern names the class, and
  `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `BakeSample`, `DisplacementMap` and `UvSpan` are final
  classes**, where they were record typedefs a minor could never add a field
  to. The fields keep their names, with `==` and `hashCode` (a
  `DisplacementMap`'s `heights` and a `UvSpan`'s `weights` compare by
  identity, as the buffers they are); a record literal names the class.

## 1.0.0-rc.1

- **Breaking: `MeshBrush` is a `final class`**, so it can gain a setting
  in a minor.
- **Breaking: `MeshHit` and `SimplifiedMesh` are classes** with the same
  fields (`MeshHit` equal by value), so a hit can later carry its normal
  and weights and a simplification more of what it measured.
- **Breaking: `IssueSeverity` is `flutter3d_foundation`'s `Severity`**,
  with the same three tiers and wire words.
- **Breaking: a modifier's `fromJson` throws a `ModifierFormatException`.**
  `ArrayModifier`, `BooleanModifier`, `MirrorModifier`, `SmoothModifier`
  and `SubdivisionModifier` say which field is missing where they answered
  null; `modifierFromJson` still answers null for a modifier it skips.
- **Breaking: `FittedBox` is `FittedCuboid`.** A public name does not shadow
  one of Flutter's, and `FittedBox` is a Flutter widget; the fields are the
  same, and `dart fix` renames it.
- **Breaking: `CsgOperation`, `ElementLevel`, `IssueSeverity`,
  `MeshAttribute`, `MeshDomain` and `RecipeCategory` are open sets, and
  `Modifier` and `ParametricShape` are `abstract final`.** Classes with
  constants rather than enums, and hierarchies no longer sealed, so a corner
  level, a fourth boolean or a new modifier in a later minor breaks no
  `switch`. The constants, `values`, `name` and `toString` are unchanged,
  `byName` reads a name back, and `IssueSeverity` keeps `index` for sorting.
- **Breaking: `SculptMeshBvh.raycast` answers a `TriangleHit`**, the core's
  class for what `TriangleBvh.raycast` answers, where it answered a record;
  its getters are the record's fields, so a read of one is unchanged.
- **Breaking: `LinearColor` is not re-exported.** It is
  `flutter3d_foundation`'s.

- **Breaking: `Brush` is `MeshBrush`, and `ImportReport` is
  `MeshImportReport`.** A public name has one home across the published
  packages: `Brush` is the level's box in `flutter3d_sim`, and
  `ImportReport` the project import's in `flutter3d_model_core`.
  `applyBrushStroke` and `importMeshData` take and return the renamed
  types; `dart fix` renames every use.
- **Breaking: a corner's colour is a `LinearColor`.** `CornerAttributes`'
  `color`, `EditMesh.colorOf` (which no longer takes an out vector) and
  `setColor` are linear `LinearColor`s, with the same numbers;
  `EditMesh.hasSameColor` compares two corners without making either.
  `LinearColor` is `flutter3d_foundation`'s.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `FaceTriangulator.fannedLastFace` is `didFanLastFace`;
  `MeshLayoutPlan.fannedAnyFace` is `didFanAnyFace`;
  `ImportReport.worthReporting` is `isWorthReporting`;
  `MergeReport.worthReporting` is `isWorthReporting`; `OpResult.ok` is
  `isOk`. `dart fix` carries the renames.
- **Breaking: `EditMesh.makeConsistent` is `ensureConsistent`.** `dart fix`
  carries it.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `bevelledCube` is `beveledCube`, `centre` is `center`, `colour`
  is `color`, `colourOf` is `colorOf`, `isCancelled` is `isCanceled`,
  `JournalledFloats` is `JournaledFloats`, `JournalledInts` is
  `JournaledInts`, `setColour` is `setColor`. Only the Dart names changed:
  a file keeps the keys it was written with, and `dart fix` carries the
  renames.
- **Breaking: the float32 ray is `LocalRay`.** `MeshBvh.raycast`,
  `SculptMeshBvh.raycast` and `MeshPicker`'s `faceAt`, `vertexNear` and
  `edgeNear` take a `LocalRay`, the geometry library's `Ray` renamed so it
  no longer collides with vector_math's. Nothing else changed; `dart fix`
  renames it.

- **1.0.0 is a promise: strict semver from there.** This release candidate
  already keeps it. A patch fixes bugs and
  breaks nothing, a minor adds, and a break waits for a major. The whole
  public API is stable, with no experimental exceptions, and is held to the
  snapshot in `api/`. A deprecated name stays until the next major and for
  at least six months, and says what replaces it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#the-api-is-a-snapshot)
  has the rules, and
  [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md)
  says which releases get fixes and on which platforms.

- **The web is declared.** `editInIsolate` comes from `isolate_run.dart`, or
  from `isolate_here.dart` in a browser, so a browser build has no
  `dart:isolate` in it.

**Moves with the stack to 1.0.0**, whose `flutter3d_hardware` gives
`PassEncoder.draw` a window of the bound indices and every `PassEncoder`
`setAlphaToCoverage`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0

**`clusterMesh` reorders a mesh's triangles into runs a renderer can cull.**
`clusterMesh(mesh, maxTriangles: 4096, minTriangles: 1024, foldAngle: pi / 4)`
grows each run across shared positions, keeping it near its centre and close
to its average normal, and records every run's box and cone of normals in
`MeshData.clusters`. No vertex moves and the index buffer holds the same
triangles in a new order, so anything that ignores the table draws the whole
mesh as before. `flutter3d_build`'s `--chunks` calls it for meshes above 65536
triangles. `C9`

**`simplifyMeshWithAttributes` takes a `targetError`.** A collapse that would
bend the surface further than that is refused, so the run can stop short of
`targetTriangleCount`. Left out, the result is what 0.7 returned.
`simplifyMeshWithAttributesMeasured` is the same pass and returns a
`SimplifiedMesh`: the mesh and its `error`, the largest error any accepted
collapse reached, in the mesh's own units and measured against the original
faces alone, without the boundary penalty. It is a loose upper bound (on a
sphere cut to a tenth it reads about six times the furthest any vertex moved),
good for comparing levels and for a budget. The pass is deterministic, so the
error only grows as the target falls, and a chain of levels cut from one base
has errors in the same order as its ratios. `C5`

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**Released with the rest of the stack at 0.7.1.** Nothing in this package
changed. The release it resolves against builds from pub.dev again and no
longer crashes Metal on the first unlit draw.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**The first publication.** The 0.6.0 below calls itself the first release, and
it was the first inside the workspace: it never reached pub.dev. 0.7.0 is the
number the whole shelf goes out on, so that one number names one tree and
`^0.7.0` on any `flutter3d_*` package resolves against every other;
`doc/boundary-0.7.0.md` lists the thirteen packages that begin here. What
0.6.0 describes was a spike of three entries. The rest of the package is below.

* **Breaking against the spike.** `EditMesh.halfEdgesOf(face)` is gone; walk a
  face with `forEachHalfEdge`. `verticesOf` returns a `List<int>` where it
  returned an `Iterable<int>`. `vertexCount` and `faceCount` count live
  elements, and an id is a slot that may hold a deleted one. `toMeshData` was a
  flat-normal fan and now goes through `MeshLayoutPlan`, so the vertex count of
  the same mesh differs. `MeshData`, `Ray` and `TriangleBvh` come from
  `package:flutter3d_core/geometry.dart`; `flutter3d_geometry` was folded into
  `flutter3d_core`, which is the one sibling this package depends on.

* **`EditMesh` keeps a journal, and deletion is a tombstone.** Storage is
  `JournalledFloats` and `JournalledInts`, and `beginStep`/`endStep` bracket a
  `JournalStep` that covers all nine arrays or none, so positions and topology
  cannot be undone to different versions. `undo` and `redo` walk it,
  `abandonStep` drops a step without clearing redo, and `journalBytes` with
  `dropOldestJournalSteps` serve a history budget counted in bytes. A journal
  of previous values measured 2% of a full copy where chunked copy-on-write
  measured 92 to 100% on scattered edits. `deleteFace` and `deleteVertex` leave
  slots behind so ids stay stable, and `compact()` returns the packed mesh with
  an `IdRemap`. The mesh grows in place through `addVertex`, `addFace`,
  `splitEdge`, `splitFace`, `weldTwins` and `cutTwin`.

* **Attributes live in four domains and cost nothing until written.**
  `MeshAttribute` names `uv0`, `colour`, `weights`, `joints`, `crease`, `flags`
  and `materialSlot`. UVs are per corner, because a seam is two faces
  disagreeing about one vertex; `EdgeFlags.sharp` and `EdgeFlags.seam` are
  written to both halves of an edge; `FaceFlags.smooth` is per face. A layer
  nobody wrote answers a neutral value and is not allocated, and one created
  late is padded back to the journal's depth.

* **Conversion to and from `MeshData` is three decisions made in the open.**
  `importMeshData` welds by position within `max(diagonal * 1e-6, 1e-9)`,
  rebuilds polygons and returns the mesh, an `ImportReport` and the file's
  morph targets as `ShapeKey`s. Going back, `MeshLayoutPlan.build` ear-clips
  concave faces, splits normals at `MeshNormals.defaultSmoothAngle` of 30
  degrees, merges identical corners into one GPU vertex and keeps
  `gpuVertexToVertex`, `gpuVertexToCorner` and `triangleToFace`. A kept plan
  refills positions without rebuilding: at 200 thousand triangles the full
  conversion measured 102 ms, a refill 6.7 ms and a refill of 40 vertices
  1.5 µs. Import was quadratic, 6.6 s at 50 thousand triangles, and is 101 ms
  after the edge-key fix. `toBytes` and `fromBytes` are a little-endian tagged
  format that skips sections it does not know, and `editInIsolate` runs a
  `MeshWork` on another isolate, or inline on the web.

* **Normals.** `MeshNormals.build` weights by corner angle, without which a
  cube corner moves by 19 degrees depending on how the cube was triangulated,
  and breaks averaging at a face that is not smooth, a sharp edge or an angle
  past the threshold. `rebuildAround` recomputes only the fans around moved
  vertices. `flipNormals` and `makeConsistent` are on `EditMesh`;
  `makeConsistent` leaves an open island as it found it.

* **`Selection` is a value outside the journal**, so undo does not undo a
  click. It has an `ElementLevel` of vertex, edge or face, an edge id is the
  smaller of its two half-edges, and it offers `union`, `difference`,
  `intersection`, `toggle`, `convertedTo`, `grown`, `shrunk`, `linked`,
  `boundary`, `Selection.edgeLoop`, `Selection.edgeRing` and
  `Selection.byMaterialSlot`. A loop steps only through valence 4 and a ring
  only across quads.

* **Operations take `(mesh, selection, params)` and return an `OpResult`.** A
  refusal is `OpResult.refused` with a sentence. `translateSelection`,
  `rotateSelection`, `scaleSelection` and `transformSelection` pivot on
  `medianOf`; `extrudeFaces` builds no interior walls for a region; `loopCut`,
  `insetFaces`, `bevelEdges`, `bevelVertices`, `bridgeLoops`, `slideEdges`,
  `triangulateFaces`, `deleteSelection`, `duplicateSelection` and
  `splitSelection` are the rest of that shape. Others are shaped differently:
  `mergeByDistance` and `mergeAt` rebuild the mesh and return it with a
  `MergeReport`, `separateComponents` returns a mesh and an `IdRemap` per
  island, and `dissolveEdge` and `dissolveVertex` are methods on `EditMesh`.
  Extruding one face of a box gives 12 vertices, 20 edges and 10 faces with
  the Euler characteristic still 2. Not built: a bevel with more than one
  segment, which is refused in a sentence, a knife, and
  `insetFaces(individual:)`, which is accepted and has no effect.

* **Checks, holes and picking.** `MeshChecks.all` reports n-gons, boundary
  edges, non-manifold vertices, isolated vertices, degenerate faces, duplicate
  vertices and inverted shells as `MeshIssue`s that each carry a `selection`.
  `fillHoles(mesh)` closes every boundary chain and returns how many it
  closed.
  `MeshBvh` answers `raycast`, `facesInAabb` and `facesInFrustum` and can
  `refit` without a rebuild: at 200 thousand triangles a rebuild measured
  55 ms, a refit 5 ms and one ray 0.5 µs, and 10 000 random rays agree with a
  brute-force scan. `MeshPicker` finds `faceAt`, `vertexNear` and `edgeNear`.

* **Parametric shapes, recipes and fixtures.** `ParametricShape` is sealed
  over `ParametricCuboid`, `ParametricPlane`, `ParametricLathe`,
  `ParametricSphere`, `ParametricCylinder` and `ParametricTorus`; each builds
  quads with sharp rings where the engine's primitives duplicate vertices, a
  flat cap is one n-gon, and the UVs match the engine's corner for corner.
  `recipes()` lists sixteen builders in four `RecipeCategory`s, from
  `floorLamp` to `window`, at real dimensions.
  `package:flutter3d_mesh/testing.dart` is a second library with eight fixture
  meshes.

* **Modifiers.** `Modifier` is sealed over `ArrayModifier`, `MirrorModifier`,
  `SmoothModifier`, `SubdivisionModifier` and `BooleanModifier`, each with
  `toJson`; `modifierFromJson` answers null for a kind it does not know.
  `ModifierStack.evaluate` is memoized on the identity of the base and of the
  operands, since an operand can change while the base does not.
  `catmullClark` honours semi-sharp creases and interpolates UVs per face so
  seams stay, and ten passes of `smoothVertices` with `preserveVolume` shrink
  a sphere's mean radius by 0.04% where plain Laplacian smoothing shrinks it by
  26%. `mirror(bisect: true)` throws `UnimplementedError`, and the array and
  mirror modifiers carry positions, topology and material slots and no UVs,
  colours, creases or skin.

* **Booleans.** `booleanUnion`, `booleanSubtract` and `booleanIntersect`
  return a `CsgResult` or null past `maxPolygons`, 200 000 by default, checked
  before the work and again on the result. The BSP runs on its own stack so a
  deep tree does not overflow the native one. Coplanar polygons are counted
  into `CsgResult.warnings`. The result can contain T-junctions, so it may not
  be watertight; its volume is right.

* **UV.** `projectUv` with `UvProjection.planar` or `.box`, `splitIslands`
  along seams, `lscm` solved by conjugate gradients with a Jacobi
  preconditioner, `unwrapMesh` with `onProgress` and `isCancelled`, `stretchOf`
  reading 1.0 for an isometry, and `packIslands`, a shelf packer that may
  rotate by 90 degrees.

* **Skin weights and shape keys.** `paintWeight`, `normalizeVertexWeights`,
  `pruneVertexWeights`, `mirrorWeights`, `smoothVertexWeights` and
  `gradientWeights` edit the `weights` and `joints` layers, and
  `limitInfluences` holds them to a count. A `ShapeKey` is a set of positions
  that `grownTo` and `remappedBy` keep in step with the mesh, and
  `shapeKeyMorphTargets` emits one delta per GPU row of a `MeshLayoutPlan`.

* **Simplification, remeshing and collision shapes.** `simplifyMesh` and
  `simplifyMeshWithAttributes` take and return `MeshData`, the second holding
  borders with `boundaryWeight`. `isotropicRemesh` and `retopologize` return
  an `EditMesh`; the remesher assumes a closed mesh and does not project back
  onto its source. `computeConvexHull`, `decomposeConvex` with a default of 12
  pieces, `fitBoxByInertia`, `fitSphereByInertia`, `fitCapsuleByInertia` and
  `staticMeshShape` make what a physics world needs. There is no LOD chain in
  this package; `LodSpec` is `flutter3d_model_core`'s.

* **Sculpting, multiresolution and baking.** `SculptMesh` stores a mesh in
  chunks of 1024 vertices with `dirtyChunks`, so a stroke re-uploads what it
  touched. `applyBrushStroke` takes a `Brush` of eight `BrushKind`s and three
  `BrushFalloff`s, with `symmetryX`. `Multires` keeps levels with `meshAt`,
  `displace` and `displacementMap`; a million vertices over four levels
  measured 4.1 s. `bakeNormalMap`, `bakeAmbientOcclusion`, `bakeCurvature` and
  `bakeThickness` fill a `BakedMap` through `rasterizeUv`, and `dilate` pads
  the islands. `projectBrush` maps a 3D brush to `UvSpan`s for texture paint.
  Dynamic topology is not built.

* Plain Dart. Dependencies are `flutter3d_core` `^0.7.0` and `vector_math`.
  The archive carries `skills/flutter3d-mesh-editing-topology/` for a coding
  agent, installed with `dart run skills@ get`.

## 0.6.0

**The first release, taking the set's number rather than a first of its own**,
because the whole workspace goes out together.

* **`EditMesh`: half-edge topology over `Int32List` and `Float32List`.** Faces
  of any valency, twins matched by the pair of vertices an edge runs between,
  boundaries answered as boundaries rather than as a face that is not there.

* **A cuboid as six quads, an extrusion, and the way back to `MeshData`.**
  Quads and not triangles, which is the point: a loop cut through a
  triangulated cube has nothing to cut along.

* **`validate()` and the Euler characteristic**, because every invariant here
  has been broken silently by an operation in some modeller — a `next` that
  leaves its face, a twin that is not mutual — and each is invisible until a
  loop walk runs forever.