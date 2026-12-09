# 55. Without Flutter, step 1: inventory and the adapter line

K14, the first step of goal 1 of 1.0: everything but the adapters runs without
Flutter (decision 22 of 2026-12-07 and its clarification "everything except the
adapters"). Read-only against R4 at `9e6d8e829` on 2026-12-09, except for what
§6 says this step committed. Nothing in §3 has been started: the plan waits for
Dmitrii's approval, as the ticket asks.

How it was measured. Flutter types in `.api`: every line of
`packages/<p>/api/<p>.api` that names a type from `package:flutter` or
`dart:ui` (`super.key` counted as `Key`); the counts below are lines, not
occurrences. Imports: files of `lib/` with an `import`/`export` of
`package:flutter/`, `dart:ui`, `flutter_gpu`, `flame`, `flutter_soloud` or
`flutter_webrtc`. "Plain files": files of `lib/` whose whole import closure
(in the package and through the workspace) reaches no Flutter and no
Flutter-resolving sibling, i.e. what could move to a plain package as is.
Test files: files of `test/` importing Flutter or `flutter_test`.

## 1. Where the workspace stands

- 66 packages under `packages/` with a pubspec (`packages/gamepad/` holds only
  an `example/` and is no package).
- 26 resolve the Flutter SDK (`flutter: sdk` in their own pubspec; all of them
  at run time except `flutter3d_demo_content`, whose own `sdk: flutter` is
  `flutter_test` only and which reaches Flutter through the genres).
- 40 are plain Dart: the 33 of `flatDartPackages` and seven that resolved
  without Flutter but were on no list, so nothing held them to it:
  `flutter3d_conformance_render`, `flutter3d_elements`, `flutter3d_fields`,
  `flutter3d_hub`, `flutter3d_physics_rapier`, `flutter3d_viewer_kit`,
  `flutter3d_wgpu`. (The ticket's 39 was counted before `flutter3d_window`.)
  §6: all seven are in `flatDartPackages` now.

## 2. The 26 packages

Side: **A** adapter (Flutter is its point), **L** a leak (core by decision,
still resolves Flutter), **M** mixed (an adapter with a core half inside).

| Package | Side | Flutter lines in `.api` | Types in `.api` | `lib/` files importing Flutter | Plain files | Test files on Flutter | Essence or accident |
|---|---|---|---|---|---|---|---|
| `flutter3d` | A | 3 / 1188 | `Color` 2 (`ColorToLinear`, `LinearColor.toColor`), `AssetBundle` 1 (`assetUriResolver`) | 9 / 15 (foundation, services, `dart:ui`) | 1 | 244 | Essence: the thin shell mcp-03n left over `flutter3d_core` (`rootBundle`, the `dart:ui` image decoder, the `Color` bridge). Accident: `ModelAsset`, `bindMaterial`, `loadMaterial` live here only because they default to that decoder, and `flutter3d_game`, `flutter3d_game_kit` and `flame_flutter3d` name `ModelAsset` (fork F3) |
| `flutter3d_app` | M | 176 / 1784 | `Widget` 40, `Key` 36, `State` 23, `BuildContext` 17, `Offset` 14, `StatefulWidget` 13, `StatelessWidget` 6, `ValueListenable` 5, `VoidCallback` 5, `Color` 4, `Alignment` 4, `ui.Image` 4, `TargetPlatform` 4, `PointerDeviceKind` 3, `ChangeNotifier` 3, `Size` 2, `Rect` 1, `ValueNotifier` 1, `AssetBundle` 1, `Locale`/`LocalizationsDelegate` 2+2, `FocusNode`/`KeyEvent`/`KeyEventResult` 2+2+2, `BoxFit`/`FilterQuality` 2+2, `PointerEvent` 2, render-tree types 4 | 40 / 111 (widgets 19, foundation 18, scheduler 7, `dart:ui` 9, gestures 3, rendering 3, material 3, services 2) | 22 (+18 that reach only `flutter3d`, the shell) | 89 | Essence: `Flutter3dView`, `Scene3D` and the declarative widgets, widget surfaces and textures, the frame presenters, l10n, the AR button, `ModelViewer3D`. Accident: the level loader, hot swap (`ValueNotifier`, `ValueListenable`), storage and photo paths (`TargetPlatform`), diagnostics, the XR session, `Flutter3dEngine.hitTest(Offset, PointerDeviceKind)` and `.published`, `EnvironmentSource.asset(AssetBundle)`, `SemanticObject.bounds` (`Rect`), `semanticObjectsFor`/`ViewResolution.pixelRatioFor` (`Size`) |
| `flutter3d_game` | L | 20 / 2702 | `Color` 6, `Offset` 4, `ChangeNotifier` 2, `KeyEvent`/`KeyEventResult` 2+2, `ValueListenable` 1, `LogicalKeyboardKey` 1, `BuildContext` 1, `WidgetsBindingObserver`/`AppLifecycleState` 1+1, `MethodChannel` 1, `AssetBundle` 1 | 16 / 58 (foundation 5, services 5, widgets 5, `dart:ui` 3, gestures 1) | 19 | 55 | Essence: none; the package is the run, settings, input map and visuals. Accident: `ColorRole`/`ColorRoles`/`outlineColorOf` (`Color`), `DragLook`/`MouseCapture` (`Offset`), `GameSettingsController`/`CaptionLog` (`ChangeNotifier`), `DesktopInput`/`settingsKeys` (key events), `Autosave` (lifecycle observer), `Accommodations.of(BuildContext)`, `PlatformCloudSaves` (method channel), `loadLevelAsset(AssetBundle)`; depends on `flutter3d_app`, `pad_input`, `flutter3d_pointer_lock` |
| `flutter3d_game_kit` | L | 8 / 594 | `HapticFeedback` 8 (the private argument of `Haptic`'s four constants, listed twice) | 2 / 22 (`best_run.dart` foundation, `reaction.dart` services) | 14 | 3 | Accident: `Haptic` calls `HapticFeedback` directly; `ghost.dart` names the shell's `ModelAsset`; depends on `flutter3d_app` |
| `flutter3d_game_physics` | L | 0 / 468 | none | 0 / 17 | 11 | 4 | Accident: only through `flutter3d_game` and `flutter3d_game_kit` |
| `flutter3d_game_shooter` | L | 14 / 573 | `StatelessWidget`/`Widget`/`BuildContext` 3 each, `Key` 3, `Color` 5, `TextStyle` 2 | 1 / 36 (`hud.dart`) | 33 | 9 | Accident: `AmmoReadout`, `HealthBar`, `KeyPips`, `ShooterReadoutStyle`; the rest is simulation |
| `flutter3d_game_racing` | L | 9 / 526 | widget types 2 each, `Color` 2, `TextStyle` 2 | 1 / 30 (`hud.dart`) | 28 | 23 | Accident: `LapReadout`, `PositionReadout`, `RacingReadoutStyle` |
| `flutter3d_game_platformer` | L | 9 / 559 | widget types 2 each, `Color` 2, `TextStyle` 2 | 1 / 33 (`hud.dart`) | 31 | 24 | Accident: `LivesStrip`, `PurseReadout`, `PlatformerReadoutStyle` |
| `flutter3d_game_strategy` | L | 0 / 457 | none | 0 / 23 | 22 | 19 | Accident: `bridge.dart` imports `flutter3d` (the shell) where the core would do, and the suite runs on `flutter_test` with no widget test in it |
| `flutter3d_demo_content` | L | 0 / 204 | none | 0 / 6 | 1 | 25 | Accident: through the shooter and strategy genres; `test/shooter/hud_test.dart` is the one widget test and goes where the HUD goes |
| `flutter3d_sim_mcp` | L | 0 / 141 | none | 0 / 12 | 3 | 4 | Accident: a server a host should start with `dart run`, Flutter only through `flutter3d_app` (and the shell) |
| `flutter3d_openxr` | L | 0 / 309 | none | 0 / 9 | 0 | 4 | Accident: FFI to the OpenXR loader, on top of `flutter3d_app`'s XR layer (6 imports) |
| `flutter3d_stereo` | L | 10 / 128 | `ValueListenable` 3, widget types 1–2 each, `VoidCallback` 1 | 3 / 10 | 1 | 9 | Accident: `HeadTracker.pose` as a `ValueListenable`; `StereoSurface` and `LessonStereoView` are widgets that belong with the adapter |
| `flutter3d_webgl` | L | 5 / 87 | `BoxFit` 2, `FilterQuality` 2, one presenter widget | 3 / 22 | 11 | 36 | Accident: `WebglFramePresenter`, the widget a frame becomes; the device is core (the `cpu_frame_presenter.dart` precedent, mcp-02n) |
| `flutter3d_webgpu` | L | 6 / 121 | `BoxFit` 3, `FilterQuality` 3, one presenter widget | 2 / 28 | 23 | 41 | As `flutter3d_webgl` |
| `flutter3d_samples` | L | 0 / 2 | none | 0 / 1 | 1 | 1 | Accident: `flutter: sdk` declared only for `flutter.assets`, which `flutter3d_physics_native` shows needs no SDK |
| `flutter3d_impeller` | A | 8 / 76 | `ui.Image` 3, a `StatefulWidget`, `BoxFit`, `FilterQuality` | 16 / 32 (`flutter_gpu` 14, `dart:ui` 4) | 12 | 29 | Essence: a backend over `flutter_gpu` |
| `flutter3d_editor_widgets` | A | 79 / 249 | widget types, `ValueChanged` 7, `Icons`/`IconData` 4+3 | 15 / 17 (material) | 1 | 15 | Essence |
| `flutter3d_game_ui` | A | 442 / 1424 | `Color` 120, `Widget` 88, `BuildContext` 74, `Key` 68, `StatelessWidget` 52, `Locale` 14, … | 39 / 57 | 4 | 34 | Essence: HUD, menus, touch, settings screens |
| `flame_flutter3d` | A | 25 / 677 | `Key` 13, key events 5, `ui.Image` 2, `Color` 2, `Rect` 1, `ui.Canvas` 1 | 41 / 53 (59 imports of Flame, 13 of Flutter and `dart:ui`) | 3 | 45 | Essence: Flame is a Flutter engine |
| `flame_flutter3d_audio` | A | 0 / 26 | none (Flame types only) | 2 / 3 | 0 | 1 | Essence |
| `pad_input` | A | 0 / 116 | none | 3 / 18 (services, foundation) | 8 | 10 | Essence: a platform plugin |
| `flutter3d_pointer_lock` | A | 4 / 38 | `Offset` 4 (`PointerLock.drainDelta`, `deltas`) | 5 / 8 | 0 | 5 | Essence: a platform plugin; the `Offset` is the plugin's own surface |
| `flutter3d_audio` | A | 0 / 74 | none | 1 / 6 (`flutter_soloud`) | 2 | 3 | Essence: the speaker; the mix is `flutter3d_audio_core` |
| `flutter3d_net_webrtc` | A | 0 / 7 | none | 2 / 3 (`flutter_webrtc`) | 0 | 1 | Essence: a Flutter plugin transport (fork F6) |
| `flutter3d_testing` | A | 0 / 155 | none | 2 / 15 (`flutter_test`, `dart:ui` in `golden.dart`) | 8 | 18 | Essence: goldens over `flutter_test`; the fakes and FLIP are plain and could serve a plain program's tests (fork F6) |

Against the ticket's counts: `flutter3d_app` `Color` 4, `Offset`/`Size`/`Rect`
18 (14 + 2 + 1, plus one `ui.Offset`), `ui.Image` 4, listenables 8
(`ValueListenable` 5, `ChangeNotifier` 3), `AssetBundle` 1: as stated.
`flutter3d_game`: `Color` 6, `Offset` 4, `AssetBundle` 1 as stated; listenables
are 3 (`ChangeNotifier` 2, `ValueListenable` 1), not 2.

## 3. The line, one list

**Adapters** (`flutterAdapters` in `tool/structure/repository.dart`, 11
packages, plus the widget half of `flutter3d_app` once it is alone):

1. `flutter3d`: the shell over `flutter3d_core` (asset bundle, `dart:ui`
   decoder, `Color` bridge).
2. `flutter3d_impeller`.
3. The widgets: `Flutter3dView`, `Scene3D` and the declarative widgets, widget
   surfaces and textures, the frame presenters (CPU, wgpu, and after S7 WebGL
   and WebGPU), l10n, the AR button: today in `flutter3d_app` (`flutterLeaks`,
   side M), which becomes this adapter when its core half has left (S3).
4. `flutter3d_editor_widgets`.
5. `flutter3d_game_ui`.
6. `flame_flutter3d`, `flame_flutter3d_audio`.
7. The platform plugins: `pad_input`, `flutter3d_pointer_lock`,
   `flutter3d_audio`, `flutter3d_net_webrtc`.
8. `flutter3d_testing` (goldens on `flutter_test`).

Items 1, 7's `flutter3d_net_webrtc` and 8 are not in the ticket's list; they
are adapters by what they are, and fork F6 asks to confirm them.

**Everything else is plain Dart**: the 40 of `flatDartPackages` now, and the
15 of `flutterLeaks` as the plan pays them. When it is done: 54 plain, 12
adapters.

## 4. The plan, package by package

"Breaking lines" are `.api` lines whose meaning changes for a caller: a
Flutter type swapped for one of §5's, or a symbol moved to another package
(the import changes, the type does not). Swaps go through the rc.3→rc.4
migration table and `**Breaking:**`; moves get an import rewrite in
`flutter3d_lints:migrate`. `VoidCallback`/`ValueChanged` written as function
types change no caller and are not counted.

| Step | Package | What moves where | Breaking lines | Depends on |
|---|---|---|---|---|
| S1 | `flutter3d_samples` | drop `flutter: sdk` and `flutter_test`; keep `flutter.assets` | 0 | — |
| S1 | `flutter3d_game_strategy` | `bridge.dart` and the pubspec onto `flutter3d_core` (to check: every name it uses is one the core declares); 19 test files from `flutter_test` to `test` | 0 | — |
| S2 | `flutter3d_foundation` (+ the shell) | the value types of §5, additive; the shell gains the crossings (`toOffset`, `asListenable`, …) | 0 | — |
| S3 | `flutter3d_app` → new plain package (F1) + `flutter3d_app` as the widget adapter re-exporting it | level/, hot_swap/, storage/, the core of photo/, diagnostics/, the XR session, `Flutter3dEngine`; backend choice through `DeviceRegistry` with Impeller registered by the adapter | 13 (hitTest 1, published 1, `EnvironmentSource.asset` 1, `HotSwap.swaps` 1, `Swappable*.changes` 3, `SemanticObject.bounds` 1, `semanticObjectsFor` 1, `pixelRatioFor` 1, two directory functions 2, `capturePhotoImage` gains a plain twin 0); up to 23 if F8 puts `Tap3D`/`Hover3D`/`Drag3D*` and `OrbitCamera3DController` in the core | S2, F1, F3 |
| S4 | `flutter3d_game` (stays the core) → its Flutter half to `flutter3d_game_ui` | `Color`→`SrgbColor` 6, `Offset`→§5 4, listenables 3; moved: `DesktopInput` and `settingsKeys` 3, `Autosave`'s observer 2 (the core keeps `Autosave` with a lifecycle hook), `Accommodations.of` 1, `PlatformCloudSaves` 1; `loadLevelAsset(AssetBundle)`→`AssetSource` 1 | 21 (13 swaps, 8 moves) | S2, S3 |
| S5 | `flutter3d_game_kit` | `Haptic` plays through a sink the adapter installs (the constants keep their names); the ghost on the core's model loading (F3); onto S3's package | 0–1 | S3, F3 |
| S6 | shooter, racing, platformer | the HUD widgets leave the genre (F2) | 32 moved (14 + 9 + 9), 0 swapped | S4, F2 |
| S7 | `flutter3d_webgl`, `flutter3d_webgpu` | the presenters to `flutter3d_app`, which re-exports them, as `cpu_frame_presenter.dart` did | 11 moved (5 + 6); 0 for whoever imports `flutter3d_app` | S3, F7 |
| S7 | `flutter3d_stereo` | `HeadTracker.pose` onto §5's notifier 3; `StereoSurface` and `LessonStereoView` to the adapter 2 types | 3 swapped + ~7 moved | S2, S3 |
| S8 | `flutter3d_game_physics`, `flutter3d_demo_content`, `flutter3d_sim_mcp`, `flutter3d_openxr` | nothing of their own: each turns plain when its dependencies do; tests to `test` (`demo_content`'s HUD test goes with the HUD) | 0 | S3–S6 |

Total: about 40 swapped lines (13–23 in the app, 13 in the game, 3 in stereo,
0–1 in the kit) and about 58 moved (32 genre HUD, 11 presenters, 8 game, ~7
stereo). Each step that empties an entry of `flutterLeaks` is told so by the
new rule, which then asks for the entry in `flatDartPackages`.

## 5. Own value types for `dart:ui` and Flutter's foundation

| Flutter | Ours | Status |
|---|---|---|
| `Color` | `SrgbColor` (UI, palettes), `LinearColor` (shading), `flutter3d_foundation` | exists |
| `AssetBundle` | `AssetSource`, `AssetRequest`, `flutter3d_core`; `BundleAssetSource` in the shell is the crossing | exists |
| `ui.Image` | `CapturedImage`, `Rgba8Image`, `DecodedImage`, `flutter3d_core` | exists |
| `Size` (logical px, double) | new, e.g. `LogicalSize {width, height}`; `PixelExtent` (int, device px) stays what it is | new (F4) |
| `Rect` (logical px) | new, e.g. `LogicalRect`; neither `ViewportRect` (a viewport of a target) nor `ScreenRect` (int px) means it | new (F4) |
| `Offset` (position, delta) | `Vector2` (in every graph already) or a new immutable `LogicalPoint` | F4 |
| `Listenable`, `ValueListenable<T>`, `ChangeNotifier`, `ValueNotifier<T>` | new in foundation: a `Watchable` (listen, unlisten) and a `WatchedValue<T>` with a settable cell, the shell's `asListenable()` crossing; `flutter3d_app` already calls its base `_Watched` | new (F5) |
| `TargetPlatform` | new `HostPlatform` enum | new |
| `PointerDeviceKind` | new `PointerKind` (touch, mouse, stylus, trackpad) | new |
| `KeyEvent`, `LogicalKeyboardKey` | the simulation's actions, and one key-code table shared with `flutter3d_window`'s `WindowKey` | new (F9) |
| `HapticFeedback` | `Haptic` (game kit) with a sink | exists, needs the sink |
| `VoidCallback`, `ValueChanged<T>` | `void Function()`, `void Function(T)` | no type needed |
| `MethodChannel`, `BuildContext`, `Widget` | stay in adapters | — |

Names are held by `no public type takes a name Flutter, dart:core or
vector_math already exports`, which rules out `Size`, `Rect`, `Offset`,
`Listenable` and `Color`.

## 6. What this step committed

- `flatDartPackages` gains the seven unlisted plain packages, each with its
  caller. Their suites now run under `dart test` in `tool/ci.sh`; five were run
  so here (`fields` 16, `hub` 92, `elements` 31, `viewer_kit` 69,
  `conformance_render` 2, all green). `flutter3d_wgpu` and
  `flutter3d_physics_rapier` were not run: their hooks build native code and
  swap was at 14.9 GB. Their hooks are the same under either runner, and
  `flutter3d_window`'s `dart test` already runs wgpu's.
- `flutterAdapters` (11) and `flutterLeaks` (15), each entry with its reason.
- The rule `every package is plain Dart or a named Flutter adapter`: every
  package in exactly one of the three lists, no stale name, no adapter that
  resolves without Flutter, no leak that has stopped resolving it. Proven by
  mutation: `flutter3d_wgpu` out of `flatDartPackages` (on neither side);
  `flutter3d_samples` also in `flutterAdapters` (in two lists); its two
  `sdk: flutter` entries dropped (asks for `flatDartPackages`); `flutter3d_hub`
  moved to `flutterAdapters` and a name that is no package (both named).
- 180 rules; the documents that state the count say so.

## 7. For decision

- **F1.** The home of `flutter3d_app`'s core half. Recommended: a new plain
  package (working name `flutter3d_runtime`) that `flutter3d_app` re-exports,
  so every `import 'package:flutter3d_app/...'` keeps compiling. The
  alternative is folding it into `flutter3d_core` or `flutter3d_level_scene`,
  one package fewer and a core that grows an application layer.
- **F2.** Where the genre HUD widgets go. `no package names a genre` keeps
  `flutter3d_game_ui` from naming the shooter. Recommended: generic readout
  widgets in `flutter3d_game_ui` over plain readout models that stay in each
  genre (32 lines move as models plus widgets). Alternatives: three
  `*_ui` packages, or an exemption in `genreRuleExempt`.
- **F3.** `ModelAsset`, `bindMaterial`, `loadMaterial` into the core with the
  decoder named, the shell keeping the default. Moving them breaks a caller
  that relied on the default decoder; leaving them makes the game, the kit and
  Flame take a loader function instead.
- **F4.** `Offset`, `Size`, `Rect`: `Vector2` for offsets and deltas
  (mutable, shared) or new immutable logical-pixel types for all three.
  Recommended: new immutable types.
- **F5.** The notifier's name and shape (`Watchable`/`WatchedValue` proposed).
- **F6.** Confirm `flutter3d` (shell), `flutter3d_net_webrtc` and
  `flutter3d_testing` as adapters; and whether the plain half of
  `flutter3d_testing` (fakes, FLIP, replay pacing) becomes a plain package
  for plain programs' tests.
- **F7.** Is a browser host without Flutter a 1.0 target? If not, WebGL and
  WebGPU can be adapters and their 11 lines stay put.
- **F8.** `Tap3D`, `Hover3D`, `Drag3D*` and `OrbitCamera3DController` in the
  core, so a window program gets picking and an orbit camera (10 more breaking
  lines), or in the adapter.
- **F9.** One key-code table for both hosts, and whose numbering (HID
  usages, as Flutter's physical keys, or GLFW's, as `WindowKey`).
- **F10.** The release: the plan assumes the breaks land in rc.4 with the
  migration table. After 1.0 they would need a 2.0.

## 8. What branch rc4-k14 did after the approval

Decisions F1–F10 approved on 2026-12-09. Done, a commit each, every touched
suite green and `tool/structure.dart` holding all 180 rules:

- **S2, F4 and F5.** `LogicalPoint`, `LogicalSize`, `LogicalRect` and
  `ValueSignal`/`SettableSignal` in `flutter3d_foundation`; the crossings
  (`toOffset`/`toLogicalPoint`, `toSize`, `toRect`, `asListenable`,
  `asSignal`) in the shell, which re-exports the five. Additive, no
  migration entry. `ValueSignal` is an abstract base class (the hook rule),
  and `listen` stands in `hookValueParameters`.
- **F9.** `KeyCode` in `flutter3d_sim`, numbered as Flutter's
  `LogicalKeyboardKey.keyId` so saved `key:<id>` bindings keep their meaning,
  with the GLFW crossing beside it. `flutter3d_window` binds by it
  (`WindowInput.keys`, `WindowKeyEvent.code`; new in rc.4, so no published
  caller changes), and `DesktopInput` writes its defaults in it.
- **S1, samples.** `flutter3d_samples` declares no SDK and is in
  `flatDartPackages`.

Left, in the plan's order:

- **S1, strategy.** Blocked by its own dev dependencies: `combined_genres_test`
  takes the platformer and racing genres, which resolve Flutter until S6.
- **S3 (F1, F3, F8).** `flutter3d_runtime`, re-exported by `flutter3d_app`.
  The level loader, hot swap, storage, diagnostics and the XR session each
  reach Flutter or the shell through at least one file, so they move with
  the swaps of §4 (13 lines, 23 with F8's gestures and orbit), each
  through the rc.3→rc.4 table. A new package also takes the README and site
  package tables, `SUPPORT.md`, the publishing order, the layers and the
  package counts in prose. F3 (`ModelAsset`, `loadMaterial`, `bindMaterial`
  to `flutter3d_core`) needs the core's default decoder decided first: the
  pure decoder is slower than `dart:ui`'s, so the shell keeping the default
  means a seam, not a re-export.
- **S4–S8** as §4, after S3; F2 makes `flutter3d_genre_ui` in S6.
