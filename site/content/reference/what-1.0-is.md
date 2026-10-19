---
description: What the 1.0 line promises, what it is made of, and why a project on 0.8 should move to it, with the one command that does most of the moving.
---

# What 1.0 is, and why migrate

1.0 is the release I mean to keep. Everything before it was allowed to change shape between minors, and did. From 1.0.0 on, a break waits for a major version, and the release candidates already keep that promise. If you have a project on 0.8, this page is the case for moving it, and the [migration guide](/reference/migrating-to-1.0/) is how.

## The candidates, then 1.0.0

- **`1.0.0-rc.1`** went to pub.dev on 2026-10-14 with 45 of the 61 packages. The other 16 missed it, the build tool among them, so that upload is not something to start from.
- **`1.0.0-rc.2`** is the finished candidate: all 61 packages, reliability and the shape of the API. Everything you can write against it is the 1.0 contract.
- **The next candidate** is breadth on top of that contract: the viewer widget, text and sprites, video on a surface, the model hub's client that downloads and caches models, more lighting models, terrain, WebXR. All of it adds to rc.2 and changes nothing in it. The hub's contract (the `<uuid>@<n>` reference, its refusals, the cache policy and the server protocol) is already published in `flutter3d_hub`, and the client fills it in.
- **1.0.0** comes after that candidate, never straight after rc.2. Between candidates a break is still allowed, with its migration. At 1.0.0 the contract freezes.

Until 1.0.0 is out, pub.dev's default version is 0.8.x, so ask for the candidate by name: `^1.0.0-rc.2`. That constraint admits 1.0.0 when it follows.

## Strict semver, checked rather than promised

Every public name of every published package is in a committed snapshot under the package's `api/`, and CI compares the tree with it on every push. A name that changes without a major version fails the build. There is no "experimental" corner of the API that the promise leaves out: what is public is covered.

The command line is held the same way. `flutter3d help --surface` prints every subcommand, flag and `--json` key, `api/flutter3d_build.cli` commits that list, and the structure check fails when the two differ. A CI script calling `flutter3d convert` compiles against nothing, so without the snapshot it would be the last to find out.

The published packages are at one version, `1.0.0-rc.2`, the platform plugins `pad_input` and `flutter3d_pointer_lock` included, and they move together at a minor or a major. A patch goes only to the package that needs it. After 1.0.0 you may see `flutter3d_impeller` at 1.0.1 next to the rest at 1.0.0, and every `^1.0.0` reaches it. [SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md) has the version policy in full, and which platforms each backend is supported on.

## Four backends behind one HAL

The renderer is written against `flutter3d_hardware`, a hardware abstraction layer that names no graphics API, and four packages implement it: Impeller through Flutter GPU on a device, WebGPU and WebGL2 in a browser, and a software rasteriser in plain Dart. `flutter3d_app` picks one at run time and falls back down the list, with a banner when it does, so an application names none of them.

`flutter3d_conformance` is the suite each backend passes, and the golden scenes are drawn on all four and held to reference images. The software rasteriser is the one I trust most for that, because it shares no driver, shading language or command buffer with the others. It is also why a widget test of your scene can draw a frame with no GPU at all. The [cookbook](https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook) builds every recipe that way in CI.

## A run that happens the same way twice

The simulation steps at a fixed rate, in ordered phases, on arithmetic chosen to round the same way on every machine. A run is its inputs on a tape, and the tape replays it: the same steps, the same world digest at every checkpoint. So a bug report can be a tape that a test reproduces, rollback netcode has something to roll back to, and a server can check a student's laboratory run by replaying it.

The C physics core is held to the same standard across compilers and targets. On the two recorded tapes, dart2js and dart2wasm agree with the native library on every one of the 22 digests; Android, iOS, Linux and MSVC are still to be measured, and until they are I am not claiming more than that. A laboratory that wants accuracy over replay picks the `accurate` profile, which says so in its capabilities. A game, and anything a server verifies, stays on the deterministic one.

## An agent works on the same documents you do

The level editor and the model editor are MCP servers as well as applications, plain Dart over stdio. An agent's edits go through the same commands as a person's and land in the same undo history, and the model editor's `view.render` tool hands the agent a picture of what it did. Every package also ships agent skills (what its API is for, and the mistakes it has already paid for), which `dart run skills@ get` installs into your project. The [home page](/#an-agent-in-two-minutes) has the configuration.

## Moving takes one command

```bash
dart pub global activate flutter3d_build 1.0.0-rc.2
dart pub global activate flutter3d_lints 1.0.0-rc.2
dart pub global run flutter3d_build:migrate --dry-run .
```

`migrate` moves your constraints to the candidate, runs `dart fix` with the fix data every package ships, and applies the rewrites that need the resolved code. Between 0.8 and this candidate the API changed in 2880 places, and 354 of them need a decision from you; each of those gets a TODO with a link to its entry in the [migration guide](/reference/migrating-to-1.0/), which counts them from the same table the tools read. A project on the October `1.0.0-rc.1` upload moves the same way. Your levels, effects and recordings keep working without a step of their own, because 1.0 reads every older version of each format.

## Why now rather than at 1.0.0

Because rc.2 is the contract. What you migrate to today is what 1.0.0 will be, apart from additions, and a problem you hit now is one I can still fix before it freezes. After 1.0.0, a fix that needs a break waits for 2.0.

- [Migrating from 0.8](/reference/migrating-to-1.0/): every change, and how each is carried out
- [Quickstart](/quickstart/): a new project on the candidate
- [What changed, by release](/changelog/)
