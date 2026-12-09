## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.
- **Breaking: the three servers say the version they are.**
  `editorMcpVersion`, `modelMcpVersion` and `projectMcpVersion` are
  `'1.0.0-rc.4'`, the pubspec's, where they said `'1.0.0-rc.3'`; a client
  that compared one with a literal reads the new number.
- **`render_memory` names the caches** among the categories it
  describes: pipelines, samplers, bind groups and staging buffers.


## 1.0.0-rc.3

- **Breaking: `modelMcpSchemaVersion` is `'1.3.0'`.** The modeller's tools
  gained `view: viewer`, so the schema's number moved from `'1.2.0'`; a
  client that compared it with a literal reads the new one.
- **`render` and `renderSnapshot` draw the viewer's view.** `view:
  viewer` frames the project as a `ModelViewer3D` opens on it, so an agent
  sees what a product page and the share page show first. The audit's
  sheet keeps its seven views and its empty eighth tile. The modeller's
  tools are schema 1.3.0.
- **Breaking: the three servers say the version they are.**
  `editorMcpVersion`, `modelMcpVersion` and `projectMcpVersion` are
  `'1.0.0-rc.3'`, the pubspec's, where they said `'1.0.0-rc.2'`; a client
  that compared one with a literal reads the new number.
- **The inspector's panels, for an agent.** `render.gpuHistory`,
  `render.memoryHistory` and `net.history` ask the running game (the one
  `play.start` runs, or any by `vmService`) for its `ProfilePanels`: each
  pass's CPU and GPU time over the last frames, the renderer's memory
  sampled over them, and the traffic its transport recorded. Read-only,
  in the editor tools' 1.4.0 with `scene.*`.
- **An agent sculpts and paints the ground.** `level.ground` gives the
  level a flat heightfield, `level.sculpt` raises, lowers, smooths or
  flattens it along a stroke of `[x, z]` points and `level.paint` lays
  one of its four layers, each stroke one step of undo with the brush's
  `radius`, `strength` and `falloff`. `EditorSession` reads the splat map
  the ground names when it opens and writes it beside the level on
  `level.save`; `view.screenshot` draws the ground.
- **An agent splits the picture as the editor does.** `view.viewports`
  sets the layout and each pane's angle, centre, span and cut (a plan cut
  above the floor shows an indoor level's rooms), and `view.panes` draws
  every pane in one frame. Both join the tools of schema 1.4.0, beside
  `EditorSession.viewports`, `addGround`, `sculpt`, `paint`,
  `setViewports` and `panes`, and `LevelView.panes`.
- **An agent reads and edits the running game's scene.** `scene.tree`,
  `scene.node` and `scene.set` ask the game's `ext.flutter3d.scene.*`:
  the tree with the path that names each node, a node's properties, and
  a write of `values` onto it (position, rotation, scale, visibility,
  layers, a mesh's tint and shadow, a light's colour, intensity and
  range). They join the tools of schema 1.4.0.
- **`asset.import` tells the importer its settings.** `EditorSession` and
  `serveEditorMcp` take `importSettings`, an `ImportSettingsLookup` that
  answers an `ImportSettingsQuery` (a file's path and the importer's
  plugin id, from `kit.dart`, a value a later minor adds fields to) with
  that plugin's settings, handed to the importer as `ImportRequest.settings`. A project
  passes `manifestImportSettings` from `flutter3d_build`, which reads its
  `flutter3d_assets.yaml`; without one every importer is told nothing, as
  before.
- **`render.parity` holds the game's frame against the software
  reference.** The editor asks a running game's
  `ext.flutter3d.render.parity` and answers how many pixels differ and by
  how much, what the software frame could not copy, and a picture of
  where the two part; with `path` it writes the bug-report bundle (both
  frames, the difference and, with `capture`, the frame pass by pass).
  It joins the tools of schema 1.4.0.
- **An agent reads what happened to the document.** `editor.events`
  answers, after a cursor as `play.events` does, the events the editor's
  plugins hear: the selection changing, the document opened, about to be
  saved, saved and closed, the game started and stopped, a step undone or
  redone. `EditorSession` says them through `EditorPieces.events`, a
  plugin's change made while `document.saving` is heard is in the file
  written, and `PlaySession.onPlaying` reports the game coming up and
  stopping, on its own too.
- **Breaking: `editorMcpSchemaVersion` is `'1.4.0'`**, a minor past rc.2's
  1.3.0, for `editor.events`; a host that reads 1.3.0 calls every tool as
  before.

## 1.0.0-rc.2

- **Breaking: the three servers say the version they are.**
  `editorMcpVersion`, `modelMcpVersion` and `projectMcpVersion` are
  `'1.0.0-rc.2'`, the pubspec's, where they said `'1.0.0-rc.1'`; a client
  that compared one with a literal reads the new number.
- **Breaking: `command.run` holds a plugin's command to what its own tool
  is held to.** It ran any command the editor knew, so an agent drove the
  commands of a plugin that never asked for the `tools` permission, and a
  command its plugin said nothing about ran under `command.run`'s
  `writes` although its own tool is offered as destructive. Now a plugin
  without `tools` keeps its commands in the editor, and a destructive
  plugin command is refused there and run through its own tool, whose
  hints make the host ask first. Built-in and application commands run
  as before.
- **Breaking: `editorMcpSchemaVersion` is `'1.3.0'` and
  `modelMcpSchemaVersion` `'1.2.0'`.** The level editor's server grew a
  tool since rc.1 (`render.graph`) and the modeller's a field
  (`occlusionAffects`, which `material.setField` takes), so the schema
  each announces moves by a minor, and a host that cached a tool list
  against the old number knows to read it again. Code that compared
  either constant with its old value reads the newer number.
- **`material.setField` names `occlusionAffects`** among its fields:
  `both`, `direct` or `indirect`, which light the material's occlusion
  map darkens.
- **Breaking: `CommandTarget` is a class.** It was a record typedef whose
  optional fields showed it had grown once already; it is a `final class`
  with the same fields, each optional, and `==`.
- **Breaking: `ModelSession.import` takes `settings:`, where it took
  `options:`.** A parameter or a field that holds a `…Settings` is named
  `settings`, as every other one is, where some were `tuning`, `config` or
  `options`: the same value under one name. `dart fix` renames the arguments
  and the fields.
- **Breaking: `PlaySession.dispose` is `close`.** `dispose()` is
  synchronous, as Flutter's is, and an end that has to be waited for is
  `Future<void> close()`: a `Future` from `dispose` was left unawaited by
  every caller that wrote it in a widget's own `dispose`. `dart fix` renames
  the calls and the overrides.
- **Breaking: `ToolTableServer.shutdown` is `ToolTableServer.close`.** A
  server ends with `close`, as a connection does; it stops answering and
  closes the channel as before. `dart fix` renames the calls.
- **`render.graph` in the level editor's server.** The running game's last
  frame graph: the passes that ran with the resource versions they read and
  wrote, the ones left out with why, as JSON and as a Mermaid flowchart.
  Published under the name it is written with, so no alias promises a name
  no release had.
- **Breaking: `editorMcpSchemaVersion` is `'1.3.0'`.** `render.graph` is a
  new tool, so the schema `flutter3d.editor` announces moves a minor past
  the 1.2.0 that 1.0.0-rc.1 published; code that compared the constant
  with `'1.2.0'` reads the new one.
- **Breaking: `modelMcpSchemaVersion` is `'1.2.0'`.** `material.setField`
  takes `occlusionAffects`, an addition to the modelling server's tools, so
  the schema `flutter3d.model` announces moves a minor past the 1.1.0 that
  1.0.0-rc.1 published; code that compared the constant with `'1.1.0'`
  reads the new one.
- **A plugin's editor command reaches an agent only with the `tools`
  permission, and is never safer than it says.** `shareCommands` offers a
  command as a tool of its own only when its plugin declares
  `PluginPermission.tools`, as `McpTools.addTool` holds a plugin's own
  tools to, and carries the command's hints, a command that gave none
  offered as destructive.
- **Breaking: results that were records are final classes.** `GameAsk`,
  `PieceReport` and `ProjectRoot` answered or held a record, which can never
  gain a field. Each answers a final class now, with the record's field
  names (a positional `$1` has a name of its own), `==` and `hashCode`. A
  field read compiles as before; a destructuring pattern names the class,
  and `flutter3d_build:migrate` rewrites the `$1` reads.
- **Breaking: `LevelCamera` is a final class**, where it was a record
  typedef a minor could never add a field to. It keeps `from` and `at`,
  with `==` and `hashCode`; a record literal names the class.
- **`tools/list` offers each tool once, under its current name.** The old
  names of renamed tools (209 here: `render`, `addBrush`, `capture_draw`
  and the rest) still answer when called, until 2.0, through the same brake,
  argument check and watcher as before; they are no longer listed, so an
  agent stops reading every renamed tool twice into its context, and a
  prompt cannot learn a name that is already on its way out. The snapshot
  keeps each one as an `alias` line, so dropping one is still a break the
  schema rule sees.

## 1.0.0-rc.1

- **The tools' contract is the plugin API's.** `McpTools`,
  `McpToolRegistry`, `ProjectTool`, `ProjectToolRun`, `ToolCall`,
  `SessionToolCall`, `ToolSpec`, `ToolHints` and `ToolResult` are declared
  in `package:flutter3d_plugin_api/tools.dart`; `kit.dart` and
  `project_tools.dart` re-export them, so every import and every type is
  the one it was.
- **Breaking: a tool's body takes one call object.** `ProjectToolRun`, what
  `McpTools.addTool` takes, is a function of a `ToolCall` (new: the
  `arguments` and the published `name`), and `OfferedTool.run` of a
  `SessionToolCall` (new: the same with the `session`), where they took
  the arguments' map and the session as parameters; `OfferedTool.runOn`
  (new) runs a tool outside a server. A minor can hand a tool progress,
  cancellation or the project's root as members of the call; a parameter
  added to the function would break every tool written against 1.0.
- **Breaking: the application's tools may not take an area of the
  engine as their namespace.** `addTool(tool, run, namespace: 'game')` is
  refused, as `level` or any of `PluginManifest.reservedAreas` and `f3d`
  are: the servers' own tools there would shadow the application's. Name
  them after the application.
- **Breaking: `Answer` is a class, and `PictureAnswer` is gone into it.**
  `Answer(did:, says:, png:)` has the record's `did` and `says` and the
  picture a drawing tool hands back. A record never gains a field, which
  is why a second answer type existed at all; every tool a plugin writes
  returns this one, so it can carry more in a minor.
- **The modeller's tools take American spellings (schema 1.1.0).**
  `paint.stroke` and `paint.vertexColor` take `color` and a sample's
  `center`, and `object.setOrigin` takes `boundsCenter`; the British words
  are still read, so no agent breaks. `light.add` takes an `area` light.
- **Breaking: `ToolName` takes its hints by name.**
  `ToolName('level.save', hints: ToolHints.destroys)`: an optional
  positional argument could never have a named one beside it.
- **A plugin's tools are published under its namespace.**
  `McpTools.addTool` and `declareSchemaVersion` file a plugin's tools under
  `PluginManifest.namespace`, so the editor half of a package (`wind.editor`)
  offers `wind.gust` beside the runtime half's tools, and one schema version
  covers them; a plugin naming another namespace is refused with a
  `PluginException`. `shareCommands` offers a plugin's editor command under
  the same name. The editor server's schema version is 1.2.0.
- **A plugin's editor command is a tool of its own.** `shareCommands`
  (new, in `editor.dart`) offers every command a plugin added to
  `EditorPieces` as a project tool, `<plugin id>.<name>`, its argument
  hints as its input schema, kept in step as plugins are switched on and
  off; `serveEditorMcp` does it for the plugins it installs.
- **The editor server lists what the plugins brought and runs their
  importers.** `plugin.list` names their commands, hints, gizmos, importers
  and asset-browser entries; `asset.import` runs an importer on a file
  inside the project and writes only inside it.
- **An experiment is edited beside the level.** `experiment.open`,
  `experiment.list`, `experiment.edit`, `experiment.undo` and
  `experiment.save` open an `f3d.experiment` inside the project, make one
  `ExperimentEdit` at a time with the document reader's refusals as
  answers, and write it back. The editor server's schema version is 1.1.0.
- **Breaking: every file tool reads and writes inside one directory.**
  `ProjectRoot.resolve` (new, in `kit.dart`, with `PathOutsideRootException` under
  `ResourceException`) takes each path a tool is handed — the modeller's
  `project.save`, `project.export`, `project.import`, `project.journal`, the
  editor's `level.save`, `capture.open`, `render.saveCapture` — and refuses
  one that leaves the project by `..`, an absolute path elsewhere or a link.
  `ModelSession`, `EditorSession` take `root:`; left out, it is the nearest
  directory above the document with a `pubspec.yaml`, or the document's own.
  A save under another spelling of a generated level is refused like the
  plain one.

- **Breaking: the loopback transport takes its token in the header only.**
  `Authorization: Bearer <token>`; a `?token=` query is refused. The token
  is compared in constant time, a body over
  `LoopbackMcpServer.defaultMaxBodyBytes` (64 MiB, `maxBodyBytes:` on
  `start`) is answered `413`, and `writeMcpSessionFile` writes the file
  `0600` on macOS and Linux.

- **`play.start` refuses a device id a shell would read.** On Windows the
  id is an argument to `cmd.exe`; one outside `isFlutterDeviceId` is
  refused before a run is made.

- **The editor server draws its level through `flutter3d_level_scene`**,
  where `LevelScene` lives since it left `flutter3d_editor_core`.

- **`McpToolRegistry` is declared here**, the slot `McpTools` fills; it was
  a marker in `flutter3d_plugin_api`.

- **Breaking: a call watcher is handed one `AnsweredCall`.**
  `ToolTableServer.onCall` and `onProjectCall`, `ModelMcpServer(onCall:)`
  and `ModelHttpServer.start(onToolCall:)` take an `AnsweredCall` (tool
  name, arguments, answer, elapsed) where they took four arguments, so a
  feed keeps working when a call says more. `model.dart` re-exports it and
  `PictureAnswer`.
- **Breaking: `ToolContent` is an `abstract base class`, no longer
  `sealed`**, so an exhaustive `switch` over it needs a default. It gains
  `ToolAudio`, `ToolResource`, `ToolResourceLink`, `ToolOtherContent` and
  `ToolContent.fromJson`; content of a kind this build does not know is
  kept as `ToolOtherContent` instead of becoming an empty `ToolText`.
- **`McpTools.declareSchemaVersion` is honoured whenever it is called, and
  returns a `Registration`.** Tools already added get the version and a
  running server offers them again; through a plugin's view the
  declaration is withdrawn with the plugin.
- **Every editor tool declares an `outputSchema`** (`editorAnswerSchema`)
  and answers `structuredContent` `{did, says, selection, hasPicture}`.
  `render.saveCapture` and `play.keepTape` are marked destructive: they
  write over a file.
- **The servers' schema versions start at 1.0.0** with the first stable
  release (editor, model, project).
- **The stdio servers exit with the command's contract codes**: 2 for usage
  and 1 for a document they cannot open, not 64 and 66; a project that will
  not open throws a `ProjectFormatException`.

- **New: one package for what was three.** `flutter3d_mcp_kit`,
  `flutter3d_editor_mcp`, `flutter3d_model_mcp` are libraries of this package
  now: `kit.dart`, `editor.dart`, `model.dart`, each with the API its package
  had, and `flutter3d_mcp.dart` exports them all. `dart run
  flutter3d_build:migrate` moves a project's dependencies and imports; the
  packages' own histories are in `doc/changelogs/`.
- **The commands keep their names**: `dart run flutter3d_mcp:editor_mcp`,
  `:model_mcp` and `:project_mcp`, and each server announces the name and schema
  version it did. The skills are `flutter3d-mcp-editor-*` and
  `flutter3d-mcp-model-*`.

### `kit.dart`, from `flutter3d_mcp_kit` 1.0.0-rc.1

- **Breaking: tools and answers are flutter3d's own types.** A tool is a
  `ToolSpec` (name, description, JSON Schema input and output, `ToolHints`,
  `_meta`) and an answer a `ToolResult` (`ToolText` and `ToolImage` content,
  `structuredContent`, `isError`). The MCP library underneath is pre-1.0, and
  none of its types is in a signature any more: `OfferedTool.tool` is
  `OfferedTool.spec`, `ProjectTool.tool` is `ProjectTool.spec`,
  `ProjectToolRun` and `onProjectCall` speak `ToolResult`, `toResult`,
  `resultOf` and `pictureResultOf` answer `ToolResult`, `refuseArguments`
  takes a `ToolSpec`, and `OfferedPrompt.prompt` is gone (the server builds
  the prompt itself). `ToolTableServer` holds the protocol server instead of
  extending it, so it no longer has `MCPServer`'s members; `done`,
  `shutdown`, `serverInfo` and `offeredSpecs` are what a caller needs.
- **One naming scheme, `area.verb`, with the old names kept.** A server
  takes `names:` — each tool's written name to a `ToolName`, the name it is
  published under and its hints — and keeps the written name answering as an
  alias until 2.0. `ToolName.pattern` is the rule; the area may be
  camel-cased like any other word (`textureGraph.addNode`), which the
  modelling server's names need to start at all.
- **Every server says what its tools do and which schema it speaks.** Each
  tool carries `ToolHints` (read-only, destructive, idempotent, open world)
  as the protocol's annotations and its schema version in `_meta`
  (`flutter3d/schemaVersion`); the `initialize` result carries it in `_meta`
  too, and every server answers `flutter3d.schema` with its own version and
  each plugin namespace's. A structured answer comes from a tool that
  declared its `outputSchema`.
- **A plugin asks for the `tools` permission to add a tool.**
  `McpTools.addTool` refuses a plugin whose manifest does not list
  `PluginPermission.tools`, with a `PluginException` naming it, so a person
  installing a plugin sees that it talks to agents.
  `McpTools.declareSchemaVersion` gives a namespace's own schema version, and
  `schema_snapshot --plugin package:<package>#<Plugin>` in `tool/api`
  snapshots a plugin's tools to its `api/<package>.plugin.mcp`.
