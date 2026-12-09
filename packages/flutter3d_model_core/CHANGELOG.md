## 1.0.0-rc.4

- **`ProjectModelDocument` lets old versions go.** Its mesh and level
  caches were keyed by `(id, version)` and kept every version an edit ever
  made, for as long as the document lived — a whole MCP session. Each `of`
  now keeps the meshes of the objects as they stand and the
  `staleVersionsKept` built most recently of the rest (16 by default,
  `ProjectModelDocument.defaultStaleVersionsKept`, so an undo or two is
  still a hit), and drops the others with their levels and, for an object
  no longer in the project, its modifier fold. `cachedMeshes`,
  `cachedMeshBytes` and `evictedMeshes` say what it holds and what went.
- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **Breaking: `RenderProjectView.values` grows.** `viewer` joins its
  end, and the seven before keep their order. A switch that named every
  view adds `viewer` or a wildcard.
- **A picture from the view a product viewer opens on.**
  `RenderProjectView.viewer` is `ModelViewer3D`'s opening framing, number
  for number: 0.6 radians round, 0.3 up, a lens of a quarter of pi, a
  quarter further off than the bounding sphere's tight fit. Every view
  says its margin as `fit`; the other seven keep 1.2 and their pictures.
- **A model draws to stills and turntables with no window.**
  `ModelStudio.open(document, device:, width:, height:)` uploads a decoded
  model once, textures included, decoded in pure Dart, and lights it as
  the modeller lights a project; `shoot(yaw:, pitch:)` answers RGBA with
  straight alpha over a transparent page, `turntable(frames:)` a turn at
  one distance, and `encodeTurntable` writes the turn as one looping
  animated PNG. What a still cannot draw (an image no decoder reads, a
  skinned or morphed surface, a texture transform) is in `warnings`.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, a project keeps what it does not know.**
The project format is version 3, `.f3d`'s flagged directory: a section
this version cannot read is kept, and after an edit only the sections
flagged safe-to-copy go on. A project names a plugin's lighting model by
its word and needs the plugin. Every `options:` is `settings:`, a time in
a `double` ends in `Seconds`, and the results that were records are final
classes. `dart fix` and `migrate` rewrite every one.

- **A material's `occlusionAffects` survives the editor.** The project
  file writes it as a word when it is not `both`, the material key tells
  two materials apart by it, an import and a linked `.fmat` keep it, and
  `material.setField` takes `occlusionAffects` with `both`, `direct` or
  `indirect`.
- **A morphed mesh is flagged only when its texture cannot be built.**
  Readiness warned for any morphed mesh wider than the profile's texture
  limit; the deltas wrap into rows now, so it warns when the rows they
  need exceed the limit, and says how many.
- **Breaking: `DescribedElement` is a class.** It was a record typedef;
  it is a `final class` with the same fields and `==`, and `normal`,
  `area` and `length` may be left out.
- **An edited project keeps only the later sections flagged safe-to-copy.**
  `writeProject` wrote back every section it did not read, so a 1.0 editor
  that moved the objects kept a later section naming them by their old
  places. A section read from a file is written back unflagged only into
  the project read with it; once the project is edited, only a section
  flagged `F3dSectionFlags.safeToCopy` is kept, as `.f3d` does.
- **A project names a plugin's lighting model by its word, and needs the
  plugin.** A material's `lightingModel` is `LightingModel.name`
  (`acme_ink.Ink`), as in `.fmat` and `.f3d`, where it was the shader name
  (`acme_ink__Ink`, still read). `readProject` refuses a material whose
  model's plugin is not among its `lightingModels`, naming the plugin,
  where it opened the material unset and the next save dropped the model.

- **Breaking: one concept has one spelling.** A field of view is
  `fieldOfView` (where it was `fovY`, `yfov` or `fov`), a ray is cast with
  `rayCast` and half a size is `halfExtents`, as the rest of the engine
  names them: `ImpostorAtlas.cameraFor`,
  `ImpostorCard.framing`, `bakeImpostor`. The same values under
  the one name; serialized keys are unchanged, and `dart fix` renames the
  calls, the arguments and the overrides.
- **Breaking: `buildSkeleton`, `previewRig`, `fromModelDocument`,
  `importInto` and `importReportOf` take `settings:`, where they took
  `options:`.** A parameter or a field that holds a `…Settings` is named
  `settings`, as every other one is, where some were `tuning`, `config` or
  `options`: the same value under one name. `dart fix` renames the arguments
  and the fields.
