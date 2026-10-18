# 39. Tools, MCP and build configuration, rechecked (2026-10-18)

This audit reads the working tree of branch `1.0.0` at `c4961e843`, after 4.3N, for step 4.3.6 (the third recheck). It repeats audit 31 (`31-tooling-surfaces.md`, tree `da3b09a6e`) over the same surfaces: the `flutter3d` command and every `bin/`, the MCP servers, build configuration, `flutter3d_lints` with its migration table, `fix_data.yaml` and `migrate`, the third-party conformance and golden surface, and the templates, including the level editor's genre templates, which must match `packages/flutter3d_game/example` byte for byte. It measures them against decisions 159–170 and 187–190 (`1.0-readiness-review.md` §6) and the plan's dated decisions of 2026-10-17 and 2026-10-18. `nextPublication` is null (`tool/structure/repository.dart:30`), so no published number past `1.0.0-rc.1` is assumed anywhere below.

Nothing was changed and no suite or analyzer was run. The evidence comes from `rg`, `fd`, `Read`, `git diff v1.0.0-rc.1` on the snapshots, and `cmp` on the editor templates.

Severity:
- **BLOCKER**: breaking to change after the freeze, or a bug that ships broken output in rc.1. It is fixed before 4.3Z.
- **RC2**: additive. A minor or rc.2 can do it.
- **NOTE**: cosmetic.

## Verdict

Wave 4.3 did what audit 31 asked. Both of its blockers are closed with rules:
- aliases are answered but not listed;
- check names follow `ToolName.pattern`.

There is now one badge judge, which writes a file. The CLI rule reads exit codes and `--json` keys, and three table-driven tests hold the parsers, the exits and the JSON to the committed surface. The golden CI switch reads the environment. The template constraints come from one table, `init` keeps every hook text, `assets_src/shaders/` is reserved, `user_defines` refuse bad values, and CONTRACTS "Tools and the command line" now states all of it. Of the twenty findings, fourteen are fixed, two are partly fixed and four stay open. The four open ones are all additive.

Three new problems need fixing before the freeze:

1. **`flutter3d_lints:migrate` is half in the contract.** CONTRACTS puts its `--json` in the 1.0 command line. SUPPORT and README put the package outside the 1.0 promise. Its output still has none of the versioned envelope decision 166 asked for, and it breaks decision 163's uniform exits.
2. **The MCP kit invents aliases.** A tool new since rc.1, `render.graph`, arrived with an alias `render_graph`, a name no release ever published. Every new editor tool written under a snake name will do the same, and each such alias is promised until 2.0.
3. **The level editor's four genre templates no longer match their seed** after 4.3N's renames. A game created from the editor today does not compile.

**Three blockers, eleven RC2, eight NOTE.**

| # | Blocker | Fix | Files | Size |
|---|---|---|---|---|
| B1 | `flutter3d_lints:migrate` is promised by CONTRACTS while its package is outside the promise. Its `--json` is unversioned JSON Lines (decision 166 not done), `--help` exits 2 on stderr, and unknown options are ignored (decision 163). | Give `--json` the `f3d.cli` envelope (one document, `version: 1`, `files: [...]`) and make `flutter3d_build:migrate` refuse a newer version with a sentence. Apply the uniform exits, snapshot its usage as `api/flutter3d_lints.cli` under the same rule, and add one SUPPORT sentence: the `migrate` command line and the rule names are held to the promise although the Dart API is not. | `flutter3d_lints/bin/migrate.dart`, `flutter3d_build/lib/src/migrate/command.dart:211-290`, `SUPPORT.md:233-241`, `docs/CONTRACTS.md:601-602`, `tool/cli_surface.dart`, `tool/structure/rules.dart` (`_cliSurfaceCurrent`) | M |
| B2 | `alias render_graph -> render.graph` (`flutter3d_mcp.mcp:40`) is new since `v1.0.0-rc.1` for a tool that is also new. `_aliasesOf` (`kit/tool_table.dart:428-438`) makes an alias of every written name that is published under another. | Drop the alias by publishing new tools under their dotted name, or by having `_aliasesOf` skip written names absent from the last tag's snapshot. Add a schema rule: a new `alias` line must name a tool or alias the tag's snapshot had. | `flutter3d_mcp/lib/src/editor/editor_server.dart:92`, `editor_tools.dart:286`, `kit/tool_table.dart`, `tool/structure/schema.dart`, `api/flutter3d_mcp.mcp` | S |
| B3 | The four `apps/flutter3d_editor/assets/templates/*/app.main.dart.txt` differ from `packages/flutter3d_game/example/lib/main.dart` at line 201 (`openRegistryFor` for `registryFor`) and line 310 (`_keys.dispose()` for `_keys.close()`). Commits `efbd6bdcc` and `8e663111f` changed the seed without regenerating. | Run `dart run tool/regenerate_levels.dart` in `flutter3d_editor_core`. Hold the bytes in a fast test or structure rule beside `templates_test.dart`, not only in `tool/ci.sh`'s `levels` step. | the four `app.main.dart.txt`, `packages/flutter3d_editor_core/tool/levels/templates.dart:691-699`, `apps/flutter3d_editor/test/templates_test.dart` | S |