- **`ProjectMcpServer` announces itself as `flutter3d.project`**, the
  scheme every server follows now (`flutter3d.editor`, `flutter3d.sim`,
  `flutter3d.diagnostics`, `flutter3d.model`, `flutter3d.plugins`). Schema
  1.1.0.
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

- **The project server starts from the command line**, as `dart run
  flutter3d_mcp_kit:project_mcp`. `project_tools.dart` exports `McpTools`
  alone, without `dart:io`, so an application built for the browser can fill
  the registry too.

- **A server announces its schema version, and a renamed tool keeps its old
  name.** `ToolTableServer` takes an optional `schemaVersion`, sent in the
  `initialize` result's `serverInfo` beside `version`, so a host can tell
  whether the tool list it cached still holds; it moves only when the tools
  do. And an optional `aliases`, old name to new: the old name stays in
  `tools/list` with the new tool's schema and a description that opens by
  saying it is deprecated and what to call instead, and a call to it runs
  the new tool through the same brake, argument check and watcher. An alias
  that names no tool, or shadows one, is refused when the server is built.
  Both are additions; every server built on this passes the first, and no
  tool has been renamed. The tools themselves are held to `api/<package>.mcp`
  in each server's package — see "Tools for agents are a contract too" in
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#tools-for-agents-are-a-contract-too).