- **Breaking: a time in a `double` says seconds in its name.**
  `CurveSample.time` is `CurveSample.timeSeconds`, `KeyShape.time` is
  `KeyShape.timeSeconds`, `KeyTable.duration` is `KeyTable.durationSeconds`,
  `Keyframe.time` is `Keyframe.timeSeconds`, `MoveKeys.deltaTime` is
  `MoveKeys.deltaSeconds`, `SetKey.time` is `SetKey.timeSeconds`,
  `evaluateShapeDriversLive(… time:)` takes `timeSeconds:`,
  `resolveIkConstraint(… time:)` takes `timeSeconds:` and
  `resolveLookAtConstraint(… time:)` takes `timeSeconds:`; the value and its
  unit are what they were. `dart fix` carries each rename out.
- **The project, its history and the material commands read the engine's
  lighting models.** `readProject`, `CommandJournal.replay` and
  `modelCommandFromJson` take `lightingModels:` (`Renderer.lightingModels`),
  and `SetMaterialField` and `LinkMaterialFile` carry it: a material set
  to, or a `.fmat` linked with, a plugin's lit model reads as that model,
  where only the built-in ones were looked up and a plugin's opened unset.
  A `lightingModel` value is read as `LightingModels.named` reads it, so a
  built-in model's name matches in any case.
- **A project keeps the sections it does not know.** A section of a kind
  `ProjectSection.known` does not list is read into
  `ModelProject.unknownSections` (`ProjectExtraSection`) and written back on
  save, through every edit, where a project a later editor wrote lost what
  that editor added the first time this one saved it.
- **The project format is version 3: `.f3d`'s flagged directory.** The
  header's fifth word is the size of a directory entry and each entry
  carries `.f3d`'s flag bits: a section nobody here knows marked
  must-understand refuses the file, and a known one with an unknown high
  bit too. `writeProject` writes version 3 only for a project holding a
  flagged section; every other project is the version 2 file a 1.0 reader
  opens. `projectVersion` is 3. `v3/workshop.f3dproj` and
  `v2/history.f3dproj` hold history, its own images and a baked simulation,
  sections no fixture held before.
- **Breaking: results that were records are final classes.** `AddNode`,
  `ImpostorAtlas`, `ModelHistory`, `TextureGraph`, `blockLayoutFor`,
  `curveSamples`, `dirtyRectOf`, `dirtyTilesBetween`, `polygonEdgesOf`,
  `renderPost`, `resolveIkConstraint`, `resolveLookAtConstraint`,
  `tangentHandles` and `valueRange` answered or held a record, which can
  never gain a field. Each answers a final class now, with the record's
  field names (a positional `$1` has a name of its own), `==` and
  `hashCode`. A field read compiles as before; a destructuring pattern names
  the class, and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `AtlasCell`, `ImpostorView` and `SourceLink` are final
  classes**, where they were record typedefs a minor
  could never add a field to. The fields keep their names, with `==` and
  `hashCode`; a record literal names the class, as a destructuring pattern
  does.

## 1.0.0-rc.1

- **A texture clamped to its border is read back as it was written.** The
  project file writes `clampToBorder` for `SamplerAddressMode.clampToBorder`
  and reads the word again; it wrote the name and read nothing before.
- **Breaking: `BoneMap`, `BuiltRig` and `TwoBoneIkResult` are `final
  class`es**, values the rig builder hands back, so they can gain fields in
  a minor.
- **Breaking: `ModelCredit`, `RigPreview` and `ImpostorBake` are classes.**
  The same fields as getters (`ModelCredit` and `RigPreview` equal by
  value); a credit is built with `ModelCredit(…)`, so it can later carry
  more of what a licence asks for.
- **Breaking: a project's lights are the scene's `LightType`, its export
  issues a `Severity`, and its colours `LinearColor`s.**
  `ProjectLightType` and `ExportSeverity` are gone into the foundation's
  types; a project holds an area light. `ProjectLight.color`,
  `ColorTextureNode.value` and `CheckerTextureNode.colorA`/`colorB` are
  `LinearColor`s, as a light node's colour is.
- **Breaking: the command arguments' readers throw.** `BrushSample`,
  `PaintMirror`, `PaintSample`, `ShapeDriver`, `SimulationCache`,
  `SkinWeightsBlob`, `JobRequest` and `JobResult` `fromJson` throw a
  `ProjectFormatException` naming the field where they answered null; a
  journal entry whose arguments do not read is still skipped whole.
- **Breaking: `TextureInputSocket` is a class.** A node of your own
  declares `TextureInputSocket(type:, from:)`; the fields read as before.
