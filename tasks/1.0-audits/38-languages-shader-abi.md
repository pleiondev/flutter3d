# 38. The languages and the shader ABI, rechecked (2026-10-18)

This is a read-only audit of branch `1.0.0` at `c4961e843`, step 4.3.6 of `tasks/1.0-rc1-plan.md`. It repeats audit 30 (`30-languages-shader-abi.md`, at `da3b09a6e`) over today's tree. The scope is the same:
- the material language (`.f3dmat`);
- the kernel language;
- the shader ABI, now with 4.3R's typed uniform blocks and 4.3S's HLSL lint and `d3d12` section name;
- the Wasm ABI, now with 4.3I's render modules (ABI 3).

The yardstick is decisions 143–158 of `1.0-readiness-review.md` §6 (the answers to audit 30), decision 151's "before the tag" condition, the plan's decision bullets of 2026-10-17 and 2026-10-18, and `docs/CONTRACTS.md` "The shader ABI" (:652–1085).

Nothing was changed and no suite was run. Evidence comes from `rg`, `fd`, `git show` and reading. Abbreviations are as in audit 30, with **MW** = `packages/flutter3d_core/lib/src/formats/material_language/material_words.dart`, **KW** = `packages/flutter3d_shaders/lib/src/kernel/kernel_words.dart`, **UB** = `packages/flutter3d_build/lib/src/uniform_blocks.dart`, **SB** = `packages/flutter3d_build/lib/src/shader_build.dart`. **C** is `docs/CONTRACTS.md`, **W** is `packages/flutter3d_plugin_runtime/lib/src/wasm`, **MP** is `packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart`.

Tags: **BLOCKER** means breaking to change later, so it must be fixed before rc.1. **RC2** means additive, so it can wait. **NOTE** means cosmetic or doc-only.

## Verdict

Audit 30's four blockers are closed:
- **The shader identifier is injective.** `<ns>.<Name>` maps to `<ns>__<Name>`, and `__` is refused in plugin ids and model names.
- **Kernel words are versioned**, and a structure rule holds that.
- **`scene_colour` is gone** from the ABI.
- **The Wasm render ABI has the shape decisions 145–147 asked for.**

So is most of the before-rc.1 band. The `.abi` now records varyings, sampler kinds and vertex formats. Three vocabulary snapshots exist, with a growth rule. GLSL keywords are refused, a `.f3dmat` refuses what follows its first block, and v3 is in the read-as-before record. The compiler corpus, the frame-resource table and the array-length sentence have all landed. The surface is close to freezable.

What is not ready is mostly new. The later waves added four things a freeze would lock in:
1. **Version 3 of the material language grew after a release had read it.** The published `1.0.0-rc.1` (tag `v1.0.0-rc.1`, 2026-10-14) reads `f3dmat 3`. 4.3I then added `lighting standard`, `surface` and four reserved names to version 3, on the stated premise that "no release has been tagged with it yet" (commit `edfca3eed`). The kernel language and the Wasm ABI took new numbers for their growth over the same span. The material language did not.
2. **A Wasm render module that runs on the interpreter can fail in the browser.** It traps there if it calls `param_floats` without exporting its memory, and it is refused there if its memory declares no maximum. ABI 3 is new, so the rule can be stated at decode now for free. After the freeze it cannot.
3. **The `d3d12` section is "reserved" in a doc comment only.** An outside compiler naming it is asked and written, like any other.
4. **4.3R's typed uniform blocks name the generated code by a second convention.** Classes, members and the identifier mapping all differ from `materials.g.dart`'s accessors, and the mapping is not injective. Both files land in user projects.

The rest is RC2 or doc-level. One regression of audit 30's F3: CONTRACTS again says a material sets only two defines, and the three injection-point defines are missing from its table.

## Blockers

