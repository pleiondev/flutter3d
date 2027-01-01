## 1.0.0-rc.5

- **`flutter3d shaders` builds the Impeller section at GLSL ES 3.00**; build
  a bundle compiled by an earlier version again.

## 1.0.0-rc.4

- **The hook compiles the engine's compute stages for Impeller, with
  `impellerCompute: true`** under the project's own name in its
  `hooks: user_defines:`. The project's bundle replaces the one
  `flutter3d_impeller` ships, so a project on Flutter beta loaded one with
  no compute stages and the device refused compute whatever that package's
  define said. Each kernel of `engineKernels` is translated to GLSL and
  compiled by `impellerc` into the Impeller section, listed as a compute
  stage of `flutter3d.f3dshaders` (the browser's files keep the drawing
  stages), only where the SDK's flutter_gpu has the compute pass
  (flutter/flutter#193805, beta from 3.51); elsewhere the log says why and
  the bundle is built without them. A value that is not a bool fails the
  build. Additions: `runShaderBuild`'s `compute` and `flutterRoot`,
  `ShaderBuildReport.computeStages`, `BuildStepContext.impellerCompute`
  and `runBuildSteps`' `impellerCompute`; the build contract snapshot
  gains the define.
- **Breaking: the plugin author's server and `init` say the version they
  are.** `pluginAuthorMcpVersion` is `'1.0.0-rc.4'` and
  `flutter3dBuildVersionConstraint` is `'^1.0.0-rc.4'`, the pubspec's,
  where they said rc.3; a client that compared one with a literal reads the
  new number.
- **Breaking: `flutterFloor` is `'3.50.0'`**, the floor every package of
  the shelf names now; it was `'3.47.0'`. `doctor` reports a Flutter below
  3.50.0 as too old, and the projects `init` writes ask for `>=3.50.0`.
- **Breaking: `dartFloor` is `'3.14.0'`**, the Dart that Flutter 3.50 comes
  with; it was `'3.12.0'`. `doctor` reports a Dart below 3.14.0 as too old,
  the projects `init` writes ask for `>=3.14.0 <4.0.0`, and `dartTested` is
  `'3.14.2'`.

## 1.0.0-rc.3

- **Breaking: `flutterFloor` is `'3.47.0'`**, the floor every package of the
  shelf names since this release; it was `'3.44.0'`, which the Impeller
  backend never compiled on. `doctor` reports a Flutter below 3.47.0 as too
  old, and the projects `init` writes ask for `>=3.47.0`.
- **An external converter that hangs is stopped.** FBX2glTF, Blender and
  usdcat ran through `Process.runSync`, so one waiting on a dialog held
  `convert` (and a server converting uploads) for ever. They run with a
  limit now, ten minutes or `FLUTTER3D_TOOL_TIMEOUT` seconds, are killed
  past it, and the conversion fails with a `ToolFailedException` that says
  so.
- **The asset build's report is a table and a file.** `AssetBuildReport`
  gains `textureBytesByFamily`, `toJson` and `toTable`; the build logs the
  table and writes the JSON beside its cache as `.flutter3d_sizes.json`
  (`assetSizesFileName`), which `tool/web_size.sh` reads to list the
  models the example carries by kind and by texture family. Additions.
- **A manifest rule's `textures:` reaches the build.** It was parsed and
  ignored: every file was written in the build's own family. A rule now
  overrides it for the files it matches (`auto` is the build's own), so
  `textures: astc` on `phone/**` writes ASTC 4×4 there, and the family is
  part of the cache key. Each `AssetSize` of the build's report names its
  `textureFamily`, in `toJson` and in the log line; the field is an
  addition.
- **Breaking: `flutterTested` is `'3.50.2'`.** The SDK the tree is built and
  its goldens recorded on, up from 3.47.9; `doctor` names it. The shaders
  and the Impeller goldens drew the same on both, pixel for pixel.
- **A level cuts into cells from the command line.** `flutter3d cells
  <level.json>` writes the files a streamed world loads cell by cell: the
  shared part, one file a cell and a manifest written last, each file whole
  or not at all, and the same bytes for the same level. `--cell`, `--layered`
  and `--ground` choose the grid. The command, its usage and its option set
  are additions to the published surface; no existing command or flag
  changes.
- **`flutterTested` is 3.47.9**, the Flutter CI now runs, so `doctor`
  notes an older 3.47 patch as outside what is tested.
- **A project's build step is `<package>.<name>`.** The four bare
  built-ins of 1.0 are frozen and a later engine step is `f3d.<name>`;
  `BuildStep.nameNote` says when a project's step is bare or under `f3d.`,
  and the build writes it to its log and to `BuildStepsReport.notes`
  without refusing the step. `doctor` notes a plugin manifest naming an
  undotted backend that is not the engine's.
- **`doctor` notes a bare manifest key the plugin API does not read.** A
  plugin whose manifest carries an unknown key with no namespace is told
  to name it `<package>.<key>`, since a later minor may read the bare
  name.
- **`migrate --data` and `doctor` know a viewer's bookmarks.**
  `f3d.viewBookmarks` joins `formatsByPackage`, and a test opens every
  enveloped engine format through its own reader and writer with a key a
  later minor might add, at the top and in each nested object an editor
  rewrites, and fails when one is lost.
- **A browser fetches only its own backend's shaders.** The hook wrote one
  project bundle with every section, and a page fetches the whole of an
  asset, so the WebGPU page of `flutter3d_app`'s example downloaded
  Impeller's compiled stages and WebGL2's sources beside its own section:
  2,559,992 bytes gzipped to read 391,834. The WebGL2 and WebGPU sections
  are written each into a bundle of its own now,
  `flutter3d_generated/shaders/flutter3d.webgl.f3dshaders` and
  `flutter3d.webgpu.f3dshaders`, with the same stages and stamp;
  `flutter3d.f3dshaders` keeps Impeller's and the outside backends'. A
  build that leaves a section out removes its file, so a native
  application does not carry what only a browser reads.
- **Breaking: the plugin author's server and `init` say the version they
  are.** `pluginAuthorMcpVersion` is `'1.0.0-rc.3'` and
  `flutter3dBuildVersionConstraint` is `'^1.0.0-rc.3'`, the pubspec's,
  where they said rc.2; a client that compared one with a literal reads the
  new number.
- **`migrate --data` lifts an effect no further than it needs.** An
  `.f3dfx` is written at version 2 unless it has sub-emitters, so a
  version-1 effect comes out at 2, and one already at 2 is current.
- **Textures as Basis Universal, by choice.** `TextureFamily.basis`
  (`--textures basis`, `textures: basis` among the hook's user defines)
  writes each image as UASTC LDR 4×4 in KTX2 with the descriptor that
  names it, alpha kept and a mip chain as the other families have: the
  file every Basis-aware tool and `KHR_texture_basisu` reader opens. This
  engine's loader unpacks it to RGBA8; `universal` stays the family it
  loads in a GPU format.
- **A plugin's model decoder converts in the build, with its settings.**
  `buildAssetsWith(steps, decoders: [...])`, `runBuildSteps(decoders:)`
  and `runAssetBuild(decoders:)` plan the files a decoder claims by name
  beside the built-in suffixes (`AssetLayout.plan(decoders:)`), and the
  decoder that reads a file is handed the `<pluginId>.<option>` keys of the
  rule that matched it (`convertOne(importSettings:)`,
  `decodeModelFile(importSettings:)`, read with
  `ModelDecodeContext.settingsOf`). A change to those keys converts the
  file again; a build with no decoders keeps the cache it wrote.
- **`AssetSize.kinds` is an open list.** A later version appends a kind,
  which takes its bytes out of `other`; read `kinds` and `byKind` to keep
  up.
- **A streamed world is built into its files.** `writeLevelCells` cuts
  a level along a `WorldCellGrid` and writes the shared part, one file
  per cell and the `<level>.cells.json` manifest naming them, each file
  renamed into place whole and the manifest last; a cell file an earlier
  cut left behind is deleted.
- **A plugin's importer reads its settings from the manifest.**
  `AssetBuildManifest.settingsFor(path, plugin)` answers the
  `<pluginId>.<setting>` keys of the rule that matches a file, for a
  project's own importing `BuildStep`; `manifestImportSettings(root)` is
  the same reading for the editor's MCP server
  (`serveEditorMcp(importSettings:)`), matching a file under the sources
  as the build does. The sample plugin's ember importer reads its
  `acme_sample.reach`.
- **The asset build says what took the bytes.** `AssetBuildReport.sizes`
  holds one `AssetSize` per model the build carries, converted or left
  alone, largest first: its bytes split into `geometry`, `textures`,
  `animation` and `other`, read from the `.f3d` directory without
  decoding anything. `totalBytes` and `bytesByKind` sum them, and the
  build's log gains one line with the totals and the largest file.
- **`migrate --data` and `doctor` know the rule document.** A project's
  `.f3d.rule` files are counted and lifted with the simulation's other
  formats.
- **Breaking: `TextureFamily.values` gains `astc`,** after `etc2`, **and
  `basis`**, after `universal`. Every family before keeps its name, and
  `auto` never picks either; a `switch` that names each family adds them.
- **Breaking: `cliCommands` gains `pipeline` and `render`**, after
  `visibility`, in help's order; `decode-worker`, `doctor` and `help` move
  two places on. Code that matches a command by name reads as before.
- **`flutter3d pipeline check|diff|graph`.** `check` applies an
  `f3d.pipeline` document to each backend's frame, its `when:` read for
  that backend and `--tier`, `--view`, `--eye`, and names the passes the
  backend cannot run; no GPU, each backend a profile of its floor on the
  software rasteriser (`pipelineProfiles`: cpu, impeller, impeller-gles,
  webgl, webgpu). Exits 3 when one cannot. `diff` names what one pipeline
  changes from another or from the standard one; `graph` draws the frame
  as DOT or Mermaid. `checkPipeline`, `diffPipelines`, `drawPipelineGraph`
  and `standardPipeline` are the same from `cli.dart`, and
  `dart run flutter3d_build:pipeline` the alias.
- **ASTC is a texture family.** `TextureFamily.astc` (`--textures astc`,
  `textures: astc` in a manifest or a hook's define) writes ASTC 4×4 KTX2
  with its mip chain for an opaque image, and leaves an image with alpha
  as it arrived with a line saying why, as `etc2` does. A build hook still
  picks ETC2 for a phone on its own; ASTC is the choice of a project that
  knows its devices sample it.
- **`flutter3d render` draws a model's thumbnail and turntable with no
  GPU.** Each glTF, GLB, OBJ, STL or PLY named, or found under a named
  directory, becomes `<name>.png`, and with `--turntable` also
  `<name>.turntable.png`, one looping animated PNG, on the software
  rasteriser: the same bytes on every machine, so a product catalogue is
  rebuilt in CI and compared. `--size`, `--yaw`, `--pitch`,
  `--background`, `--shadows`, `--frames` (each frame as its own PNG) and
  `--json` (`{output, models}`); a model that cannot be read fails alone
  and the run exits 1.
- **`doctor vendor <reference>` takes a model off the hub and into the
  project.** The file is fetched and hashed as every hub load is, copied to
  `assets_src/hub/<uuid>-<n>.<format>` where the build hook converts it,
  and its licence, author and pinned reference written into
  `assets_src/hub/ATTRIBUTION.md`. Under `lib/`, `test/` and `assets/` a
  `hub:<reference>` path becomes the copy's path and a
  `HubAssetSource(HubReference.parse(...))` a `BundleAssetSource` of the
  converted file; another version of the model is left alone. `--dry-run`
  writes nothing, `--json` prints what was done (`vendorHubModel` from
  `package:flutter3d_build/cli.dart` does the same from code).
- **`doctor` and `plugin.report` show a plugin's manifest.** Its backends
  by `BackendId`, the native APIs it names, what it requires of the
  device, its dependencies, optional ones and conflicts, and each
  permission with its reason, read from the manifest its conformance
  report carries (`ConformanceReportFile.manifest`). `doctor` gives each
  installed plugin with a report a line (`projectPluginChecks`): a
  problem when its `conflicts` names another plugin the project installs,
  a note when a permission has no reason.
- **`convert` warns about surfaces that will fight in depth.** Every model
  it reads is checked for two surfaces that lie in one plane over an
  area — within a hundred-thousandth of the model's size, facing the same
  way or either way when one is double-sided — and each pair is a
  `coplanar:` warning in the report, with the area, the triangle pairs
  and where to look.
- **`doctor` notes a bundle WebGPU and wgpu cannot read.** A project on
  `flutter3d_webgpu` or `flutter3d_wgpu` whose engine bundle or plugin
  material bundle has no `webgpu` section, as a build without glslang and
  naga leaves it, is told which and how to get the tools.
- **A backend made from the template has a dotted id.** The template, and
  `examples/flutter3d_backend_null` it is made from, give the device
  `<package>.<name>` as its `backendId` (`NullDevice.id`), register and
  compile under it and name it in the pubspec's `flutter3d_backend:
  backend:`; the short name stays the one a refusal carries.

## 1.0.0-rc.2

- **Breaking: the plugin author's server says the version it is.**
  `pluginAuthorMcpVersion` is `'1.0.0-rc.2'`, the pubspec's, where it said
  `'1.0.0-rc.1'`; a client that compared it with a literal reads the new
  number.
- **Breaking (for outside backends): `flutter3d_backend: section:` has a
  dot.** Discovery refused only the sections the engine lists; it now
  refuses every section without a dot, which is the engine's to name, and
  the backend template and the null example write
  `<package>.<name>`.
- **`plugins.g.dart` says which package marks each plugin.** It
  wraps each plugin in `PluginGroup.marked`, so the plugin manager refuses a
  plugin that takes one of the engine's namespaces from a package that is
  not it.
- **`plugin.conformance` no longer says it only reads.** It runs the
  plugin's tests, which write `<package>.conformance.json` and run the
  plugin's own code, so it is hinted `openWorld` and not `readOnly`.
- **Every plugin template lists `flutter3d_lints`.** Only the genre,
  element and data templates did, so a render step, a compute step, a
  codec, a material or an effect, all of which depend on `flutter3d_core`,
  could import its `src/` or `internal.dart` with nothing said, and break
  on the minor that moves the file. Every kind, the backend included, now
  gets `avoid_engine_internal_imports` and `hide_flutter_matrix4`; the
  determinism rules stay on only for the kinds that step. The constraint
  comes from `templateConstraints` like every other one a template writes.
- **`migrate` from 1.0.0-rc.1 runs the rc.1 rules alone.** The lints'
  migrator checks a project against every table it carries, so a project
  on rc.1 had the 0.8 rules run over it too (an `await` before
  `DemoFile.write`, `EnumHint` renamed to the `ChoiceHint` 0.8 meant). It
  is handed the rules of the tables after the project's release
  (`--rules`) wherever those are not all of them, and a package an
  earlier table named off the engine's number (`pad_input: ^0.5.0`) is
  still moved to the engine's constraint. And
  `tool/migrate_corpus.sh` passes `--from` with its tag's release, since
  a project copied out of the workspace has no lock to say it.
- **`migrate` moves every package of the engine's family to its pin.** A
  package an older table named off the engine's number and the newest
  does not (`pad_input`, at 0.5 at 0.8) is moved to the engine's
  constraint whatever the project wrote for it, where a constraint that
  matched no table was left alone. A member rename of an extension takes
  `on:`, the type it extends, which the lints match it by.
- **Breaking: `pluginAuthorMcpSchemaVersion` is `'1.1.0'`.** The plugin
  author server's tools grew since rc.1 (`plugin.create` takes five more
  kinds), so the schema it announces moves by a minor and a host that
  cached the tool list against 1.0.0 knows to read it again. Code that
  compared the constant with `'1.0.0'` reads the newer number.
- **Resolves outside the workspace again.** A dev dependency on the
  null backend, an example that is not published, made `dart pub get`
  in the package fail anywhere but this repository; the shader build's
  test stands its compiler in with one of its own, and still runs the
  example's real compiler where the workspace has it.
- **Breaking: a viewer project is written in `Scene3D`, `OrbitCamera3D`
  and `Model3D`.** `create project --kind viewer` wrote a `Flutter3dView` with
  an `OrbitController` and gesture handlers of its own; it now writes the
  widgets the quickstart teaches, the orbit camera taking the drag, the
  pinch and the wheel itself, and the model still fitted to a metre and a
  half whatever unit its file is in. `ProjectKind.viewer.about` says so.
- **`init` declares the directories materials compile into.** A
  `.f3dmat` under `assets_src/fx/` compiles to
  `flutter3d_generated/fx/`, and Flutter bundles a declared directory
  without its subdirectories; `init` wrote that line for a model's
  directory only, so a material there was built and never shipped.
- **`migrate` moves the constraints to `^1.0.0-rc.2`.** The rc.1 to rc.2
  table rewrites code to rc.2's API, so the constraint it writes leaves
  rc.1 out: a project it migrated cannot resolve against the release
  its code no longer compiles with.
- **`flutter3d_assets.yaml` is at `format: 2`: a rule carries a plugin's
  settings.** A key spelt `<pluginId>.<setting>` (`acme_boats.hullDetail:
  high`) is kept in `AssetRule.settings`, `settingsOf(plugin)` gives one
  plugin's without its id, and the build reads none of them; one whose id
  is no installed plugin package is a warning in the build's log. Under
  format 1 such a key is refused with the format that reads it, so a build
  that cannot read it says to update. Every format 1 manifest reads as it
  did.
- **`migrate` across several tables takes the newest table's versions.**
  A package off the engine's number at an older release and back on it
  since (`pad_input`, `flutter3d_pointer_lock`, at 0.5 at 0.8) moves to the
  engine's constraint, where it was moved to the `^0.5.0` the closed table
  named.
- **The `subscription` migration kind**, generated into the lints' table
  and the guide: `to:` names the method a slot became.
- **The backend template's compiler names its backend with a `BackendId`**,
  and its doc comments are the null backend example's, file for file.
- **`migrate` reads `flutter3d_lints:migrate`'s versioned document.** One
  `f3d.cli` document or the lines the command printed before, through
  `lintsMigrateJsonVersion`; a newer version fails the step with a sentence
  naming both, where a renamed key was a cast error mid-migration.
- **Typed uniform blocks name what they write by the material accessors'
  scheme.** A class is the stage's name with its first letter raised
  (`acme__Ink` is `Acme__InkParamsBlock`, no longer camel-cased into the
  same class as `acme_Ink`), and a member is named as the shader declares
  it, `Value` after a name the class or Dart has, through
  `flutter3d_build_hooks`' `materialMemberName`: `light_color` and
  `lightColor` are two fields, and a member is the same field in
  `uniform_blocks.g.dart` as in `materials.g.dart`.
- **A `flutter3d_backend:` marker naming a section the engine keeps is
  refused.** Discovery throws a `PluginDiscoveryException` naming the
  package for `section: d3d12`, `kernel`, `flutter3d.stamp` or an engine
  backend's section, and the shader build never asks a compiler for
  `d3d12`.
- **Typed uniform blocks, checked at build time.** The material build
  reflects each material's fragment stage with `impellerc`, holds the
  material language's layout of its blocks to the compiler's, and writes
  `lib/uniform_blocks.g.dart`: a `UniformBlock` class per block, a field per
  member, its layout as a constant. A committed file that names a member
  the stage no longer has fails the build with the member and the closest
  one the stage has, instead of a bind that draws nothing. The pieces are
  public: `uniformBlocksFromReflection`, `reflectStageBlocks`,
  `declaredMaterialBlocks`, `generateUniformBlocks`, `uniformBlocksInSource`
  and `uniformBlockProblems`.
- **Breaking: five more plugin kinds.** `flutter3d create plugin --kind`
  and `plugin.create` take `material` (also `lit-model`), `compute`,
  `codec`, `editor` and `data` (also `wasm`) beside the five before, and
  `PluginKind.values` lists all ten and the backend. Each writes a package
  that analyses clean and passes its own unit and conformance tests, which
  `tool/compile_plugin_kinds.sh` holds in CI by generating every kind
  against the tree. A material injects into the standard model from
  `assets_src/`, a compute step comes with the reader that keeps it in the
  frame, and a data plugin carries its document and its module's text.
- **Breaking: `pluginAuthorMcpSchemaVersion` is `'1.1.0'`.** `plugin.create`
  taking the five new kinds is an addition to the plugin author server's
  tools, so the schema it announces moves a minor past the 1.0.0 that
  1.0.0-rc.1 published; code that compared the constant with `'1.0.0'`
  reads the new one.
- **A backend from outside is compiled for by being a dependency.** A
  package that names its material compiler under `flutter3d_backend:` in
  its pubspec (`backend`, `section`, `compiler`; `backendMarkerKey`) is
  found by discovery (`PluginDiscovery.backendCompilers`,
  `BackendCompilerPackage`, `backendCompilerOf`), and the build runs that
  file as a process (`ProcessMaterialCompiler`, `discoveredCompilers`) for
  its section of the engine's bundle, of every plugin material and of the
  project's materials (`runMaterialBuild(registry:)`). The null backend is
  the reference, and `create plugin --kind backend` writes
  `bin/material_compiler.dart` and the marker.
- **A plugin's material is compiled in its package's namespace.** A
  package from outside the engine writes `material Hair`, and its stage is
  `<package>__Hair`, the stage of its lighting model `<package>.Hair`; a
  name in another package's namespace stops the build.
- **A plugin's shader need resolves, or the build says whose it is.** A
  need named after a plugin (`acme.hair`) is the plugin material compiled
  as `acme__hair`; one no installed package compiles stops the build,
  naming the package or the manifest that declared it, where it was
  dropped.
- **Breaking: results that were records are final classes.**
  `createProject`, `markerOf`, `selectPlugins` and `splitLargeMeshes`
  answered or held a record, which can never gain a field. Each answers a
  final class now, with the record's field names (a positional `$1` has a
  name of its own), `==` and `hashCode`. A field read compiles as before; a
  destructuring pattern names the class, and `flutter3d_build:migrate`
  rewrites the `$1` reads.
- **Breaking: `AssetManifest` is `AssetBuildManifest`.** `AssetLayout` and
  `AssetManifest` changed with it: `package:flutter/services.dart` exports
  an `AssetManifest`, the runtime one. `dart fix` renames it.
- **Breaking: the conformance badge has one judge, and it is the suite.**
  `plugin.report` reads `<package>.conformance.json`, the report
  `flutter3d_conformance`'s `runPluginConformance` writes with the badge its
  `earnsBadge` gave, and decides nothing itself. It kept its own copy of the
  suite's checks, and counted 5 of the 7 at rc.1, so it could give
  `conformant@1.0` to a suite that never ran `names` or `materials`.
  `pluginConformanceChecks` is gone, `ConformanceTest` loses `check`, and
  `ConformanceRun` loses `earnsBadge` and `missing` and gains `report`, a
  `ConformanceReportFile`; its `badge` is the report's. `plugin.conformance`
  removes a report left by an earlier run before the suite starts, so a
  suite that no longer compiles is not told it earns the old badge. A
  structure rule refuses a check list or a `conformant@` badge built in the
  server again.
- **Breaking: `cliCommands` gains `visibility` and `decode-worker`.**
  `flutter3d visibility` bakes a level's visibility table and `flutter3d
  decode-worker` compiles the web decode worker, with this command's usage
  and exit codes; `dart run flutter3d_sim:bake_visibility` and
  `dart run flutter3d_core:decode_worker` keep working.
  `dart run flutter3d_build:doctor` exists now, as the usage always said,
  and `flutter3d --version` is in the usage.
- **Every command answers the same situation the same way.** `-h`,
  `--help` and `flutter3d help <command>` print the usage to stdout and
  exit 0, where `init`, `lights`, `plugins` and `shaders` wrote it to
  stderr and `init` and `lights` exited 2. An option a command does not
  take exits 2, naming it: `create project --knd=viewer` made a scene,
  `create plugin --targte dir` wrote into `./<name>`, and `migrate` and
  `doctor` dropped what they did not know. `migrate` on a directory with no
  pubspec, or with a migration table that does not read, exits 1, not 2.
  `init --check` documents the 1 it answers for a hook edited by hand.
  Each command reads its options from `cliOptions` first, and tests hold
  every set to its usage both ways and every `--json` command's printed
  keys to `cliJsonBodies`.
- **The command's surface counts exit codes and `--json` keys as words.**
  The release rule asks a `**Breaking:**` entry for an exit code gone or
  renumbered and for a `--json` key gone, nested ones included, as it did
  for a flag.
- **A hook's `user_defines` mistakes are said.** `textures` or
  `deviceClasses` with a value that is not one of the choices fails the
  build naming them; it fell back to the platform's choice in silence. A
  key among the project's defines the hook does not read (`fullShader`) is
  a warning in the build's log. The shaders usage named the block
  `flutter3d_build:`; it is the project's own package name, as a hook
  reads only its own package's defines.
- **A material under `assets_src/shaders/` is refused.**
  `flutter3d_generated/shaders/` is the engine's bundle and the plugins'
  materials, and `assets_src/shaders/flutter3d.f3dmat` compiled onto the
  engine's own bundle. `AssetLayout.reservedShaderDir` names it.
- **The templates' constraints follow each package's version.** A project
  or plugin `create` writes asks for each package of this repository at
  the version it is released at, from one table a test holds to the
  pubspecs, where 24 literals said `^1.0.0-rc.1` whatever the release.
- **`doctor` checks what a project's models need.** In a project with
  sources under `assets_src/`, `projectAssetChecks` reports a missing
  `hook/build.dart`, without which nothing converts, and every directory
  under `flutter3d_generated/` the converted files land in that
  `flutter: assets:` does not list, since Flutter does not bundle a
  directory's subdirectories. Both are problems with the fix named;
  `unlistedGeneratedAssets` names those directories.

## 1.0.0-rc.1

- **`create plugin --kind tool` depends on the plugin API alone.** The
  plugin imports `package:flutter3d_plugin_api/tools.dart` for `McpTools`,
  where it depended on `flutter3d_mcp`, so a game that ships a tool plugin
  resolves no agent server.
- **The plugin template's simulation kinds keep their state in the run's
  snapshots from `install`.** The `genre` plugin adds its score as a
  snapshot part, and the `element` plugin is a `FieldDeclaration` and the
  `Subsystem` that steps it, which the loop snapshots; the conformance
  test no longer adds the part itself, so an application using the plugin
  rewinds and rolls back with its state. The `tool` plugin touches
  `tooling`, and its tool takes a `ToolCall`.
- **The shader build never asks an outside compiler for the stamp
  section.** `flutter3d.stamp` joins the engine's reserved sections.
- **The backend template says its `backendId` outright**, and its compiler
  matches it exactly.
- **Breaking: `PluginProcessResult` and `F3dConversion` are classes.**
  `PluginProcessResult` is built with
  `PluginProcessResult(exitCode: …, stdout: …, stderr: …)` by a runner, so a
  run can later report more.
- **`create project --kind viewer` and `--kind arcade`.** `ProjectKind`
  (`scene`, the default, `viewer`, `arcade`; a class with constants, so a
  kind added later breaks no `switch`) is what `createProject(kind:)` and
  `projectTemplate(kind:)` take. A viewer is a model on `Flutter3dView`
  that a drag turns and a pinch or a scroll brings closer, with a GLB made
  from the engine's own shapes in `assets_src/model.glb` to start from; an
  arcade is a Flame game that owns its 3D world through `HasFlutter3d`. Each
  comes with a `test/widget_test.dart` that opens it on the software device,
  and `create_project_kinds_test` scaffolds every kind, analyses it with no
  issue and runs that test.

- **A new project analyses clean before its first build.** The hook `init`
  writes says why its two imports are dev dependencies, which
  `depend_on_referenced_packages` otherwise reports in `hook/`; a hook
  written by an earlier `init` still counts as `init`'s own. `init` also
  makes the `flutter3d_generated/` directories it names under `assets:`,
  which `flutter analyze` warned were missing until a build made them.

- **`doctor` checks the keys that turn Flutter GPU on.** In a project that
  reaches `flutter3d_impeller`, `projectPlatformChecks` reads
  `FLTEnableFlutterGPU` and `FLTEnableImpeller` in each `Info.plist` and
  `io.flutter.embedding.android.EnableFlutterGPU` in the Android manifest,
  for the platform folders the project has. A key that is missing, false
  or only in a comment is a problem, with the line to add and the file to
  add it to: without it the app opens and draws through the software
  rasteriser, and nothing fails.

- **`migrate` carries the whole 0.8.5 corpus.** Every app, every package's
  example and the site's pages at v0.8.5 migrate with no error left but at
  a use the migration marked with its TODO (`tool/migrate_corpus.sh`, which
  `tool/ci.sh` now runs, counts by that rule through `corpus_errors.py`).
  New in the table: a `rewrite` may name a top-level function
  (`{arguments}`, `{typeArguments}`), a gone extension's member (`on:`), a
  static that became an instance's member (`static: true`), the old types
  of a call's first argument (`types:`), or turn a value the engine hands
  out into the one a project still takes (`on:` with no member); an
  `argument` may rename a component read (`reads: {x: r}`) and rewrites a
  `??` or a `?:`; a `manual` entry may say its members became asynchronous
  (`async: true`); a gone library, manual or internal, may list the names
  it took (`members:`). The lints now carry `moved` names, member renames
  and parameter renames, for the places `dart fix` does not reach, and
  `migrate` runs their own rewrites once before `dart fix`, so a value of a
  changed type is not met by an unrelated data-driven rename. Eleven
  functions whose named parameters were renamed while their entries said
  nothing changed (`impostorCard(centre:)`, the mesh simplifiers'
  `isCancelled`, …) have `parameters` entries now.

- **A migration table says which positional argument became named.** A
  `parameters` change `toNamed: <name>` with `index: <n>` is written to
  `fix_data.yaml` as the named parameter added with the argument that was
  at `n`, then that place removed, and to the `flutter3d_lints` table,
  which names the argument where a call still passes it by place. The six
  constructors 0.8 code met that way, and the four colours that became a
  `LinearColor` (`ProjectLight`, `ColorTextureNode`, `CheckerTextureNode`,
  `SixWayMaterial`), are carried out now rather than left as TODOs.
- **The shader build asks a backend from outside for its section.**
  `runShaderBuild(registry:)` takes the `MaterialCompilerRegistry` (or the
  one `MaterialCompilers` carries), and each compiler it holds for a
  backend outside the engine writes its section of the engine's bundle and
  of every plugin material's. A project whose only GPU backend is such a
  one now gets its bundle (`ran` was false), with that section and none of
  the engine's three.
- **Breaking: `AssetManifest` takes its rules, classes and shaders by
  name.** `AssetManifest(rules:, classes:, shaders:)`: an optional
  positional list can never grow by a named argument.
- **A web build's shader bundle carries a WebGPU section.** The hook
  writes, beside the WebGL2 sources, the project's stages in WGSL with
  their reflection, made by glslang and naga as `flutter3d_webgpu`'s own
  table is and numbered against the whole engine, so each stage is the
  table's; `ShaderBuildTarget.webGpu` says which targets carry it. A machine
  without glslang or naga writes the bundle without it and says so.
- **An impostor bakes in a twentieth of the time.** The bake draws its
  views without shadows, which its unlit and normals pictures never read;
  the sun's cascades, keyed again for every view, were most of the work.
  The atlases are the same bytes.
- **`migrate` leaves the 0.8.5 site pages compiling.** Two parameters
  added in one migration entry each get a place, so `dart fix` writes
  `open(width: 1280, height: 720)` rather than the second one twice; the
  lints run again while a pass rewrote something; and the colour, input
  and renamed-class entries are carried out rather than left as TODOs:
  306 entries are left by hand, down from 361.
- **`migrate --data` counts a file of a Flutter-owned format at its only
  version as current**, and names one of `f3d.settings`, `f3d.ghost` or
  `f3d.match` below its version with the version it is at, for the game to
  lift on read.
- **A twin's USD arrives with the ids it binds its elements by.** Custom
  attributes (declared `custom`, under `userProperties:`, or in a prim's
  `customData`) ride the level: an instance's on its row under
  `attributes`, a layer's prims' on the model row under `nodeAttributes`
  by node path, integers as integers and numbers unrounded. A relationship,
  a connection or an attribute without a value is listed in the report; a
  time-sampled one carries its first sample. Prims defined under a
  referencing prim are drawn in the layer's model instead of dropped, an
  instance written out row by row gives those rows its attributes, and
  MaterialX's `ND_UsdPreviewSurface` node reads as UsdPreviewSurface.
- **The build writes the engine's bundle with the stages the project
  needs.** A fourth step of the hook's own, `BuildStep.shaders`, after the
  plugin list: `runShaderBuild` compiles the base, the lighting the
  converted models name, impostors when a rule bakes them, the needs
  `flutter3d_assets.yaml` lists under `shaders:` (`ShaderSelection`) and the
  ones each installed plugin declares under `flutter3d_plugins: shaders:`
  (`PluginPackage.shaderNeeds`) into
  `flutter3d_generated/shaders/flutter3d.f3dshaders`, with the
  application's `impellerc`. `shaders: full`, the `fullShaders` user define
  and `flutter3d shaders --full-shaders` write every stage. The bundle
  written before is kept for a reload, older ones removed. 3.7 MB against
  8.5 MB on `flutter3d_app`'s example.
- **Every installed plugin's materials are compiled into the project.** A
  plugin package's `assets_src/*.f3dmat` becomes
  `flutter3d_generated/shaders/<material>.f3dshaders`, for the SDK that
  builds the application.
- **`flutter3d shaders`** runs that step by hand and prints the bundle's
  size; `--target` picks the sections, `--json` reports the stages and
  needs. `dart run flutter3d_build:shaders` is its alias.
- **Breaking: `BuildStep.builtIn` and `cliCommands` each gain a name.**
  `builtIn` is `[models, materials, plugins, shaders]`, so a project's step
  can no longer be named `shaders`, and a step that names no neighbour runs
  after the shaders; `cliCommands` lists `shaders` after `plugins`. Neither
  existed at 0.8.
- **`doctor` reads a project's shaders.** Whether `hook/build.dart` runs
  `buildAssets`, whether the pubspec ships `flutter3d_generated/shaders/`,
  whether the bundle there was compiled on the Dart and engine revision
  that build the project now, and which plugin materials are not compiled
  in yet (`projectShaderChecks`). `init` adds the asset line to a project
  that draws.
- **`PluginDiscovery` says where the plugin packages are.** `packages`
  (`PluginPackage`: name, root, shader needs) and `dependencies`, every
  package the application reaches.
- **`flutter3d create plugin --kind backend` writes a graphics backend.**
  `PluginKind.backend`, with `PluginKind.isPlugin` false: the null backend
  of `examples/flutter3d_backend_null`, file for file, under the package's
  name (`flutter3d_metal` declares `MetalDevice` and
  `registerMetalBackend`). It passes every conformance check but the
  shader tier as written; a test holds the template to the example.
- **`migrate --data` and `doctor` know `f3d.experiment`**, the experiment
  document of `flutter3d_education`.
- **New: the lightmap baker** (`lightmap.dart`, `LightmapBaker`) and the
  `flutter3d lightmap` command (`dart run flutter3d_build:lightmap`), moved
  from `flutter3d_sim` and its `bake_lightmap`: a bake is a build step, and
  the command now has the usage and exit codes of the others. The library has no `dart:io` behind it, so a page
  that bakes a small room as it is shown still compiles for the web.
- **A conversion's report carries the model's author, licence and
  copyright.** `ConvertReport.author`, `license` and `copyright`, read from
  the document, and the same three keys, when present, in `--json` and
  `--report`. The `.f3d` it writes carries the three as well (its asset
  rights section), so nothing is dropped.
- **A MaterialX material is made of what the catalog knows it as.** The
  converter looks the material's name, its shader's and, for a document of
  one material, the document's up in `MaterialCatalog.byExternal('MaterialX',
  …)`: a material it finds is written with `physicalMaterial` naming it,
  and a program written for its graph reflects with that material's optical
  F0 (soda-lime glass 0.0426) where it wrote 0.04. A material the catalog
  does not know is said so in the report and reflects as `dielectricF0`,
  the shaders' constant.
- **The project's plugin list is a plugin group.** `lib/plugins.g.dart`
  defines `installedPlugins` as a `PluginGroup` (its `plugins` is the list
  an engine takes), and the application's own `flutter3d_plugins:` adjusts
  it with the group's words: `without:` takes plugins out by package,
  library or class, `set:` constructs one with the arguments written (in
  place, or at the end), `with:` adds one no dependency marks.
  `selectPlugins` takes `without`, `set` and `add`, and `DiscoveredPlugin`
  carries its `arguments`. The `include:` and `exclude:` of the earlier
  release candidate are gone: any other key is warned about, and
  `flutter3d migrate` renames `exclude:` to `without:` and says what to write
  for an `include:`.

- **Breaking: `usage` is `modelConvertUsage`.** It is what `runConvert`, the
  one-model converter, prints for arguments it cannot read, and it now says
  so: its first line names the function, not `dart run
  flutter3d_build:convert`, which is the command line's name for `flutter3d
  convert` since this release. `dart fix` renames it.
- **Every file in `bin/` is the `flutter3d` command.** `convert`, `create`,
  `init`, `lights`, `migrate` and `plugins` are one line each over
  `runFlutter3d`, new in `package:flutter3d_build/cli.dart`, so `dart run
  flutter3d_build:<command>` and `flutter3d <command>` run the same code
  with one usage text and one exit code table. `dart run
  flutter3d_build:convert` therefore converts as `flutter3d convert` does:
  `-o` names a directory, every format is read, and `--classes` and a
  single output file are `runConvert`'s, for a build script.
- **`ConvertCommandSettings.parse` throws instead of answering null.** No
  input is a `ConvertUsageException` saying so, and `-h`/`--help` one whose
  new `isHelp` is set (`ConvertUsageException.helpAsked()`), so a caller can
  answer each without looking at the arguments again.
- **`MissingToolException` and `ToolFailedException` are exported** from
  `package:flutter3d_build/cli.dart`, beside the external tools that throw
  them: a caller of the converter can catch an uninstalled usdcat or Blender
  by name.

- **`flutter3d migrate --data` moves data files to the current format on
  disk.** It walks a project by the suffixes of every format the engine's
  plain-Dart packages declare, lifts each JSON document below its version
  through the format's chain (a level through its reader, which turns old
  overrides into id paths) and writes it in place, reporting
  `file: format vN → vM` and what it did not carry over: a format owned by
  a Flutter package, a version newer than the build, a run or an input
  tape, which the engine writes at the lowest version that holds it so
  older builds still play it. `--dry-run` writes nothing; `--backup` keeps `<file>.v<N>.bak`.
  `doctor`, run in a project, names the files that are behind.
- **`legacyPluginMarkerKey` is no longer public.** A pubspec that
  declares its plugins under `flutter3d: plugin:` is still read, with the
  same warning; the constant was the reader's, not the API's.

- **A converted document reads only inside its own folder.** A glTF buffer
  or image, an OBJ `mtllib`, a USD reference or texture, a Godot `res://`
  path or a MaterialX image that climbs out with `..` or is absolute is
  refused and reported, where it used to be read. `flutter3d convert` holds
  each input to its own directory and `convertFiles` to the upload;
  `decodeModelFile` and `fileUriResolverFor` take a `root:`, and
  `ConvertContext` a `root`.
- **The migration table names what went internal.** A new `internal` kind
  (380 entries) marks a symbol a package no longer exports, listed in the
  guide on one line per package, so the 344 `manual` entries are the ones a
  person has to carry. The table and the lints plugin also understand
  `regroup`, `enumToClass`, `recordToClass` and `nullToThrow` entries, and
  the guide says how many entries are left by hand.
- **`migrate` fixes.** Removing a renamed dependency no longer deletes the
  line after it, the URIs of a conditional import or export are rewritten
  and counted, and `--help` (or `-h`) prints the usage to stdout with exit
  code 0.
- **`flutter3d convert` reports a relative glob's files as they were
  typed**, without a leading `./`, and plugin discovery no longer sorts the
  dependency graph's own lists in place.

- **Breaking: `DeviceClass` and `deviceClassPath` are not re-exported, nor is
  `flutter3d_build_hooks`.** The device classes are `flutter3d_core`'s, and
  `compileMaterial`, `MaterialCompilers` and `MaterialBuildException` are the
  build hooks' package's; a file that names them imports it.

- **The plugin author server's suite version is its own**: it no longer
  exports a `conformanceSuiteVersion` beside `flutter3d_conformance`'s.
- **`create project` lights its sphere.** The template's point light was
  16, which since 1.0 is 16 candela and a black screen; it is 92 650 cd,
  the light it was.
- **`migrate` renames the plugin key**: a top-level `flutter3d:` in the
  pubspec becomes `flutter3d_plugins:` (decision D), with what is under it
  unchanged. A pubspec with both keys keeps both, and the report says to
  merge them.
- **Breaking: `--json` starts with the format envelope.** `"format":
  "f3d.cli"`, `"version"`, `"requires"` and `"generator"` replace
  `"schema"` and `"schemaVersion"`; `cliJsonSchemaVersion` is
  `cliJsonVersion`. Each subcommand's keys are in `cliJsonBodies` and in
  `flutter3d help --surface`, so `api/flutter3d_build.cli` snapshots them.
- **Breaking: `convert --report` writes the envelope** (`f3d.convertReport`)
  with the reports under `reports`, where it wrote a bare list.
  `convertReportsFrom` reads both.
- **Breaking: the argument parsers throw a `ConvertUsageException` saying
  what was wrong** instead of answering null: `ConvertSettings.parse`,
  `TextureFamily.parse` and `parseLodRatios`. `TextureFamily.tryParse`
  answers null for a caller with a fallback.
- **`flutter3d --version` reads the version from the package's pubspec**,
  where it printed a number written into the command.
- **The asset and material caches carry the envelope**; a cache from before
  reads as empty, and everything builds again once.
- **The plugin marker is `flutter3d_plugins:`** (decision D); `flutter3d:`
  is still read, with a warning, until 2.0. New: `pluginMarkerKey`, the
  deprecated `legacyPluginMarkerKey`, `markerOf`, `PluginDiscovery.warnings`,
  and a `warnings` key in `plugins --json`.
- **An application picks which plugins it installs.** Its own pubspec may
  narrow its dependencies' plugins under `flutter3d_plugins:`, with
  `include:` and `exclude:` lists of a package (`flutter3d_post`), a library
  (`flutter3d_post/motion.dart`) or one class
  (`flutter3d_post/style.dart#ToonLightingAddon`), so depending on
  `flutter3d_post` no longer has to mean all twenty-three effects. An entry
  that matches nothing is a warning rather than silence. New:
  `PluginSelector`, `selectPlugins`, `PluginDiscovery.excluded`, and an
  `excluded` key in `plugins --json`.
- **The plugin author's server announces schema version 1.0.0**, and
  `plugin_mcp` exits 2 on a wrong argument (`CliExit.usage`), not 64.

- **A plugin marker per library.** `flutter3d: plugin:` may be a map from
  one of the package's libraries to the class or the list of classes it
  declares, beside the single entry and the list it already took; all three
  read into the same `plugins.g.dart`. `markerEntries` is the reading, for
  a tool that wants the same answer. `flutter3d_post` marks its six
  families this way.
- **`migrate` follows packages that merged.** Twenty-seven packages went
  into seven (`flutter3d_game_kit`, `flutter3d_game_physics`,
  `flutter3d_game_ui`, `flutter3d_camera`, `flutter3d_post`,
  `flutter3d_mcp`, `flutter3d_education`). A pubspec that named several of them is left
  naming their new package once, an `import` entry may move a whole
  directory (`package:flutter3d_addon_hud/src/` to
  `package:flutter3d_game_ui/src/hud/`), and the generated `fix_data.yaml`
  goes to the package a name lives in now, matching it by both its old and
  its new library.
- **The material compiler is `flutter3d_build_hooks`'.** `compileMaterial`,
  `MaterialCompilers`, `MaterialBuildException` and
  `generateMaterialAccessors` moved to that light package, so a package's
  own build hook (`flutter3d_effects`') compiles its materials without
  resolving this one's converters and servers into every game. This
  package depends on it and exports the four under the same names.
- **The MCP kit is `flutter3d_mcp`'s.** The plugin author's server is built
  on `package:flutter3d_mcp/kit.dart`, so this package depends on
  `flutter3d_mcp` where it depended on `flutter3d_mcp_kit`.
- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `ConvertCommandOptions` is `ConvertCommandSettings`,
  `ModelOptions` is `ModelSettings`. Every settings class is `final` with a
  `const` constructor and a `copyWith` over every field; a nullable field
  is reset with `copyWith(clearX: true)`. `dart fix` carries the renames.
- **Breaking: public constants are lowerCamelCase, without the k prefix,
  as Effective Dart asks.** `kAssetPipelineVersion` is
  `assetPipelineVersion`, `kDartFloor` is `dartFloor`, `kDartTested` is
  `dartTested`, `kDefaultChunkThreshold` is `defaultChunkThreshold`,
  `kFlutter3dBuildVersionConstraint` is `flutter3dBuildVersionConstraint`,
  `kFlutterFloor` is `flutterFloor`, `kFlutterTested` is `flutterTested`,
  `kGitignoreEntry` is `gitignoreEntry`, `kHookBuildContent` is
  `hookBuildContent`. The values are the same; `dart fix` carries the
  renames.
- **Breaking: a boolean reads as a question, and no `bool` is positional.**
  `ConversionResult.ok` is `isOk`. `dart fix` carries the renames.
- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `recognisedExtensions` is `recognizedExtensions`. Only the Dart
  names changed: a file keeps the keys it was written with, and `dart fix`
  carries the renames.
- **Breaking: `flutter3d convert` writes one `.f3d` per input.** The model
  with its lights and cameras, its materials and textures, its `.f3dmat`
  programs and its scene as prefab documents travel in one bundle (the
  sections are `flutter3d_core`'s), and a scene's other models ride inside
  it, so a converted asset can no longer be shipped with a file left behind.
  The new `--split` flag writes the separate files as before (`.fmat`,
  `.f3dmat`, `textures/`, `models/`, `.level.json`). `convertFiles` takes
  `bundle:` (true by default; `false` is the split layout) with its signature
  otherwise unchanged; `ConversionTarget.materials` and `scenes` pick from
  the split layout, since a bundle is a model (`build-convert-bundle`).
- **The plugin author's server says what its tools do.** It announces
  itself as `flutter3d.plugins` (schema 1.1.0), marks `plugin.conformance`
  and `plugin.report` read-only, and answers `flutter3d.schema`. A tool
  plugin made by `flutter3d create plugin --kind tool` asks for the `tools`
  permission, declares its schema version, and is written against
  `ToolSpec`/`ToolResult` with no dependency on the MCP library.
- **The `flutter3d` command is a contract, held like the API.** Its
  subcommands, flags, exit codes and `--json` output are frozen for 1.x and
  listed in the README; `api/flutter3d_build.cli` is the whole surface as
  `flutter3d help --surface` prints it, and the repository's structure check
  fails when the two differ or a command or flag disappears without a
  **Breaking:** entry. `CliExit`, `cliJsonSchemaVersion`, `cliJson` and every
  subcommand's usage text are in `package:flutter3d_build/cli.dart`.

- **Breaking: one set of exit codes.** 0 ok, 1 failed, 2 usage, 3 refused or
  out of date, 4 would overwrite. `flutter3d` and `create` used to answer a
  usage error with 64 and a non-empty target with 73; they answer 2 and 3.
  `init --check` with changes pending exits 3, not 1, so a CI job can tell
  "out of date" from "broke".

- **Breaking: `--json` output carries its schema.** Every document starts
  with `"schema": "f3d.cli"`, `"schemaVersion": 1` and `"command"`. `doctor
  --json` prints `{"checks": [...]}` inside it instead of a bare list;
  `convert --json` keeps its keys after the three new ones.

- **`flutter3d_assets.yaml` takes `format: 1`.** The manifest's version, the
  YAML spelling of the format envelope; a manifest without it is version 1,
  and a newer one is refused with the version that reads it.

- **The plugin author server names the badge with its suite:**
  `conformant@1.0`, and `ConformanceRun.badge` answers it.

- **`flutter3d plugins --check`** writes nothing and exits 3 when
  `lib/plugins.g.dart` is missing or is not what the dependencies declare.
  `plugins --json` prints what it found.

- **Assets from other tools come in with `flutter3d convert`.** A new
  `flutter3d` executable (`dart pub global activate flutter3d_build`) runs
  every tool of this package as a subcommand, and its `convert` reads glTF,
  GLB, OBJ with MTL, STL, PLY meshes and splat captures, USDA and USDZ,
  MaterialX, Unity `.prefab`, `.unity` and `.mat`, Godot `.tscn` and
  `.tres`, and FBX and `.blend` through FBX2glTF or Blender when they are
  installed. Models become `.f3d`. A material that is parameters of a
  built-in lighting model becomes `.fmat`; a MaterialX graph that computes
  an input becomes a `.f3dmat` program beside an `.fmat` that names it.
  Scenes and prefabs become level documents with `prefabs`, a nested
  instance an instance row with its overrides, and Unity's left-handed
  transforms are mirrored into the engine's frame. Every input gets a
  report of what mapped and what was dropped and why; `--dry-run` writes
  nothing, nothing is written over a file with other contents without
  `--overwrite`, and the output is the same bytes on every run.
  `convertFiles` in `package:flutter3d_build/convert.dart` is the same
  conversion with bytes in and bytes out, for a server: plain Dart, no
  external program.

- **`flutter3d doctor` checks the toolchain.** Dart and Flutter against the
  floors and the versions CI runs, and the optional programs: impellerc,
  glslangValidator, naga, FBX2glTF, Blender and usdcat.

- **`flutter3d create project <dir>` starts a game.** One lit sphere, the
  build hook wired and `assets_src/` ready.

- **`convertDocument` runs the model steps on a document in memory.** Levels
  of detail, chunks, impostors and texture encoding, then the `.f3d` bytes,
  read back and compared; `convertOne` is it with a file on either side.
  `decodeModelFile` decodes a model as `convertOne` does.

- **Breaking:** `ManifestFormatException` extends `Flutter3dFormatException`
  instead of implementing `Exception` directly. The name and members are
  unchanged and every `on` clause that caught it still does; every exception
  the engine throws now hangs from `Flutter3dException` in
  `flutter3d_plugin_api`, in one of four families: format, capability, plugin
  and resource. The migration table marks it as nothing to do.
- **The build's other refusals joined the same root.**
  `MaterialBuildException` and `F3dRoundTripException` are
  `Flutter3dFormatException`s; `BuildStepException`, `MissingToolException`
  and `ToolFailedException` are `ResourceException`s, the first with the
  step's own error as its `cause`; `PluginDiscoveryException` is a
  `PluginException`, so its `message` is inherited.
- **Breaking: the build's own readers throw their own exceptions.** A
  source file the converter cannot read (PLY, USD, Godot and Unity text,
  XML, a ZIP, a file `decodeModelFile` has no reader for) throws
  `SourceFormatException`, a command line `ConvertCommandSettings.parse`
  cannot read throws `ConvertUsageException`, and a damaged migration table
  `MigrationTableException`, all `Flutter3dFormatException`s, where each
  threw `dart:core`'s bare `FormatException`. `flutter3d convert` still
  answers a bad command line with the usage and exit code 2, and still
  reports an unreadable input in its row. An `on FormatException` around
  one of them no longer catches; the migration table flags it
  (`build-format-exceptions`, `build-decodeModelFile-exception`).
- **Material language version 2, built for every GPU backend.** A `vertex`
  block becomes `<Name>Vertex` and `<Name>VertexSkinned` beside the fragment
  stage, in every section. A `fullscreen` source builds like a material. A
  `compute` source fails the build with the reason: no GPU backend loads a
  compute stage from a bundle.
- **Typed material accessors.** `generateMaterialAccessors` writes an
  extension type per material that has uniforms (`SeabedParams(material
  .parameters).time = t`), and the materials step writes them to
  `lib/materials.g.dart` in a package whose pubspec names `vector_math`. The
  string map stays as it was.
- **`dart run flutter3d_build:migrate` moves a 0.8 project to 1.0.** It
  moves the pubspec constraints, rewrites imports of libraries that moved
  between packages, runs `dart fix` and `flutter3d_lints:migrate`, adds the
  dependencies the new imports need, and prints what changed and what is left
  to do by hand. Each item left by hand also gets a
  `// TODO(flutter3d-1.0):` in the code, with a link to its line in the
  guide. Run it globally activated, with `--dry-run` first. Everything it
  and the other two tools do comes from one table,
  `lib/migrations/0.8_to_1.0.yaml`. That table also generates each
  package's `fix_data.yaml` and the guide on the site.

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

- **The build is a list of steps, and a project adds its own.** The hook
  was a fixed sequence: models, then materials, then the plugin list. Each
  is now a named `BuildStep` (`models`, `materials`, `plugins`), and
  `buildAssetsWith([...])` puts a project's importers and bakers among them
  by `after` and `before`, ordered as the loop orders its systems — a cycle
  names its members. A step says what it read and wrote, its inputs are
  declared to the hook so an edit to one reruns the build, and a step that
  throws fails the build with its name. `buildAssets` is `buildAssetsWith`
  with no steps of the project's and does exactly what it did;
  `runBuildSteps` runs them on a plain directory. Steps run in the hook, not
  in an engine, so a plugin package exports its steps and the application's
  `hook/build.dart` names them.

- **A flutter3d update rebuilds every material bundle that needs it.** The
  material cache's stamp now includes the F3SB container version, the
  WebGPU and material section versions and the material language version.
  An update that moves any of them recompiles every `.f3dmat` on the next
  build, so the runtime never meets a bundle it would refuse as stale.

- **The build hook finds the plugins.** Dependencies whose pubspec says
  `flutter3d: plugin: <import>#<Class>` are written into the application's
  `lib/plugins.g.dart` as `installedPlugins`. The walk starts from the
  application's own dependencies and not from everything the workspace
  resolved. The hook declares the package graph and the pubspecs it read,
  so a new plugin dependency reruns it. `dart run flutter3d_build:plugins`
  does the same by hand. An application with no plugin dependency gets no
  file.

- **`flutter3d create plugin`: a new plugin from a template.** `dart run
  flutter3d_build:create plugin --kind <kind> --name <name>` writes a
  package for one of five kinds — `render-step`, `effect`, `genre`,
  `element`, `tool` — with the plugin, the discovery marker, a test that
  installs it and `test/conformance_test.dart`. Each template's manifest
  says what it touches and declares a budget, and the two kinds that run in
  the step enable the `flutter3d_lints` analyzer plugin. `pluginTemplate`
  and `PluginKind` are the same files as a library.

- **An MCP server for a plugin's author.** `dart run
  flutter3d_build:plugin_mcp` offers `plugin.create`, `plugin.conformance`
  and `plugin.report`: create a plugin, run its conformance suite and read
  it test by test, and say whether it earns the badge — every check run and
  passed, none declined. Its tools are held to `api/flutter3d_build.mcp`,
  schema 1.0.0. The skill `flutter3d-build-authoring-a-plugin` ships beside
  it.

- **The six-way smoke baker moved to `flutter3d_particles`,** beside the
  `SixWayMaterial` it bakes for: `bakeSixWay` and `smokePuff` are no longer
  exported here.

- **A material's bundle carries its source** in the material section, and
  `assetPipelineVersion` is 3, so bundles built before it are built again.

**A material written in the material language compiles at build time into
a shader bundle every GPU backend loads.** The hook finds
`assets_src/**/*.f3dmat` and writes `flutter3d_generated/**/*.f3dshaders` at
the same relative path. It parses each source, emits GLSL through
`flutter3d_core`'s emitter, resolves the engine's headers from
`flutter3d_shaders`, and packs one `ShaderBundle` with three sections:
`impellerc` output for Impeller, GLSL ES 3.00 for WebGL2, and WGSL with its
reflection for WebGPU. `GraphicsDevice.loadShaders` takes the file on any
backend; the software backend evaluates the same source on the CPU and needs
no section. Before this, the language emitted GLSL that nothing built, so a
material could be evaluated on the CPU and could not be drawn by a GPU.

A mistake in a material fails the build with the file, line and column
(`fx/rim.f3dmat:3:13: ...`). A compiler refusing the GLSL generated from a
valid source names the source and keeps the generated `.frag` under
`.dart_tool/flutter3d_build/materials/`, so the line in the compiler's
message can be opened. Nothing compiles at run time.

The WebGPU section needs glslangValidator and naga. On a machine without
them the bundle gets the other two sections and the log says so, and the
WebGPU backend refuses that bundle by name. Failing the whole build over one
backend's tooling would make it a requirement for everyone. A missing
`impellerc` is an error, because it ships in the Flutter SDK that runs the
hook.

Every material source and every engine shader header is declared as a hook
dependency, so editing `surface.glsl` rebuilds the bundles that include it.
A bundle whose inputs did not change is not compiled again, and a bundle
whose source is gone is deleted. A project without materials does not look
for a compiler or for the engine's sources at all.

A manifest rule's `glob` and `exclude` apply to materials as they do to
models.

`init` writes `^1.0.0` for this package (`flutter3dBuildVersionConstraint`).

Its `flutter3d_*` dependencies ask for `^1.0.0`.

## 0.8.0

**Every cached model converts again once.** `kAssetPipelineVersion` is 2,
because a manifest rule can now ask for levels of detail and an impostor, and
an output cached by 0.7 may be missing what its rule asks for. The first build
after the upgrade converts every source; after that a source is skipped when
it did not change, as before.

**`convert --lods=0.5,0.25,0.1` gives a model its own levels of detail.** A
manifest rule's `lods: [0.5, 0.25]` does the same from the build hook. Each
ratio, strictly between 0 and 1, cuts one level from every node's full mesh
with `flutter3d_mesh`'s `simplifyMeshWithAttributesMeasured`, and the node
switches to it at a screen fraction of half the square root of the ratio. A
surface with morph targets stays whole in every level, and a node whose
surfaces all morph gets no levels. `generateLods` is the same from Dart and
hands back a `LodLevelReport` per ratio. Nothing is cut unless a ratio is
named, and each level adds its triangles to the file. `C5`

**`--impostor` ends the chain in a card that turns to the eye.** With the flag,
or `impostor: true` in a rule, each node that draws something is drawn by the
software rasteriser from 8x8 directions laid out on an octahedral map, into an
albedo atlas and a normal-depth atlas that come out as the same bytes on every
machine. The bake runs after the mesh levels and before texture encoding, so
it can still decode the source images; a texture it cannot decode is baked as
its material's base colour, and the report says which. At run time the node's
`LodGroup` ends in the card, one draw that casts no shadow. `bakeImpostors`
is the entry from Dart, and a `device` handed to it is left open for its
owner; everything the bake uploads it releases again. On five trees at the
switch distance, 11% of the silhouette differs from the mesh and the mean
colour error is under 13 steps a channel. Off by default. At the default
`cell` of 64 it costs two 512 by 512 atlases per node. `C4`

**`--chunks` splits a scan into runs the renderer culls one at a time.**
`--chunks`, `--chunks=N`, or `chunks: true` or a triangle count in a rule runs
`flutter3d_mesh`'s `clusterMesh` on every static mesh above the threshold,
`kDefaultChunkThreshold` (65536 triangles). Each run of up to 4096 triangles
carries a box and a cone of normals, which the scene pass tests against the
view, the facing and the occlusion test. No vertex moves, and a skinned or
morphing mesh stays whole. The table goes in a `.f3d` section of its own,
written only when a mesh has one, so a reader from before 0.8.0 loads the same
mesh and draws all of it. `splitLargeMeshes` is the entry from Dart. Off by
default. `C9`

**One file per device class.** A manifest can name `classes: [phone, web,
desktop]`, or map a class to its own `lods`, `impostor`, `impostorCell`,
`maxTextureSide` and `lightDifference`. The build then writes
`model.phone.f3d`, `model.web.f3d` and `model.desktop.f3d` in place of
`model.f3d`, each with its own level-of-detail chain, impostor and largest
texture side. The presets are `DeviceClassBudget.phone` (levels at 0.5, 0.25
and 0.1, an impostor cell of 32, `TextureBudget.mobile`),
`DeviceClassBudget.web` (0.5 and 0.25, an impostor, `TextureBudget.web`) and
`DeviceClassBudget.desktop` (the rule's own chain, `TextureBudget.desktop`).
`convert --classes phone,desktop` does the same from the command line. The
hook carries the phone and desktop files on a native target and the web files
on a build with no code configuration, which is how a web build calls it; a
`deviceClasses` hook user define overrides the choice. It deletes class files
an earlier build left, and still writes the single `.f3d` whenever a carried
class has no file of its own, so the loader's fallback always finds one. At
run time `flutter3d_core` picks the class, and `loadModelAsset` reads its file
first. A manifest without `classes:` builds what it built before, to the same
cache key. `N7`

**`dart run flutter3d_build:lights --optimize <level.json>` gives a level fewer
lights.** It runs `flutter3d_editor_core`'s `LightOptimizer`, the same one the
editor's button and its agent server call. The views come from `--poses`, the
list a game's `Recorder` writes while it plays a run back, or else four
headings from every player spawn. `--state` names a lighting state the level
must still look right under, such as the noon sun or a night with no light,
and may be repeated. The command prints the moves and the numbers, writes
before and after previews with `--preview`, writes over the input or to
`--out`, writes nothing with `--dry-run`, and refuses to overwrite a generated
level. A plan whose drawn result misses the optimizer's bounds is reported and
not written. `--classes phone,web,desktop` writes `level.phone.json` and the
others beside the output, each optimised to its class's `lightDifference`
from the nearest `flutter3d_assets.yaml` (or the preset's), and leaves the
level itself alone. The command lives under `bin/` only, so the build hook
does not compile the optimizer. `N1`

**A Gaussian splat capture converts to a paged `.f3dsplat`.** `convert` turns
a `.ply` or `.spz` capture into an octree of merged levels of detail, written
coarse levels first so a viewer reads only the pages its cut needs.
`convertSplat` is the entry from Dart. Walking a directory, a `.ply` counts as
a capture only when its header names `f_dc_0`, so a folder that also holds a
mesh saved as PLY converts. A `.ply` named on its own is still tried, and
refused with the reason.

**Smoke without an asset.** `bakeSixWay` bakes a density field into a
`SixWaySheet` for `flutter3d_particles`' six-way stage, with single scattering
along the six axes, and `smokePuff(seed:)` is a procedural puff to bake. The
defaults are 16 frames in 4 columns of 64-pixel cells at an `extinction` of
6.0; a sheet that size is a few million multiplications on the CPU. `N6`

`init` writes `^0.8.0` for this package (`kFlutter3dBuildVersionConstraint`).
The package now depends on `flutter3d_mesh`, `flutter3d_cpu`,
`flutter3d_model_core`, `flutter3d_editor_core` and `flutter3d_sim`, all plain
Dart, and on `vector_math` ^2.4.3.

Its `flutter3d_*` dependencies ask for `^0.8.0`.

## 0.7.1

**The manifest's doc says what `glob` 2.2.0 does:** `**/*.obj` matches a
root-level `a.obj` as well as `props/a.obj`.

Its `flutter3d_*` dependencies ask for `^0.7.1`, and it asks for `code_assets` ^2.1.0, `glob` ^2.2.0, `yaml` ^3.1.4, `image` ^4.10.1, `vector_math` ^2.4.3.

## 0.7.0

* **The first publication.** The 0.6.0 below was a number carried inside the
  workspace and never reached pub.dev, and it describes a scaffold with no
  exports. 0.7.0 is the number the whole shelf goes out on, so one number names
  one tree and `^0.7.0` on any `flutter3d_*` package resolves against every
  other; `doc/boundary-0.7.0.md` lists the thirteen packages that begin here.
  What follows is what the scaffold was filled in with. The package is plain
  Dart: it depends on `flutter3d_core` for the decoders and encoders, on
  `hooks` and `code_assets` for the build-hook contract, and on `glob`, `yaml`,
  `crypto` and `image`.
* **`dart run flutter3d_build:convert <model-or-directory>`.** Converts a glTF,
  GLB, OBJ or STL model into the engine's `.f3d` container, and a directory
  converts every recognised model under it. `-o` names the output file or
  directory, and `--textures` takes `auto`, `bc`, `etc2`, `universal` or
  `none`. `bc` writes BC1 for an opaque image and BC3 for one with alpha.
  `etc2` writes ETC2 RGB8 and leaves an image with alpha as it arrived, saying
  so, because the EAC alpha block is not encoded. An image whose sides are not
  multiples of four is left as it arrived too. `runConvert`, `convertOne`,
  `ConvertOptions`, `TextureFamily` and `encodeDocumentTextures` are the same
  from Dart. `TextureFamily` is a final class with static constants and not an
  enum, so a `switch` over one needs a default.
* **`buildAssets(input, output)` is the build hook.** A project's
  `hook/build.dart` calls it. With no configuration everything under
  `assets_src/` is converted into `flutter3d_generated/` at the same relative
  path with the extension `.f3d`, which is `AssetLayout.plan`. A
  `flutter3d_assets.yaml` overrides that per glob through `AssetManifest`: the
  texture family, `mips`, how an OBJ without normals gets them, or `exclude`,
  with the last matching rule winning, and a `ManifestFormatException` names
  the line. The glob `**/*.obj` does not match a file directly under
  `assets_src/`; `**.obj` matches both.
* **A source is converted again when its content changed, and not when its
  date did.** `runAssetBuild` keeps a cache of a content hash per source with
  the texture family that wrote the output and two version stamps,
  `kAssetPipelineVersion` and the `.f3d` format's own, and any of the four
  moving converts the file again. A cache that cannot be read converts
  everything. `AssetBuildReport` lists what was `converted`, what was `skipped`
  and the `dependencies` the hook declares, so the next build is asked for when
  one of them changes.
* **The hook picks the texture family from the platform it builds for.**
  `familyForTargetOS` answers `bc` for macOS, Windows and Linux, `etc2` for
  Android and iOS, and `auto`, which converts no texture, for anything else,
  the web included. A `textures:` value under this package's key in the
  project's `hook_user_defines` comes first. The target is read only when the
  build input carries a code configuration.
* **A compressed texture carries a mip chain.** Each level is a box filter of
  the one above in the channel's stored values, down to the last level that is
  whole 4x4 blocks: a 64-pixel image gets five levels and a 12-pixel one gets
  one.
* **`--textures universal` cooks one texture for every device.** It writes a
  4x4 block intermediate of `kUniversalBlockBytes`, twenty, bytes a block that
  is not a GPU format, and `flutter3d_core`'s upload turns it into BC1, BC3,
  ASTC 4x4, ETC2 or RGBA8 against what the device says it samples. A project
  that ships to desktop and phone from one build sets it in
  `hook_user_defines`.
* **`--no-mips` skips something.** It was accepted and answered with a note,
  because nothing generated a chain to skip; every compressed family has since
  learned to write one. `convertOne` and `encodeDocumentTextures` take
  `mips:`, and with it false a texture keeps its base level alone — `bc`,
  `etc2` and `universal` alike. The note `--textures auto` prints, and the
  usage text, stop promising a per-target choice the converter was never going
  to make: a build hook is told its target and resolves `auto`, a command line
  names a family, and `universal` is the one that needs no target at all.
* **A project stops needing a person to wire up its own build hook.**
  `dart run flutter3d_build:init` (`ap-10`) writes the four things the hook
  needs — `hook/build.dart`, a `dev_dependencies:` line on this package, the
  `flutter: assets:` entries for the generated directory, and a `.gitignore`
  line for it — each idempotent on its own, so a second run is an empty diff.
  `--check` reports what a run would change and changes nothing; a
  `hook/build.dart` somebody edited is reported and left alone without
  `--force`. **One `assets:` entry per generated subdirectory, not one for the
  root:** Flutter bundles a declared directory without recursing, so a single
  `flutter3d_generated/` line ships the hook's own cache file and silently
  drops every model converted under `models/`.

## 0.6.0

* **The scaffold, and nothing else.** `ap-02` in `doc/asset-pipeline-plan.md`:
  a plain Dart package, `flutter3d_formats` and `flutter3d_geometry` for the
  decoders a hook will convert through, `package:hooks` for the contract
  `ap-00`'s spike proved works on macOS, web, Android and iOS without
  `package:data_assets`, which stays experimental on stable. No exports yet —
  those arrive with `ap-03` through `ap-05`.