- **A plugin brings its own tools, and every server of the project offers
  them.** `McpTools` fills the plugin API's `McpToolRegistry` slot: a
  plugin's `install` calls `host.registry<McpTools>().addTool(tool, run)`,
  and the tool is published as `<plugin id>.<name>`, so two plugins'
  `reset`s do not meet. The application adds its own under a namespace it
  names. A name that is not letters, digits, `_` and `-`, or one already
  added, is refused with the owner's name, and switching a plugin off
  withdraws its tools. `ToolTableServer` takes the registry as an optional
  `projectTools` and offers it after its own tools, through the same brake
  and argument check, with `onProjectCall` as its watcher. It keeps the list
  in step while it runs and tells the client when it changes. A project
  tool named like one of the server's own is not offered, and
  `shadowedProjectTools` says which. `ProjectMcpServer` offers the
  registry alone, for a project that runs no other server; its own surface
  is empty and is snapshotted in `api/flutter3d_mcp_kit.mcp`. The plugins'
  tools are snapshotted and versioned by the packages that bring them. All
  of it is an addition. The package now depends on `flutter3d_plugin_api`,
  which is plain Dart with no dependencies.

**Moves with the stack to 1.0.0**, whose `flutter3d_hardware` gives
`PassEncoder.draw` a window of the bound indices and every `PassEncoder`
`setAlphaToCoverage`. Nothing in this package changed.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