| # | Item | Fix | Files |
|---|---|---|---|
| B1 | `f3dmat 3` changed after the published 1.0.0-rc.1 read it (N1) | Either move the injection points to `f3dmat 4` (the new words and the four reserved names at 4, the `sheen_standard` fixture under `v4/`), or amend decision 151 and C:846-849 to say outright that the 2026-10-14 prerelease reads a narrower v3 and is not supported for plugins. Then correct the commit-era claim in the vocabulary doc. | MW:33-48, 221-227; MP (`lighting`/`surface` gates); `flutter3d_core/test/fixtures/v3/sheen_standard.f3dmat`; `api/material_language.vocabulary`; `tool/api/abi_base/`; C:846-849 |
| B2 | A render module's memory rules differ by runtime (N2) | At decode, a `wasmRender` module that imports `param_floats` must export its memory, and every render module declares a memory maximum within `WasmLimits.memoryPages`. Both are refused by name on every runtime. Say so in C's "Wasm render modules" section. | W/module.dart (decode, near :931-946); W/js_runtime_web.dart:59-68, 185-195; C:530-557; `flutter3d_plugin_api/API.md`:1235-1262 |
| B3 | The `d3d12` section reservation is not enforced (N3) | Add `ShaderBundle.d3d12Section` to `_engineSections`. Have `MaterialCompilerRegistry.add` and `backendCompilerOf` refuse an outside compiler or marker that names a reserved section (`impeller`, `webgl`, `webgpu`, `material`, `kernel`, `d3d12`, the stamp). | SB:92-99; `flutter3d_shaders/lib/src/material_compiler.dart`:221-235; `flutter3d_build/lib/src/plugin_discovery.dart`:193-213; `flutter3d_hardware/lib/src/shader_bundle.dart`:243-253 |
| B4 | The typed uniform block generator's names (N4) | Use one naming scheme for both generators. Keep member names as the source declares them, with the `Value` suffix rule and one `_taken` set. Derive class names from the stage name with only the first letter raised, so `acme__Ink` stays distinct from `acmeInk`. | UB:219-222, 346-371; `flutter3d_build_hooks/lib/src/material_accessors.dart`:152-170; `flutter3d_build/api/flutter3d_build.api` |

## 1. Audit 30's findings today

