# The Windows session

One sitting on a Windows machine with a real GPU, written down before it
happens so that the report answers the questions SUPPORT asks and not the
ones that occur to me on the day. Until it is done, every Windows cell in
[SUPPORT.md](../SUPPORT.md#platforms-and-backends) is Best effort or To
verify, and none of them moves without a filled-in report below.

What CI already covers on Windows, so the session does not repeat it: the
five games and the editor build in debug (`desktop` job in
`.github/workflows/ci.yml`), the native physics core is tested under MSVC
(`physics-native-windows`), the racing and shooter tapes are held to the
Mac's digests on that build (`tape_parity.yml`), and the wgpu sidecar's
compute and sharing checks run on WARP (`wgpu-warp`). What CI cannot do is
open a window on a GPU, play, and look, and that is what this session is
for.

## Before the day

**Install:**

- Flutter **3.47.9**, stable. It is the version every workflow pins
  (`flutter-version: '3.47.9'`); a different one makes the report about
  another Flutter. 3.47.1 is the least a release build with Flutter GPU
  needs on Windows (flutter/flutter#190684).
- Visual Studio with the "Desktop development with C++" workload. Flutter's
  Windows build needs it, and so do the native assets hooks, which build the
  physics core with MSVC.
- Git for Windows. Its Bash runs the repository's `.sh` scripts.
- Chrome, current stable, with hardware acceleration on.
- The GPU vendor's current driver. Write down its version before starting
  rather than after updating it halfway through.

**Check out and build once**, the same steps the `desktop` job runs:

```bash
git clone https://github.com/pleiondev/flutter3d && cd flutter3d
git checkout <the tag or commit under test>
flutter pub get
flutter precache --windows
(cd packages/flutter3d_impeller && dart run bin/build_shader_bundle.dart)
flutter doctor -v > doctor.txt
```

`doctor.txt` goes with the report. It names the Visual Studio, the Windows
build and the Chrome that were actually used.

## Native: Impeller on Windows

Flutter 3.47 made Impeller the default renderer on Windows, with Vulkan
where the machine has a usable one and OpenGL ES through ANGLE on Direct3D 11
where it has not (SUPPORT has the two pull requests). Which of the two a
machine takes is Flutter's decision, and flutter3d cannot see it: the engine
asks Flutter GPU for a device and gets one, whatever is underneath.

So the session finds out from the outside:

1. **Does Flutter GPU start at all?** On Linux the embedder keeps it off
   unless the engine is given `--enable-flutter-gpu`, and the Windows runners
   in `apps/*/windows/runner/` pass no engine switch. If Windows behaves like
   Linux, every game opens on the software rasteriser and says so in a banner
   ("Drawing with …: the GPU backend would not start, so this is slower
   than it should be"). That banner is the first thing to look for and the
   first line of the report.
2. **If it does not start**, try again with the switches the Linux harness
   uses (`packages/flutter3d_impeller/tool/conformance.sh`), from Git Bash:

   ```bash
   export FLUTTER_ENGINE_SWITCHES=2
   export FLUTTER_ENGINE_SWITCH_1=enable-impeller
   export FLUTTER_ENGINE_SWITCH_2=enable-flutter-gpu
   ```

   I have not seen a Windows debug build read these, so write down whether
   the banner went away. If it did, the runners need the switch, the way
   Linux's do, and that is a fix for the repository rather than a note.
3. **Which API Impeller took.** Copy the lines `flutter run -v` prints about
   Impeller and the renderer at start-up into the report as they are. If they
   name neither Vulkan nor OpenGL ES, write that down too; on a machine with
   a Vulkan driver installed, a second run with Vulkan unavailable is what
   would show the ANGLE path, and that is worth doing only if there is time.

**The conformance suite through Impeller.** `conformance.sh` drives the
engine's example on `macos` or `linux` only, so on Windows run the example by
hand and read the list on screen:

```bash
cd packages/flutter3d/example && ./tool/build_shaders.sh
flutter run -d windows -t lib/conformance_main.dart --dart-define=stay=true
```

That is the command `conformance.sh` runs with `-d macos`, and
`--dart-define=stay=true` keeps the list up.

Write down passed, failed and declined as the screen counts them, and the
name of every failure. On a Mac the same list is 46 passed, 0 failed and 11
declined, so anything else is the interesting part.

## Native: the games

The three the release proof is measured on, first, then the rest CI builds:

| Order | App | Why |
|---|---|---|
| 1 | `apps/flutter3d_demo_dungeon` | the shooter: pointer lock, mouse look, audio |
| 2 | `apps/flutter3d_demo_platformer` | the game played on the A55 |
| 3 | `apps/flutter3d_demo_racing` | the third game the pacing runs measure |
| 4 | `apps/flutter3d_demo_arcade` | built by CI, never opened on Windows |
| 5 | `apps/flutter3d_demo_strategy` | built by CI, never opened on Windows |
| 6 | `apps/flutter3d_editor` | open a level, open a run (`site/assets/samples/*.f3drun`) |

`apps/flutter3d_demo_hollow` and `apps/flutter3d_demo_reef` have Windows
runners too, but CI does not build them. Leave them for the end.

Each one in profile, with the frame log on:

```bash
cd apps/flutter3d_demo_dungeon
flutter run -d windows --profile --dart-define=FLUTTER3D_TIMINGS=true
```

`FrameTimingLog` prints, every 120 frames, the mean and worst of the build
half and the raster half. Copy two or three of those lines from the middle
of play rather than the first ones, which include loading.

Five minutes per game is enough. I would rather have six short reports than
two long ones and four blanks. Per game, check:

- it starts, and on which backend (the banner, or its absence);
- keyboard and mouse: walking, looking, and in the dungeon the captured
  pointer (`flutter3d_pointer_lock`), including that Escape gives it back;
- a gamepad, if there is one. `pad_input`'s XInput, Raw Input and GDK sides
  are compiled by CI and have never had a controller in front of them;
- sound plays, and stops when the window loses focus if the game does that
  on the Mac;
- resizing the window, and full screen if the game has it;
- anything that looks different from the Mac: a screenshot of it, with the
  same view on the Mac beside it if possible.

## Chrome: both browser backends

A browser build tries WebGPU first and falls back to WebGL2. The switch is a
compile-time define (`FLUTTER3D_WEBGPU` in
`packages/flutter3d_app/lib/src/backend_web.dart`), so each backend is its
own run:

```bash
cd apps/flutter3d_demo_dungeon
flutter run -d chrome --profile                                   # WebGPU (Dawn on Direct3D 12)
flutter run -d chrome --profile --dart-define=FLUTTER3D_WEBGPU=false  # WebGL2 (ANGLE on Direct3D 11)
```

On the WebGPU run, a browser that hands out no adapter falls back to WebGL2
quietly, so check which one drew: the view's console says why a backend
refused before the next was tried (lines starting `flutter3d_app:`), and
`chrome://gpu` says whether WebGPU is enabled at all. Save `chrome://gpu` as a page with the report.

The dungeon, the platformer and the racing game, once per backend. Then the
two suites:

```bash
(cd packages/flutter3d_webgl && flutter test --platform chrome test/conformance_test.dart)
(cd packages/flutter3d_webgpu && flutter test --platform chrome test/conformance_test.dart)
```

CI's headless Chrome gets no WebGPU adapter, so its WebGPU suite declines
rather than draws. Whether the one here does depends on the machine, so
write down "declined: no adapter" if that is what it says. I count that as
an answer about the machine and not as a failed check.

## The report

Copy this block into a new file `doc/windows/<date>.md` and fill it in as
you go. Blank means not checked; "no" means checked and it did not work.

```markdown
# Windows session, ____-__-__

Commit: ________
Played by: ________

## Machine
- Windows edition and build: ________
- CPU: ________
- GPU: ________ (driver ________)
- Second GPU, if any, and which one Windows gave the app: ________
- Flutter: 3.47.9 (`flutter --version`: ________)
- Visual Studio: ________
- Chrome: ________  `chrome://gpu` saved: yes / no

## Impeller
- Flutter GPU starts without engine switches: yes / no
- With FLUTTER_ENGINE_SWITCHES set: yes / no / not tried
- What `flutter run -v` says about the renderer: ________
- API taken: Vulkan / OpenGL ES (ANGLE) / could not tell
- Conformance (example app): ___ passed, ___ failed, ___ declined
- Failures by name: ________

## Native games
| App | Starts | Backend | Build mean / worst ms | Raster mean / worst ms | Keys + mouse | Pointer lock | Pad | Sound | Resize | Notes |
|---|---|---|---|---|---|---|---|---|---|---|
| dungeon | | | | | | | | | | |
| platformer | | | | | | | | | | |
| racing | | | | | | | | | | |
| arcade | | | | | | | | | | |
| strategy | | | | | | | | | | |
| editor | | | | | | | | | | |

## Chrome
| App | WebGPU: drew / fell back | Notes | WebGL2: drew | Notes |
|---|---|---|---|---|
| dungeon | | | | |
| platformer | | | | |
| racing | | | | |

- WebGL2 conformance: ___ passed, ___ failed, ___ declined
- WebGPU conformance: ___ passed, ___ failed, ___ declined (or: no adapter)

## Screenshots
- ________

## What changes in SUPPORT
- Windows, Impeller (Vulkan): Best effort → ________
- Windows, Impeller (OpenGL ES): Best effort → ________
- Chrome on Windows, WebGL2: To verify → ________
- Chrome on Windows, WebGPU: To verify → ________
- Issues opened: ________
```

The last section is the point of the exercise. A cell moves to Supported
only on a game that was played on that path and drew right; a cell nobody
reached stays where it is, with a sentence in SUPPORT saying why. The
report is committed with the SUPPORT change it justifies.