- **Breaking: `Key` is `Keyframe`, `BlendMode` is `PaintBlendMode`, and
  `RenderRefusal` is `RenderRefusalException`.** The first two are names
  Flutter's material library exports too, which every file importing both
  had to `hide`; a thrown type says so in its name. Same members; `dart
  fix` renames each use.
- **A paint command reads `color` and `center`.** `paintStroke` and
  `paintVertexColour` read `color` and a sample's `center` where they are
  given, and `colour` and `centre`, the words a journal holds, otherwise;
  `setOrigin` reads `boundsCenter` as well as `boundsCentre`.
- **A project says who made it and on what terms, and what its materials
  are made of.** `ModelProject.rights` (a `DocumentAsset` holding the
  copyright, the author and the licence; `copyWith(rights:,
  clearRights:)`) is taken from the model a project is opened from
  (`fromModelDocument`), kept through the `.f3dproj` file under `rights`,
  and written into what it exports (`toModelDocument`). A material's
  `physicalMaterial` and `materialVersion` are kept through the file as
  well. Both are optional keys of version 2, written only when said, so a
  project without them is the bytes it was.
- **Breaking: fifteen enums are open sets and five sealed types are not
  sealed.** `AuditCheck`, `ExportFormat`, `ExportSeverity`,
  `OriginPlacement`, `ProfileTarget`, `ResizeFilter`, `SelectionMode`,
  `StepAuthor`, `TextureBlendMode`, `TextureEncoding`, `TextureFileFormat`,
  `TextureValueType`, `TransformPivot`, `TransformSpace` and `UpAxis` are
  classes with constants; `ExportResult`, `Geometry`, `ModelCommand` and
  `ParamHint` are `abstract final`. A value or a case a later minor adds
  breaks no `switch`, which ends with a wildcard; the words `.f3dproj` and
  the journal write are unchanged. `TextureChannel` and `RecoveryDecision`
  stay enums, closed for good.
- **Breaking: `TextureNode` is an `abstract base class` with a visitor.**
  `accept` hands a node to a `TextureNodeVisitor`, which has a method per
  kind and answers `visitUnknown` for a kind it predates, so a pass over a
  texture graph keeps compiling when a later minor adds a node.
- **Breaking: a project's lights are lux and candela, in `.f3dproj`
  version 2.** `ProjectLight.intensity` holds what `LightNode.intensity`
  holds, lux for a directional light and candela for the others, and
  `LightingSync` hands it over as it is; a new light is
  `LightNode.defaultIntensity`, about 5 790.6, the light it always drew
  as. A version 1 file held the engine's pre-1.0 unit and is lifted as it
  is read, so an old project opens as bright as it was; it is saved back at
  version 2. `test/fixtures/v2/workshop.f3dproj` is the file this build
  writes, a lamp of 800 cd in it.
- **A selected object is tinted as it was in 0.8.** `renderProject` mixed
  the linear base color with the selection orange as if both were sRGB
  numbers; it now encodes the color to sRGB, mixes 60% of the way to the
  orange there and decodes the result.

- **Breaking: `WeightPair` is not re-exported.** What `bindWeights` hands back
  is `flutter3d_mesh`'s, and a caller that spells it depends on that package.

- **Breaking: `EnumHint` is `ChoiceHint`, and `TextureUsage` is
  `TextureBudgetUsage`.** `EnumHint` is the material's in `flutter3d_core`
  and `TextureUsage` the device's in `flutter3d_hardware`; a file that
  read both had to hide one, and the modeller's own names now say what
  they are. `measure` returns the renamed type; `dart fix` renames every
  use.
- **`rootMotionExtra` is `flutter3d_core`'s.** The key a clip's root
  motion is kept under was declared here too, with the same value; the
  root motion commands use the core's, so the document and the player
  cannot drift apart.
- **Depends on `flutter3d_foundation` instead of the plugin API**, for the
  `CapabilityException` a render refusal extends.

- **Breaking: `RenderPreset.clearColor` and `bakeImpostor(clearColor:)`
  are `LinearColor`s**, linear as `RenderView.clearColor` is, where they
  were sRGB `Vector4`s: `LinearColor.fromSrgb(r, g, b, a)` draws the same
  picture.
- **`.f3dproj` keeps the manifest keys it does not read.**
  `ModelProject.unknown` holds them, every edit carries them, and a save
  writes them back where they were, so a project a later minor wrote keeps
  what it added; a key this build writes is never taken from them.
- **Words in `.f3dproj` come from explicit tables.** Every Dart enum the
  project file, the command journal and a command's arguments hold — the
  history step's author, the profile's target and texture format, a
  material's alpha and wrap modes, a selection, a texture node's blend and
  channel, a transform's pivot and space, a key's path and interpolation, a
  boolean's operation — is written and read through `project_wire.dart`,
  with the words it had, so renaming a Dart value changes no file.