| F | Audit 30 | Today | Evidence |
|---|---|---|---|
| F1 | `<ns>_<Name>` not injective; no way to name a namespaced model | **Fixed** | `lighting_model.dart`:267-287 (`name`, `shaderNameOf` with `.` → `__`), :720-744 (model rest refused with `__`, `.`, leading `_`); `flutter3d_plugin_api/lib/src/manifest.dart`:481-489 (`__` refused in ids); `material_namespace.dart`:19-26 (a bare `material Hair` in plugin `acme_hair` compiles as `acme_hair__Hair`); C:1185-1194. Residue: N7, N11 |
| F2 | Kernel reserved words one unversioned set | **Fixed** | KW:22-130 (`kernelWordVersions`, `kernelWordsReservedEarly` = v2's five only); KP:240-265 (`_word`, `_taken`, `_unknown` naming the version); rule `every kernel-language word says the version it arrived in` (`tool/structure/rules.dart`:328, :7435-7460; detector `detectors.dart`:2101-2152); C:851-860. Residue: public `KernelBinding` still has no `atomic` flag (`compute_kernel.dart`:165-197), RC2 |
| F3 | CONTRACTS wrong in three places, small drifts | **Partly fixed, one regression** | Fixed: C:875-885 (kernel parser and the material form), C:515-522 (reserved names now `f3d.rule` only), C:524-557 (render modules), `material_compiler.dart`:35-37 (all four vertex stage names), C:921-927 (one `<name>`), MA:629 and :657 ("every version so far"), MP's doubled `/// ///` gone. **Regressed:** C:748-752 again says a material sets two defines and no other. MG:368-370 writes `F3D_SURFACE_HOOK`, `F3D_LIGHT_HOOK` and `F3D_LIGHT_TYPE_HOOK`, which the table at C:734-746 does not list (N5). Open: MG:2 and :81 still carry `gfx-84n` into every generated stage; `tasks/1.0-api-migrations.md`:517-528 and :625-635 still say the render ABI is "reserved, not implemented" with `f3d_render_node(encoder, frame)` and "a host reads ABI 1 to 2" (NOTE) |
| F4 | No vocabulary snapshot; "new word, new N" unenforced | **Fixed, with a gap** | `flutter3d_core/api/material_language.vocabulary` (519 lines), `flutter3d_shaders/api/kernel_language.vocabulary`, `flutter3d_plugin_runtime/api/wasm_abi.vocabulary`; rule `a language's vocabulary grows only with its version` (rules.dart:6541-6580); bases in `tool/api/abi_base/`; C:830-844. Gaps: N8 (no signatures), N9 (material words not held to the parser) |
| F5 | `.abi` blind to varyings, sampler kinds, formats | **Fixed** | `.abi` has 79 `vertex … out`, 246 `fragment … in`, 115 `fragment … out`, 83 `vertex … format` lines and a kind on every sampler line (e.g. `stage PbrLayered sampler scene_color_texture sampler2D`, :1229). Shape checked by `shaderAbiShapeProblems` in rules.dart:6494-6525; C:692-710, 933-940 ("float32 throughout") |
| F6 | Base not the tag's | **Fixed by process** | `tool/api/abi_base/*` line 1 says "Recorded from the working tree"; rule `the ABI and vocabulary bases are the tag's` (rules.dart:6582-6618); C:712-720. Residue: N6 (the tag it names already exists) |
| F7 | British names in the ABI | **Fixed** | `.abi`:69 `SceneColorCopy`, :1193 `LayerInfo … scene_color`, :1229 `scene_color_texture`; no `colour` in either `.abi` or base |
| F8 | GLSL keywords pass the parser | **Fixed** | MW:97-157 (`materialGlslWords`, 4.60 + Vulkan + ES 3.00 + reserved); `material_vocabulary_test.dart`:59-106 tests the sixteen probe words in every version; C:822-828 |
| F9 | Multi-block `.f3dmat` had no grammar | **Fixed** | MP:232-347 (`_checkAfterFirstBlock` refuses a second `material`/`fullscreen` and anything but `compute Name { … }`); C:875-885. Residue: N10 |
| F10 | A header identifier added in a minor can take a `let`'s name | **Open, RC2** | No rule or frozen list of header identifiers (`rg` finds none in `tool/structure` or the tests). 4.3I added `StandardLight`, `ShadeSurfaceHook`, `ShadeLightHook` (`pbr.glsl`:677-691) and `F3dLightTypeHook` (`surface.glsl`:587), reserved only from v3 (MW:221-227), and only one of the four has the `F3d…` shape. `FogTransmittance` (`contributor_eye.glsl`:49) is reserved nowhere. Fix as audit 30 said, before the first minor that adds a header function: a frozen list of 1.0 header identifiers plus an `F3d…`/`f3d_…` shape rule for later ones |
| F11 | v3 output not in the read-as-before record | **Fixed** | `test/fixtures/material_language_read.txt`:864 (v3 `rim_glow`), :1321 (`tube_light`, with `lighttype`), :1450 (`sheen_standard`), :1523 (`hatch`); `material_language_read_as_before_test.dart`:35-52 asserts a fixture per version and the instanced/lightmapped halves |
| F12 | "Must accept" unsaid, no compiler corpus | **Fixed** | C:1017-1028; `flutter3d_core/test/data_plugin/material_compiler_corpus_test.dart`. Open (NOTE): `MaterialCompileRequest.webGpuStagesOption` still carries `Map<String, PackedStage>` through an untyped key (`material_compiler.dart`:69-73); the process encoder drops it anyway (`material_compiler_process.dart`:33-37) |
| F13 | Prebuilt plugin bundle carries no ABI marker | **Open, RC2** | Only the engine bundle has `EngineBundleStamp` (`engine_bundle.dart`:20); `material_build.dart`:169-173 is a cache key, not a section. Fix as audit 30: a `flutter3d.abi` section, absent read as 1.0 |
| F14 | 4 of 24 frame resources say what they hold | **Fixed** | C:1044-1083 (every `f3d.` id, five frozen, the rest "readable, encoding not frozen"); rule `every frame resource says what it holds` (rules.dart:6620-6643) |
| F15 | Array lengths frozen, unsaid | **Fixed** | C:722-727, 942-951 |
| F16 | Wasm growth rules only for the render export; no outside-toolchain fixture | **Partly fixed, RC2** | `wasmExportSince` (W/abi.dart:174-184) covers every `f3d_` export; minimum stays 1 (W/abi.dart:21-29, C:526-527, vocabulary `wasm minimum 1`). One module built outside the tree is committed, `example/plugin/pulse.wasm` from `pulse.wat` by `wat2wasm`, and it is ABI 3 render only. No ABI 1/2 step module from an outside toolchain, no Rust/C/AssemblyScript guide; whether their default output passes the decoder is still unshown |
| F17 | Render ABI shape undecided | **Fixed** | Own instance outside save and digest (W/render.dart:119-160, C:540-545); `f32` only in render modules (W/module.dart:543-544, 572); `f3d_step` required only of step modules, `f3d_render_node(i32,i32)` of render ones (W/module.dart:931-960); render imports with typed signatures (W/module.dart:179-183); `(ptr, len)` copied during the call (`flutter3d_plugin_api/API.md`:1244); `fuelPerFrame` (W/abi.dart:226-242). Residue: B2, N12, N13 |
| F18 | No kernel-language fixtures | **Open, RC2** | `tool/structure/repository.dart`:1862-1869 still exempts `kernelLanguageVersion`; no `kernel 1`/`kernel 2` source fixtures under `flutter3d_shaders/test`. Now that version 2 exists, a fixture per version costs two files |
| F19 | Error wording unstated | **Fixed** (statement), codes RC2 | C:887-896; `ComputeKernelException.message` (`kernel_exception.dart`:25-26) joins line and column like the material one. Kernel reasons are still fragments ("expected …, found …", KP:292-295), NOTE |
| F20 | Exponents, comparisons, more builtins, no include | **Open, RC2** | `materialSyntax` still `exponents: false, logic: false` (MP:126-131); builtins still the sixteen (vocabulary :84-99) |

## 2. New findings

### N1. Version 3 of the material language grew after a release read it. BLOCKER (B1).

- `git show v1.0.0-rc.1:…/material_parser.dart` reads `materialLanguageVersion = 3`, with `lighttype` and `updates` (:612, :664) and no `lighting` or `surface`. That tag is the one 45 packages went to pub.dev under on 2026-10-14 (plan, "Decision of 2026-10-18").
- Since then 4.3I added the `lighting`, `standard` and `surface` words to version 3 (MW:35-37, :48). It added the four injection-point names to what a v3 `let` cannot take (MW:221-227). It added two v3 fixtures (`git diff --stat v1.0.0-rc.1 HEAD -- …/fixtures/v3`: `sheen_standard.f3dmat`, `tube_light.f3dmat`).
- Commit `edfca3eed` re-recorded the vocabulary base with the reason "the words arrive in version 3 because no release has been tagged with it yet", which is not so.
- Over the same span the kernel language went from 1 to 2 (`git show v1.0.0-rc.1:…/kernel_version.dart` has `kernelLanguageVersion = 1`), and the Wasm ABI went from 2 to 3 (`wasmPluginAbiMax = 2` at the tag). Those are the right moves.
- The effect, both ways:
  - A plugin's `f3dmat 3` source with `lighting standard;` read by the published prerelease is refused as an unknown word, not with the version sentence C:345-346 promises.
  - A v3 source that published prerelease read with `let StandardLight` is now refused.
- The vocabulary rule cannot see this, because its base is recorded from the working tree.

Decision 151 says "`f3dmat 3` if before the rc.1 tag". The tag came first. Whichever way it is decided, it must be decided before the base is recorded at 5.7.

### N2. A render module's memory is held to different rules by its runtime. BLOCKER (B2).

- `param_floats` reads floats at `(ptr, len)` in module memory. The browser runtime refuses the call when the module exports no memory: "a render module run in the browser exports its memory" (W/js_runtime_web.dart:185-195). The interpreter reaches unexported memory and has no such rule. `pulse.wat` exports its memory for exactly this reason (its :20-23).
- The browser runtime also refuses any module whose memory has no declared maximum within `WasmLimits.memoryPages` (W/js_runtime_web.dart:59-68). The interpreter does not.
- `data_plugin.dart`:1020-1024 hands render nodes the same `wasmRuntime` as step systems, so an app that picks the browser runtime for speed gets both refusals at its first frame.
- For step modules this is ABI 1 behaviour and stays a documented runtime limit. For render modules, ABI 3 is new. Stating "exports its memory, declares a maximum" at decode now refuses nothing that ever shipped. Stating it after the freeze refuses modules that run.

### N3. `d3d12` is reserved in a comment only. BLOCKER (B3).

- `ShaderBundle.d3d12Section`'s doc says it is "Named before the freeze so that no other backend's `MaterialCompiler` takes the name" (`shader_bundle.dart`:243-253).
- Nothing does that:
  - `_engineSections` (SB:92-99) lists the stamp and the five engine sections but not `d3d12`, so `_outsideCompilers` (SB:103-109) asks a compiler that names it;
  - `MaterialCompilerRegistry.add` refuses only two backends sharing one section (`material_compiler.dart`:221-235);
  - the `flutter3d_backend:` marker takes any `section:` string (`plugin_discovery.dart`:193-207).
- An outside D3D12 backend can ship its own format under `d3d12` in 1.0. When the engine's writer arrives, either it or that backend loses the section.

### N4. Typed uniform blocks: a second naming convention for generated code. BLOCKER (B4).

4.3R's generator (UB, public in `flutter3d_build.api`) writes `lib/uniform_blocks.g.dart` beside `materials.g.dart`. The two describe the same `MaterialParams` differently:

| | `materials.g.dart` (`material_accessors.dart`) | `uniform_blocks.g.dart` (UB) |
|---|---|---|
| Class | `<Name>Parameters` (:152) | `<Stage><Block>Block`, `MaterialParams` → `Params` (UB:219-222) |
| Member | as declared, `Value` after a taken name (:156) | camel-cased by `_identifier`, which splits on `_+` (UB:351-362) |
| Taken words | Dart's full reserved and built-in list (:158-170) | a shorter list (UB:364-371) |

`_identifier` is not injective: `acme__Ink` and `acme_Ink` give one class, and `light_color` and `lightColor` give one field. That is a compile error in the generated file rather than a silent fault. Still, it throws away decision 143's injectivity at the last step.

Both files are committed into user projects. Renaming a generated class or field in 1.x breaks user code, so the scheme freezes with rc.1.

### N5. The defines table misses the injection points. NOTE (doc), with a RC2 rule.

MG:368-370 writes `F3D_SURFACE_HOOK`, `F3D_LIGHT_HOOK` and `F3D_LIGHT_TYPE_HOOK`. `pbr.glsl` and `surface.glsl` test them (`rg -o F3D_` over `shaders/`: 14 names). C:734-746 lists 11, and C:748-752 says a material "sets two of them and no other".

Fix: add the three rows and rewrite C:748-752. Then add a structure rule that the table equals the `F3D_*` names under `shaders/` (`docs/CONTRACTS.md`, `tool/structure/rules.dart`).

### N6. The base is to be recorded from a tag name that is taken. NOTE.

C:714 and rules.dart:6586 say `dart run api_snapshot:abi_base v1.0.0-rc.1`. `v1.0.0-rc.1` already exists at `41688a1cc` (the 2026-10-14 publication), and the finished candidate's number is chosen at 5.7 (`nextPublication`, plan :862-868). Run as written, the command records the old tree.

Fix: write "the tag of `nextPublication`" in C:712-720 and the rule's doc.

### N7. A plugin id with `-` gives a stage no shader compiler takes. RC2.

`_idPattern` allows `-` (`manifest.dart`:311). `materialStageIn` and `shaderNameOf` then produce `acme-ink__Ink` (`material_namespace.dart`:19-26, `lighting_model.dart`:287), which glslang refuses with its own message.

Fix: refuse, in `materialStageIn` and `LightingModels.add`, a namespace or name that is not a GLSL identifier, with a sentence. That refuses nothing that ever compiled. Files: `material_namespace.dart`, `lighting_model.dart`.

### N8. The vocabularies carry names, not signatures. RC2.

`wasm render import f3d param 3` records no `(i32 i32 f32)`, although the decoder checks exactly that type (W/module.dart:179-183). `f3dmat builtin mix 1` records no arity.

A changed signature under the same name passes `a language's vocabulary grows only with its version`. New lines are additive under the rule, so this can come in 1.x. It should come before the first minor that touches an import.

Fix: write the type on each `wasm … import`/`export` line and the arity on each builtin. Files: `flutter3d_plugin_runtime/tool` (vocabulary writer), `flutter3d_core/tool/material_vocabulary.dart`.

### N9. The material word table is not held to the parser. RC2.

The kernel parser's dispatch words are held to KW by a detector (`detectors.dart`:2101-2152). MW's `materialWordVersions` is a parallel description: MP never reads it (`rg` finds no use), and `material_vocabulary_test.dart`:108-155 checks only six words and two kinds. 4.3I's `lighting`, `standard` and `surface` are not among them.

Fix: a detector like `kernelWordProblems` over MP's `word == '…'` dispatch. Files: `tool/structure/detectors.dart`, `rules.dart`.

### N10. Kernel blocks after a material are split without `/* */`. RC2.

`_blockEnd` (MP:265-285) skips `//` comments only. The kernel language has `/* … */` (KP:121-137). A valid trailing `compute` block with `/* { */` in it is refused as never closed.

Fix: skip block comments in `_blockEnd`. That accepts more, so it is additive.

### N11. Old `<ns>_<Name>` words read as whichever model registered first. NOTE.

`LightingModels.named` maps a pre-dot word by `model.name.replaceFirst('.', '_')` (`lighting_model.dart`:683-687). `acme_ink_Ink` matches both `acme.ink_Ink` and `acme_ink.Ink`, and the loop takes the first.

Fix: refuse the ambiguous word with both names. It is read-only compatibility.

### N12. The browser runtime does not meter render modules. NOTE.

C:542-545 and `API.md`:1255-1256 say a render module's fuel is counted per frame, and W/abi.dart:192-195 says it "stops at the same instruction on every device". `_BrowserRuntime.isMetered` is false (W/js_runtime_web.dart:48-49), so a runaway render module hangs the page there.

Fix: say in C that per-frame fuel is the interpreter's, as `API.md`:1284-1290 says for steps.

### N13. Small Wasm points. NOTE.

- `WasmInstance.fuelUsed` says "the last [step]" (W/abi.dart:558-560), but `WasmRenderNode.fuelUsed` reports a frame's call with it (W/render.dart:175-176).
- `time() -> f32` is seconds since the renderer began (W/abi.dart:439-441). After a day of uptime its step is about 8 ms, half a frame, so a kiosk or twin animating from it jitters. A wrapped or delta time import can come in 1.x.

### N14. CONTRACTS lags the backend-compiler discovery. NOTE.

C:1003-1011 says no shipped path hands `runShaderBuild` a registry, and that pubspec discovery is "planned for rc.2". Discovery has shipped:
- `discoveredCompilers` (`backend_compilers.dart`:35-41) is used by SB:323;
- the `flutter3d_backend:` marker (`plugin_discovery.dart`:133-146) is read;
- the compiler runs as a process with `request.json out` (`material_compiler_process.dart`:18-38).

The marker's three keys and the process protocol are contracts an outside backend writes against, and C names neither.

Fix: replace C:1003-1011 with the marker and the protocol, plus the reserved sections of B3.

### N15. The HLSL lint covers the engine's stages only. RC2.

`tool/hlsl_lint.dart` runs `requiredShaders` and `flutter3d.compute.json` through SPIR-V, naga's HLSL and DXC (its :1-25; `tool/ci.sh`:242). It does not run material-language output (the v1–v3 fixtures, the corpus materials) or kernel-language kernels (WGSL → naga → HLSL).

These are what a future `d3d12` writer will mostly compile.

Fix: add the read-as-before record's materials and `PrefixSum` from the kernel language to the lint. Files: `flutter3d_shaders/tool/hlsl_lint.dart`.

### N16. The site still has no list of reserved names. NOTE.

`site/content/reference/material-language.md` (273 lines) documents the injection points (:97-110) but neither lists nor links the vocabulary file. An author learns that `filter` is taken from the refusal.

Fix: one paragraph linking `api/material_language.vocabulary`.

## 3. What the rules claim and cannot see, now

| Rule | Claims | Cannot see |
|---|---|---|
| `the shader ABI only grows` | Every base line stays; shape has varyings, sampler kinds, formats | Defines (N5), header function names (F10) |
| `a language's vocabulary grows only with its version` | Base lines stay; new lines carry a newer version | Signatures (N8); words the material parser dispatches on without the table (N9); growth inside a version a published prerelease already read, while the base is the working tree's (N1) |
| `the ABI and vocabulary bases are the tag's` | A tag-recorded base matches that tag | The tag it names is already taken (N6) |
| `every kernel-language word says the version it arrived in` | Parser dispatch ⊆ table, versions in range | Fine as it is |
| `every versioned format has a fixture for each version it reads` | `.f3dmat` v1–v3 | Kernel language, still exempted (F18) |

## 4. Additive later or a break now

| Item | Tag |
|---|---|
| N1 `f3dmat 3` grown after a published read | BLOCKER |
| N2 render module memory exported and bounded, at decode | BLOCKER |
| N3 `d3d12` and the engine sections refused to outside compilers | BLOCKER |
| N4 one injective naming scheme for generated material code | BLOCKER |
| F10 header identifier shape and frozen list | RC2 (before the first minor adding a header function) |
| F13 ABI marker in plugin bundles | RC2 |
| F16 step-module fixture from an outside toolchain, toolchain guide | RC2 |
| F18 kernel fixtures v1, v2 | RC2 |
| F20 exponents, comparisons, builtins | RC2 |
| F2 residue: `KernelBinding.atomic` | RC2 |
| N7 non-identifier namespaces refused at shader naming | RC2 |
| N8 signatures in the vocabularies | RC2 |
| N9 material word detector | RC2 |
| N10 block comments in `_blockEnd` | RC2 |
| N15 HLSL lint over language output | RC2 |
| N5 defines table and its rule | NOTE (doc now), RC2 (rule) |
| N6 base recorded from `nextPublication`'s tag | NOTE |
| N11 ambiguous pre-dot model words | NOTE |
| N12 browser runtime unmetered, said in C | NOTE |
| N13 `fuelUsed` doc, f32 `time()` | NOTE |
| N14 CONTRACTS on compiler discovery and its protocol | NOTE |
| N16 site links the vocabulary | NOTE |
| F3 residue: `gfx-84n` in generated GLSL, `1.0-api-migrations.md` render ABI text | NOTE |
| F12 residue: `PackedStage` behind an untyped option | NOTE |
| F19 residue: kernel reasons as fragments | NOTE |

## 5. What is good

- **Each of audit 30's blockers was closed with a lock.** The `__` refusal sits in the id check and in `LightingModels.add`. Kernel words have a detector-backed rule. The ABI rule checks shape, not only lines.
- **The three languages now share one growth discipline that a machine checks.** Each has a vocabulary file, a base and a rule, and the Wasm minimum is a line in the file.
- **The render ABI landed as decided.** It has its own instance, kind by declaration, typed imports checked at decode, per-frame fuel, a pinned hash for remote modules, and a committed module built by an outside assembler.
- **The `.abi` is now the document a backend author needs.** Varyings with locations, sampler kinds and attribute formats are on one line each, and CONTRACTS says which fact each line freezes.
- **The compiler contract is testable.** The corpus runs on the null backend, and a backend from outside is discovered from its pubspec and run as a process, so the build never imports it.