### `editor.dart`, from `flutter3d_editor_mcp` 1.0.0-rc.1

- **Breaking: American spelling in identifiers, as Flutter and Dart
  use.** `removeBehaviour` is `removeBehavior`, `setBehaviour` is
  `setBehavior`. Only the Dart names changed: a file keeps the keys it was
  written with, and `dart fix` carries the renames.
- **Tools are named `area.verb`, and the old names still answer.**
  `brush.add`, `selection.move`, `prefab.place`, `render.passes`,
  `play.start`: `editorToolNames` lists each with what it does to the level
  (read-only, writes, destructive), and `addBrush`, `moveBy`, `play_status`
  and the rest stay aliases until 2.0. The server announces itself as
  `flutter3d.editor`, schema 1.2.0.
- **`command.run` reaches every command the editor knows, a plugin's
  included.** It takes a command's name and its arguments, and reads it
  through the session's `EditorPieces` (`EditorSession.pieces`, filled by the
  plugins `serveEditorMcp` installs), so a plugin's `boats.sink` is called
  the way `moveBy` is.
- **Breaking:** `EditorSession.run` takes any `DocumentCommand`, a plugin's
  too, and tools are `ToolSpec`s (see `flutter3d_mcp_kit`): the `Tool` type
  of the MCP library is in no signature.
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

