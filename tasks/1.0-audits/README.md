# The audits behind the readiness review

The full notes of the read-only audits that `1.0-readiness-review.md`
and `1.0-product-review.md` condense, as the agents handed them back on
2026-10-09. They describe the
working tree of that day: paths and line numbers are as they were then,
and nothing here is a decision. The decisions are in the review's §6 and
the order of work in `1.0-rc1-plan.md`.

They are kept so that the waves can start from the line-level findings
without auditing again, and so that a later reader can see what was
measured against what.

| File | What it covers | Review section |
|---|---|---|
| `01-plans-vs-tree.md` | Every item of the 1.0 plans against the tree | §2 (throughout), §1 |
| `02-documents.md` | README, ARCHITECTURE, ROADMAP, SUPPORT, SECURITY, CONTRACTS, the site, the CHANGELOGs | §2.8 |
| `03-public-api.md` | The public surface under semver: records, sealed sets, modifiers, naming | §2.4 |
| `04-physical-constants.md` | Hardcoded physics and the materials catalog | §2.6 |
| `05-boundaries.md` | Package layers, re-exports, dependencies, globals | §2.5 |
| `06-renderer.md` | Reversed depth, the physical camera, pacing, TAA, origin shift, resources | §2.1 |
| `07-simulation-formats-tools.md` | Determinism, snapshots, replays, codecs, `.f3d`, convert, migration, network, audio | §2.1, §2.2 |
| `08-tests-ci-publish.md` | The fast suites, CI coverage, goldens and tapes, `pub publish` | §2.3 |
| `09-engine-concerns.md` | Hot path, precision, threads, memory, shaders, platforms, security, crutches | §2.7, §2.2 |
| `10-pipeline-extensibility.md` | What a plugin can reach at every stage of the frame | §2.9 |
| `11-hal-outside-backends.md` | Writing a backend outside the repository | §2.10 |
| `12-engine-patterns.md` | Public API patterns and regrets of twelve other engines | §2.11 |
| `13-surface-inventory.md` | flutter3d's surface along the comparison axes | §2.11 |
| `14-feature-inventory.md` | Every feature, area by area, with status | §2.12 |
| `15-application-requirements.md` | What stable engines ship and what applications ask for | §2.12 |
| `16-reader-beginner.md` | The surface read by a Flutter developer new to 3D | §6, before decision 50 |
| `17-reader-veteran.md` | The surface read by a senior engine programmer | §6, before decision 50 |
| `18-flutter-scene.md` | Against flutter_scene 0.24.3 | §2.13 |
| `19-post-processing-parity.md` | The post stack, effect by effect, against flutter_scene 0.24.3 | §2.13 |

The five below fed `1.0-product-review.md`, the product review of the
target state, the same evening.

| File | What it covers | Product review section |
|---|---|---|
| `20-audiences.md` | The offer for games, twins and laboratories, and the conflicts between them | §2, §6 |
| `21-adoption.md` | The first hour, the manual steps, the documentation plan, versions, migration, the editor | §3 |
| `22-release-definition.md` | What the 1.0 label promises, the gates, the schedule, the freeze risk, platforms, legal | §4, §8.1 |
| `23-twins-labs.md` | What a twin pilot and a school pilot need against the target state; the catalog | §2, §8.2 |
| `24-ecosystem-ops.md` | Publishing, CI, community, the site, MCP, comparison claims, the launch | §5, §8.3 |

The four below rechecked the tree at `9f4312f64` on 2026-10-15, after
waves 0–4.1; the review's decisions 63–126 answer them and wave 4.3 of
the plan carries the work. They are in English.

| File | What it covers |
|---|---|
| `25-public-api-recheck.md` | The API principles and decisions against the tree; Effective Dart; naming across packages |
| `26-hal-surface.md` | The HAL contract mapped, coverage across five backends, additive-or-break against WebGPU, WebGL2 and flutter_gpu |
| `27-hal-compute.md` | The compute contract, backend × feature, placement and determinism, the kernel language |
| `28-extension-api.md` | Every decided hook, eight developer journeys, plugin lifecycle and isolation |

The four below rechecked the contracts outside Dart signatures at
`da3b09a6e` on 2026-10-15, the same day; they are in English and wait for
Dmitrii's answers.

| File | What it covers |
|---|---|
| `29-formats-wire.md` | `.f3d`, `f3d.pipeline`, the project format, saves, replays, the network wire, native ABIs, platform channels |
| `30-languages-shader-abi.md` | The material and kernel languages, the shader ABI, the Wasm ABI |
| `31-tooling-surfaces.md` | The command line, MCP tool surfaces, build configuration, lints, conformance and goldens for third parties, templates |
| `32-domain-api-coherence.md` | Whether the domain packages speak one vocabulary and keep the units contract |

The one below models 32 non-game applications against the tree at
`6b3c7a2ec` (4.3Z) on 2026-10-20, before 1.0.0-rc.2; it is in English and
its seam list waits for Dmitrii's answers.

| File | What it covers |
|---|---|
| `45-applications.md` | 32 applications in commerce, science, data and education, and media and devices: needs walked through the API, the seams before rc.2, recommendations by surface, bugs, extension packages, changes to the rc.3 plan |

The four below are rc.3's additive recheck (step 4.7), read-only against
R3 at `16c1a28ef` on 2026-10-25 and compared with `v1.0.0-rc.2`. Each ends
with what integration (4.7Z) resolved and what it left open.

| File | What it covers |
|---|---|
| `46-applications.md` | The application API of 4.4A–D, 4.4J1–J2 and wave 4.5, and audit 45's 32 applications walked again |
| `47-hal.md` | The HAL and the backends after 4.4E and 5W |
| `48-extensions.md` | The extension API after 4.4F–I, 5K and 5L |
| `49-features.md` | The feature audit's candidates as landed, and the formats' new optional fields |
| `52-recheck-after-fixes.md` | The rc.3 public surface after the 4.7 fixes and the commits since, against rc.2 (8 blockers) |

The one below is K14's first step, read against R4 at `9e6d8e829` on
2026-12-09, before 1.0.0-rc.4; its plan waits for Dmitrii's approval.

| File | What it covers |
|---|---|
| `55-without-flutter-inventory.md` | The 26 packages that resolve Flutter: their Flutter types in `.api`, their imports, adapter or leak; the line as one list; the plan to split `flutter3d_app`, `flutter3d_game`, the kit and the genres; value types to replace `dart:ui` |

The notes before 25 are in Russian, as the agents wrote them. Where a note names a
scratchpad path, that scratchpad belonged to the session and is gone.