- **`.f3dproj` is a format in the registry**: `projectFormat`
  (`f3d.project`), with its fixture. `ProjectRefused.toException` gives a
  `ProjectFormatException` to a caller that cannot go on.
- **Breaking: a texture graph that will not read throws
  `TextureGraphFormatException`**, a `Flutter3dFormatException`, where it
  threw the SDK's `FormatException`. A project whose graph does not read is
  refused with a sentence (`ProjectRefused`), and a journal entry whose
  graph does not read is skipped like every other unreadable one.

- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `ImportOptions` is `ImportSettings`, `LodSpec` is `LodSettings`,
  `RigBuildOptions` is `RigBuildSettings`. Every settings class is `final`
  with a `const` constructor and a `copyWith` over every field; a nullable
  field is reset with `copyWith(clearX: true)`. `dart fix` carries the
  renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kHistoryBudgetBytes` is
  `defaultHistoryBudgetBytes`, `kMaxSkinInfluences` is `maxSkinInfluences`,
  `kPanoramaCubeLevels` is `panoramaCubeLevels`, `kPanoramaCubeSize` is
  `panoramaCubeSize`, `kProjectChecksumEntryBytes` is
  `projectChecksumEntryBytes`, `kProjectChecksumOffset` is
  `projectChecksumOffset`, `kProjectHeaderBytes` is `projectHeaderBytes`,
  `kProjectImageEntryBytes` is `projectImageEntryBytes`,
  `kProjectImportedEntryBytes` is `projectImportedEntryBytes`,
  `kProjectMagic` is `projectMagic`, `kProjectMeshEntryBytes` is
  `projectMeshEntryBytes`, `kProjectSectionEntryBytes` is
  `projectSectionEntryBytes`, `kProjectSimulationEntryBytes` is
  `projectSimulationEntryBytes`, `kProjectVersion` is `projectVersion`,
  `kRootMotionExtra` is `rootMotionExtra`. The values are the same;
  `dart fix` carries the renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `AssetAudit.clean` is `isClean`; `BudgetUsage.over` is `isOver`;
  `JournalReplay.ok` is `isOk`; `Outcome.ok` is `isOk`;
  `PanoramaSync.rebuiltLast` is `didRebuildLast`;
  `ProfileBudgetReport.anyOver` is `hasAnyOver`. `dart fix` carries the
  renames.
- **Breaking: units in names (docs/CONTRACTS.md).** `BendJoint.degrees` is
  `angle`, in radians; the journal and the `bendJoint` tool keep their
  `degrees` argument and convert. `ImpostorCard.framing(fovYRadians:)` is
  `fovY`.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `baseCentre` is `baseCenter`, `boundsCentre` is `boundsCenter`,
  `centre` is `center`, `colour` is `color`, `elementCentre` is
  `elementCenter`, `licence` is `license`, `normalise` is `normalize`,
  `PaintVertexColour` is `PaintVertexColor`, `texelsPerMetre` is
  `texelsPerMeter`. Only the Dart names changed: a file keeps the keys it
  was written with, and `dart fix` carries the renames.
- **Breaking: `poseOf` returns an `AnimationPose`.** The engine's
  animation `Pose` is `AnimationPose` in 1.0, so it no longer shares a name
  with the simulation's; `dart fix` renames it.

- **`BakeClothJobRequest` takes the `physics` its cloth steps on.**
- **Breaking:** `RenderRefusal` extends `CapabilityException` instead of
  implementing `Exception` directly. The name and members are unchanged and
  every `on` clause that caught it still does; every exception the engine
  throws now hangs from `Flutter3dException` in `flutter3d_plugin_api`, in one
  of four families: format, capability, plugin and resource. A caller who
  reports anything the engine refused catches the root; one who acts on a kind
  catches its family. The migration table marks it as nothing to do.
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

- **A project file names a plugin's lighting model.** Reading a material's
  `lightingModel` and setting it through a command search
  `LightingModels.all`, the built-in models and every one a plugin
  registered, where they searched `LightingModel.builtIn` alone.

- **Breaking: `ModelProjectView` and `SimulationBakeRequest` can no longer be
  implemented outside their own library: each is an `abstract base mixin
  class` now, so a game or a test mixes it in (`with`) and its class is
  `final` or `base`. A member added to one in a 1.x release arrives with a
  body, which an `implements` could not have taken without breaking somebody.

**The cloth bake runs on the run's physics.** `BakeClothJobRequest` steps
its mesh through `PhysicsBackend.current.cloth`, which is the core when the
game started on it and `stepCloth` otherwise. This package still does not
depend on the core.

**The rigid bake takes its solver.** `BakeRigidBodyJobRequest(dynamicsFor:)`
steps the box with what a caller hands over: the reference by default, the
physics core from a caller that has it. The box's corners turn as the body
turns.

**A project keeps its characters' animation graphs.**
`ModelProject.animationGraphs` holds them by name, as `AnimationGraphJson`
writes them. `SetAnimationGraph` sets one, refused with the reason when it
does not read or has any of `AnimationStateMachine.problems` against the
project's clips. `RemoveAnimationGraph` takes one away. The project file
writes them when there are some, and every history step that changed them,
so an undo after reopening puts them back. An export writes them into the
model's root `extras`, and an import keeps every one, as the project file
does: one this build cannot read is refused only when somebody sets it.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0

**A project keeps a material's layers beyond metal-rough.** A
`SurfaceMaterial`'s `extensions`, the `MaterialExtensions` holding
`KHR_materials_ior`, `KHR_materials_specular` and `KHR_materials_clearcoat`,
is written to the project's material entry under `"extensions"` when a layer
is set and read back from it. The material commands carry it, `importInto`
remaps its textures, and the scene built from a project draws such a material
with the layered lighting model when a layer changes its shading. A material
with no layer is written as before. `M1`

**`AssetAudit.of(project)` measures an asset that arrived before it is
used.** Its `findings` are `AuditFinding`s, one sentence each with the
numbers in it, under five `AuditCheck`s: `units`, an overall size outside
`assetMinSize` (1 cm) to `assetMaxSize` (100 m), naming the unit the file was
most likely written in; `pivot`, the distance from the origin to the middle of
the base (`baseCentre`, `pivotDistance`); `materials`, materials identical
but for their names; `mesh`, what rebuilding each imported mesh's topology
would drop, split or turn round (`MeshAudit`); and `readiness`, every
`ExportReadiness` issue including the triangle and texture budgets. `says`
puts it in words. It measures and changes nothing; `flutter3d_model_mcp`'s
`audit` does the repairs.

**`materialKey(surface, named:)` is public.** It is the comparison key
`importInto` deduplicates materials by, and `named: false` leaves the name out,
which is how the audit finds duplicates.

**`renderSheet` takes `views`.** They are laid out in two rows. The default
four draw the same sheet as before, and all seven of
`RenderProjectView.values` make a 4x2 sheet with one tile empty.

**Animation pointer tracks pass through the rig pipeline.** Retargeting
carries an `AnimationPath.pointer` track, which moves a material or light
value, and the keyframe commands refuse the path as they refuse `weights`.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**A project's sun keeps its shadow.** The renderer reads `castsShadow` on a
directional light since 0.7.1, and every saved project wrote `false` for its
sun as a default nobody chose. `LightingSync` hands a directional light
`castsShadow: true` whatever the project says, which is what it always drew;
the flag still decides for point and spot lights.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `vector_math` ^2.4.3.

## 0.7.0

**The first publication.** The 0.6.0 below was a number carried inside the
workspace and never reached pub.dev, and it describes a registered skeleton.
0.7.0 is the number the whole shelf goes out on, so that one number names one
tree and `^0.7.0` on any `flutter3d_*` package resolves against every other;
`doc/boundary-0.7.0.md` lists the thirteen packages that begin here. What
follows is what the skeleton was filled in with. Nothing in it imports Flutter
or `dart:ui`, and `dart:io` appears only under `bin/` and `tool/`.

**A project is a value, and an edit is a command.** `ModelProject` is
immutable and its object ids are never reused. `ModelCommand` is sealed; each
has a `name`, a `says` that reads as a sentence, `arguments`, `hints` for a
panel to draw from, and a `toJson` that `modelCommandFromJson` reads back,
answering null and never throwing. `modelCommandNames` lists 125 of them.
`ReplaceDocument` is deliberately outside that table. A refusal is an
`Outcome` with a sentence: every mesh command says why it will not touch a
parametric shape, an imported mesh or a socket.

**`ModelHistory` keeps documents and rolls mesh journals with them.** `run`,
`amend`, `undo`, `redo`, `transaction` and `markSaved`, 64 steps deep and
trimmed by bytes as well, under `kHistoryBudgetBytes` of 512 MiB, because the
size of a sculpt step cannot be predicted; the newest step is never dropped.
A `HistoryStep` carries a `StepAuthor` of `person` or `agent` and a `client`.
`undo(onlyIfAuthoredBy:)` lets an agent's undo refuse a person's step,
`undoAllBy` stops at the first step somebody else made, and a person who
amends an agent's step takes it over.

**`CommandJournal` and recovery.** A journal is JSON Lines with the author on
every record. A transaction's begin marker is written lazily, so an empty one
writes nothing, and `rollbackTransaction` marks a batch that must replay as
all or nothing. `CommandJournal.replay`, `recoveryPathFor`, `decideRecovery`
and `AutosavePolicy` are what an application builds crash recovery from.
Selection is a command too, from `SelectAll` to `SelectFacing`, `SelectNear`
and `SelectElements`, so a journal that selects and then edits replays.

**The `.f3dproj` container.** `writeProject` and `readProject` with
`kProjectMagic` "F3DP", numbered sections for the manifest, edited meshes,
blobs, imported meshes, images, checksums, history and simulation caches, a
CRC-32 per section and a header sum over the table. A fuzz found 7342 of
10 488 single-byte flips opening silently before the checksums.
`kProjectVersion` is 1 and has not moved: every key added since is optional on
read, so a file written at any point of this package's history opens. The
reader refuses a newer version and a missing required field, and turns an
unknown enum name into a default with a warning in `ProjectOpened.warnings`.
The undo history is written only on request and trimmed to `maxHistoryBytes`,
4 MiB by default, since it measured about nine times the file. An object's
modifier stack and the project's `SceneLighting` are written when they are not
the default, and lighting is carried through a saved history the way the
material table is, so an undo after reopening puts back that step's lamps. For
most of this package's life neither was written: `ModifierSlot` had a `toJson`
the format never called, and a mirror or three lights lasted until the file
was closed. A slot or a light this build cannot read is dropped with a warning
and the file still opens.

**Objects.** `AddPrimitive`, `AddLathe`, `AddSocket`, `SetParametric`,
`BakeToMesh`, `BuildTopology`, `DuplicateObjects`, `DeleteObjects`, `Rename`,
`SetParent`, `SetObjectVisible`, `SetObjectLocked`, and `MoveBy`, `RotateBy`
and `ScaleBy` with a `TransformPivot` and a `TransformSpace`. `SetOrigin` and
`ApplyTransform` compensate the children and flip the winding under a mirror.
A duplicate copies its `EditMesh` through `toBytes`, since a shared instance
extruded both objects.

**Mesh commands.** `Extrude`, `LoopCut`, `BevelEdges`, `InsetFaces`,
`BridgeLoops`, `SlideEdges`, `DeleteElements`, `MergeByDistance`,
`DissolveEdges`, `Separate`, `FillHoles`, `Triangulate`,
`RecalculateNormals`, `TransformElements`, `SubdivideMesh`, `Retopologize`
and `DrawQuad`, over `flutter3d_mesh`. A command that adds vertices grows the
object's shape keys to cover them. `SubdivideMesh` and `Retopologize` refuse a
mesh with skin weights or shape keys.

**A modifier stack per object.** `ModelObject.modifiers` holds `ModifierSlot`s
with `enabled` and `inExport`; `AddModifier`, `SetModifierField`,
`ToggleModifier`, `ToggleModifierExport`, `ReorderModifier`, `RemoveModifier`
and `ApplyModifier` edit it. `ModifierEvaluationCache.evaluatedMesh(project,
object)` resolves a boolean's operand recursively behind a cycle guard.
`toModelDocument` folds the slots marked `inExport`, and `planExport` takes
`applyModifiers`. Long work leaves the step through `JobRequest` and comes
back through `ApplyJobResult`, which refuses a result whose `baseVersion` is
stale.

**Materials, texture graphs and budgets.** `ProjectMaterial` carries a
`surface`, a linked `fmat` and a `graph`. `AddMaterial`, `DuplicateMaterial`,
`RemoveMaterial`, `SetMaterialField`, `SetTexture`, `AddImage`,
`AssignMaterial`, `LinkMaterialFile` and `EmbedMaterial` edit it; images are
interned by their bytes. A `TextureGraph` is eleven sealed `TextureNode`
kinds edited by `AddNode`, `Link`, `Unlink`, `SetNodeField`, `MoveNode` and
`RemoveNode`, checked by `validate` and baked by `bakeTextureGraph`. Its noise
is an integer hash with no `Random`, so two bakes are the same bytes.
`TextureBudget` has `desktop`, `mobile` and `web`, and `FitTexturesToProfile`
resizes what is over and leaves its input alone.

**Painting, UVs, baked maps and sculpting.** `PaintStroke` is a sphere in 3D,
so a stroke crosses a UV seam; layers are a `PaintStack` of 64-pixel
`PaintTile`s under five `BlendMode`s. `UnwrapCommand`, `MarkSeam` and
`PackAtlas` are the UV commands, and an unwrap can be restricted to the
selected faces. `BakeMaps` writes `normal`, `ambientOcclusion`, `curvature`
and `thickness`; the occlusion samples a Halton sequence so a bake repeats.
`SculptStroke` is a whole polyline with pressures and one journal step, and
`ProjectProfile.sculptTriangleLimitWeb` defaults to 300 000.

**Skeletons and skin.** `AddSkeleton`, `BindSkin`, `AddJoint`, `RemoveJoint`,
which moves the joint's weights to its parent, `RenameJoint`,
`ReparentJoint`, `SetRestPose`, `MirrorJoints`, `BendJoint`, `SetRig` and
`PaintWeights`. `buildSkeleton` fits a `RigTemplate`, a `humanoid` of 17
joints or a `quadruped` of 15, to markers, and `previewRig` shows it first.
`rigIssues` runs nine checks against the profile's limits, which
`SetProfileLimits` holds to 64 joints and 4 influences. `retargetClip` with
`lockFeet`, `autoMap`, `looseAutoMap` and `solveTwoBoneIk` came with
`flutter3d_rig`, with three fixes since: a sign error in the two-bone solver
for a chain bent at rest, a `RangeError` in `lockFeet` for tracks of mixed
kinds, and inverse bind matrices for a mesh whose transform is not identity.

**Animation and shape keys.** `ProjectClip` with `ProjectTrack`s and a
`KeyTable`; `AddClip`, `SetKey`, `MoveKeys`, `DeleteKeys`,
`SetInterpolation`, `SetTangent` and `PoseJoint`; `curveSamples` and
`tangentHandles` for a curve editor; `ProjectProfile.fps`, 30 by default, and
`frameSnap`. `IkConstraint` with `bakeIk`, and `LookAtConstraint` with
`bakeLookAt`, which is resolved and baked and not yet stored on a skeleton.
`ExtractRootMotion` and `BakeRootMotionIntoClip` keep the motion under
`kRootMotionExtra`. `ShapeSet`, `SetShapeWeight`, `AddShapeFromMesh`,
`RenameShape`, `DeleteShape` and `KeyShape` are the shape keys, and a
`ShapeDriver` moves one from a joint's rotation, live through
`evaluateShapeDriversLive` or baked through `bakeShapeDrivers`.

**Simulation.** `BakeClothJobRequest`, `BakeRigidBodyJobRequest` and
`BakeParticleSystemJobRequest` bake through `flutter3d_physics` and
`flutter3d_particles` into a `SimulationCache`. `ApplySimulationCache`
refuses a stale `baseVersion`, `BakeSimulationToShapes` reduces a cache to
shape keys, 8 at most by default, and a cache is saved in its own project
section with its frames deduplicated by identity.

**Levels of detail and impostors.** `LodSpec` with a `ratio` and a
`maxScreenFraction`; `AddLod`, `SetLodRatio` and `RegenerateLods`;
`LodMeshCache.meshFor`. `bakeImpostor` renders an `ImpostorAtlas` of views
around an object through a device the caller supplies.

**Scene lighting.** `SceneLighting` holds `ProjectLight`s, a
`SceneEnvironmentPreset`, exposure and `ScenePostSettings`, edited by
`AddLight`, `RemoveLight`, `SetLightField`, `SetLightTransform`,
`SetEnvironment`, `SetSceneLightingField` and `SetPanorama`, which refuses an
image that is not 2:1 and names its size. `ProjectLightType` and
`SceneEnvironmentPreset` are final classes with static constants and not
enums, as are `RigTemplate`, `BlendMode`, `RenderShading` and
`RenderProjectView`, so a `switch` over one needs a default.

**A headless picture of a project.** `renderProject(request,
deviceFactory:)` draws one of seven `RenderProjectView`s in a `RenderShading`
of `material`, `normals`, `weights` or `wireframe`, up to 1024 pixels a side,
and answers a `RenderRefusal` in words when it will not. `renderSheet` puts
four views on one labelled sheet with a 5x7 font of its own. A wireframe is
drawn from the document's polygon edges, so a cube shows 12 and not the 18 of
its triangles. The package names no backend: the caller hands in the factory,
and `RenderSnapshotJob` takes `concurrency`, 1 by default, since the core
count cannot be asked without `dart:io`.

**Import, sources and credits.** `fromModelDocument` and `importInto` with
`ImportOptions` of `scale` and `upAxis`; an import deduplicates materials and
images by content, keeps the hierarchy and answers an `ImportReport`.
`LinkToSource`, `UnlinkSource` and `Reimport` tie an object to a `SourceLink`
of a path and a hash the caller supplies. `ModelCredit`, `creditsIn` and
`creditsFile` carry attribution to an export, and `creditsFile` is null when
nothing is owed.

**Export and readiness.** `planExport` takes an `ExportFormat` of `f3d`,
`obj`, `glb`, `stl`, `stlAscii` or `usdz`, a `TextureEncoding` of `png` or
`ktx2`, `bakeTransforms`, `only` and `force`, and answers `ExportWritten`,
`ExportRefused` or `ExportBlocked`. `dart run flutter3d_model_core:export
<in.f3dproj> <out.ext>` is the same from a command line, with `--anyway`.
`ExportReadiness` gained rules for a blend material with opaque alpha, a
texture coordinate set other than 0, a texture over budget, a linked `.fmat`,
texel density off by more than two times, and a morph target wider than the
profile's texture limit; `ReadinessCache` keeps the answer per version, and
`ProfileBudgetReport` totals a project against a `ProjectProfile`.

**An object's levels of detail are in the file it is exported to.**
`ModelObject.lods` was edited by three commands, turned into meshes by a cache
and shown on a screen, and the converter to a `ModelDocument` never read it, so
`.f3d`'s section for levels and `.glb`'s `MSFT_lod` were always written empty.
`ProjectModelDocument.of` and `toModelDocument` take `withLods`, and
`planExport` passes it for the formats whose `ExportFormat.carriesLods` is
true, `.f3d` and `.glb`. Each level is cut from the mesh the file carries, with
the export-bound modifiers folded in, and is cached per object version. OBJ,
STL and USDZ are given the one mesh, because their writers walk every surface
and would put every level in the same place. `withLods` defaults to false for
the same reason.

**Accepted `flutter3d_rig`, because this package and the server above it were
its only callers.** Bone-name mapping, rest-relative retargeting with a
two-bone-IK foot lock and automatic skin weights now live under `lib/src/rig/`
and are exported from this package's own library, unchanged. They still read a
rig as nodes and tracks and know nothing of a project; what went is a package
boundary nothing outside the modeller ever crossed. `flutter3d_rig` was never
published, so no pubspec outside this repository names it.

**Accepted `flutter3d_render_job` too, and with it the second scene builder
it carried.** `RenderSnapshotJob`, `RenderPreset` and `SnapshotCamera` — a
tiled snapshot with a 2×2 supersample — live in `render_snapshot.dart`, and
`sceneFromProject` is now the one walk over a project that both it and
`renderProject` draw through; the two copies had already drifted on whether a
material's own lighting model is read. The job now takes its `tileDevice`
rather than defaulting to `CpuDevice`, because this package names no backend;
the default was the only thing the old package needed Flutter for. Its tests
live in `flutter3d_cpu`, beside `renderProject`'s, where a real device is.

**What it depends on.** `flutter3d_mesh`, `flutter3d_core`,
`flutter3d_physics` and `flutter3d_particles` at `^0.7.0`, and `vector_math`.
The PNG and JPEG decoders, the PNG encoder and DEFLATE that lived here for a
while are `package:flutter3d_core/formats.dart`'s. `render_snapshot.dart` and
`texture_bake.dart` import `dart:isolate`. The archive carries
`skills/flutter3d-model-core-project-and-commands/` for a coding agent,
installed with `dart run skills@ get`.

## 0.6.0

**A registered skeleton, and it is honest about that.** The package exists so
that the structure scan, the publishing order and the check that a plain `dart
pub get` resolves it all cover the modeller's document layer from its first
commit. What goes in it — `ModelProject`, `ModelCommand`, `ModelHistory`,
`ExportReadiness` — is `doc/model-editor-plan.md` §2.2.

* **The `.f3dproj` manifest's own fields, as they have grown since**:
  `ProjectProfile` gained `target`, `maxTextureBytes`, `requireTriangles` and
  `requireManifold` (`doc-13`); `ProjectMaterial` gained `fmat`, naming a
  standalone `.fmat` file a material defers its look to, relative to the
  project (`doc-10`); and a texture binding's `mipLinear` — `flutter3d_formats`'
  `fmt-05` — is now carried through a save and a reopen, which it silently was
  not for one commit's length of this package's own history. Every one of
  these reads with a fallback rather than as a required key, so a file saved
  before any of them existed keeps opening exactly as it did — `doc-28`'s own
  rule for why none of this moved `kProjectVersion`.