- **Captures saved and opened, memory and debug views listed.**
  `render_capture_save` writes the running game's frame to a capture file,
  `capture_open` and `capture_draw` read one back with a picture of its last
  pass, `render_memory` reports what the renderer holds, and
  `render_debug_views` lists the views `screenshot` and the renderer take.

- **Prefab tools for agents.** `createPrefab`, `placePrefab`,
  `setOverride`, `applyOverrides`, `revertOverrides`, `unpackPrefab` and
  `setPrefabField` are the editor's prefab commands; `prefabs` lists the
  templates with the paths their overrides take; `select` takes `also` to
  pick several things. All additions: the schema version is 1.1.0.

- **Breaking: `editorMcpSchemaVersion` is `'1.1.0'`**, as the tools above
  require. Code that compared it with `'1.0.0'` should compare versions.

- **The editor's server offers a project's plugin tools.**
  `serveEditorMcp(arguments, plugins:)` installs the plugins into an
  `McpTools` and hands it to the server as `projectTools`.
  `bin/editor_mcp.dart` is that call with no plugins; a project that wants
  its plugins' tools calls it from its own `bin/` with its
  `installedPlugins`.

- **The project's plugin tools are offered beside the server's own.**
  `EditorMcpServer` takes an optional `projectTools`, the project's
  `McpTools` from `flutter3d_mcp_kit`, and `onProjectCall` to watch calls
  to them. Each plugin tool is listed as `<plugin id>.<name>` after the
  server's own, and the list follows plugins as they are switched on and
  off. A server built without it offers exactly what
  `api/flutter3d_editor_mcp.mcp` lists, so the schema version does not
  move. An addition.

