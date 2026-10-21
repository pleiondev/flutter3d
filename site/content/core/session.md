---
description: The device, the frame surface and the level lifecycle every shipped game assembles the same way, through flutter3d_app and flutter3d_game.
---

# Assembling an application

[The tutorial](/core/tutorial/) opens a device and drives a `Ticker` by hand, because that is what is actually happening underneath. By the second game, the same conditional import, the same forty-line frame widget and the same load-restart-save sequence had been written out three times, close enough to identical that a bug fixed in one copy stayed broken in the other two. Two packages exist because of that: `flutter3d_app` (the backend choice, the frame surface and level loading, which any application needs) and `flutter3d_game` (the input, the run, and the settings, rebinding and save screens no game owns). This page is what they do, and how `apps/flutter3d_demo_dungeon` puts them to use. It is the most complete worked example of both together.

<div class="goal">
<ul>
<li><code>flutter3d_app.openDevice()</code>: one line that opens Impeller on desktop and WebGL2 on the web, without either name appearing at the call site</li>
<li><code>SceneSurface</code>: the widget that hands a frame to Flutter, and why its settings are a function rather than a value</li>
<li><code>RunSession&lt;L&gt;</code>: the five questions a game answers to get loading, restarting, saving and moving on for free</li>
<li>Where the settings screens, the engine's own words and the input packages fit in, how <code>flutter3d_app</code> puts all of it behind one import, and where one of the six applications has not caught up to any of this yet</li>
</ul>
</div>

## Picking a device

```dart
import 'package:flutter3d_app/flutter3d_app.dart';

final device = await openDevice(width: 1280, height: 720);
```

`openDevice` picks between backends two different ways. Web or native is a **conditional export**, resolved at compile time, because `flutter_gpu` does not compile for the web and `dart:js_interop` does not compile for macOS. A file importing both could target neither. On the native half, Impeller or software is a **runtime `try`/`catch`**: `flutter3d_impeller`'s `GpuRenderBackend.open(width:, height:)` is tried first, and if it throws, `openDevice` falls back to `flutter3d_cpu`'s `CpuDevice`, built from `CpuShaderLibrary(builtinCpuShaders())`. It throws when Flutter GPU refuses to start on Skia, or when the platform never enabled Impeller. It has to be a runtime check: `flutter_gpu` ships with the SDK and is always importable, so no `dart.library.*` condition can see whether it will actually start. On the web half it is `flutter3d_webgl`'s `WebGlDevice.open(width:, height:)`, with no software fallback: a software rasteriser would not make a browser without WebGL2 any more able to draw the picture. Every backend opens the same way, `await X.open(width:, height:)`; Impeller only checks the size, since it sizes itself per frame, and WebGL and the software fallback, which cannot, use it.

<div class="warn">
<p>The software fallback is <code>flutter3d_cpu</code>, which the rest of this site describes as a golden-test backend and a dev dependency, not a production one. It is a Dart rasteriser with no GPU under it, and a frame that would take a millisecond on Impeller takes a great deal longer here. It exists as a last resort, so that a broken Impeller start shows <em>something</em>, playable if slow, instead of nothing at all. It is not a supported way to ship a game. <code>debugPrint</code> logs which one actually ran; <code>openDevice</code>'s return type does not say, on purpose, so every existing caller keeps compiling unchanged.</p>
</div>

What it does not decide is the size of a frame. A `Flutter3dView` draws at the layout's size times the pixel ratio by default, and on every backend the picture follows a resize: Impeller allocates its targets at that size, and on the web the canvas, WebGL2's and WebGPU's alike, takes the size of each frame it is handed, so a 2560×1440 window shows a 2560×1440 frame and not a stretched 720p one. `DeviceSettings.canvasSize` is where the application says otherwise: `CanvasSize.layout(maxPixels: …)` caps the frame, and `CanvasSize.fixed(960, 540)` holds one size whatever the layout, stretched to it by the presenter's `BoxFit`. `fixedResolution` is the hint the games read for that choice: `true` on the web, where fill rate and memory are a tab's, `false` natively. The crypt and the platformer draw at 720p there, the racing game at 960×540, and each says why where the number is.