B3 is a bug rather than a shape, and it may enter after the freeze as one. It is listed here because rc.1 must not ship an editor whose "new game" does not build.

## 1. Audit 31's findings today

| # | Audit 31 | Status | Evidence at `c4961e843` |
|---|---|---|---|
| 1 | 224 pre-1.0 aliases listed in `tools/list` | **Fixed** (decision 159) | `ToolTableServer.listTools` filters aliases (`packages/flutter3d_mcp/lib/src/kit/tool_table.dart:573-584`). They are still registered and answered (:532-544). The doc comment is at :247-252 and CONTRACTS at `:561-564`. Snapshot alias counts: editor 57, model 153, sim 10, diagnostics 5. One of them is new and has never been published: B2. |
| 2 | Render check names with spaces | **Fixed** (160, 187) | `render.nodes … render.codec`, 12 names (`flutter3d_conformance_render/lib/src/render_checks.dart:117-128`). Plugin checks renamed `plugin.<word>` (`flutter3d_conformance/lib/plugins.dart:100-108`). Rule `_checkNamesFollowToolNames` (`tool/structure/rules.dart:308,7483-7502`). |
| 3 | The CLI rule sees command names and long flags only | **Fixed**, with residue | `cliSurfaceWords` reads the top-level exit table and every `--json` key path (`tool/structure/detectors.dart:1741-1788`). `cli_options_test.dart` holds `cliOptions` to the usage and to the parsers' own option words, both ways. `cli_json_test.dart` holds printed top-level keys to `cliJsonBodies`. The residue is R1. |
| 4 | No `flutter3d_build:doctor`; `--version` unlisted | **Fixed** | `bin/doctor.dart` exists. `cli_aliases_test.dart:49-61` checks the reverse direction. `--version` is in the surface (`api/flutter3d_build.cli:25`). |
| 5 | Exits and streams differ between subcommands | **Fixed** for `flutter3d`, **open** for `flutter3d_lints:migrate` | `cli_exits_test.dart` covers all 12 commands: help on stdout with exit 0, an unknown option on stderr with exit 2, a missing file with exit 1, and `init --check` exiting 1 on an edited hook (:111-127). `flutter3d_lints/bin/migrate.dart:51-54` still writes help to stderr with exit 2 and drops any `--x` silently (:50): B1. |
| 6 | Two badge authorities | **Fixed** (161) | `pluginConformanceChecks` is gone (migration entry `1.0.0-rc.1_to_rc.2.yaml:376`). `plugin.report` reads `<package>.conformance.json` and never judges it (`plugin_author_server.dart:87-154,371-379`). `earnsBadge`/`badgeFor` are the only judges (`plugins.dart:147-188`). |
| 7 | Goldens recorded on CI | **Fixed** | `golden.dart:68` is `recordMissing ?? !_onCi()`, and `_onCi` reads `Platform.environment['CI']` (:145-148). `test_replay.dart` passes `recordMissing` through (:167-188, 256-323). |
| 8 | Template constraints hard-coded | **Partly fixed** | One table (`flutter3d_build/lib/src/template_versions.dart:14-29`), held by `template_versions_test.dart`. Two places stay literal and the test skips both: the backend kind's pubspec (`plugin_template.dart:1147-1149,1160-1161`; test :62 `kind != PluginKind.backend`) and the lints plugin line (`plugin_template.dart:416`; test :75). R2. |
| 9 | Decision 66 must move five places | **Superseded** by decision 190 (lints stays `1.0.0-rc.1`, `flutter3d_lints/pubspec.yaml:3`), so the template, README and constraint no longer break. Its other half is **open**. | The `migrate --json` envelope (decision 166) is not there (`flutter3d_lints/bin/migrate.dart:141-145`, JSON Lines, no format or version), and `flutter3d_build` still parses it with `!` casts (`migrate/command.dart:246-290`): B1. The project template still enables no lints plugin (`project_kinds.dart:34-46`), so `avoid_engine_internal_imports` (decision 80, `flutter3d_lints/lib/src/import_scan.dart:124`) reaches no application: R3. |
| 10 | A material can overwrite the engine bundle | **Fixed** | `AssetLayout.reservedShaderDir` (`layout.dart:58-61`), refused in `material_build.dart:103`. CONTRACTS `:623-625`. |
| 11 | `user_defines` mistakes are silent | **Fixed**, with residue | Bad `textures`/`deviceClasses` values throw `BuildError` (`build_assets.dart:455-462`), and unknown keys warn (`:371-375`, `user_defines.dart:32`). `fullShaders: "yes"` is still read as false (`build_assets.dart:487`): N4. |
| 12 | No statement of what a generated project relies on | **Fixed** (165) | CONTRACTS `:610-628`. `init_test.dart:40-90` keeps `_hooksEveryReleaseWrote`. `init.dart:57-64,116-119` accepts both texts. Residue: R6 (CRLF). |
| 13 | The conformance report has no writer | **Fixed** | `report_file_io.dart:1-20` writes it, and `runPluginConformance` writes it (`plugins.dart:257-282`). The catalogue reads the file first (`site/tool/plugins.mjs:211-228`). `conformance: conformant@1.0` is documented (`site/content/reference/plugins.md:23-26,38`). |
| 14 | Docs teach alias names and a missing transport | **Mostly fixed** | README's row says "154 tools, `view.render`" (`README.md:139`). `what-1.0-is.md:39` says `view.render`. The sim README says `run.expect`/`run.verify` and drops the socket claim (`flutter3d_sim_mcp/README.md:9-27`). CONTRIBUTING `:383` still says every tool has an `out` line (see 16). `flutter3d_mcp/bin/editor_mcp.dart:19-21` still says "no package in this repository declares" `executables:`, against `flutter3d_mcp/pubspec.yaml:36-39` and `flutter3d_build/pubspec.yaml:27-28`: N1. |
| 15 | Ten `bin/` entry points outside any contract | **Fixed** (162) | `flutter3d visibility` and `decode-worker` are in the command (`api/flutter3d_build.cli:18-21,230-252`), and CONTRACTS names what is in and what is out (`:591-608`). Residue: the two kept twins, `flutter3d_sim:bake_visibility` and `flutter3d_core:decode_worker`, are promised to keep "the same options and exit codes" (CONTRACTS `:596-598`) with parsers of their own, and no test compares them with the command: R4. |
| 16 | Sim and plugin answers have no declared shape | **Open** (RC2) | `out` is on 3 of 17 tools in `flutter3d_sim_mcp.mcp` and 1 of 4 in `flutter3d_build.mcp`. `plugin.report`, which third-party agents now read for the badge, has none: R5. |
| 17 | Refusals are prose | **Fixed for 1.0** (168) | CONTRACTS `:565-569` says the wording is not a contract and the code comes in 1.1. |
| 18 | `plugin.conformance` hinted `readOnly` | **Open**, and less true than before (RC2) | It is still `ToolHints.reads` (`plugin_author_server.dart:50`). The run it starts now writes `<package>.conformance.json`, and the comment admits it (:46-48): R7. |
| 19 | A new `flutter3d_assets.yaml` key must bump `format` | **Fixed** (167) | `_assetsKeysMoveFormat` (`tool/structure/rules.dart:320,7636-7647`). |
| 20 | No published way for a third party to snapshot its tools | **Open** (RC2) | There is no `snapshot` entry in `flutter3d_build/bin/` and no `plugin.snapshot` tool: R8. |