- **The tools are a contract too.** Their names and input schemas are
  written down in `api/flutter3d_editor_mcp.mcp` and held to the same semver
  as the Dart API: a tool removed or renamed without an alias, or a new
  required argument, waits for a major. The server announces
  `editorMcpSchemaVersion` (1.0.0) as `schemaVersion` in its `initialize`
  result, and it moves only when the tools do.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#tools-for-agents-are-a-contract-too)
  has the rules.

- **`play_build` says whether the game compiles without running it.** It
  runs `flutter build` in the project above the level, for this computer's
  desktop or a named target, debug unless `release` is given, and answers
  a failure with the lines that carry an error rather than the whole log.
  It is refused while `play` runs the game, since both would write into the
  same `build` directory.

- **`play_send_level` hands the running game the level as it stands.**
  Unsaved changes go with it and the file on disk is left alone, so an
  agent can try a change in the game before keeping it, or put the level
  back after a hot restart.

- **`play_events` hears what the running game says about itself.** A level
  loaded, the player died or came back, a pickup taken, the way out
  reached: whatever the game posts with `postToolEvent`, in order, each
  with a sequence number, kind, time and data. An agent passes back the
  `next` it was given and sees nothing twice and skips nothing, through a
  `play_stop` and a `play` as well; `kinds` narrows it, and `missed` says
  when more was posted than was kept before it asked.

- **`generate_level`** replaces the open level with one made from a seed
  and rules.

- **`screenshot` takes a `debugView`**, which draws each surface as one of
  its numbers.