A device on the web is one canvas, and a canvas is one element of the page, so it shows in one widget: a second live `Flutter3dView` borrowing a device another one shows is refused with a `DeviceUnavailableException` saying so, where it would otherwise take the canvas from the first and leave it blank. Two views on a web page each open a device of their own, and a page holds only as many live WebGL or WebGPU contexts as the browser allows (Chrome keeps sixteen and drops the oldest).

**On the web a device shows in one widget.** The web presenters blit into the device's own canvas and hand Flutter one `HtmlElementView` of it, so a page with three views opens three devices, each with its GPU context, and the browser caps how many live contexts a page may hold (Chrome drops the oldest past sixteen). A page that wants several pictures of one scene draws them with one device for now, as `RenderTexture`s shown inside one view. A later minor may add a scope that shares a device, a renderer and assets across views; until then each `Flutter3dView` on the web is a context of its own.

<div class="note">
<p>The backend choice lives in <code>flutter3d_app</code>, which every application stands on, <code>apps/flutter3d_editor</code> included, even though the editor is desktop only and resolves the WebGL backend anyway; the conditional import is what keeps a native build from compiling it. It was its own package once, until most of its consumers turned out to already reach it through that same barrel and the few that didn't cost nothing to repoint.</p>
</div>

**On the web the 3D is a platform view, and it behaves as one.** The canvas sits in the page beside Flutter's own, not inside Flutter's picture, which has four consequences an application meets. A Flutter widget drawn above the view (a menu, a tooltip, a dialog's scrim) makes the engine split its picture around the platform view, and each layer above one costs the page a further canvas, so keep overlays few and flat. `RepaintBoundary.toImage` does not see the 3D: a screenshot of the page has a hole where the view is, and a still of the scene comes from the renderer (`capturePhoto` for a file, `capturePhotoImage` for a `ui.Image`, [both described here](/core/rendering/#exporting-beside-a-live-preview)). A `Transform` above the view is applied to the canvas as a CSS transform, so rotation and scale work, at the cost of the browser resampling the picture. And a click on the view gives it the keyboard focus, so keys stop reaching Flutter's widgets until something else is clicked, which strands a keyboard-only user; [the demo](/strategy/demo/) asks for a click on the frame for the same reason.

## The frame surface

`SceneSurface` is the widget every game's build method ends with:

```dart
SceneSurface(
  renderer: renderer,
  scene: loaded.scene,
  view: _view,
  onBeforeDraw: _placeCamera,
  settings: () => RenderSettings(
    reflections: const ReflectionSettings(),
    fog: fogFromLevel,
  ),
  presentFrame: presentFrame,
)
```

<small>from `apps/flutter3d_demo_dungeon/lib/main.dart`</small>

`renderer`, `scene` and `view` are unsurprising, and `presentFrame` is the same backend choice `openDevice` made, handing the finished frame to Flutter. `settings` is not a `RenderSettings` value. It is a **function called once per frame, immediately after `onBeforeFrame`**. That ordering is the whole reason it's a function: the racing game's fog colour is the colour of the air along the current view, which only exists once the camera has moved for this frame, and `onBeforeFrame` is where the camera moves. A stored `RenderSettings` would describe last frame's air.

`SceneSurface` clamps the render target to at least one pixel in each dimension, because a panel mid-animation or a window dragged to nothing is a real, zero-sized layout, and a render target of zero pixels is not a state the renderer has to tolerate.

## The run

`RunSession<L>` is loading a level, restarting it, moving to the next one, saving, resuming, and reporting how a run ended. Three games wrote that sequence out separately: a 278-line cubit in the dungeon, nine private methods in a 1441-line platformer widget, and nothing at all in the racing game, whose saves never worked. A game answers five questions and gets the sequence for free:

```dart fragment
final class DungeonRun extends RunSession<LevelReady> {
  DungeonRun({required super.firstLevel, required super.saves, /* ... */});

  @override
  Future<LevelReady> loadLevel(String asset) async {
    final loaded = await const LevelLoader().load(asset, device: device, registry: registry, rules: sampleRules());
    // ... build the scene and collision visuals, stage the level
    return LevelReady(/* ... */);
  }

  @override
  RunOutcome outcomeOf(LevelReady level) => level.staged.sim.state.outcome;

  @override
  String? nextOf(LevelReady level) => level.staged.sim.nextLevel;

  @override
  Snapshot snapshotOf(LevelReady level) => level.staged.sim.save();

  @override
  void restoreInto(RunRestoreContext<LevelReady> context) =>
      context.level.staged.sim.restore(context.snapshot);

  // Keys do not carry between levels. A level designer's promise, and the
  // plumbing must not break it.
  @override
  void carryFrom(RunCarryContext<LevelReady> context) => inventory.keys.clear();
}
```

<small>abridged from `apps/flutter3d_demo_dungeon/lib/src/run_cubit.dart`</small>

`RunSession` is an ordinary class, not a `Cubit`. Two of the three games wrap it in one, calling `onChanged` from `emit`, and the package neither knows nor requires that. Driving it is five methods: `begin()` (the saved run, or `firstLevel`, falling back to a fresh start if the save names a level that no longer exists), `load(asset, {resume})`, `restart()`, `advance()` (moves on once `outcomeOf` reports the level is over, and does nothing on the second call, since a finished level would otherwise restart a load on every subsequent frame), and `save()`.

<div class="warn">
<p>Two optional overrides matter more than they look. <code>startFresh()</code> is what a restart rebuilds from. Skip it and a restart begins with the health you died at, which is not a restart. <code>carryFrom(level, next)</code> runs on the level being left, before the next is read, which is the only moment both are knowable; the dungeon empties the key ring there, the platformer copies lives and elapsed time.</p>
</div>

Not every game fits the shape. The racing game moves from one circuit to the next and remembers where somebody got to, which looks like a `RunSession` and isn't one: nobody resumes a race half a lap in, so `snapshotOf`/`restoreInto` would be two required overrides returning nothing. It uses `SceneSurface` without `RunSession`, and `test/one_assembly_test.dart`, the check that exactly one function per game turns a level document into a run, reads all three applications instead of assuming the base class applies to all of them.

## Settings and saves

The screens a game has that are not the game are `flutter3d_game_ui`'s `settings.dart`: `SettingsOverlay`, a panel of `SettingsSection`s (volumes, gamepad and accessibility sliders, a rebinding list that takes a key or a pad button, and where a licence's attribution goes). What they show and write stays in `flutter3d_game`: `GameSettings`, its controller, and `SaveFile` (where `RunSession.saves` reads and writes, per platform, through `Storage`). Wiring the overlay into a HUD is one widget per game:

```dart
import 'package:flutter3d_game_ui/settings.dart';

SettingsOverlay(
  settings: gameSettings,          // a GameSettingsController, a ValueListenable
  sections: SettingsSection.standard(
    padConnected: pad.isConnected, // asked every frame, not assumed
    defaultActions: shooterActions, // what "reset" goes back to
  ),
  opening: pauseTheGame,
)
```

`GameSettings` is a value: a volume per `AudioBus`, typed `SettingKey`s under namespaced ids, and the player's action map, each change a copy the controller saves in the format envelope. The accessibility sliders are its keys (`GameSettingKeys.cameraMotion` and its kin), and `Accommodations` supplies their defaults from the platform's own reduce-motion flag, so a slider the player moved wins over the flag. The widgets read the flag themselves: while `MediaQuery.disableAnimations` is set, a `Model3D`'s clip and a `Particles3D` hold still, and `respectReduceMotion: false` on either plays motion that carries meaning, a gauge's needle or a pump's flow.

### The engine's words

The few sentences the engine shows itself (*Loading…*, the screen when the renderer did not start or a level would not load, a panel's *Close*) come from `Flutter3dAppLocalizations`, in English and Russian. Another language is a subclass that overrides what it translates; every member has an English body, so a member added in a minor reads in English until the subclass catches up. `delegateFor` lists the application's tables beside the engine's own, the app's winning for a language both have:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

final class GermanFlutter3d extends Flutter3dAppLocalizations {
  const GermanFlutter3d();

  @override
  String get languageCode => 'de';
  @override
  String get loading => 'Wird geladen…';
}

final app = MaterialApp(
  localizationsDelegates: <LocalizationsDelegate<Object>>[
    Flutter3dAppLocalizations.delegateFor(
      const <String, Flutter3dAppLocalizations>{'de': GermanFlutter3d()},
    ),
    ...GlobalMaterialLocalizations.delegates,
  ],
  supportedLocales: const <Locale>[Locale('en'), Locale('ru'), Locale('de')],
  home: const SizedBox(),
);
```

Without a delegate the widgets speak English, so a test or an app that never thought about languages still reads; a widget that takes a string parameter still says the caller's words.

It was extracted when the second game wanted rebinding, which mattered for accessibility more than for convenience: the alternative was four hundred lines of panel copied into the second game, and the racing game's copy had already drifted: it told its own panel there was no controller connected while the other two asked the pad.

## Input

A game rarely calls `pad_input` or `flutter3d_pointer_lock` directly. `flutter3d_game`'s `DesktopInput` and pad-action layer already wrap both, and that is what `_devices.isCaptured` and `_devices.captureMouse()` in an app's `main.dart` reach. The two packages underneath matter because they're where a fifth platform gets implemented:

```dart
import 'package:pad_input/pad_input.dart';

final pad = Gamepad.instance;
final snapshot = PadSnapshot();
pad.read(snapshot);                                  // once per frame
if (snapshot.down(PadButton.faceSouth)) jump();
```

`Gamepad` is pull, not push. A fixed-step simulation asks *what is the pad doing now* exactly once per step, and a stream would push edge detection into every caller differently. Button identifiers are physical positions (`face.south`, not `a`), because the string is what lands in a player's config file, read back on a possibly different pad. Implemented on macOS, iOS, Web and Android; Windows and Linux are not yet.

```dart
import 'package:flutter3d_pointer_lock/flutter3d_pointer_lock.dart';

final lock = PointerLock.instance;
if (lock.isSupported) await lock.capture();
final delta = lock.drainDelta();                       // synchronous, drained once per step
```

`PointerLock` fills a gap Flutter leaves on every desktop platform: no pointer lock, which an FPS-style camera needs, since without it the cursor reaches the window edge and the view stops turning. `drainDelta()` is synchronous on purpose. It is called from inside the simulation step, where awaiting anything would mean the step no longer sees a consistent snapshot of its inputs. Two kinds of backend: a method channel to native code on macOS, Windows, Linux, Android and iPadOS, and the browser's own `requestPointerLock` through static interop. The choice is a conditional export, so nothing registers a plugin on the web and `flutter test --platform chrome` can exercise it. A phone or a tablet captures only while a mouse is connected and says so on `supportChanges`; without one `isSupported` is false, so a game falls back to touch controls instead of to a camera that does not turn. Losing focus drops the capture automatically, which a game should treat as a reason to pause rather than as an error; in a browser the capture also has to be asked for inside the handler of the press that prompted it, because `requestPointerLock` is refused without a user gesture behind it.

## One import for all of it

The packages this page walks are re-exported by `flutter3d_app`, so an application names the layer once rather than naming its parts:

```dart
import 'package:flutter3d_app/flutter3d_app.dart';
```

Thirty-five lines of `export`, plus the backend choice itself, which lives in this package directly rather than behind one more `export` line. It changes nothing about how the four sibling packages relate: none of them knows about the others, and the barrel does not make them. What it saves is import lines being copied into every new project, which is how this page's subject started.

What is deliberately not behind it: `flutter3d`, `flutter3d_sim`, `flutter3d_game` and a genre package. Those say what a scene looks like and what kind of game this is, and a facade cannot choose a genre for an application.

## Where one application has not caught up

The four demo games import `flutter3d_app`, and so does `packages/flutter3d_game/example`, the game a new project starts as: the scaffold names `flutter3d_app` in its pubspec and opens its device through `openDevice`, which picks Impeller or WebGL for the build and falls back to the software rasteriser at run time when flutter_gpu will not start. That is the pattern this page teaches, fallback included. It also names `flutter3d_game`, for the input and the run.

`apps/flutter3d_editor` is the one that does not: it names `flutter3d_impeller` and opens its device with `GpuRenderBackend.open(width:, height:)`, the way [the tutorial](/core/tutorial/) does. That is defensible where it is, since the editor is desktop-only and there is no backend to choose between, but it is the reason the editor is not the thing to copy. Copy the scaffold, which is what it is for.

## Next

- [Core: what core is](/core/): the packages underneath all of this
- [Tutorial: first scene](/core/tutorial/): the raw version of device-opening this page builds on
- [The level editor](/core/editor/): the fourth application, and the one with no genre package at all
