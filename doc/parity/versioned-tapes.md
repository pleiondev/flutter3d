# The versioned tapes across platforms

Every simulation change of 1.0.0-rc.3 came in behind a setting of its own,
with its own `SimulationVersion` and a tape recorded under it, while every
older tape replays byte for byte. [c-core.md](c-core.md) holds the racing
and shooter tapes to the same bits on every target; this holds the five
tapes recorded since to the same question: the world's digest every 100
steps and at each tape's last step, bitwise equal on every column.

## What is played

`packages/flutter3d_physics_native/tool/tape_parity/versioned/`, one Flutter
test a tape, run from the tape's application:

| Tape | Recorded under | Played through | Physics |
|---|---|---|---|
| `racing_rapier` (`apps/flutter3d_demo_racing/test/tapes/racing_rapier.f3drun`, 600 steps) | `racingOnRapierSimulationVersion` | `stage()` on the ring circuit, the driver read as `main.dart` reads it | Rapier: natively the library its hook builds, in a browser the crate compiled to WebAssembly |
| `hold_the_ridge` (`apps/flutter3d_demo_strategy/test/tapes/hold_the_ridge.match.f3drun`, 4 768 steps) | `strategyObjectivesSimulationVersion` | `openMatch(objectives: true)` and its map world, the order tape replayed | the core |
| `drawbridges` (`apps/flutter3d_demo_arcade/test/tapes/drawbridges.f3drun`, 600 steps) | the arcade's genre version 2 | `ArcadeGame(withDrawbridges: true)` on the software rasteriser, `replayArcadeRun` | the core |
| `dive` (`apps/flutter3d_demo_reef/test/tapes/dive.f3drun`, 240 steps) | `reefSimulation` | `ReefApp` on the software rasteriser, the loop's replay | the core |
| `valley` (`apps/flutter3d_demo_hollow/test/tapes/valley.f3drun`, 240 steps) | `hollowSimulation` | `HollowApp` on the software rasteriser, the loop's replay | the core |

Each harness also holds its tape to the checkpoints it was recorded with,
so a column that agrees with this table is also a column that replays the
tape. The digest is `StateDigest` of the run's whole save, as a checkpoint
holds it.

## The table

`tool/digest_platforms.sh versioned vm js dart2wasm`, run from
`packages/flutter3d_physics_native` on 2026-10-29 on top of `8942418fc`.
The reference column is this Mac's VM (the core as its hook builds it with
Apple clang, Rapier as cargo builds it); "=" agrees with it. `js` is Chrome
with the game compiled by the development compiler, which is what
`flutter test --platform chrome` compiles with: the numbers of dart2js,
every `int` a double, from another compiler. The Linux and MSVC columns are
the `tapes` jobs' (`.github/workflows/tape_parity.yml`, `.refchain/ci.yml`).