## 2. New findings

### BLOCKER

**B1. `flutter3d_lints:migrate` is in the 1.0 command line and its package is outside the promise.**
- CONTRACTS `:601-602` lists `dart run flutter3d_lints:migrate --json [--automatic] <project>` among "the command line 1.0 promises".
- SUPPORT `:233-241` and README `:40-45` say `flutter3d_lints` is outside the 1.0 promise (decision 190).
- The output decision 166 asked to version is still bare JSON Lines: `{"file", "applied", "manual", "hidden"}` per line (`flutter3d_lints/bin/migrate.dart:125-145`). `flutter3d_build:migrate` reads it in the user's project with `as`/`!` casts (`flutter3d_build/lib/src/migrate/command.dart:246-290`), so a lints release that renames `applied` breaks a 1.x build tool with a cast error, not a sentence.
- The same binary breaks the uniform exits CONTRACTS `:583-586` states for "every command": `--help` writes to stderr and exits 2 (`migrate.dart:51-54`), and any unknown `--option` is filtered out of the paths and ignored (:50).
- Its usage is not in any `.cli` snapshot, so the release rule cannot see a flag go.

After the freeze, each of these is either frozen or fixed through a break. Fix: see the blocker table.

**B2. The kit makes a permanent alias for a name that was never published.** `git diff v1.0.0-rc.1 -- packages/flutter3d_mcp/api/flutter3d_mcp.mcp` adds `tool render.graph` and `alias render_graph -> render.graph` together (from 4.3R's frame graph snapshot). `render.graph` is written as `'render_graph'` (`editor_tools.dart:286`) and published through `ToolName('render.graph')` (`editor_server.dart:92`). `_aliasesOf` turns every such written name into an alias (`tool_table.dart:428-438`). CONTRACTS `:562-564` says an alias exists because of a rename. This one is not, but removing it after 1.0 is a break the schema rule will flag. The mechanism will repeat for every editor tool added in 1.x. Fix: see the blocker table.

**B3. The editor's genre templates fell behind their seed.** `cmp` of each `apps/flutter3d_editor/assets/templates/{platformer,racing,shooter,strategy}/app.main.dart.txt` against `packages/flutter3d_game/example/lib/main.dart` fails at line 201. The template calls `openRegistryFor(level)`, which no longer exists (`flutter3d_game/lib/fix_data.yaml:184-188` migrates it to `registryFor`, `level_walk.dart:138`). It also calls `_keys.dispose().ignore()` where the seed says `_keys.close().ignore()` (decision 182). The four `app.test.dart.txt` files still match. The generator copies the seed (`flutter3d_editor_core/tool/levels/templates.dart:687-699`), and only `tool/ci.sh:208-211` (`levels`) would notice, and only on a full CI run. Fix: see the blocker table.

### RC2

**R1. What the CLI rule still cannot see.** The flags regex starts at `--` (`detectors.dart:1781-1785`), so dropping `-o` from `convert` or `lights` needs no label. Only the top-level exit table is read (:1772-1780), so the per-command meanings are invisible: `convert`'s 4, `init`'s 1 for an edited hook, `create`'s 3. `?` is stripped from key names (:1811), so a `--json` key made optional is not a break. Value sets (`--textures auto|bc|…`, `--target native|web|any`) and defaults (`lightmap --density 4`) are not read. Fix: add `-x` short flags and each `Exit codes:` line under a command heading as words, keep `?` as part of the key word, and read `a|b|c` value lists as words. Files: `tool/structure/detectors.dart`, `tool/structure/rules.dart:7332-7412`.

**R2. Two template constraints sit outside the table.** The backend kind writes `^1.0.0-rc.1` for five packages (`plugin_template.dart:1147-1149,1160-1161`), and the simulation analysis options write `flutter3d_lints: ^1.0.0-rc.1` (:416). The test skips both (`template_versions_test.dart:62,75`). Fix: substitute both from `templateConstraints` (add `flutter3d_lints`) and drop the two exclusions. Files: `plugin_template.dart`, `template_versions.dart`, `template_versions_test.dart`.

**R3. The project template enables no lints plugin** (`project_kinds.dart:34-46`; decision 166's third part). So `avoid_engine_internal_imports` and `hide_flutter_matrix4` reach no application, only simulation plugins. Fix: add the `plugins: flutter3d_lints:` block to `analysisOptions`, from the table. Files: `project_kinds.dart`, `create_project_kinds_test.dart`.

**R4. The kept twins of `visibility` and `decode-worker` have parsers of their own.** These are `flutter3d_sim/bin/bake_visibility.dart:35-63` and `flutter3d_core/bin/decode_worker.dart:20-36`. CONTRACTS `:596-598` promises they match the command's options and exits, and nothing checks that. Their usages also differ in case and wording from the command's. Fix: a test in `flutter3d_build` that runs each twin with `--help`, `--frobnicate` and a missing file and compares its exits with `flutter3d <cmd>`'s. Files: `flutter3d_build/test/cli_exits_test.dart` or a sibling.

**R5. `out` on the sim and plugin servers.** `out` is on 3 of 17 tools and 1 of 4 tools. `plugin.report`'s answer (check, backend, passed, declined, badge) is what a plugin author's agent reads. Fix: declare `out` for `plugin.report`, `plugin.conformance` and `state.snapshot` first. Files: `plugin_author_server.dart`, `flutter3d_sim_mcp/lib/src/sim_server.dart`, the two `.mcp` snapshots. CONTRIBUTING `:383` should say "where declared" until then.

**R6. `init` compares the hook byte for byte, CRLF included** (`init.dart:116-119`). On Windows with `core.autocrlf=true`, a checkout of an untouched hook reads as "edited by hand", so `init --check` exits 1. Fix: compare with `\r\n` normalised to `\n`. This only accepts more, so it is additive. Files: `init.dart`, `init_test.dart`.

**R7. `plugin.conformance` claims `readOnly`.** It runs the plugin's tests, and the suite writes `<package>.conformance.json` (`plugin_author_server.dart:46-50`). Fix: hints `writes` plus `openWorld`. This is minor by `schema.dart`. Files: `plugin_author_server.dart`, `api/flutter3d_build.mcp`.

**R8. No third-party tool snapshot.** This is audit 31's item 20, unchanged. Fix: `dart run flutter3d_build:snapshot` writing `api/<package>.plugin.mcp` for an outside plugin.

**R9. Public constants that hold the package version.** There are nine: `editorMcpVersion`, `modelMcpVersion`, `projectMcpVersion`, `renderMcpVersion`, `simMcpVersion`, `pluginAuthorMcpVersion` and `flutter3dBuildVersionConstraint` (`flutter3d_mcp.api:142,452,464`, `flutter3d_sim_mcp.api:166,170`, `flutter3d_build.api:723,757`). Each publication changes their value. The API rule reads that as a change and needs a `BuildAllowance` each time (`tool/structure/api.dart:1224-1258,1738-1743`). After 1.0 every minor would carry a fake break or a new allowance. Fix: teach the API snapshot to print a constant documented as "follows the pubspec" as `= …` (the `_elided` form, `api.dart:498-499`), or make them private now while removal is free. Files: `tool/api/lib/api_snapshot.dart`, `tool/structure/api.dart`. It is RC2 only because the rule fix is internal. Making them private is free only before the publication.

**R10. The `**Picture:**` label has no keeper.** CONTRACTS `:640-643` and `flutter3d_testing/CHANGELOG.md:23` promise it, and CONTRIBUTING's CHANGELOG labels do not list it. Fix: add it to CONTRIBUTING's labels. Optionally, a rule asks for it when `flutter3d_cpu`'s rasteriser files change between tags.

**R11. Two plugin kinds' spellings are refused by MCP.** The CLI accepts the aliases `lit-model` and `wasm` (`plugin_template.dart:86,121`). `plugin.create`'s enum lists only the canonical eleven (`api/flutter3d_build.mcp:22`). Fix: accept the aliases in the tool, or say in the description that they are CLI-only. This is additive.

### NOTE

- **N1.** `flutter3d_mcp/bin/editor_mcp.dart:19-21` says no package declares `executables:`. Two do. Reword it.
- **N2.** `site/content/reference/plugins.md:46` lists six `--kind` values. There are eleven (`api/flutter3d_build.mcp:22`, decision 122). List them all.
- **N3.** In `flutter3d_testing/lib/src/golden.dart:137-144`, the `_readPng` doc comment ("The reference image as RGBA bytes…") sits on top of `_onCi`, merged with its doc. Move it back above `_readPng` (:150).
- **N4.** `fullShaders` takes any non-`true` value as false, silently (`build_assets.dart:487`). Refuse a non-bool as `textures` is refused (`user_defines.dart`).
- **N5.** The top-level help says `migrate` moves "flutter3d 0.8 to 1.0" (`api/flutter3d_build.cli:15`). Its own section says "0.8 or later … to this release" (:169-170). The lints migration rules still describe themselves as "written against flutter3d 0.8 that 1.0 changed" (`migration_rules.dart:43-45,73-75`), and `migrate.dart:38` as "the flutter3d 1.0 migrations", although the table now also carries the 676 entries after `1.0.0-rc.1`. Say "an earlier release" everywhere.
- **N6.** The open migration table's file is named `1.0.0-rc.1_to_rc.2.yaml` while its `to:` is `unchosen` (`:118`). The chain ignores file names (`migrate/table.dart:206-208`). Rename it to `1.0.0-rc.1_to_next.yaml` until 5.7, or rename it at 5.7 with `nextPublication`.
- **N7.** Some generated migration messages read badly: "`demand:` is gone of `ComputePlacementException`" (`flutter3d_lints/lib/src/migration/table.g.dart:19391,19415`). Fix the generator's template for parameter removals.
- **N8.** `plugin_author_server.dart:39-44` says the plugin schema went to 1.0.0 "with the first stable release" so that a host never meets a version that skipped numbers. The editor server already announces 1.2.0 and the model server 1.1.0. Since rc.1, `plugin.create`'s kind enum widened and `render.graph` was added, so once `nextPublication` is set the rule (`rules.dart:6893-6915`) will ask plugins 1.1.0 and editor 1.3.0. Reword the comment so step 5.7 is not surprised.

## 3. What the rules claim and cannot see, today

| Rule or test | Claims | Cannot see |
|---|---|---|
| `_cliSurfaceCurrent` (`rules.dart:304,7343`) with `cliSurfaceWords` | subcommands, long flags, the top-level exit table, every `--json` key path; a word gone needs `**Breaking:**` | short flags, per-command exit lines, optional-key markers, value sets, defaults (R1); `flutter3d_lints:migrate` (B1) |
| `cli_options_test.dart`, `cli_exits_test.dart`, `cli_json_test.dart`, `cli_aliases_test.dart` | parsers match usage both ways; uniform exits over 12 commands; real top-level JSON keys; one alias per command | nested JSON keys against real output; the twins in `flutter3d_sim`/`flutter3d_core` (R4) |
| `_schemaSnapshotsCurrent` / `_schemaBreaksLabelled` (`rules.dart:292,296,6742`) | tools, args, hints, aliases, declared `out`; schema version moves once `nextPublication` is set | an alias that names no published name (B2); undeclared answers (R5) |
| `_checkNamesFollowToolNames` (`rules.dart:308,7502`) | every plugin and render check name is tool-shaped | — |
| `_assetsKeysMoveFormat` (`rules.dart:320,7647`) | a key new since the tag moves `format` | — |
| `template_versions_test.dart` | template constraints follow the pubspecs | the backend kind and the lints plugin line (R2) |
| `tool/ci.sh` `levels` step | editor templates are what the generators write | anything until a full CI run (B3) |
| the API rule over `api/*.api` | a changed public const is a change | that a version constant is meant to change (R9) |

## 4. What is good

- **The command line is now a contract that a script can lean on.** The usage, the parser and the JSON are each held to the same committed surface by a test, exits are uniform across twelve commands, and the release rule reads codes and keys.
- **One badge, one judge, one file.** `earnsBadge` decides, `runPluginConformance` writes `f3d.conformance`, and the build server, the catalogue and CONTRACTS all read that file.
- **Aliases cost an agent nothing.** They are answered and snapshotted but never listed, so the model server's listing is 154 entries, not 307.
- **CONTRACTS "Tools and the command line" says in one place** what 1.0 promises and what it does not: entry points, the generated project, build configuration, goldens and the badge.
- **The migration table is one source.** All 49 `fix_data.yaml` files and the lints `table.g.dart` carry the same stamp, `e2d2fad7638f8963`. The open table says `to: unchosen`, as the 2026-10-18 decision asks.