- **The frame the running game drew, for an agent.**
  - `render_*` tools sit over the game's `ext.flutter3d.render.*`. Among
    them is `render_pick`, which answers which draws painted a pixel.
  - `play_keep_tape` keeps the run the game recorded in `test/tapes/`.

- **`setCutscene` and `removeCutscene`.** An agent writes a level's
  cutscene from nothing — camera keys, subtitles, fades, signals and actor
  cues in one document — and is told every problem with it, and where,
  before anything changes.

- **An agent writes behaviour trees.** `setBehavior` and
  `removeBehavior`, the first describing every composite, leaf and
  consideration a tree may use and refusing one that does not read with
  each problem; `list` names the level's trees and `validate` reports an
  entity running a tree the level does not have.

- **An agent can play the level it is editing.** `play` runs the game the
  level belongs to through `flutter3d_editor_play`, the editor's own Play,
  and waits until it is up or has failed; `play_status`, `play_swap`,
  `play_stop` and `play_devices` follow it. While it runs, `save` sends the
  level to the game, which takes it without starting over.
- **`EditorSession.save` returns a `Future`**, for that send.
  `EditorSession(play:)` takes a `PlaySession` of the caller's making.

Its `flutter3d_*` dependencies ask for `^1.0.0`.

### `model.dart`, from `flutter3d_model_mcp` 1.0.0-rc.1

- **Breaking: one suffix for settings, Settings, and Descriptor in the
  HAL.** `ImportOptions` is `ImportSettings`. Every settings class is
  `final` with a `const` constructor and a `copyWith` over every field; a
  nullable field is reset with `copyWith(clearX: true)`. `dart fix` carries
  the renames.
- **Breaking: `ModelSession.makeGameReady` is `prepareForGame`.** The MCP
  tool keeps its name; `dart fix` carries the Dart call.
- **Tools are named `area.verb`, and the old names still answer.**
  `object.addPrimitive`, `mesh.extrude`, `selection.facing`,
  `material.setField`: `modelToolNames` lists every one with what it does to
  the project, and the command names (`addPrimitive`, `extrude`), which
  `history.batch` still takes inside its list, stay aliases until 2.0. The
  server announces itself as `flutter3d.model`, schema 1.1.0.
- **Every tool declares the shape of its structured answer.**
  `modelAnswerSchema` (`did`, `says`, `ids`, `selection`) is each tool's
  `outputSchema`, so a host can validate what it reads.
- **Breaking:** tools are `ToolSpec`s and answers `ToolResult`s (see
  `flutter3d_mcp_kit`); this package re-exports them, so a host adding its
  own tools needs no import of the MCP library.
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

- **The modeller's server takes the project's tools.**
  `serveModelMcp(arguments, projectTools:)` is what `bin/model_mcp.dart`
  runs, and a project's own `bin/` passes the registry its plugins filled.

- **The project's plugin tools are offered beside the server's own.**
  `ModelMcpServer` takes an optional `projectTools`, the project's
  `McpTools` from `flutter3d_mcp_kit`, and `onProjectCall` to watch calls
  to them. Each plugin tool is listed as `<plugin id>.<name>` after the
  server's own and after `extraTools`, and the list follows plugins as they
  are switched on and off. A server built without it offers exactly what
  `api/flutter3d_model_mcp.mcp` lists, so the schema version does not move.
  An addition.

- **The tools are a contract too.** Their names and input schemas — as the
  server offers them, with the target arguments every selection command
  gains — are written down in `api/flutter3d_model_mcp.mcp` and held to the
  same semver as the Dart API: a tool removed or renamed without an alias,
  or a new required argument, waits for a major. The server announces
  `modelMcpSchemaVersion` (1.0.0) as `schemaVersion` in its `initialize`
  result, and it moves only when the tools do; tools a GUI host adds through
  `extraTools` are the host's and not part of it.
  [CONTRIBUTING.md](https://github.com/pleiondev/flutter3d/blob/main/CONTRIBUTING.md#tools-for-agents-are-a-contract-too)
  has the rules.

**`setAnimationGraph` and `removeAnimationGraph`.** An agent sets a
character's graph by name over the project's clips, with the whole shape
described in the tool, and is told where a wrong one is wrong.

Its `flutter3d_*` dependencies ask for `^1.0.0`.