| Tape, step | macOS ARM64 | clang/x64 Linux | MSVC/x64 | js | dart2wasm |
|---|---|---|---|---|---|
| racing_rapier, start | `dcb02509` | to measure | to measure | = | = |
| racing_rapier, 100 | `7b7648e6` | to measure | to measure | = | = |
| racing_rapier, 200 | `138892b0` | to measure | to measure | = | = |
| racing_rapier, 300 | `cc446d5d` | to measure | to measure | = | = |
| racing_rapier, 400 | `6a9009ca` | to measure | to measure | = | = |
| racing_rapier, 500 | `91f8f08d` | to measure | to measure | = | = |
| racing_rapier, 600 | `c7cc665b` | to measure | to measure | = | = |
| drawbridges, start | `3ee0cc0d` | to measure | to measure | = | = |
| drawbridges, 100 | `dae222fc` | to measure | to measure | = | = |
| drawbridges, 200 | `4ece75f9` | to measure | to measure | = | = |
| drawbridges, 300 | `2feffa52` | to measure | to measure | = | = |
| drawbridges, 400 | `48dd4909` | to measure | to measure | = | = |
| drawbridges, 500 | `9cdd6e85` | to measure | to measure | = | = |
| drawbridges, 600 | `1fbbbca0` | to measure | to measure | = | = |
| dive, start | `0cafe796` | to measure | to measure | = | = |
| dive, 100 | `b89f3f73` | to measure | to measure | = | = |
| dive, 200 | `c23c3626` | to measure | to measure | = | = |
| dive, 240 | `884a1eb5` | to measure | to measure | = | = |
| valley, start | `e99c73a1` | to measure | to measure | = | = |
| valley, 100 | `4a815a7a` | to measure | to measure | = | = |
| valley, 200 | `becb527f` | to measure | to measure | = | = |
| valley, 240 | `bf866a46` | to measure | to measure | = | = |
| hold_the_ridge, start | `0f6b292e` | to measure | to measure | = | = |
| hold_the_ridge, 100 | `9182664b` | to measure | to measure | = | = |
| hold_the_ridge, 200 | `7f57dae5` | to measure | to measure | = | = |
| hold_the_ridge, 300 | `daec30cc` | to measure | to measure | = | = |
| hold_the_ridge, 400 | `671afb9f` | to measure | to measure | = | = |
| hold_the_ridge, 500 | `3257b354` | to measure | to measure | = | = |
| hold_the_ridge, 600 | `96d225b0` | to measure | to measure | = | = |
| hold_the_ridge, 700 | `e5d2719b` | to measure | to measure | = | = |
| hold_the_ridge, 800 | `23bebcf2` | to measure | to measure | = | = |
| hold_the_ridge, 900 | `6714aad8` | to measure | to measure | = | = |
| hold_the_ridge, 1000 | `49eb15cf` | to measure | to measure | = | = |
| hold_the_ridge, 1100 | `3190956f` | to measure | to measure | = | = |
| hold_the_ridge, 1200 | `c0ffd2ef` | to measure | to measure | = | = |
| hold_the_ridge, 1300 | `e70aef18` | to measure | to measure | = | = |
| hold_the_ridge, 1400 | `12e26e05` | to measure | to measure | = | = |
| hold_the_ridge, 1500 | `83b3ca61` | to measure | to measure | = | = |
| hold_the_ridge, 1600 | `5219c508` | to measure | to measure | = | = |
| hold_the_ridge, 1700 | `c82a4a06` | to measure | to measure | = | = |
| hold_the_ridge, 1800 | `8e82f831` | to measure | to measure | = | = |
| hold_the_ridge, 1900 | `c402e0bd` | to measure | to measure | = | = |
| hold_the_ridge, 2000 | `7a793c59` | to measure | to measure | = | = |
| hold_the_ridge, 2100 | `c9fc87df` | to measure | to measure | = | = |
| hold_the_ridge, 2200 | `53d8986e` | to measure | to measure | = | = |
| hold_the_ridge, 2300 | `c90369a7` | to measure | to measure | = | = |
| hold_the_ridge, 2400 | `6c2b3e15` | to measure | to measure | = | = |
| hold_the_ridge, 2500 | `b86bf35b` | to measure | to measure | = | = |
| hold_the_ridge, 2600 | `07238d60` | to measure | to measure | = | = |
| hold_the_ridge, 2700 | `b2b1bafe` | to measure | to measure | = | = |
| hold_the_ridge, 2800 | `585fe741` | to measure | to measure | = | = |
| hold_the_ridge, 2900 | `7840386e` | to measure | to measure | = | = |
| hold_the_ridge, 3000 | `dfe0319c` | to measure | to measure | = | = |
| hold_the_ridge, 3100 | `750f30e7` | to measure | to measure | = | = |
| hold_the_ridge, 3200 | `c4fd96c1` | to measure | to measure | = | = |
| hold_the_ridge, 3300 | `f1f2359c` | to measure | to measure | = | = |
| hold_the_ridge, 3400 | `2ee36e05` | to measure | to measure | = | = |
| hold_the_ridge, 3500 | `f8e70303` | to measure | to measure | = | = |
| hold_the_ridge, 3600 | `024f0707` | to measure | to measure | = | = |
| hold_the_ridge, 3700 | `c293831f` | to measure | to measure | = | = |
| hold_the_ridge, 3800 | `e53f7a43` | to measure | to measure | = | = |
| hold_the_ridge, 3900 | `bf27c536` | to measure | to measure | = | = |
| hold_the_ridge, 4000 | `825e336c` | to measure | to measure | = | = |
| hold_the_ridge, 4100 | `4ad2711f` | to measure | to measure | = | = |
| hold_the_ridge, 4200 | `12b537d4` | to measure | to measure | = | = |
| hold_the_ridge, 4300 | `f0e9830e` | to measure | to measure | = | = |
| hold_the_ridge, 4400 | `5cbe0502` | to measure | to measure | = | = |
| hold_the_ridge, 4500 | `1784f75d` | to measure | to measure | = | = |
| hold_the_ridge, 4600 | `d70552d5` | to measure | to measure | = | = |
| hold_the_ridge, 4700 | `634ed084` | to measure | to measure | = | = |
| hold_the_ridge, 4768 | `54ae2f47` | to measure | to measure | = | = |

The ridge rows were played again on 2026-10-29 on top of the lattice fix
below: all 49 equal on the VM, in JavaScript and under dart2wasm. The dive
and valley rows were played on 2026-10-29 on top of `c6b7166cf` with
`F3D_VERSIONED_TAPES="dive valley"`, once the harness answered the asset
bundle (below): all 8 equal on the three columns.

## What differed

**The ridge match in JavaScript, from before its first step.** Its start
digest was `497c2ad5` against the VM's `0f6b292e`, and every digest after.
Split field by field, the whole save agreed except the map world's
component, and that because the trees stood elsewhere: their positions come
from `latticeHash` (`apps/flutter3d_demo_strategy/lib/src/ground_paint.dart`),
whose second multiply, `(h ^ (h >> 13)) * 1274126177`, wants 62 bits.
Under JavaScript an `int` is a double that keeps 53, so the low 32 bits it
kept were other bits. The class is the crypt's `seedOf` in c-core.md. The
multiply is now done in sixteen-bit halves, every product under 2^53, which
gives the VM's own answer, so no VM digest moves and no tape is recorded
again. The valley's and the reef's ground (`terrain.dart` in each) roll by
the same hash and had the same multiply; they are fixed the same way.

**The dive and the valley did not open in a browser test.** No digest
differed: the applications never reached `onRun`, so there was none to
compare. First the runner served no asset bundle, so their textures and
models were not there; the script now puts the bundle the VM's run built
beside the harness for the browser targets. Then the view threw "no
presenter added for CpuDevice" on its first frame: the web registry had
presenters for WebGL2 and WebGPU only, and it now presents a software
device too. Then laying the reef waited for ever on its first
`rootBundle.load`, raising nothing. A browser widget test answers no
platform message at all (the web engine's test environment drops them
unanswered), and `rootBundle` asks for an asset on `flutter/assets`; on the
VM the test binding answers that channel from the built bundle, in a browser
nothing does. The harness now answers it from the staged bundle
(`serveStagedAssets` in `staged_web.dart`). Last, with the run played, the
test failed for pending timers: the test page carries no `init_soloud.js`,
so opening the speakers polls for flutter_soloud's module and retries for
some 105 s of the test's clock before the application plays on silent, and
the harness now runs the clock that far once the run is over. The speakers
open after the run is handed over and are never stepped, so none of this
reaches a digest. With those, all eight rows agree with the VM in
JavaScript and under dart2wasm.
