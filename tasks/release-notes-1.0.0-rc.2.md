<!--
Release notes for `v1.0.0-rc.2` (draft).

The text of the GitHub Release for the tag `v1.0.0-rc.2`, for Dmitrii to
publish with `gh release edit v1.0.0-rc.2 --notes-file` (see
`tasks/1.0-publish.md`). This comment is for us and GitHub does not show it; the
rest of the file is the release. Facts come from the tree and the package
CHANGELOGs as of 2026-10-19 (`4.3Z`). A line marked **(fill)** waits for a
number that only exists on the day: a proof on hardware, a count at the
tag. The counts of the migration tables are the ones the migration guide
prints, and the structure rule holds the guide to them; read them off the
guide again at the tag.
-->

## flutter3d 1.0.0-rc.2

This is the release candidate of flutter3d 1.0, and the API I mean to keep.
From 1.0.0 on, a break waits for a major version, and the candidates
already hold to that. If you are on 0.8, this is the release to move to.
If you installed `1.0.0-rc.1` in October, there is a section for you
below.

All 61 packages are at `1.0.0-rc.2`, the two platform plugins (`pad_input`
and `flutter3d_pointer_lock`) included. pub.dev still shows 0.8.x as the
default for most of them until 1.0.0, so ask for the candidate by name:

```yaml
dependencies:
  flutter3d: ^1.0.0-rc.2
  flutter3d_app: ^1.0.0-rc.2
```

The same constraint admits 1.0.0 when it comes, so you will not have to
touch it again.

### Coming from 0.8

```bash
dart pub global activate flutter3d_build 1.0.0-rc.2
dart pub global activate flutter3d_lints 1.0.0-rc.2
dart pub global run flutter3d_build:migrate --dry-run .
```

`migrate` moves your constraints, runs `dart fix` with the fix data every
package ships, and then makes the rewrites that need resolved code. Between
0.8 and this release the API changed in 2880 places. 354 of them need a
decision from you, and each of those gets a TODO in your code with a link
to its entry in the
[migration guide](https://flutter3d.pleion.dev/reference/migrating-to-1.0/).
Another 383 are backend internals that no application called. Your levels,
effects and recordings from 0.8 open without a step of their own, because
1.0 reads every older version of each format.

### Coming from 1.0.0-rc.1 (October 14)

On 2026-10-14, 45 packages went to pub.dev as `1.0.0-rc.1`. The other 16
did not, and the build tool was one of them, so the `migrate` that upload
pointed at could not be installed. That upload went out before the
candidate was finished. This release is the finished candidate, it
has all 61 packages, and it breaks some of what that upload shipped.

The same `migrate` command carries a project from `1.0.0-rc.1` to here. The
table for that step has 785 entries. 46 are left to you, 166 need nothing
at all, and `dart fix` or `migrate` does the rest.

What changed since October 14:

- **Every public member is documented**, and an undocumented one now fails
  analysis.
- **Names say one thing.** A callback has one name across the packages. A
  listener is subscribed, its callbacks begin with `on`, and what it hands
  back is a `Registration` you cancel. A settings value is named
  `settings`, every registry adds the same way, and a name taken twice is
  the same refusal (`NameTakenException`) in all nine registries. A field
  of view, a ray cast and a half-size had two names each; they have one.
- **Time is a `Duration` wherever a setting holds one**: coyote time, a
  clip blend, the runner's timers, a shake. A clock steps or updates, and
  `advance` is gone. A structure rule keeps both.
- **Numbers carry their units.** A type that lives in a world takes the
  world's numbers, the water's sun is in lux and its glow in nits, and a
  saved pose turns as its body does (`BodyPose.orientation`).
- **Plugins reach further, and break less.** A Wasm module can drive a
  render step, and the sample draws on all four backends. A
  plugin's broken pass skips that pass and names the plugin, and the
  frame still draws. A frame graph that cannot compile is a
  `PluginException`. A plugin's vertex layouts are refused until something
  can bind one, rather than accepted and ignored.
- **The hardware layer answers to Direct3D 12** as well as Vulkan, Metal
  and WebGPU. A back face's stencil masks and an exact integer clear are
  features a device has or lacks, a shader error the device reports late
  reaches the app, and a bit-exact kernel computes `sin`, `cos` and `pow`
  one way on every backend.
- **Formats.** The material language is at version 4 (the standard model's
  injection points moved), and a version 3 material still reads. The
  network wire refuses protocol 3.0 by name. A project file keeps the
  sections it does not know and writes the safe-to-copy flag. `pad_input`
  and `flutter3d_pointer_lock` end with `close()`.
- **Liquids live in their world.** Spilt liquid lies down as a puddle, the
  air holds water, and a fluid's step goes where the hardware layer puts
  it. The river's water is stepped and its surface built on the GPU.
- **Testing a game.** Each edge of the engine ships its fake beside it, so
  a game is tested without mocking the simulation. The site has a page for
  it, [Testing a game](https://flutter3d.pleion.dev/reference/testing-a-game/).
- **Replays** name the physics they were recorded on and check the
  simulation they are played back on.
- **A cookbook.** Twenty tasks, one file each and none over forty lines,
  in [`examples/cookbook`](https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook).
  CI draws a frame of every recipe on the software rasteriser.

The full list is in each package's CHANGELOG, under `1.0.0-rc.2`.

### What 1.0 is

The short version. The [longer one](https://flutter3d.pleion.dev/reference/what-1.0-is/)
is on the site.

- **Semver, checked by CI.** Every public name is in a committed snapshot,
  and a change that breaks one without a major version fails the build.
  The command line is held the same way.
- **Four backends behind one hardware layer**: Impeller through Flutter
  GPU, WebGPU, WebGL2, and a software rasteriser in plain Dart. The app
  picks one at run time and falls back with a banner when it has to.
- **A run happens the same way twice.** A fixed step, ordered phases, and
  arithmetic chosen to round the same everywhere, so a run is a tape and
  the tape replays it. Bug reports, rollback netcode and laboratory runs a
  server checks are all built on that.
- **An agent edits what you edit.** The level editor and the model editor
  are MCP servers too, and every package ships agent skills.

### What is not proven yet

I would rather say this here than have someone find it.

- **Phones.** Frame pacing is measured on a Mac: 660 frames of the shooter
  tape, p99 12.25 ms, no frame over 50 ms (`doc/pacing/macos.md`). The A55
  and the iPhone 13 runs, and the two-hour soak: **(fill)**.
- **The C physics core across platforms.** dart2js and dart2wasm agree
  with the native library on all 22 digests of the two tapes
  (`doc/parity/c-core.md`). Android, iOS, Linux and MSVC: **(fill)**.
- **Windows.** CI builds the games and the editor and runs the native
  physics tests under MSVC. Nobody had played a game on Windows when I
  wrote this. The session that will is written down in
  `doc/windows-session.md`; its result: **(fill)**.
- **The nightly on the GPU runner**: **(fill: green nights in a row at the
  tag)**.
- **App sizes.** A web build of `flutter3d_app`'s example loads 1.78 MB
  with its shaders. APK and IPA: **(fill)**.

### What comes next

The next candidate adds to this contract and changes nothing in it: the
viewer widget, text and sprites, video on a surface, more lighting models,
terrain and WebXR, and the cookbook loading its models from the model hub.
1.0.0 follows it, once the hub's server is running.

Bugs and questions: **(fill: the issue tracker, Discussions and the chat
channel, once they exist)**.
