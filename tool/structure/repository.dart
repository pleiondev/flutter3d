/// What this repository is made of, and where each rule is relaxed.
///
/// **One table rather than a file per package.** The rules used to live as a
/// `boundaries_test.dart` in each package, which meant a new package was
/// covered only if somebody remembered to add one — and thirteen of twenty-one
/// were not. A runner that walks `packages/` covers a new package the day it
/// exists, and every exemption is visible in one place instead of being spread
/// across twenty-one files nobody reads together.
///
/// Every entry here should say *why*. An exemption nobody explained is an
/// exemption on its way to being the rule.
library;

import 'dart:io';

/// The number the next publication of the release line goes out under, as
/// `1.0.0-rc.4`; null while it is not chosen.
///
/// **Chosen when it is published, not before** (decided 2026-10-18). 64
/// packages went to pub.dev as `1.0.0-rc.3` (tag `v1.0.0-rc.3`) on
/// 2026-12-09, and the tree moved to the next candidate's number,
/// `1.0.0-rc.4`, the same day. While
/// this is null, `a break in a published API is labelled and versioned` and
/// its twin for the tools still hold every change since the tag to its
/// CHANGELOG label, but skip the comparison of a version with the published
/// one, the package's and each server's own; and the open migration table
/// says `to: unchosen`. Set on the day of the publication, and both rules
/// ask again for a version past the tag, held against this number, and the
/// table for `to:` this number.
// Nullable for the stretch before a number is chosen; `tool/bump_version.dart`
// writes the number in.
// ignore: unnecessary_nullable_for_final_variable_declarations
const String? nextPublication = '1.0.0-rc.4';

/// Lines of the shader ABI a release candidate may drop from the base
/// recorded at a tag, by that tag, each list with the reason it may.
///
/// **A candidate is not yet the promise, a stable release is.** Between two
/// candidates a stage name can still be fixed, and the base the rule holds
/// the ABI to is the published candidate's; without a way to say "this
/// changed, on purpose, labelled and migrated", the only way past such a
/// change would be to record the base from the working tree, which would
/// leave every other line of the candidate unguarded. The list is keyed by
/// the tag the base names, so recording the next base retires it.
const Map<String, ({List<String> lines, String reason})>
abiCandidateBreaks = <String, ({List<String> lines, String reason})>{
  'v1.0.0-rc.1': (
    lines: <String>[
      'entry SceneColourCopy fragment',
      'stage PbrLayered block LayerInfo member scene_colour 272 16 1 Vector4',
      'stage PbrLayeredOpaque block LayerInfo member scene_colour 272 16 1 Vector4',
      'stage SceneColourCopy block SceneCopyInfo',
      'stage SceneColourCopy block SceneCopyInfo member params 0 16 1 Vector4',
      'stage SceneColourCopy sampler source_texture',
      'stage PbrLayered sampler scene_colour_texture',
      'stage PbrLayeredOpaque sampler scene_colour_texture',
    ],
    reason:
        'the scene\'s colour copy is spelled `SceneColorCopy`, the '
        '`LayerInfo` member `scene_color` and the sampler '
        '`scene_color_texture`, as the shader ABI spells every name in '
        'American; the same offsets, sizes and bindings. Labelled in '
        'flutter3d_shaders\' CHANGELOG and migrated by '
        '`shaders-SceneColourCopy`',
  ),
};

/// Every package that holds one genre's vocabulary.
///
/// Two of them did not exist when the list was written. They are named anyway,
/// because the cost of a name in a list is nothing and the cost of finding out
/// later is a package that was allowed to grow the wrong way for a month.
const List<String> genrePackages = <String>[
  'flutter3d_game_shooter',
  'flutter3d_game_platformer',
  'flutter3d_game_racing',
  'flutter3d_game_strategy',
];

/// Packages named `flutter3d_game_*` that are not a genre, and what they are.
///
/// The prefix is how the list above is checked against the workspace: a
/// fifth genre arrives as `flutter3d_game_<genre>` and is told to join it.
/// These three take the prefix for the reader on pub.dev, where they sit
/// beside `flutter3d_game` as the parts a game is built from; neither holds
/// a genre's vocabulary, and the genre rules scan them like any package.
const Map<String, String> notAGenre = <String, String>{
  'flutter3d_game_kit':
      'the gameplay parts every genre shares — reactions, a soundtrack, '
      'ghosts, seeded levels and the world',
  'flutter3d_game_physics':
      'the gameplay parts every genre shares that need the native physics '
      'core — ragdolls, wrecks, parties and the elements heard',
  'flutter3d_game_ui':
      'the widgets around any game — the HUD, touch controls, '
      'accessibility, screens, photo mode and capture',
};

/// Every application in this repository, which is also its directory name.
///
/// `_demo_` marks the ones that exist to show the engine works. The others are
/// tools — a level editor and a modeller — and the lessons, and rules about
/// *games* filter on the infix rather than carrying a fourth list. The seed a
/// new project starts from is not here: it is two package examples,
/// `flutter3d_app`'s for an application and `flutter3d_game`'s for a game.
const List<String> applications = <String>[
  'flutter3d_demo_arcade',
  'flutter3d_demo_dungeon',
  'flutter3d_demo_platformer',
  'flutter3d_demo_racing',
  'flutter3d_demo_river',
  'flutter3d_demo_sandbox',
  'flutter3d_demo_strategy',
  'flutter3d_demo_hollow',
  'flutter3d_demo_reef',
  'flutter3d_editor',
  'flutter3d_modeler',
  'flutter3d_showcase',
  'flutter3d_lesson_viewer',
  'flutter3d_stereo_lesson_viewer',
  'flutter3d_lab_incident',
  'flutter3d_lab_pendulum',
  'flutter3d_playground',
];

/// Packages that must run with no Flutter SDK anywhere near them, and what
/// each one is for.
///
/// **A list rather than a rule per package, because the second one arrived.**
/// The rule was written for `flutter3d_sim` alone and named it in its own
/// source, so `flutter3d_editor_core` — extracted for exactly the same reason,
/// from an application instead of from a package — would have got either a
/// thirty-first rule that reads the same file twice or no rule at all. A list
/// makes the third one a line here.
///
/// What earns a place is not "happens to compile without Flutter". It is a
/// package with a caller that has no Flutter SDK to give it: the simulation
/// because a server replays a submitted run through the same code the player
/// ran, and the editor's core because a linter, a service or a tool opens a
/// level without a window. Since 1.0 that is every package that is plain Dart
/// today (`tasks/1.0-arch-review.md`): a package left off this list was one
/// a Flutter import could reach unnoticed, and `tool/ci.sh` ran its suite
/// under `flutter test`, where it passes either way.
const Map<String, String> flatDartPackages = <String, String>{
  'flutter3d_core':
      'mcp-03n\'s own split: a modeller\'s document layer, the tool an agent '
      'starts with `dart run`, and a service checking an uploaded asset all '
      'want a `Renderer` that draws a frame with no window in front of it, '
      'and the geometry and model formats under it, which the same callers '
      'read with no window at all. `flutter3d` stays the thin '
      'Flutter shell three seams could not leave: `BundleAssetSource` and '
      '`assetUriResolver` name `rootBundle`, `defaultImageDecoder` names '
      '`dart:ui`, and `ModelAsset`/`bindMaterial`/`loadMaterial` default to '
      'that decoder so every existing caller of either keeps compiling '
      'unchanged',
  'flutter3d_mesh':
      'the mesh a modeller edits is a document before it is a picture: a bench '
      'compiled by `dart compile exe`, the tool an agent starts with `dart '
      'run`, and a test of a loop cut all hold one and none of them draws',
  'flutter3d_particles':
      '`pro-sim-02`\'s own row: `flutter3d_model_core`\'s '
      '`BakeParticleSystemJobRequest` bakes a `ParticleSystem` into a cache from '
      'a command line or a service with no window in front of it, the same '
      'way `BakeRigidBodyJobRequest` already does through `flutter3d_physics`. '
      'The two contributors that draw a system live beside it because they '
      'draw through `flutter3d_core` and name no Flutter either',
  'flutter3d_model_core':
      'a model is a document, and the programs that check, convert or drive '
      'one — an exporter on a command line, a service validating an upload, '
      'the tool an agent speaks to — have no window',
  'flutter3d_mcp':
      'it is those tools. A host starts the level editor\'s, the modeller\'s '
      'and the project server with `dart run`, which cannot resolve a '
      'package that depends on the Flutter SDK — so a single Flutter import '
      'anywhere in this graph is not a heavier process, it is every server '
      'here failing to start on a machine without the Flutter tool. The kit '
      'they share is a library of the same package, and `flutter3d_sim_mcp`, '
      'which plays a game and so needs Flutter, stays a package of its own '
      'for exactly this reason',
  'flutter3d_sim':
      'a server replays a run through it, in a container with no '
      'Flutter SDK in it',
  'flutter3d_foundation':
      'every package depends on it, the simulation and the plugin API '
      'included, so it is in every graph a replaying server or a command '
      'line resolves',
  'flutter3d_matter':
      'a world\'s properties and the material catalogue are read by the '
      'simulation a server replays, by the audio\'s mix and by the tool that '
      'writes the native core\'s header, none of which has a window',
  'flutter3d_plugin_api':
      '`flutter3d_sim` implements its loop and bus against it, so it is in '
      'the graph the replaying server resolves; and a plugin that touches '
      'only the simulation runs on that server too',
  'flutter3d_plugin_runtime':
      'a Wasm module or a data plugin that touches the simulation is '
      'replayed with the rest of the run, so the interpreter that steps it '
      'resolves where the replaying server does',
  'flutter3d_education':
      'a server verifies a student\'s submitted lab run the same way it '
      'verifies a game run — by replaying it, in a container with no '
      'Flutter SDK in it. The chemistry bench that draws is this '
      'package\'s `example/`, an application of its own',
  'flutter3d_education_lti':
      '`cloud/lti` checks a launch and files a grade with it, in a container '
      'with no Flutter SDK in it',
  'flutter3d_voxel':
      'a sandbox\'s state is its blocks, and a server that holds or checks '
      'one reads the same edits into the same colliders and navigation the '
      'player\'s game did — in a container with no Flutter SDK in it',
  'flutter3d_build':
      '`hook/build.dart` is a separate process the Flutter tool starts with '
      'no window and no Flutter SDK to resolve — `ap-00`\'s spike is the '
      'reason this is stated as a fact rather than assumed: a hook that '
      'named Flutter would not fail loudly, it would simply not start',
  'flutter3d_build_hooks':
      'it is what a package\'s own `hook/build.dart` imports to compile its '
      'materials, a process the Flutter tool starts with no Flutter SDK to '
      'resolve, as `flutter3d_build`\'s is',
  'flutter3d_editor_core':
      'a level is a document, and the programs that check one — a linter, a '
      'service, a tool an agent speaks to — have no window',
  'flutter3d_level_scene':
      'the editor\'s agent server and its light optimizer draw a level on '
      'the software renderer under `dart run`, through the same scene a '
      'game\'s level loader builds',
  'flutter3d_editor_play':
      'the editor\'s MCP server (`flutter3d_mcp`) runs Play through it, and '
      'that server is '
      'started with `dart run`: a Flutter import here is `play` taking the '
      'whole server down with it',
  'flutter3d_hardware':
      'the vocabulary a backend implements named no graphics API already; '
      '`GraphicsDevice.present` was its one Flutter import, returning the '
      'widget a finished frame becomes, and replacing it with a device '
      'registry a backend adds itself to (mcp-01n) left nothing here that '
      'names Flutter at all',
  'flutter3d_shaders':
      '`lib/`\'s own `requiredShaders` is a plain `const` list; its `flutter: '
      'sdk` dependency was never real, only ever inherited from the split out '
      'of `flutter3d_impeller`, and every backend\'s own `conformance_test.dart` '
      'resolved the Flutter SDK through it for no reason at all',
  'flutter3d_conformance':
      'the behaviour a backend has to have is not itself GPU-shaped; it names '
      'no Flutter import of its own, and `flutter3d_shaders` — the one '
      'dependency that used to carry the SDK in — no longer does either',
  'flutter3d_cpu':
      'no GPU, no shading language, and now nothing in its own dependency '
      'graph names Flutter either: `flutter3d_conformance` and '
      '`flutter3d_shaders`, dev dependencies for `conformance_test.dart` and '
      '`shader_names_test.dart` alone, are both flat themselves',
  'flutter3d_physics':
      'the simulation steps it, so it is in the graph the replaying server '
      'resolves, and a tool that bakes a rigid body\'s cache '
      '(`flutter3d_model_core`) runs it with no window',
  'flutter3d_physics_native':
      'the native core a server steps a run with is the one the player\'s '
      'game stepped; its `flutter: assets:` key only lists the web build\'s '
      'files for an application, and names no SDK',
  'flutter3d_camera':
      'the virtual cameras are simulation, stepped and snapshotted with the '
      'run, so a replaying server steps them too',
  'flutter3d_post':
      'its effects are render steps over `flutter3d_core`, which draws '
      'headless; a tool that renders a frame with no window installs them',
  'flutter3d_effects':
      'its views are render steps over the core and the particles, which a '
      'tool that draws a replayed run with no window installs; the fire and '
      'the water a server replays are `flutter3d_elements`\', and '
      'its `flutter: assets:` key only ships compiled materials to an '
      'application',
  'flutter3d_net':
      'a dedicated server, a relay or a bot runs the rollback session in a '
      'process with no window',
  'flutter3d_audio_core':
      'the mix is decided in the simulation, which a server replays, before '
      'any speaker is opened',
  'flutter3d_lints':
      'an analyzer plugin and `dart run flutter3d_lints:migrate` run in the '
      'analysis server and on a command line, neither of which has a Flutter '
      'SDK to resolve',
  'flame_multiplayer':
      'a party\'s wire protocol is spoken by a relay or a server as well as '
      'by the game',
  'flame_multiplayer_dashwire':
      'the transport a relay or a server speaks, as `flame_multiplayer` is',
  'flutter3d_window':
      'it is the window a scene runs in when the program is plain Dart: '
      'started with `dart run`, drawn by wgpu, with no Flutter SDK to '
      'resolve, so one Flutter import anywhere in its graph is the window '
      'program not starting at all',
  'flutter3d_fields':
      'the simulation, the physics core and the rendering core all depend on '
      'its grids, so it is in every graph a replaying server or a windowed '
      'program resolves',
  'flutter3d_hub':
      '`flutter3d_core` and the `flutter3d` command resolve a hub reference '
      'through it, which a build hook and a service checking an upload do '
      'with no window',
  'flutter3d_elements':
      'the fire and the water a server replays are stepped here, and '
      '`flutter3d_effects` draws them headless',
  'flutter3d_viewer_kit':
      '`migrate --data` and `doctor` in the `flutter3d` command read its '
      'bookmark shelf on a command line',
  'flutter3d_wgpu':
      '`flutter3d_window` draws through it under `dart run`, so a Flutter '
      'import here is the window program not starting',
  'flutter3d_physics_rapier':
      'a server steps a run with the physics backend the player\'s game '
      'stepped; its `flutter:` key only lists files for an application, and '
      'names no SDK',
  'flutter3d_conformance_render':
      'a plugin author holds render steps to these checks on the software '
      'device with `dart test`, and nothing in them needs a window',
};

/// Programs with a window of their own, in plain Dart, by directory, with
/// why each must stay so: the examples of [flatDartPackages] that are
/// applications rather than libraries, and so are not in [packages].
///
/// Held by `a windowed program resolves and imports without Flutter` to
/// what [flatDartPackages] is held to: no Flutter in their sources, none in
/// their graph.
const Map<String, String> plainDartWindowPrograms = <String, String>{
  'packages/flutter3d_window/example':
      'it is the proof that a scene runs with `dart run` in a window of its '
      'own: a demo that resolved the Flutter SDK would prove the opposite',
};

/// The packages whose Flutter is their point, by name, with why: the
/// adapters.
///
/// **Everything but the adapters is plain Dart** (the decision of
/// 2026-12-07, its point 22, and K14): a program started with `dart run`, a
/// server and a window of `flutter3d_window`'s own get the whole engine, the
/// game layer and the genres, and Flutter is one way to show them. So a
/// package is in exactly one of three lists — [flatDartPackages],
/// this one, or [flutterLeaks] — and `every package is plain Dart or a named
/// Flutter adapter` holds that: a package in none is a side nobody chose, one
/// here that resolves without Flutter is core under the wrong name.
///
/// The account of every package, its Flutter types in `.api` and its
/// imports, is `tasks/1.0-audits/55-without-flutter-inventory.md`.
const Map<String, String> flutterAdapters = <String, String>{
  'flutter3d':
      'the thin shell over `flutter3d_core` that mcp-03n left: '
      '`BundleAssetSource` and `assetUriResolver` read `rootBundle`, '
      '`defaultImageDecoder` decodes with `dart:ui`, and `LinearColor` '
      'crosses to Flutter\'s `Color`; the rest it exports is the core\'s',
  'flutter3d_impeller':
      'a backend over `flutter_gpu`, which exists only inside a Flutter '
      'engine',
  'flutter3d_editor_widgets':
      'the editor\'s panels, fields and docks are Material widgets',
  'flutter3d_game_ui':
      'a game\'s HUD, menus, touch controls and settings screens are '
      'widgets; the state they show is `flutter3d_game`\'s',
  'flame_flutter3d': 'the bridge into Flame, a game engine built on Flutter',
  'flame_flutter3d_audio': 'the Flame bridge\'s sound, a Flame component',
  'pad_input':
      'a platform plugin: a gamepad reaches Dart through a method channel',
  'flutter3d_pointer_lock':
      'a platform plugin: pointer lock is a method channel and the '
      'browser\'s API',
  'flutter3d_audio':
      'the speaker, through the `flutter_soloud` plugin; the mix is '
      '`flutter3d_audio_core`\'s',
  'flutter3d_net_webrtc':
      'a transport through the `flutter_webrtc` plugin; the session it '
      'carries is `flutter3d_net`\'s',
  'flutter3d_testing':
      'golden helpers over `flutter_test`, for the widget tests of an '
      'application',
};

/// Packages on the core's side of the line that still resolve Flutter, by
/// name, with what holds it in.
///
/// Not a second list of adapters: each entry is a debt K14's plan pays
/// (`tasks/1.0-audits/55-without-flutter-inventory.md`, §4). The day one of
/// them resolves without Flutter, `every package is plain Dart or a named
/// Flutter adapter` asks for it in [flatDartPackages], so the line it
/// crossed is held from then on rather than remembered. A mixed package
/// whose core half has left moves to [flutterAdapters] by hand.
const Map<String, String> flutterLeaks = <String, String>{
  'flutter3d_app':
      'mixed: `Flutter3dView`, `Scene3D`, the declarative widgets, the widget '
      'surfaces and the frame presenters are the adapter; the level loader, '
      'hot swap, storage, diagnostics, the XR session and the choice of '
      'backend are core, held in by `ChangeNotifier`, `ValueListenable`, '
      '`Offset`, `AssetBundle` and `TargetPlatform`',
  'flutter3d_game':
      'the run, the settings, the input map and the visuals are core; '
      '`Color` in the colour roles, `Offset` in mouse capture and drag look, '
      '`ChangeNotifier` in the settings and the captions, Flutter key events '
      'in desktop input, `WidgetsBindingObserver` in autosave and a method '
      'channel in cloud saves hold Flutter in, with `flutter3d_app`, '
      '`pad_input` and `flutter3d_pointer_lock` under it',
  'flutter3d_game_kit':
      '`Haptic` names `HapticFeedback`, `best_run.dart` and `reaction.dart` '
      'import Flutter, and it depends on `flutter3d_app`',
  'flutter3d_game_physics':
      'it names no Flutter itself and resolves it through `flutter3d_game` '
      'and `flutter3d_game_kit`',
  'flutter3d_game_shooter':
      '`hud.dart` is three widgets (`AmmoReadout`, `HealthBar`, `KeyPips`); '
      'the rest of the genre is simulation',
  'flutter3d_game_racing':
      '`hud.dart` is two widgets (`LapReadout`, `PositionReadout`); the rest '
      'of the genre is simulation',
  'flutter3d_game_platformer':
      '`hud.dart` is two widgets (`LivesStrip`, `PurseReadout`); the rest of '
      'the genre is simulation',
  'flutter3d_game_strategy':
      'its library names no Flutter: `bridge.dart` imports `flutter3d` for '
      'names the core declares, and its tests run under `flutter_test`',
  'flutter3d_demo_content':
      'it names no Flutter and resolves it through the shooter and the '
      'strategy genres; its tests run under `flutter_test`',
  'flutter3d_sim_mcp':
      'a server that plays a game, which a host starts with `dart run`; it '
      'reaches Flutter only through `flutter3d_app`',
  'flutter3d_openxr':
      'it names no Flutter itself; its session runs on `flutter3d_app`\'s XR '
      'layer',
  'flutter3d_stereo':
      'the rig and the lesson player are core; `StereoSurface`, '
      '`LessonStereoView` and `HeadTracker.pose` as a `ValueListenable` hold '
      'Flutter in',
  'flutter3d_webgl':
      'the device is core; `WebglFramePresenter`, the widget a frame becomes, '
      'is its one Flutter seam, as `cpu_frame_presenter.dart` was before '
      'mcp-02n moved it into `flutter3d_app`',
  'flutter3d_webgpu':
      'the device is core; `WebgpuFramePresenter` is its one Flutter seam, '
      'as for `flutter3d_webgl`',
  'flutter3d_samples':
      'fixtures, and the SDK is declared only for `flutter.assets`, which '
      '`flutter3d_physics_native` shows needs none',
};

/// Dev dependencies published after the package that names them, as
/// `'<package> -> <dependency>'`, with the reason it is so.
///
/// **The order is set by what a package needs at run time**, which `pub
/// publish` resolves against pub.dev; a dev dependency is resolved too, by
/// pana when it scores the upload, so the order puts it first wherever the
/// graph allows. These are the ones it cannot: a test that proves two
/// packages work together, written in the lower of the two because the
/// higher may not depend on it. Until the later package is up, pana reports
/// the dev dependency as missing and the score waits for its next analysis;
/// nothing a user resolves is affected. The rule `the publishing order names
/// every package` fails on an inversion not here, and on an entry here the
/// order no longer inverts.
const Map<String, String> devDependencyPublishedLater = <String, String>{
  'flutter3d_impeller -> flutter3d_conformance':
      '`compute_gpu_test.dart` holds the device to the compute checks under '
      '`flutter test --enable-impeller`; the suite reaches the simulation '
      'packages, which go up after the backend',
  'flutter3d_post -> flutter3d_conformance_render':
      '`render_conformance_test.dart` holds the post addons\' render steps to '
      'the plugin render checks; the checks run a plugin through the app '
      'layer, which the post package may not depend on',
  'flutter3d_app -> flutter3d_viewer_kit':
      '`scene_widgets_viewer_test.dart` and `model_viewer_test.dart` drive the '
      'orbit widget with a saved bookmark and a cube face; the kit is plain '
      'Dart above the engine and the app layer may not depend on it, so the '
      'bookmark for the test comes from the package above',
  'flutter3d_app -> flutter3d_build':
      '`level_loader_test.dart` loads levels with lightmaps baked for the '
      'test; the baker is a build step and the loader may not depend on a '
      'build tool, so the bake for the test comes from the package above',
  'flutter3d_cpu -> flutter3d_model_core':
      '`render_project_test.dart` renders a modeller\'s project on the '
      'software device; `flutter3d_model_core` may not depend on a backend, '
      'so the proof that the two work together lives in the backend',
  'flutter3d_cpu -> flutter3d_mesh':
      'the same test builds the project it renders from a `ParametricCuboid`',
  'flutter3d_cpu -> flutter3d_particles':
      '`reactive_mask_test.dart` draws an ember through the engine\'s own '
      'particle contributor, which draws through the core on any device',
  'flutter3d_webgl -> flutter3d':
      '`engine_frame_test` drives the real renderer through the backend, the '
      'one thing the backend exists for; the engine sits above every backend',
  'flutter3d_webgpu -> flutter3d':
      'the same: a reflection probe is checked as a picture the engine draws '
      'through this backend',
  // The simulation stands on the physics, which stands on the material
  // catalogue since `flutter3d_matter` came out of it (1.0.0-rc.1), so the
  // simulation and what needs it at run time moved up past the backends and
  // the audio core, which need neither.
  'flutter3d_cpu -> flutter3d_conformance':
      '`conformance_test.dart` runs the contract suite every backend passes; '
      'the suite also checks a plugin through the simulation '
      '(`plugins.dart`), so it stands above the simulation, and a backend '
      'needs only the hardware layer and the shaders',
  'flutter3d_webgl -> flutter3d_conformance':
      'the same contract suite, run against a real WebGL2 context',
  'flutter3d_webgpu -> flutter3d_conformance':
      'the same contract suite, run against the WebGPU backend',
  'flutter3d_wgpu -> flutter3d_conformance':
      'the contract suite\'s compute and sharing checks, run against the '
      'wgpu sidecar',
  'flutter3d_audio_core -> flutter3d_sim':
      '`audio_model_test.dart` installs `AudioPlugin` into an `EngineLoop`; '
      'the mix itself needs only the world\'s air, from `flutter3d_matter`, '
      'and the loop stands above the physics',
  'flutter3d_app -> flutter3d_testing':
      '`terrain_tiles_test.dart` draws the terrain material through the '
      'software stage `flutter3d_testing` provides, and `flutter3d_testing` '
      'needs `flutter3d_app` at run time, so one of the two has to wait',
};

/// Packages the genre rule does not apply to, and why.
const Map<String, String> genreRuleExempt = <String, String>{
  'flutter3d_game_shooter': 'it is a genre; the rule it keeps is isolation',
  'flutter3d_game_platformer': 'it is a genre',
  'flutter3d_game_racing': 'it is a genre',
  'flutter3d_game_strategy': 'it is a genre',
  'flutter3d_demo_content':
      'it is the demo games\' own content — the shooter\'s roster and crypt, '
      'the strategy map\'s world — and unpublished; nothing published may '
      'depend on it',
  // `flutter3d_sim_mcp` used to be here — "it deliberately plays one genre,
  // the shooter". It plays whatever `HeadlessGame` a host hands it now, and
  // the shooter's side of that lives in the shooter, so the rule holds it like
  // any other package.
};

/// Which files of a genre package are allowed to reach a renderer.
///
/// An allowlist rather than a directory rule, so that a second file needing a
/// renderer is a deliberate line here rather than a `mv`. The platformer's list
/// is empty and that is the strongest form of the rule: nothing there draws at
/// all, and it does not depend on `flutter3d`.
const Map<String, Set<String>> genreMayDraw = <String, Set<String>>{
  'flutter3d_game_shooter': <String>{'lib/src/weapon_view.dart'},
  'flutter3d_game_racing': <String>{'lib/bridge.dart'},
  'flutter3d_game_platformer': <String>{},
  'flutter3d_game_strategy': <String>{'lib/bridge.dart'},
};

/// Which files of a genre package belong to its visible half, and so may name
/// Flutter.
///
/// **A genre's simulation is plain Dart in everything but its pubspec.** The
/// package declares `flutter: sdk` because its readouts are widgets, and nothing
/// stopped a widget, a `debugPrint` or a `MediaQuery` from arriving in the
/// simulation beside them — the simulation a server replays and a test steps
/// with no device. So the files that may name Flutter are listed here, the
/// barrel the simulation is imported through may export none of them, and
/// `bridge.dart` is where they are reached from.
///
/// Checked apart from [genreMayDraw], because a widget is Flutter without being
/// a renderer.
const Map<String, Set<String>> genreBridgeHalf = <String, Set<String>>{
  'flutter3d_game_shooter': <String>{
    'lib/bridge.dart',
    'lib/src/hud.dart',
    'lib/src/weapon_view.dart',
  },
  'flutter3d_game_racing': <String>{'lib/bridge.dart', 'lib/src/hud.dart'},
  'flutter3d_game_platformer': <String>{'lib/bridge.dart', 'lib/src/hud.dart'},
  'flutter3d_game_strategy': <String>{'lib/bridge.dart'},
};

/// Genre cameras that do not turn [CameraRig], and why.
///
/// **The seam this protects was already built, which is exactly why it needs a
/// rule.** `FollowCamera` and `ChaseCamera` keep none of the hard parts: the
/// smoothing, the impulse decay, the shake and the pull out of walls all live
/// once, in `flutter3d_camera`'s `CameraRig`, and both genres forward `kick`,
/// `shake`, `widen` and `cut` straight into it. What differs between them is
/// what should differ — where the camera looks for a runner who is turning
/// around, and how a car's heading blends between its velocity and the track.
///
/// Nothing said so. A fourth genre would reach for a camera, find two
/// implementations that look complete, and write a third — smoothing and all —
/// without ever learning that the smoothing was already solved and tested. The
/// arrangement would decay by addition rather than by edit, which is the kind
/// nobody notices in review.
///
/// Scanned over packages *and* applications, because the third camera gets
/// written where a genre starts — in a demo — more readily than in a package
/// that already has one. Taking a file off the rule costs a sentence saying what
/// it does instead: a camera with no subject to follow has no rig to turn, and
/// that is a reason; "it was easier" is not.
const Map<String, String> notARigCamera = <String, String>{
  'flutter3d_camera/lib/flutter3d_camera.dart':
      'the barrel of the virtual cameras, named for its package: it exports '
      'and places nothing. Every camera it exports turns the rig, in '
      '`virtual_camera.dart`, which this rule scans like any other',
  'flutter3d_camera/lib/src/photo_camera.dart':
      'photo mode\'s camera, flown by the player with the world paused: it '
      'follows nothing, so there is no smoothing to share, and a shake or a '
      'kick on a camera lining up a still picture is the one thing it must '
      'not have. It keeps out of walls by sweeping each move, which the rig\'s '
      'ray back from a subject cannot do for a camera with no subject',
  'flutter3d_core/lib/src/engine/render/physical_camera.dart':
      'an exposure, not a camera that moves: an aperture, a shutter time and '
      'an ISO, and the exposure value they make. It has no position, follows '
      'nothing and sits below flutter3d_camera, where the rig is',
  'flutter3d_core/lib/src/engine/scene/camera_node.dart':
      'the scene-graph camera the rig steers, not a camera that follows '
      'anything: it holds the projection and the view, sits below '
      'flutter3d_camera, and could not name CameraRig without inverting the '
      'dependency that makes the rig possible',
  'flutter3d_editor/lib/src/fly_camera.dart':
      'a tool, not a game: it flies where the author points it, so it follows '
      'nothing and has no impulse, no shake and no wall to be pulled out of',
  'flutter3d_core/lib/src/formats/model_camera.dart':
      'data, not a rig: `ModelCamera` is what a glTF file said its camera\'s '
      'projection was — yfov, znear, an aspect ratio that may be absent on '
      'purpose — with no subject to follow and nothing that ever moves it',
  'flutter3d_core/lib/src/formats/gltf/gltf_loader_lights_cameras.dart':
      'reads that same data out of glTF JSON; still nothing to follow',
  'flutter3d_core/lib/src/formats/gltf/gltf_writer_lights_cameras.dart':
      'writes it back; still nothing to follow',
  'flame_flutter3d/lib/src/camera/camera_sync_controller.dart':
      'a mirror, not a rig: it copies one camera\'s position and zoom onto '
      'the other\'s, in whichever direction was asked for, and has no '
      'subject, no impulse and no wall — the smoothing and the pull-out '
      'CameraRig gives a followed subject would be a second opinion about '
      'where the camera already, definitionally, is',
  'flame_flutter3d/lib/src/camera/camera_sync_component.dart':
      'that same mirror called from a Flame component\'s update: it holds a '
      'CameraSyncController and nothing else, so it follows nothing either',
  'flutter3d_showcase/lib/pages/flame/flame_camera_bridge.dart':
      'demonstrates that same mirror, not a rig: the camera it builds is '
      'the one CameraSyncController reads from or writes to directly, with '
      'no subject to follow — a CameraRig here would be steering a camera '
      'the demo is using to test the opposite direction of sync',
  'flutter3d_showcase/lib/pages/formats/gltf_cameras_lights.dart':
      'a page about reading the cameras and lights a glTF file carries, not '
      'a camera that follows anything: it reports what the file said, and has '
      'no subject, no impulse and no wall to be pulled out of',
};

/// Packages the repeatable-step rule does **not** apply to, and why.
///
/// **This was the other way round**, and the file it lives in opens by naming
/// exactly that mistake: the rules used to be a test per package, "and thirteen
/// of twenty-one were not covered because somebody had to remember". The
/// repeatable-step rule was then written as a table of five packages to *scan*
/// — so a new genre, or any new package a fixed step runs through, got no scan
/// for `DateTime.now()` or an unseeded `Random()` until somebody edited the
/// table. The default was exempt, which is the shape that had just been
/// removed.
///
/// It is exclusions now, so a package added tomorrow is covered today, and
/// taking one out of the rule costs a sentence saying why. `_exemptionsResolve`
/// checks this list the way it checks every other: a name here that is not a
/// package is a rule that has outlived its subject.
const Map<String, String> notARepeatableStep = <String, String>{
  'flutter3d_viewer_kit':
      'tools, not a step: a gizmo turns and a navigation cube aims when a '
      'person asks, and the sines that place a ring or an orbit angle are '
      'geometry, not a clock',
  'flutter3d_openxr':
      'a headset\'s session, not a step: it hands the runtime\'s display '
      'time to the frame and paces itself on the runtime\'s clock, which an '
      'XrFrame carries into the run as input',
  'flutter3d_hub':
      'a download and a cache, not a step: a model is fetched before a run '
      'reads it, and the time in a temporary file\'s name only keeps two '
      'writers apart',
  'flutter3d_core':
      'a renderer draws a frame; the clock it reads is the frame\'s. Its '
      'geometry turns a lathe profile with `math.sin` once, when a shape is '
      'built, and its formats slerp between two keys for a frame, on that '
      'same clock',
  'flutter3d_mesh':
      'a mesh, not a step: an extrusion happens when somebody asks for it, and '
      'the arithmetic that places its vertices is the same arithmetic '
      'geometry does one package down',
  'flutter3d_model_core':
      'a document, not a step: a command changes a project when it is run, and '
      'nothing here advances on a clock',
  'flutter3d_impeller': 'a backend, not a step',
  'flutter3d_webgl': 'a backend, not a step',
  'flutter3d_webgpu': 'a backend, not a step',
  'flutter3d_cpu': 'a backend, not a step',
  'flutter3d_hardware': 'the vocabulary a backend implements',
  'flutter3d_conformance': 'a test suite for backends',
  'flutter3d_shaders': 'GLSL and a manifest',
  'flutter3d_samples': 'fixtures',
  'flutter3d_particles':
      'display and preview, not a verified replay: its contributors draw '
      'with the frame\'s own delta, and `flutter3d_model_core`\'s '
      '`BakeParticleSystemJobRequest` steps it at a fixed `dt` only to fill a '
      '`SimulationCache` a modeller scrubs locally — nothing here is a run a '
      'server replays against a client\'s own answer the way `flutter3d_sim`\'s '
      'is, so the platform\'s libm disagreeing with itself across machines has '
      'nothing to fail',
  'flutter3d_testing': 'a test helper',
  'flutter3d_game':
      'a run\'s lifecycle, the screens that run on the frame clock, and '
      'display: it reads devices once a frame, reads a simulation and moves '
      'nodes, loads and saves, and steps nothing itself',
  'flutter3d_app':
      'chooses a device, loads a level into a scene and draws it; steps '
      'nothing',
  'flutter3d_audio': 'display: a mix is recomputed once a frame',
  'flutter3d_audio_core': 'display: a mix is recomputed once a frame',
  'pad_input': 'a device, read once a frame',
  'flutter3d_pointer_lock': 'a platform channel',
  'flutter3d_education_lti':
      'a cloud tool, not a step: an LTI launch is checked against the wall '
      'clock its own `exp`/`iat` claims are written in, and an xAPI statement '
      'or an AGS score carries the moment it was sent; nothing here is a run '
      'a client and a server must replay to the same frame',
  'flutter3d_build':
      'a build-time tool, not a step: `dart run flutter3d_build:convert` reads a '
      'wall clock to report how long a decode or an encode took a human '
      'watching it run, the same way `step_time_trace.dart` does for a '
      'step from outside it — there is no simulation here to replay, only '
      'a CLI printing what it just measured',
  'flutter3d_editor_widgets':
      'a colour swatch, not a step: `ColorField.encodeSrgb`/`decodeSrgb` '
      'convert whatever colour a person is looking at right now, on this '
      'one machine, the same formula and the same exemption '
      '`flutter3d_cpu`\'s own `cpu_shaders_color.dart` already has — never '
      'a run a server replays',
  'flutter3d_lints':
      'a linter: it names the clock, the dice and the machine\'s '
      'transcendentals in order to find them, and runs inside the analysis '
      'server rather than inside any step',
};

/// Applications the two determinism rules do **not** scan, and why.
///
/// **The rules cover `apps/` now** (decision 11 of `tasks/0.9-plugins.md`):
/// a demo is where a game's step is written first, and the shooter's own
/// first clock read was found in one. Excluded here is what steps no run at
/// all: tools a person drives, and pages that show a feature. A demo is never
/// excluded whole; a file of one that draws rather than steps says so in
/// [repeatableStepExempt] or [portableStepExempt], with its reason.
const Map<String, String> notARepeatedApp = <String, String>{
  'flutter3d_editor':
      'a tool: it edits a level on the frame clock, and its Play runs '
      'through `flutter3d_editor_play`, a package both rules scan',
  'flutter3d_modeler':
      'a tool: a model is a document, and the preview it plays is the '
      'modeller\'s own, on the frame clock, with nothing recorded',
  'flutter3d_showcase':
      'pages that each show one feature on the frame clock; none records a '
      'run, and the features they show live in packages both rules scan',
  'flutter3d_lesson_viewer':
      'a viewer: a lesson is a scene a person turns and reads, with nothing '
      'stepped and nothing recorded',
  'flutter3d_stereo_lesson_viewer':
      'the same viewer through a phone holder: a head pose, read once a '
      'frame, turns a scene nothing steps',
};

// What the files of the demos below are, by kind, so a reason is written
// once and read the same everywhere it applies.

/// A file of a demo that only draws.
const String _drawn =
    'draws, aims a camera or names a file for a person; nothing a step runs '
    'reads what it computes';

/// Files inside a scanned package that are allowed to be unrepeatable, and why.
const Map<String, Map<String, String>> repeatableStepExempt =
    <String, Map<String, String>>{
      'flutter3d_window': <String, String>{
        'lib/src/run_windowed.dart':
            'the frame clock of a windowed program, outside every step: it '
            'hands `EngineLoop.frame` the real seconds a `Stopwatch` '
            'measured between displayed frames, as a view\'s ticker does, '
            'and a step still sees only the count of fixed steps the loop '
            'owes',
      },
      'flutter3d_sim': <String, String>{
        'lib/src/save/game_random.dart': 'it is the seeded generator',
        'lib/src/save/step_time_trace.dart':
            'a profiler observing a step from outside it, not a step: '
            '`record` reads a `Stopwatch` to measure how long a caller\'s '
            'step took and writes the answer into a trace nothing in the '
            'simulation reads back, the same one-way relationship '
            '`FrameTimingLog` already has with the render loop it watches',
        'lib/src/loop/isolate_link_native.dart':
            'the frame clock of a simulation in an isolate, outside every '
            'step: it hands `EngineLoop.frame` the real seconds a `Stopwatch` '
            'measured, as a view\'s ticker does, and a step still sees only '
            'the count of fixed steps the loop owes',
      },
      'flutter3d_plugin_runtime': <String, String>{
        'lib/src/wasm/render.dart':
            'a render module runs once a frame on the view, never in a step, '
            'and nothing it keeps is in a save or a digest; on a runtime that '
            'counts no fuel a `Stopwatch` times its frame call, the clock '
            'standing in for the fuel the browser cannot count',
      },
      'flutter3d_net': <String, String>{
        'lib/src/rollback_clock.dart':
            'a profiler observing a rollback from outside its steps: '
            '`RollbackSession.stats` reads a `Stopwatch` to time each step '
            'run again, and the times go into the stats nothing in the '
            'simulation reads back, as `step_time_trace.dart` does for a '
            'step',
      },
      'flutter3d_editor_core': <String, String>{
        'lib/src/editing.dart':
            'the ids of rows a person adds in the editor (`LevelIds.fresh`): '
            'an edit is not a step and nothing replays it, and an id only '
            'has to differ from the level\'s others; the simulation\'s own '
            '`LevelIds.fresh` takes the generator it is handed',
      },
      'flutter3d_mcp': <String, String>{
        'lib/src/kit/loopback_http.dart':
            'the loopback server\'s bearer token, drawn from the system\'s '
            'entropy so no other process on the machine can guess it: it '
            'guards a socket, and nothing a step computes reads it',
        'lib/src/kit/tool_table.dart':
            "`tut-16`'s own `onCall` hook: `ToolTableServer` reads a "
            '`Stopwatch` around a tool\'s own `run`, purely to hand a '
            'caller watching a screen (`ModelerCubit.agentToolCalled`, an '
            'MCP session\'s own tool-call feed) how long that one call '
            'took — nothing a tool\'s own answer reads back, the same '
            'observing-from-outside relationship `step_time_trace.dart` '
            'above already has. `onCall` is null on every server that has '
            'no screen watching (`flutter3d_mcp`\'s own `bin/'
            'model_mcp.dart`, `flutter3d_sim_mcp` included), so nothing '
            'here reaches the clock on a run this table\'s own rule '
            'actually cares about replaying bit-for-bit',
      },
      // The demos, scanned since step 8 of `tasks/0.9-plugins.md`.
      'flutter3d_demo_dungeon': <String, String>{
        'lib/main.dart':
            'a `Stopwatch` timing each live step for the frame overlay, '
            'observing the step from outside as `step_time_trace.dart` '
            'does, and `DateTime.now()` naming a screenshot file',
      },
      'flutter3d_demo_platformer': <String, String>{
        'lib/main.dart': '`DateTime.now()` names a screenshot file',
      },
      'flutter3d_demo_racing': <String, String>{
        'lib/main.dart': '`DateTime.now()` names a screenshot file',
        'lib/src/net_race_session.dart':
            'an unseeded `Random()` makes the five letters of a room code two '
            'people read to each other before a race; nothing in the race '
            'reads it',
        'lib/src/party_report.dart':
            'a `Stopwatch` timing a ping to the other machines and back, '
            'the round trip the party\'s rollback report writes; the ping '
            'goes beside the rollback\'s frames and nothing a step runs '
            'reads the time',
      },
      'flutter3d_demo_sandbox': <String, String>{
        'lib/main.dart': '`DateTime.now()` names a screenshot file',
      },
    };

/// Files in `flutter3d_hardware` allowed to name Flutter, and why.
///
/// **Empty since `GraphicsDevice.present` moved to `presentFrame` in
/// `flutter3d_app` (mcp-01n).** `graphics_device.dart` and
/// `testing_fake_backend.dart` were the only two files this ever excused, both
/// for the same method; nothing here names Flutter now, and this map stays
/// rather than being deleted so a future exception has to be written down
/// again rather than the check quietly reopening.
///
/// The `flutter_gpu` half of that rule has no exceptions and never will. The
/// Flutter half is narrower than it looks: it is there to stop Flutter's
/// vocabulary leaking into this one, and `PixelFormat` is the collision it was
/// written for — already handled by naming ours `TextureFormat`.
///
/// **`package:flutter/` is banned as well as `dart:ui`, on purpose.** Widgets
/// re-export half of `dart:ui`, so a rule naming only `dart:ui` would let the
/// whole of Flutter in through a technicality, and an exemption here would be
/// documenting a loophole rather than a decision.
const Map<String, String> hardwareMayUseFlutter = <String, String>{};

/// Files in `flutter3d` that must still compile with `dart compile exe`, and
/// why — checked **through their imports**, not just their own text.
///
/// **Checked through imports rather than one file's own text is the whole
/// point.** A rule reading a single file's own source for `dart:ui` — this
/// package's `flutter3d_core` used to carry exactly one, for the same reason
/// `frame_resources.dart` needed one before mcp-03n moved it there, and
/// `flatDartPackages` now holds every file in that package to it, not one —
/// would have missed how this actually broke: `mesh_geometry.dart` declared both
/// `MeshGeometry`, which needs no device, and `DeviceMesh`, which holds two
/// buffers a device made. One `flutter3d_hardware` import served both. Through
/// it `geometry.dart` reached `GraphicsDevice`, whose `present` returns a
/// `Widget` — so every file that generated or decoded a mesh reached
/// `package:flutter/widgets.dart`, four hops away and named nowhere.
///
/// Nothing failed on a device, which is why it survived. What failed was
/// `dart compile exe`, where `dart:ui` does not exist: the benchmark stopped
/// building, and the numbers in ARCHITECTURE.md §14 became numbers nobody could
/// re-run. A rule that reads single files would have stayed green throughout.
const Map<String, String> engineCompilesOffDevice = <String, String>{
  'tool/bench/bench.dart':
      'the benchmark is compiled ahead of time on purpose, so that the figures '
      'in ARCHITECTURE.md §14 come from the pipeline a release build uses — a '
      'suite that cannot be compiled produces numbers that cannot be '
      'contradicted',
  // The CPU geometry layer used to be named here, as `lib/src/engine/geometry/
  // geometry.dart`. It is `flutter3d_core`'s geometry library now, in a
  // package with no Flutter SDK in its pubspec at all, and `a flat Dart package
  // resolves without the Flutter SDK` holds it to something stronger than this
  // rule could: not "no import reaches Flutter today" but "no dependency
  // could".
};

/// Sentences that say a number of scenes and are not claims about how many
/// there are, with the fragment that identifies each and why it is spared.
///
/// **The rule reads Dart now, and Dart is where this repository keeps its
/// history.** A comment saying "thirty goldens leaked thirty of them" is right
/// about the afternoon it describes and would be a lie rewritten to say
/// thirty-nine; a comment saying "two goldens caught it at 25% and 0.6%" counts
/// the two that caught a bug, not the set. Both read exactly like the claims the
/// rule exists to recount, and no phrasing tells them apart — which is why this
/// is a table of sentences rather than a cleverer regular expression.
///
/// The key is a fragment of the sentence *as the prose reads*, wrap undone. It
/// has to span the number, and `_exemptionsResolve` checks that it is still in
/// the file: rewrite the sentence and the exemption stops applying, which is the
/// direction that matters. An exemption that outlives its sentence is the rule
/// quietly narrower than it reads.
const Map<String, Map<String, String>>
goldenCountExempt = <String, Map<String, String>>{
  // History: right about the day it describes.
  'packages/flutter3d/example/lib/src/spike/golden_extras.dart':
      <String, String>{
        'all twenty-seven goldens came back byte-identical':
            'the run that found the pool bug, on the day it was run',
      },
  'packages/flutter3d_core/lib/src/engine/render/renderer.dart':
      <String, String>{
        'gives all twenty-seven goldens byte-identical':
            'the experiment that settled the registration order, as it was run',
      },
  'packages/flutter3d/test/xray_test.dart': <String, String>{
    'a call thirty-four goldens were recorded without':
        'the recording those goldens came from; a later set does not '
        'change what that one was recorded without',
  },
  'packages/flutter3d_testing/lib/src/golden.dart': <String, String>{
    'thirty goldens leaked thirty of them':
        'the leak as it was found, and the second number is the first',
  },
  'packages/flutter3d/test/ssao_test.dart': <String, String>{
    'carried "thirty-one goldens" for eight scenes':
        'the wrong number this rule was extended to catch, quoted. Both '
        'numbers in it are about the drift, not about today',
  },
  'packages/flutter3d_webgl/test/bloom_orientation_test.dart': <String, String>{
    'thirty-two goldens did not':
        'the set on the day a flipped blit got past it',
  },
  'packages/flutter3d/example/lib/src/spike/golden_store_io.dart':
      <String, String>{
        'so forty-three scenes meant':
            'the size of the set on the day the dart-define build was '
            'measured and abandoned; the megabytes and the count are both '
            'about that afternoon',
      },
  'tool/structure/rules.dart': <String, String>{
    '"thirty scenes" in `tool/ci.sh`':
        'the three wrong answers this rule was written for, quoted',
    '"twenty-six scenes" in `golden_web.sh`': 'the same three',
    '"32 scenes" in `ARCHITECTURE.md`': 'the same three',
    'still saying "thirty scenes" two recounts later':
        'why the prose pages are scanned, told as what happened',
    'said "thirty-one goldens" for eight scenes':
        'the drift that made the rule read Dart, quoted from the file it '
        'was found in',
  },

  // A subset: the number is right about some of them.
  'packages/flutter3d/example/lib/cpu_main.dart': <String, String>{
    'Two scenes, switched with the space bar':
        'the example application\'s two scenes, which are not a golden set',
  },
  'packages/flutter3d_core/lib/src/formats/lighting_model.dart':
      <String, String>{
        'Two goldens caught it at 25% and 0.6%':
            'the two that caught it, named with what each one showed',
      },
  'packages/flutter3d/test/lighting_model_test.dart': <String, String>{
    'which two goldens found at 25% and 0.6%': 'the same two',
  },
  'packages/flutter3d_cpu/lib/src/cpu_encoder.dart': <String, String>{
    'the twenty-seven scenes that have no mip chain':
        'the scenes without a mip chain, which is fewer than all of them',
  },
  'packages/flutter3d/test/engine_parity_test.dart': <String, String>{
    'the lesson of two goldens that sat at 0.178%':
        'the two that sat under a threshold nobody was reading',
  },
  'packages/flutter3d_webgl/test/engine_parity_test.dart': <String, String>{
    'how two goldens sat under one': 'the same two',
    'the lesson of two goldens that sat at 0.178%': 'the same two',
    'equal on both backends across six scenes': 'the six the atlas appeared in',
  },
  'packages/flutter3d_webgl/lib/engine_shaders.dart': <String, String>{
    'equal on both backends across six scenes':
        'the six the atlas appeared in, restated in each generated shader',
  },
  'packages/flutter3d_webgl/test/cross_backend_test.dart': <String, String>{
    'Seven scenes have been in the second group':
        'the seven that disagreed by whole percents, counted across the life '
        'of this backend rather than today',
    'the three scenes that were exactly': 'the three that were exactly zero',
  },
  // ARCHITECTURE.md's four are the same species, written up rather than in
  // a comment: each counts the scenes one measurement touched.
  'ARCHITECTURE.md': <String, String>{
    'five scenes passed through it': 'the five that passed one merge',
    'Six scenes disagreed by whole percents':
        'the six the third set found on the day it was recorded',
    'the three scenes that were': 'the three that were exactly zero',
    'Six scenes were in whole percents': 'the same six',
    'While WebGPU had 42 of the 43 scenes recorded':
        'the count as it stood on the branch that recorded WebGPU\'s set, '
        'before mesh-overlay existed to make either number bigger',
  },
};

/// Calls that put a document's contents into a world, or dress what it built.
///
/// Each is something a shipped game does exactly once, and a second caller is a
/// second answer to "what is in this level" — which will disagree with the
/// first, not today but on the day somebody adds a field to one of them.
///
/// **Deliberately not the simulation constructors**, and this list was narrowed
/// after they were tried: `slope_test.dart` builds a bare `PlatformerSimulation`
/// on purpose, because it measures the shape of a level's brushes and spawning
/// its entities would put a crate in the way. Those are narrower harnesses, not
/// second assemblies, and a rule calling them offenders is a rule people learn
/// to route around.
const List<String> assemblyCalls = <String>[
  'spawnInto(',
  'startSlot(',
  'ActorVisuals(',
  'FixtureVisuals(',
];

// ------------------------------------------------------------------ the tree

/// The repository root, found by walking up from wherever this was run.
///
/// Walked rather than assumed, so that `dart run tool/structure.dart` works
/// from a subdirectory — which is where somebody chasing one rule will be.
Directory get repositoryRoot {
  var dir = Directory.current;
  while (true) {
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains('name: flutter3d_workspace')) {
      return dir;
    }
    final up = dir.parent;
    if (up.path == dir.path) {
      throw StateError(
        'no flutter3d_workspace pubspec above ${Directory.current.path} — '
        'run this from inside the repository',
      );
    }
    dir = up;
  }
}

/// Every package directory, by name: `packages/*`.
///
/// **`packages/addons/` is still read when it exists.** The game parts and
/// the post-processing families lived there, a directory down, until 1.0.0-rc.1
/// merged them into `flutter3d_game_kit`, `flutter3d_game_ui`,
/// `flutter3d_camera` and `flutter3d_post`; a package put there again is
/// covered by every rule the day it appears.
Map<String, Directory> get packages => <String, Directory>{
  ..._childrenOf('packages'),
  if (Directory('${repositoryRoot.path}/packages/addons').existsSync())
    ..._childrenOf('packages/addons'),
};

/// Every application directory, by name.
Map<String, Directory> get apps => _childrenOf('apps');

Map<String, Directory> _childrenOf(String what) {
  final root = repositoryRoot;
  final entries = Directory('${root.path}/$what')
      .listSync()
      .whereType<Directory>()
      .where((Directory d) => File('${d.path}/pubspec.yaml').existsSync());
  return <String, Directory>{
    for (final dir in entries) dir.path.split(Platform.pathSeparator).last: dir,
  };
}

/// Every `.dart` file under [dir], recursively, skipping build output.
///
/// `build/` and `.dart_tool/` hold copies of the very files being scanned, so a
/// walk that included them would report every offence twice and every path in a
/// form nobody can open.
List<File> dartFilesIn(Directory dir) {
  if (!dir.existsSync()) return const <File>[];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((File f) => f.path.endsWith('.dart'))
      .where(
        (File f) =>
            !f.path.contains(
              '${Platform.pathSeparator}build${Platform.pathSeparator}',
            ) &&
            !f.path.contains('.dart_tool'),
      )
      .toList();
}

/// [file]'s path relative to [dir], in the form the rules and the exemption
/// tables use: forward slashes, no leading dot.
String relative(File file, Directory dir) => file.path
    .substring(dir.path.length + 1)
    .replaceAll(Platform.pathSeparator, '/');

/// The packages whose code writes the engine's wire messages, every `.dart`
/// file under each one's `lib/` and `bin/` read by the rule "an engine wire message carries the
/// reserved key": the network core with its relay, and the turns, the feed
/// and the party built on it.
const List<String> wireEncoders = <String>[
  'flutter3d_net',
  'flame_multiplayer',
];

/// The envelopes a wire wraps every message in, which carry bare keys on
/// purpose, as `<package>/<path>#<keys, sorted>` with why. Everything on
/// such a wire is inside the envelope, so a game's message is in its
/// `body` and never beside its keys.
const Map<String, String> wireFraming = <String, String>{
  'flutter3d_net/lib/src/peer_room.dart#...,body,met,tag':
      'the room\'s hello: every message on a room\'s wire is framed by '
      '`tag`, and the hello is the room\'s own tag',
  'flutter3d_net/lib/src/peer_room.dart#body,tag':
      'a room\'s channel: every message on a room\'s wire is framed by '
      '`tag`, the game\'s inside `body`',
  'flutter3d_net/bin/relay.dart#body,from':
      'the party envelope the relay signs a binary frame into, as it signs '
      'every message it forwards',
};

/// Enums a published package may keep, and why each is machinery.
///
/// **The rule this feeds refuses an enum in a published package**, because a
/// published enum is a closed list somebody else's `switch` is written against:
/// adding a value to it is a breaking change, and for a package whose whole
/// purpose is that other people build on it, that is the wrong shape by
/// default. The audit that produced this table is `doc/boundary-0.5.0.md`.
///
/// What survives since 1.0 is a set closed for good, whose members are fixed by
/// what the type means (a direction, a sign, a yes or a no, a specification's
/// own frozen list), or one nothing outside can reach: private, or exported by
/// no library. The public ones are in [closedForGood] too, which the rule
/// `a public enum or sealed type is decided` reads against the snapshots.
/// Machinery that merely mirrors something (`flutter_gpu`'s state, a document
/// key) was opened rather than kept here, because the thing it mirrors grows.
///
/// A file's entry names each enum and says why. An enum that appears in a
/// published package without a reason here fails the rule, which is the point:
/// the next one has to be argued for rather than typed.
const Map<String, Map<String, String>>
boundaryEnumExempt = <String, Map<String, String>>{
  'flutter3d_shaders/lib/src/kernel/kernel_parser.dart': <String, String>{
    '_Kind':
        'private to the kernel parser: what a token of the source is, which '
        'the lexer writes and the parser reads in the same file, and nothing '
        'outside it can name',
  },
  'flutter3d_lints/lib/src/migration/migration_rule.dart': <String, String>{
    'MigrationKind':
        'private to the package (under src/, exported by no library): the '
        'three things the generated migration table asks of a resolved use. A '
        'new kind comes with the scan that carries it out, in the same '
        'commit, and nothing outside switches over it',
    'MigrationMatch':
        'private to the package for the same reason as MigrationKind: which '
        'uses a manual migration reports, read only by the scan beside it',
  },
  'flame_flutter3d/lib/src/world/grid_mover.dart': <String, String>{
    'GridHeading':
        'closed for good, as `closedForGood` says: the four ways out of a '
        'square cell, and standing still: a square has no fifth side to leave '
        'by',
  },
  'flame_flutter3d/lib/src/transform/object3d_component.dart': <String, String>{
    'SyncDirection':
        'closed for good, as `closedForGood` says: which of the two engines '
        "writes the other's transform: a bridge has two ends, and a write "
        'comes from one of them',
  },
  'flutter3d_education_lti/lib/src/ags_score.dart': <String, String>{
    'AgsActivityProgress':
        'closed for good, as `closedForGood` says: the five values of IMS '
        'Assignment and Grade Services 2.0: the specification carries its own '
        'version, and another value is another version of it',
    'AgsGradingProgress':
        'closed for good, as `closedForGood` says: the five values of IMS '
        'Assignment and Grade Services 2.0: the specification carries its own '
        'version, and another value is another version of it',
  },
  'flutter3d_core/lib/src/formats/gltf/gltf_accessor_type.dart': <String, String>{
    'GltfComponentType':
        "closed for good, as `closedForGood` says: glTF 2.0's own component "
        'types: the specification is versioned, and a file naming another is '
        'not glTF 2.0',
    'GltfAccessorType':
        "closed for good, as `closedForGood` says: glTF 2.0's own accessor "
        'types: the specification is versioned, and a file naming another is '
        'not glTF 2.0',
  },
  'flutter3d_core/lib/src/formats/gltf/gltf_primitive_mode.dart': <String, String>{
    'GltfPrimitiveMode':
        "closed for good, as `closedForGood` says: glTF 2.0's seven primitive "
        'modes, numbered by the format: the specification is versioned, and a '
        'file naming an eighth is not glTF 2.0',
  },
  'flutter3d_core/lib/src/engine/render/shadow_settings.dart': <String, String>{
    'ShadowCasterFaces':
        'closed for good, as `closedForGood` says: front, back or both: every '
        "non-empty set of a triangle's two faces",
  },
  'flutter3d_core/lib/src/engine/render/composite_mix.dart': <String, String>{
    'CompositeView':
        'exported by no library: which buffer the composite shows, each value '
        'a branch in a shader that ships compiled. The set grows (the velocity '
        'view joined it in R1), which is why it may stay an enum only while '
        'no library exports it',
  },
  'flutter3d_core/lib/src/engine/render/parity_scene.dart': <String, String>{
    'ParityScene':
        'exported by no library: names the fixtures this repository compares '
        'across backends. Adding one is recording three golden sets, which is '
        'not something a caller does',
  },
  'flutter3d_core/lib/src/engine/render/renderer_shadow_pass.dart':
      <String, String>{
        '_StaticTile':
            'private to the shadow pass: what a static tile does this frame, one '
            'branch of the pass each',
      },
  'flutter3d_cpu/lib/src/cpu_encoder.dart': <String, String>{
    '_Storage':
        'private to the encoder: the three pixel storages the software '
        'rasteriser keeps a target in',
  },
  'flutter3d_physics/lib/src/collision_wedge.dart': <String, String>{
    'WedgeUphill':
        'closed for good, as `closedForGood` says: the four horizontal '
        'directions of the grid a wedge rises towards: a grid has no fifth',
  },
  'flutter3d_sim/lib/src/level/level_sketch.dart': <String, String>{
    '_Axis':
        'private to the sketch: the two horizontal axes a wall runs along. '
        'There is no third horizontal axis',
  },
  'flutter3d_model_core/lib/src/texture_graph.dart': <String, String>{
    'TextureChannel':
        'closed for good, as `closedForGood` says: r, g, b and a: the four '
        'channels of an RGBA colour',
  },
  'flutter3d_model_core/lib/src/autosave.dart': <String, String>{
    'RecoveryDecision':
        'closed for good, as `closedForGood` says: open the saved file or '
        'offer the autosave: the two answers to whether the autosave is newer',
  },
  'flutter3d_hardware/lib/src/formats.dart': <String, String>{
    'WindingOrder':
        'closed for good, as `closedForGood` says: clockwise or '
        'counter-clockwise: the two orientations a triangle has',
    'CompareFunction':
        'closed for good, as `closedForGood` says: never, always and the six '
        'comparisons: every function from less, equal and greater to pass or '
        'fail',
    'FramebufferOrigin':
        'closed for good, as `closedForGood` says: whether row zero is the '
        'top or the bottom: the sign of the y axis',
  },
  'flutter3d_hardware/lib/src/resources.dart': <String, String>{
    'StorageTextureAccess':
        'closed for good, as `closedForGood` says: read, write, or both: '
        'every non-empty set of the two ways to touch a texel',
  },
  'pad_input/lib/src/gamepad_platform_interface.dart': <String, String>{
    'PadConnection':
        'closed for good, as `closedForGood` says: connected or not: a yes or '
        'a no, kept as two states for which way it changed',
  },
  'flutter3d_pointer_lock/lib/src/pointer_lock_platform_interface.dart':
      <String, String>{
        'CaptureState':
            'closed for good, as `closedForGood` says: captured or released: a '
            'yes or a no, kept as two states for who released it',
      },
};

/// Whole packages whose enums are all machinery, and the one reason each time.
///
/// Empty since 1.0. Three packages used to be here because they mirror
/// something they do not own (`flutter_gpu`'s pipeline state, a gamepad, the
/// browser's pointer lock), but a mirrored set still grows when the thing on
/// the other side does, and that growth is exactly what an enum cannot take
/// in a minor release. What is left of them is one closed enum each, named
/// above with its reason like any other.
const Map<String, String> boundaryEnumPackageExempt = <String, String>{};

/// Files inside a stepped package allowed to call the machine's `dart:math`.
///
/// **The rule and this table are about a run, not about accuracy.** A
/// transcendental in `dart:math` is the host's libm on the VM and the browser's
/// own routine on the web, and `flutter3d_sim/test/parity_test.dart` measured
/// that all ten of them give different bits in the two places — which cost a
/// car twenty-three of forty checkpoints. `Portable` is what a step calls
/// instead; see `flutter3d_sim/lib/src/math/portable_math.dart`.
///
/// Ten rather than nine because of `pow`, which is worth a sentence. On the one
/// machine the sweep first ran on it agreed in both places, and a function that
/// agrees on both runtimes of one machine looks like a function the
/// specification pins. A third machine, an x86-64 Ubuntu, disagreed with both —
/// so the agreement was two runtimes sharing one host's libm rather than a
/// guarantee, and `pow` joined the list a step may not call.
///
/// Everything below is outside a run: it decides what a frame *looks* like, or
/// it runs once before the game ships. Two platforms drawing a lamp a
/// ten-thousandth of a shade apart is not a divergence, and holding a camera to
/// this would be a cost with nothing bought. Each line says which it is, and a
/// file that stops being one of those stops being exempt.
const Map<String, Map<String, String>>
portableStepExempt = <String, Map<String, String>>{
  'flutter3d_wgpu': <String, String>{
    'lib/src/wgpu_draw_device.dart':
        'the drawing device\'s mip arithmetic and its readback\'s colour '
        'conversion: what a frame looks like, which no snapshot or tape '
        'holds; the sidecar\'s compute half is in other files',
    'lib/src/wgpu_formats.dart':
        'reads a half-float readback back into numbers, with powers of two '
        'only: an image a test compares with a tolerance, which no snapshot '
        'or tape holds',
  },
  // The modeller's server was excused whole while it was a package of its
  // own (`notARepeatableStep` said "a server that answers a host"); in
  // `flutter3d_mcp` beside the kit and the level editor's server, the one
  // file that needs it says so.
  'flutter3d_mcp': <String, String>{
    'lib/src/model/render_tool.dart':
        'aims the camera a picture of a model is rendered through for an '
        'agent to look at; a picture is not a run, and nothing replays it',
  },
  'flutter3d_foundation': <String, String>{
    'lib/src/linear_color.dart':
        'the sRGB curve, applied when a colour a person picked enters the '
        'engine or leaves it for a swatch; a colour is what a frame looks '
        'like, and no snapshot or tape holds one',
  },
  'flame_flutter3d': <String, String>{
    'lib/src/debug/hitboxes3d.dart':
        'rings drawn round hitboxes for a person to look at; nothing steps '
        'on a debug line',
    'lib/src/embed/model3d_component.dart':
        'frames a camera on a model drawn into the canvas; the angle is '
        'where the picture is taken from and no run depends on it',
    'lib/src/transform/billboard_atlas.dart':
        'the quad a sprite card is drawn on, stood up once and shared; '
        'nothing steps on a vertex of it',
    'lib/src/transform/sprite_billboard_component.dart':
        'turns a sprite card to face the camera it is seen through; the '
        'component it draws is moved by Flame and never reads the turn',
  },
  'flutter3d_sim': <String, String>{
    'lib/src/world/light_fixture.dart':
        'how bright a lamp looks on a frame, which nothing steps on',
    'lib/src/loop/pace.dart':
        'a dropped-frame meter, measured against the wall clock — it is '
        'already a thing no two machines agree about',
  },
  'flutter3d_game_kit': <String, String>{
    'lib/src/world/daylight.dart':
        'where the sun and the moon stand and how the sky is lit, moved on '
        'the frame for a person to look at; nothing steps on the hour',
    'lib/src/world/horizon.dart':
        'the ground and the sea past the simulated square, built once as '
        'meshes to be drawn; nothing collides with or steps on them',
    'lib/src/ghost/ghost.dart':
        'places the drawn ghost where a recorded track already says it '
        'was; a ghost is not in the collision world and nothing steps on '
        'where it stands',
  },
  'flutter3d_level_scene': <String, String>{
    'lib/src/level_scene.dart':
        'turns a level document into the nodes it is drawn with — meshes, '
        'lights, probes and decals; the simulation reads the document, '
        'never these',
  },
  'flutter3d_camera': <String, String>{
    'lib/src/camera_rig.dart':
        'a camera is where the picture is taken from; no run depends on it',
    'lib/src/photo_camera.dart':
        'flown only while the run is paused for a photo, and nothing it '
        'does reaches a snapshot or a tape',
    'lib/src/framing.dart':
        'where a camera wants to stand to keep its subjects in the picture; '
        'no step reads a camera and no run depends on where one was',
    'lib/src/presets.dart':
        'the genres\' cameras as framings, with the arithmetic they had '
        'before they moved here; a camera, as `chase_camera.dart` was',
    'lib/src/shake.dart':
        'how the view rattles after a blow. Its noise is seeded by the step '
        'so a replay shakes alike, but the shake itself is drawn and never '
        'stepped on, and a last-bit difference between two machines moves '
        'a picture, not a run',
  },
  'flutter3d_effects': <String, String>{
    'lib/src/fire_light.dart':
        'the lumens and colour a flame shows a person, worked out from a '
        'fire the core has already stepped; nothing steps on a light',
    'lib/src/liquid_view.dart':
        'the mist over falling water drawn for a person to look at; the '
        'water itself is the core\'s, already stepped',
    'lib/src/fire_view.dart':
        'tongues of flame, smoke and embers drawn for a person to look '
        'at, from fires the core has already stepped; nothing steps on '
        'a particle of them',
    'lib/src/physics_hearing.dart':
        'how loud the fires and the falls are to a listener, read off '
        'a world the core has already stepped; it steps nothing and '
        'nothing steps on what it says',
    'lib/src/liquid_shapes.dart':
        'the meshes a liquid in a vessel, a jet and its particles are drawn '
        'with, built from what the physics already stepped; nothing steps '
        'on a vertex of them',
  },
  'flutter3d_editor_core': <String, String>{
    'lib/src/picking.dart':
        'where a click points, given a camera. Nothing steps on it: the '
        'answer is compared against the boxes on one machine and then '
        'thrown away, and the document only ever records which box was '
        'chosen',
  },
  'flutter3d_stereo': <String, String>{
    'lib/src/stereo_viewer.dart':
        'the frustum a holder lens gives an eye, worked out on the device '
        'from the size of its own screen. A pose is stepped on; the shape '
        'of the picture around it is not, and two phones disagreeing in '
        'the last bit of a field of view change nothing a replay could '
        'notice',
    'lib/src/head_pose.dart':
        'turns a sensor reading into the frame the eye cameras look '
        'through. The reading is already different on every phone, and a '
        'game that steps on where the head looks steps on the pose it was '
        'handed, not on how it was worked out',
    'lib/src/stereo_rig.dart':
        'turns the stage the eye cameras stand on to a yaw the game has '
        'already stepped; a camera is where the picture is taken from',
  },
  'flutter3d_game_racing': <String, String>{
    'lib/src/sky.dart': 'the colour of the sky',
    'lib/src/chase_camera.dart': 'a camera',
  },
  'flutter3d_game_platformer': <String, String>{
    'lib/src/follow_camera.dart': 'a camera',
  },
  'flutter3d_demo_platformer': <String, String>{
    'lib/src/elements.dart':
        'water, fire and floating wood drawn in a physics world of their '
        'own, which reads the run and never writes to it; the air that '
        'drifts the wood and the lean it is held to steps nothing a '
        'replay or a ghost depends on',
    'lib/src/runner_looks.dart':
        'how the runner is drawn — squash, stretch and lean eased with '
        '`exp` — worked out from a runner the step already moved',
    'lib/src/scarf.dart':
        'the runner\'s scarf, a pose of its own carried behind the drawn '
        'runner and swung by spring bones on the frame; nothing in the step '
        'reads a link of it, and a run steps to the same bytes with it on '
        'or off (test/flourishes_test.dart)',
  },
  // The rest of the demos, scanned since step 8 of
  // `tasks/0.9-plugins.md`. What the scan first found inside a step, or
  // building the world before it, has moved onto `Portable`; what is left
  // here only draws.
  'flutter3d_demo_arcade': <String, String>{
    'lib/src/crafts.dart':
        'turns the model a craft is drawn with to face its course; the '
        'body it draws is stepped elsewhere and never reads the angle',
  },
  'flutter3d_demo_dungeon': <String, String>{
    'lib/src/wooden_props.dart':
        'the lathe of a barrel\'s and its hoops\' meshes, built once and '
        'uploaded to be drawn; nothing in the step reads a vertex of them',
    'lib/src/exit_door.dart':
        'stands the drawn arch where the level says the exit is; the step '
        'reads the exit from the level, never from the model',
    'lib/src/fixture_looks.dart':
        'what a torch, a lamp and a window look like; the fixture itself '
        'and its brightness are the simulation\'s, already stepped',
    'lib/src/crypt_lamps.dart':
        'turns a torch\'s light into an upright tube and a hanging lamp\'s '
        'into a disc facing down: what the dressing draws, which a saved '
        'crypt holds byte for byte the same with it on or off '
        '(test/crypt_dressing_test.dart)',
  },
  'flutter3d_demo_hollow': <String, String>{'lib/main.dart': _drawn},
  'flutter3d_demo_racing': <String, String>{
    'lib/reel_main.dart': _drawn,
    'lib/src/elements.dart':
        'water, fire and dust in a world of their own beside the race, '
        'which reads the cars and never writes to them; the laps, the '
        'ghosts and the demos are stepped without it',
  },
  'flutter3d_demo_reef': <String, String>{
    'lib/reel_main.dart': _drawn,
    'lib/src/diver.dart': _drawn,
    'lib/src/launch.dart': _drawn,
    'lib/src/reef_life.dart': _drawn,
  },
  'flutter3d_demo_river': <String, String>{
    'lib/src/pieces.dart':
        'the yaw a model is drawn at; Flame moves the piece and the '
        'bridge only draws it',
    'lib/src/river_water.dart': _drawn,
    'lib/src/craft.dart':
        'the yaw a craft\'s model is uploaded at, so it faces the way its '
        'body moves; the body is stepped elsewhere and never reads it',
    'lib/src/models.dart': _drawn,
  },
  'flutter3d_demo_sandbox': <String, String>{'lib/src/staging.dart': _drawn},
  'flutter3d_demo_strategy': <String, String>{
    'lib/reel_main.dart': _drawn,
    'lib/src/kit.dart': _drawn,
    'lib/src/effects.dart':
        'the map\'s water, fire and thrown stones drawn and heard from a '
        'world the match has already stepped; it never writes to it',
  },
  'flutter3d_lab_pendulum': <String, String>{
    'lib/main.dart':
        'places the drawn bob where the lab\'s angle says; the angle is '
        'stepped by `flutter3d_education`\'s lab library, which both rules '
        'scan',
  },
  'flutter3d_game_shooter': <String, String>{
    'lib/src/weapon_view.dart':
        'the weapon the player sees, not the one '
        'that fires',
  },
};

/// Getters that answer a vector somebody holds and are right to, by library,
/// with the reason: `a getter hands out a copy of a vector, and a parameter
/// is not kept` reads none of them.
///
/// **Two kinds, and nothing else** (`liveGetterReasonProblem` holds the
/// reasons to them). A chain that ends in another getter which already
/// copies (`rig.eye`, `world.properties.gravity`) answers a copy too; the
/// reason names the getter. And a cache refreshed when it is read, which a
/// public `final` field cannot be, because a field read runs no code: the
/// reason starts "live: the object's own cache, read-only by contract;" and
/// says what the read refreshes, and the getter's doc says the same words
/// (`MeshNode.localBounds` says whose instead: the mesh's, which can be
/// swapped).
/// A vector the object holds and keeps current itself is a public `final`
/// field instead, live by the rule (`CollisionBox.boundsHalfExtents`,
/// `Runner.shove`, `AudioListener.right`).
const Map<String, Map<String, String>>
liveVectorGetterAllowed = <String, Map<String, String>>{
  'flutter3d_core/lib/src/engine/scene/occlusion/occlusion_test.dart':
      <String, String>{
        'OcclusionQueryContext.bounds':
            'live: the object\'s own cache, read-only by contract; the box '
            'the render list asks about now, handed again and again with the '
            'box changed so a question per node allocates nothing, which a '
            'final field could not be',
      },
  // Chains that end in a copy.
  'flutter3d_physics/lib/src/dynamics.dart': <String, String>{
    'Dynamics.gravity': '`WorldProperties.gravity` answers a copy',
  },
  'flutter3d_physics_native/lib/src/native_dynamics.dart': <String, String>{
    'NativeDynamics.gravity': '`WorldProperties.gravity` answers a copy',
  },
  'flutter3d_physics_rapier/lib/src/rapier_dynamics.dart': <String, String>{
    'RapierDynamics.gravity': '`WorldProperties.gravity` answers a copy',
  },
  'flutter3d_sim/lib/src/actors/brain.dart': <String, String>{
    'Mind.focus': '`ActorSystem.focus` answers a copy',
    'Mind.toFocus': '`ActorSystem.toFocus` answers a copy',
    'Mind.heading': '`ActorSystem.heading` answers a copy',
  },
  'flutter3d_game_platformer/lib/src/follow_camera.dart': <String, String>{
    'FollowCamera.eye': '`CameraRig.eye` answers a copy',
    'FollowCamera.target': '`CameraRig.target` answers a copy',
  },
  'flutter3d_game_racing/lib/src/chase_camera.dart': <String, String>{
    'ChaseCamera.eye': '`CameraRig.eye` answers a copy',
    'ChaseCamera.target': '`CameraRig.target` answers a copy',
  },
  'flutter3d_game_shooter/lib/src/first_person_camera.dart': <String, String>{
    'FirstPersonCamera.eye': '`CameraRig.eye` answers a copy',
    'FirstPersonCamera.target': '`CameraRig.target` answers a copy',
  },
  'flutter3d_game_strategy/lib/src/map_camera.dart': <String, String>{
    'MapCamera.focus': '`OverheadFraming.focus` answers a copy',
    'MapCamera.eye': '`CameraRig.eye` answers a copy',
    'MapCamera.target': '`CameraRig.target` answers a copy',
  },
  'flutter3d_game_ui/lib/src/photo_mode/photo_mode.dart': <String, String>{
    'PhotoMode.gaze': '`PhotoCamera.forward` builds a new vector',
  },
  // The caches a field cannot hold: each is refreshed when it is read,
  // and a field would answer whatever the last read left in it.
  'flutter3d_core/lib/src/engine/scene/scene_node.dart': <String, String>{
    'SceneNode.localMatrix':
        'live: the object\'s own cache, read-only by contract; '
        'rebuilt from position, rotation and scale when read after a change',
    'SceneNode.sceneMatrix':
        'live: the object\'s own cache, read-only by contract; '
        'verified against the ancestors\' epoch when read',
    'SceneNode.inverseSceneMatrix':
        'live: the object\'s own cache, read-only by contract; '
        'inverted when read on a new world version',
    'SceneNode.subtreeBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from the children when read on a new epoch',
  },
  'flutter3d_core/lib/src/engine/scene/camera_node.dart': <String, String>{
    'CameraNode.viewMatrix':
        'live: the object\'s own cache, read-only by contract; '
        'the node\'s inverse world matrix, inverted when read',
  },
  'flutter3d_core/lib/src/engine/scene/mesh_node.dart': <String, String>{
    'MeshNode.localBounds':
        'live: the mesh\'s own bounds, read-only by contract; the mesh can '
        'be swapped, and a field would keep the old one\'s box',
    'MeshNode.sceneBounds':
        'live: the object\'s own cache, read-only by contract; '
        'refreshed when read after the transform or the mesh changed',
    'MeshNode.ownBounds':
        'live: the object\'s own cache, read-only by contract; '
        'the world bounds, refreshed when read',
    'MeshNode.sceneBoundsCenter':
        'live: the object\'s own cache, read-only by contract; '
        'refreshed with the world bounds when read',
    'MeshNode.sceneNormalMatrix':
        'live: the object\'s own cache, read-only by contract; '
        'inverted and transposed when read on a new world version',
  },
  'flutter3d_core/lib/src/engine/scene/instanced_mesh_node.dart':
      <String, String>{
        'InstancedMeshNode.localBounds':
            'live: the object\'s own cache, read-only by contract; '
            'gathered from the instances when read after they changed',
      },
  'flutter3d_core/lib/src/engine/scene/line_strip_node.dart': <String, String>{
    'LineStripNode.localBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from the points when read',
  },
  'flutter3d_core/lib/src/engine/scene/point_cloud_node.dart': <String, String>{
    'PointCloudNode.ownBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from the points when read after they changed',
  },
  'flutter3d_particles/lib/src/ribbon_trail.dart': <String, String>{
    'RibbonTrailNode.localBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from the trail\'s points when read',
  },
  'flutter3d_particles/lib/src/particle_trails.dart': <String, String>{
    'ParticleTrailsNode.localBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from every trail\'s points when read',
  },
  'flutter3d_core/lib/src/engine/scene/line_set_node.dart': <String, String>{
    'LineSetNode.localBounds':
        'live: the object\'s own cache, read-only by contract; '
        'gathered from the points drawn when read',
  },
  'flutter3d_core/lib/src/engine/scene/morph_state.dart': <String, String>{
    'MorphState.growth':
        'live: the object\'s own cache, read-only by contract; '
        'summed from the weights when read after they changed',
  },
};

/// Members that keep a vector they were passed, by library, with the reason.
const Map<String, Map<String, String>> keptVectorParameterAllowed =
    <String, Map<String, String>>{
      'flutter3d_core/lib/src/engine/scene/occlusion/occlusion_test.dart':
          <String, String>{
            'OcclusionQueryContext(bounds)':
                'a question the engine makes about a box it owns, and asks '
                'again with the next box: a copy would be an allocation per '
                'node per frame, for `OcclusionQueryContext.bounds`\'s reason',
          },
      'flutter3d_game_kit/lib/src/reactions/reaction.dart': <String, String>{
        'Felt.kick(by)':
            'a `const` value type, which takes ownership of the vector its '
            'constructor is given (CONTRACTS "Who owns a vector")',
      },
    };

/// Libraries that are where a substance's numbers are written, whole, each
/// with its reason: `a world's gravity, air and sea are read from the
/// world` reads none of them.
const Map<String, String> worldLiteralCatalogues = <String, String>{
  'flutter3d_matter/lib/src/materials/materials.g.dart':
      'the material catalogue, generated from its data: f3d.air\'s density, '
      'f3d.seawater\'s, a law\'s points at 20 °C and the sources quoting '
      'them are what the rule sends a reader to',
  'flutter3d_lints/lib/src/migration/table.g.dart':
      'the migration table, generated from lib/migrations/*.yaml: a '
      'required parameter added since a release carries the value an old '
      'call got by default, which migrate writes into that call',
};

/// Where a world's or a substance's number may be written as a literal, by
/// file, by literal, with the reason.
///
/// **Each default is written once, where it is defined** — a world's in
/// `standard_world.dart`, a substance's on its preset — and everything else
/// reads the world or the preset. What is left here is the definitions
/// themselves, a law's own constant — the air a correlation was fitted in,
/// which no world's air may change — and numbers that only look like one of
/// a world's: a reason says which.
const Map<String, Map<String, String>>
worldLiteralExempt = <String, Map<String, String>>{
  'flutter3d_matter/lib/src/standard_world.dart': <String, String>{
    '9.81': 'the definition of standardGravity',
    '293.15': 'the definition of standardAirTemperature',
    '1.204': 'the definition of standardAirDensity',
    '101325.0': 'the definition of standardAtmosphere',
    '343.0': 'the definition of standardSpeedOfSound',
  },
  // A game's own world, set once where it stages (decision 1 of
  // tasks/1.0-physics-audit.md): everything in that game reads it from
  // the world these build.
  'flutter3d_game_shooter/lib/src/shooter_world.dart': <String, String>{
    '24.0': 'the shooter\'s world, `shooterWorld`, set where it stages',
  },
  'flutter3d_game_platformer/lib/src/runner.dart': <String, String>{
    '24.0': 'the platformer\'s world, `platformerWorld`, set where it stages',
  },
  'flutter3d_game_racing/lib/src/racing_world.dart': <String, String>{
    '20.0': 'the racing game\'s world, `racingWorld`, set where it stages',
  },
  'flutter3d_sim/lib/src/procgen/erosion.dart': <String, String>{
    '4.0':
        'an erosion drop\'s unitless gain on its fall, a parameter of the '
        'algorithm and not any world\'s gravity',
  },
  'flutter3d_core/lib/src/engine/animation/graph/spring_bone_goal.dart':
      <String, String>{
        '1.0':
            'a spring joint\'s default gravityDir, straight down as the '
            'VRM format writes it: a unit direction scaled by the joint\'s '
            'own gravityPower, not any world\'s gravity',
      },
  'flutter3d_effects/lib/src/liquid_view.dart': <String, String>{
    '1.2':
        'the air in `mistShare`\'s correlation: the density the '
        'handbook\'s fit was made in (DOE-HDBK-3010-94, eq. 3-13), part '
        'of that law and not of any world\'s air',
  },
  'flutter3d_showcase/lib/pages/animation/spring_bones.dart': <String, String>{
    '1.5':
        'a ponytail\'s spring gravity, the `gravityPower` its spring '
        'bones are pulled down with in metres a second squared; a '
        'look of the hair, not any world\'s gravity, and the head '
        'that carries it stands 1.5 m up',
  },
  'flutter3d_demo_platformer/lib/src/run_elements.dart': <String, String>{
    '1.204':
        'the cistern water\'s red absorption, per metre — a colour, '
        'which shares its digits with the air\'s density and nothing else',
  },
};

/// Where each property of a world and each group of a material is read, as
/// `package/lib/...`: one library of a package other than
/// `flutter3d_matter` that reads it, for `every world property and material
/// group has a reader`. One is enough; it is the proof that the number goes
/// somewhere, not a list of every use.
const Map<String, String> propertyReaders = <String, String>{
  'WorldProperties.gravity':
      'flutter3d_physics_native/lib/src/native_dynamics.dart',
  'WorldProperties.gravityMagnitude':
      'flutter3d_physics/lib/src/cloth/cloth_settings.dart',
  'WorldProperties.wind': 'flutter3d_physics/lib/src/cloth/cloth_settings.dart',
  'WorldProperties.airDensity':
      'flutter3d_physics/lib/src/cloth/cloth_settings.dart',
  'WorldProperties.airDensityOverride':
      'flutter3d_game_racing/lib/src/vehicle/sphere_vehicle.dart',
  'WorldProperties.airTemperature':
      'flutter3d_physics_native/lib/src/native_world.dart',
  'WorldProperties.airPressure':
      'flutter3d_physics_native/lib/src/native_world.dart',
  'WorldProperties.airHumidity':
      'flutter3d_physics/lib/src/fluid/fluid_air.dart',
  'WorldProperties.medium': 'flutter3d_sim/lib/src/level/level.dart',
  'WorldProperties.profile':
      'flutter3d_physics/lib/src/cloth/cloth_settings.dart',
  'WorldProperties.speedOfSound': 'flutter3d_audio_core/lib/src/spatial.dart',
  'WorldProperties.geoOrigin': 'flutter3d_app/lib/src/xr/xr_anchor.dart',
  'PhysicalMaterial.mechanical':
      'flutter3d_physics/lib/src/cloth/cloth_settings.dart',
  'PhysicalMaterial.fluid': 'flutter3d_physics/lib/src/fluid/fluid_medium.dart',
  'PhysicalMaterial.thermal':
      'flutter3d_physics_native/lib/src/native_world.dart',
  'PhysicalMaterial.acoustic':
      'flutter3d_game/lib/src/visuals/sound_occlusion.dart',
  'PhysicalMaterial.optical': 'flutter3d_level_scene/lib/src/level_scene.dart',
  'PhysicalMaterial.electrical':
      'flutter3d_physics_native/lib/src/native_world.dart',
  'PhysicalMaterial.inelastic': 'flutter3d_physics/lib/src/impact_loss.dart',
};

/// Properties with no reader yet, with what would read one.
///
/// **A to-do list, not an exemption**, like [hookParametersPending]: the
/// rule passes these while no library reads them and fails on an entry once
/// one is named in [propertyReaders], so the list only shrinks. A property
/// added from now on is not added here; it comes with its reader.
const Map<String, String> propertyReadersPending = <String, String>{};

/// The packages and applications that promise WCAG 2.2 at level AA, with
/// what the promise covers (decision 34 of the readiness review).
///
/// **A promise a rule can see.** For each, `a package that promises WCAG AA
/// keeps it` reads its libraries — no colour typed outside
/// [accessibleColorsAllowed], no pinned text size, no `TextPainter` without
/// a scaler, no control a screen reader cannot name, no animation in a
/// library that never asks for reduced motion — and finds its
/// `test/accessibility_test.dart`, which `tool/ci.sh` runs in every package and
/// application that carries one. The demo games are best effort and are not
/// here.
const Map<String, String> accessibleUis = <String, String>{
  'flutter3d_game_ui':
      'every widget around a game: the heads-up display, the touch '
      'controls, the settings, the screens, photo mode and sharing',
  'flutter3d_lesson_viewer':
      'the lesson viewer for the laboratory audience: Semantics on every '
      'control, the textScaler, the focus order and the reduced-motion flag',
  'flutter3d_lab_pendulum':
      'the pendulum laboratory: its length as a slider a screen reader and '
      'a keyboard reach, the pause for reduced motion',
};

/// Where a package of [accessibleUis] may type a colour in, by file under
/// the package, with the reason.
const Map<String, String> accessibleColorsAllowed = <String, String>{
  'flutter3d_game_ui/lib/src/theme/game_ui_theme.dart':
      'the tokens themselves, held to their ratios over any frame by '
      '`GameUiTheme.contrastPairs` and the accessibility test',
  'flutter3d_game_ui/lib/src/theme/contrast.dart':
      'the arithmetic: the clear background a pair defaults to, and the '
      'colour a blend makes',
  'flutter3d_lesson_viewer/lib/src/lesson_theme.dart':
      'the viewer\'s tokens themselves, each in one of `LessonTheme.pairs`, '
      'held to its ratio over any frame by test/theme_contrast_test.dart',
  'flutter3d_lab_pendulum/lib/src/lab_theme.dart':
      'the lab\'s tokens themselves, each in one of `LabTheme.pairs`, held '
      'to its ratio over any frame by test/theme_contrast_test.dart',
};

/// Applications whose promise is not kept yet, with when it will be.
///
/// **A to-do list, not an exemption**, like [propertyReadersPending]: the
/// rule fails on an entry that already carries
/// `test/accessibility_test.dart`, so it moves to [accessibleUis] the day it can be held.
const Map<String, String> accessibleUisPending = <String, String>{};

/// Fixtures a format's reader is held to beyond its one per version: a
/// section added at a version, which a file of every version since has to
/// carry, by the format's name in [versionedFormats], with the version it
/// came in and the fixture's path, `<N>` standing for the version.
const Map<String, Map<String, ({int since, String fixture})>>
formatSectionFixtures = <String, Map<String, ({int since, String fixture})>>{
  '.f3d': <String, ({int since, String fixture})>{
    'physicalMaterials, section 36': (
      since: 2,
      fixture: 'packages/flutter3d_core/test/fixtures/v<N>/physical.f3d',
    ),
  },
};

/// The container formats whose fixtures are read for their section kinds,
/// by suffix: the reader declaring the kinds, the class they are constants
/// of, and the directory the fixtures are under. Every constant has to be
/// in the directory of some fixture there.
const Map<String, ({String reader, String className, String fixtures})>
sectionedFormats =
    <String, ({String reader, String className, String fixtures})>{
      '.f3d': (
        reader: 'packages/flutter3d_core/lib/src/formats/f3d/f3d_format.dart',
        className: 'F3dSection',
        fixtures: 'packages/flutter3d_core/test/fixtures',
      ),
      '.f3dproj': (
        reader: 'packages/flutter3d_model_core/lib/src/project_format.dart',
        className: 'ProjectSection',
        fixtures: 'packages/flutter3d_model_core/test/fixtures',
      ),
    };

/// A file format a 1.x build promises to keep reading: where its reader
/// declares the version it writes, which constant that is, and the fixture
/// minted at each version, with `<N>` standing for the version. [since] is
/// the oldest version the reader opens — 1 for every format so far.
typedef VersionedFormat = ({
  String reader,
  String constant,
  String fixture,
  int since,
});

/// **Every versioned format, and the fixture each of its versions is read
/// from** — decision 8 of `tasks/1.0-stability.md`. A 1.x engine reads every
/// 1.x file, so a version bump without a fixture is a promise nobody can
/// check; the rule that reads this fails on the bump, not on somebody's disk.
///
/// Keyed by the name a person calls the format. Paths are from the
/// repository root.
const Map<String, VersionedFormat> versionedFormats = <String, VersionedFormat>{
  '.f3d': (
    reader: 'packages/flutter3d_core/lib/src/formats/f3d/f3d_format.dart',
    constant: 'f3dVersion',
    fixture: 'packages/flutter3d_core/test/fixtures/v<N>/box.f3d',
    since: 1,
  ),
  '.fmat': (
    reader: 'packages/flutter3d_core/lib/src/formats/fmat/fmat.dart',
    constant: 'fmatVersion',
    fixture: 'packages/flutter3d_core/test/fixtures/v<N>/brass.fmat',
    since: 1,
  ),
  '.f3dmat': (
    reader:
        'packages/flutter3d_core/lib/src/formats/material_language/'
        'material_parser.dart',
    constant: 'materialLanguageVersion',
    fixture: 'packages/flutter3d_core/test/fixtures/v<N>/rim_glow.f3dmat',
    since: 1,
  ),
  // `EditMesh.toBytes`, the bytes a `.f3dproj` carries its meshes in, held
  // apart so a bump of the mesh's own number needs a file of its own.
  'edit mesh': (
    reader: 'packages/flutter3d_mesh/lib/src/edit_mesh.dart',
    constant: '_version',
    fixture: 'packages/flutter3d_mesh/test/fixtures/v<N>/cube.f3dmesh',
    since: 1,
  ),
  '.f3dsplat': (
    reader: 'packages/flutter3d_core/lib/src/formats/splat/splat_octree.dart',
    constant: 'splatOctreeVersion',
    fixture: 'packages/flutter3d_core/test/fixtures/v<N>/one.f3dsplat',
    since: 1,
  ),
  'F3SB shader bundle': (
    reader: 'packages/flutter3d_hardware/lib/src/shader_bundle.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_hardware/test/fixtures/v<N>/effects.f3shaders',
    since: 1,
  ),
  '.f3dtrace': (
    reader: 'packages/flutter3d_hardware/lib/src/trace/trace.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_hardware/test/fixtures/v<N>/frame.f3dtrace',
    since: 1,
  ),
  '.f3dproj': (
    reader: 'packages/flutter3d_model_core/lib/src/project_format.dart',
    constant: 'projectVersion',
    fixture:
        'packages/flutter3d_model_core/test/fixtures/v<N>/workshop.f3dproj',
    since: 1,
  ),
  'level': (
    reader: 'packages/flutter3d_sim/lib/src/level/level.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/first.level.json',
    since: 1,
  ),
  'visibility table': (
    reader: 'packages/flutter3d_sim/lib/src/level/level_visibility.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/deep.visibility.json',
    since: 1,
  ),
  'lightmap': (
    reader: 'packages/flutter3d_sim/lib/src/level/lightmap.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/room.lightmap.bin',
    since: 1,
  ),
  'save': (
    reader: 'packages/flutter3d_sim/lib/src/save/snapshot.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/save.json',
    since: 1,
  ),
  '.f3drun': (
    reader: 'packages/flutter3d_sim/lib/src/save/demo.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/run.f3drun',
    since: 1,
  ),
  'input tape': (
    reader: 'packages/flutter3d_sim/lib/src/input/input_tape.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/input.tape.json',
    since: 1,
  ),
  'action map': (
    reader: 'packages/flutter3d_game/lib/src/input/action_map.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_game/test/fixtures/v<N>/controls.actions.json',
    since: 1,
  ),
  'strategy match .f3drun': (
    reader: 'packages/flutter3d_game_strategy/lib/src/order_tape.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_game_strategy/test/fixtures/v<N>/match.f3drun',
    since: 1,
  ),
  'share bundle': (
    reader: 'packages/flutter3d_sim/lib/src/share/share_bundle.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/first.share.json',
    since: 1,
  ),
  'telemetry upload': (
    reader: 'packages/flutter3d_sim/lib/src/telemetry/telemetry_upload.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_sim/test/fixtures/v<N>/upload.json',
    since: 1,
  ),
  '.f3dfx': (
    reader: 'packages/flutter3d_particles/lib/src/effect_document.dart',
    constant: 'formatVersion',
    fixture: 'packages/flutter3d_particles/test/fixtures/v<N>/blast.f3dfx',
    since: 1,
  ),
  '.f3dplugin': (
    reader: 'packages/flutter3d_plugin_runtime/lib/src/data/data_plugin.dart',
    constant: 'formatVersion',
    fixture:
        'packages/flutter3d_plugin_runtime/test/fixtures/v<N>/glow.f3dplugin',
    since: 1,
  ),
  'track': (
    reader: 'packages/flutter3d_game_racing/lib/src/track_reader.dart',
    constant: 'formatVersion',
    fixture:
        'packages/flutter3d_game_racing/test/fixtures/v<N>/ring.track.json',
    since: 1,
  ),
  // The physics core's world snapshot, by its major: a world of every
  // subsystem, in each precision the core steps in, restored and stepped to
  // a recorded digest by test/snapshot_fixture_test.dart and
  // csrc/tests/test_snapshot_fixture.c.
  'native physics snapshot (f32)': (
    reader: 'packages/flutter3d_physics_native/lib/src/core/constants.dart',
    constant: 'snapshotFormatVersion',
    fixture:
        'packages/flutter3d_physics_native/test/fixtures/v<N>/'
        'world.f32.snapshot',
    since: 1,
  ),
  'native physics snapshot (f64)': (
    reader: 'packages/flutter3d_physics_native/lib/src/core/constants.dart',
    constant: 'snapshotFormatVersion',
    fixture:
        'packages/flutter3d_physics_native/test/fixtures/v<N>/'
        'world.f64.snapshot',
    since: 1,
  ),
};

/// Where a file format's code lives, for the rule that keeps enum ordinals
/// out of files: a directory (every Dart file under it) or one file, from the
/// repository root.
///
/// A binary format is where an ordinal hides best, because nothing reads
/// the number back as a word; the JSON formats write words from their wire
/// tables and are held by the envelope's own tests.
const List<String> formatCodePaths = <String>[
  'packages/flutter3d_core/lib/src/formats/f3d',
  'packages/flutter3d_core/lib/src/formats/fmat',
  'packages/flutter3d_hardware/lib/src/trace/trace.dart',
  'packages/flutter3d_hardware/lib/src/shader_bundle.dart',
  'packages/flutter3d_model_core/lib/src/project_format.dart',
  'packages/flutter3d_core/lib/src/engine/animation/graph/animation_graph_json.dart',
  'packages/flutter3d_game/lib/src/config/color_vision_setting.dart',
  'packages/flutter3d_game/lib/src/input/action_map.dart',
];

/// A `.name` the format paths write as a code, as `path: expression`, each
/// with why that name is the format's code rather than a Dart identifier.
const Map<String, String> formatNamesAllowed = <String, String>{
  'packages/flutter3d_core/lib/src/engine/animation/graph/animation_graph_json.dart: '
          'p.type.name':
      '`AnimationParameterType` is a class whose constants spell their '
      'word in the constructor (`AnimationParameterType._(\'float\', …)`): '
      'the name is that literal, the format\'s code, and renaming the Dart '
      'constant leaves it alone',
  'packages/flutter3d_core/lib/src/engine/animation/graph/animation_graph_json.dart: '
          'comparison.name':
      '`AnimationComparison` spells its word in its constructor as '
      '`AnimationParameterType` does: the literal is the code',
  'packages/flutter3d_game/lib/src/input/action_map.dart: action.name':
      'an action\'s name is the game\'s own string (`AxisAction(\'move\')`), '
      'given when the action is made, not a Dart identifier',
  'packages/flutter3d_game/lib/src/input/action_map.dart: actions.name':
      'an action set\'s name is the game\'s own string, as an action\'s is',
  'packages/flutter3d_core/lib/src/formats/fmat/lighting_json.dart: '
          'model.name':
      'a lighting model\'s registered name, `<namespace>.<Name>`, which the '
      'contract makes the word a file names it by (CONTRACTS, "A lighting '
      'model is"); a plugin\'s model is a string its manifest declares, '
      'not a constant of ours',
  'packages/flutter3d_model_core/lib/src/project_format.dart: model.name':
      'the same registered lighting model name, written as `.fmat` and '
      '`.f3d` write it',
};

/// Libraries that play a recorded run's tape as it is, by path from the
/// repository root, with the reason: the rule
/// `a recorded run is played only on the simulation it was recorded on`
/// lets each of these through, and fails on one that no longer needs it.
const Map<String, String> uncheckedTapePlaybacks = <String, String>{
  'packages/flutter3d_sim/lib/src/input/input_tape.dart':
      'the checked constructor itself, which plays the tape after '
      '`demo.checkSimulation`',
  'packages/flutter3d_game_strategy/lib/src/order_tape.dart':
      'the checked constructor itself, which plays the tape after '
      '`demo.checkSimulation`',
  'packages/flutter3d_sim/lib/src/telemetry/resimulation.dart':
      'only for a game that names no simulation (`HeadlessGame.simulation` '
      'null), whose tapes are played and let the checkpoints speak; a game '
      'that names one is refused as `ResimulationOnOtherSimulation` first',
  'packages/flutter3d_testing/lib/src/test_replay.dart':
      'only for a tape that names no simulation, recorded before they had '
      'numbers: its checkpoints speak for it',
  'packages/flutter3d_testing/lib/src/replay_golden.dart':
      'only when the caller gives no `simulation`, having checked the run '
      'itself; given one, the playback checks it',
  'packages/flutter3d_testing/lib/src/replay_pacing.dart':
      'after `demo.checkSimulation` when a `simulation` is given, once for '
      'every pass, since the tape is played again each one',
};

/// Snapshots a published library builds from another's data without its
/// `requires`, by `path#argument` (the argument as written, whitespace
/// folded), with the reason.
const Map<String, String> snapshotsWithoutRequires = <String, String>{
  'packages/flutter3d_sim/lib/src/loop/genre_plugin.dart#data.cast<String, Object?>()':
      '`runStateOf`: one part\'s data, the genre\'s own, which goes back '
      'through the genre; the other parts\' plugins stay in the loop\'s '
      'capture, and a run state is digested whole, so carrying the loop\'s '
      'list would move every checkpoint a tape was recorded with',
  'packages/flutter3d_game/lib/src/run/run_part.dart#data.cast<String, Object?>()':
      '`runStateIn`, for the reason `runStateOf` gives',
  'packages/flutter3d_sim/lib/src/loop/run_loop.dart#data.cast<String, Object?>()':
      '`RunLoop`\'s part restoring the run, which is handed one part\'s data '
      'after the loop\'s restore has answered the capture\'s `requires`; and '
      '`saveIn`, for the reason `GenrePlugin.runStateOf` gives',
  'packages/flutter3d_conformance/lib/src/plugins/plugin_checks.dart#start.data':
      '`rewindWorld` on a loop built without the plugin under test: the '
      'check compares the world the two loops share and leaves the '
      'plugin\'s state out on purpose, as its doc says',
};

/// Formats declared with a `FormatSpec` and no fixture, by id, with the
/// reason. Short on purpose: a format a 1.x build reads needs a file minted
/// at each version.
const Map<String, String> formatWithoutFixture = <String, String>{};

/// Libraries outside the simulation stack that still read a run's live
/// world, by `package/path`, with the work that takes each off the list.
const Map<String, String> readsSimulationWorld = <String, String>{
  'flutter3d_effects/lib/src/elements.dart':
      'the elements\' view and hearing take the native world itself; they '
      'move to probes and published components when probes land',
  'flutter3d_demo_hollow/lib/src/show.dart':
      'the valley\'s show hears its rollers\' contacts and follows its bombs '
      'from the run\'s world, which the valley steps in the isolate it '
      'draws in; it moves to probes when the valley publishes its car and '
      'its volcano',
};

/// Version constants that number something other than a file a reader opens,
/// by `path#constant`, with the reason.
const Map<String, String> notAVersionedFormat = <String, String>{
  'packages/flutter3d_game_strategy/lib/src/simulation_version.dart#version':
      'a part of the strategy game\'s `SimulationVersion`, the number a '
      'recorded match is checked against, and no file: the match tape '
      '(`strategy match .f3drun`) is the file, with its own fixtures',
  'packages/flutter3d_build/lib/src/plugin_author_server.dart#_reportVersion':
      'the newest `f3d.conformance` report this server reads; the format is '
      'declared, with its fixtures, by flutter3d_conformance\'s '
      '`conformanceReportFormat`',
  'packages/flutter3d_physics_native/lib/src/liquid_lanes_native.dart#'
          '_expectedVersion':
      'the version of the C the binding is written against, matched exactly '
      'as an ABI number is; no file a reader opens',
  'packages/flutter3d_foundation/lib/src/expressions/expression_ast.dart#expressionLanguageVersion':
      'the expression language, which is text inside other formats (an '
      '`f3d.rule`, a physical law, a data plugin, an experiment) and no file '
      'a reader opens: each embedding format carries its own version and '
      'fixtures, and a new word arrives with a bump of every one of them. '
      'Its words are in packages/flutter3d_foundation/api/'
      'expression_language.vocabulary, held to its base by the rule `a '
      'language\'s vocabulary grows only with its version`',
  'packages/flutter3d_app/lib/src/diagnostics/parity_probe.dart#fileVersion':
      'the parity probe\'s report, written into a bug report for a person or '
      'a tool to read; nothing in the engine reads one back',
  'packages/flutter3d_shaders/lib/src/kernel_version.dart#kernelLanguageVersion':
      'the kernel language, which is source text inside a bundle\'s kernel '
      'section and no file a reader opens: the section has its own version '
      '(`kernelSectionVersion`, with its fixture), and a source of a newer '
      'language is refused by `ComputeKernel.parse`, which a test holds. '
      'Sources of every version it reads are under '
      'packages/flutter3d_shaders/test/fixtures/kernel/v<N>/, and '
      'test/kernel_version_fixtures_test.dart runs each as it ran',
  'packages/flutter3d_shaders/lib/src/kernel_version.dart#kernelLanguageFirstVersion':
      'the kernel language version a source without a `kernel` line is, '
      'for the reason `kernelLanguageVersion` gives',
  'packages/flutter3d_hub/lib/src/hub_reference.dart#maxVersion':
      'the largest version of a model on the hub a reference can name, '
      'which is no file a reader opens: the reference format itself has no '
      'version and never gains one, and its fixture is '
      'test/fixtures/references.json',
  'packages/flutter3d_core/lib/src/formats/material_language/material_ast.dart#materialLanguageFirstVersion':
      'a version of `.f3dmat` that `f3dmatFormat` already lists, the one a '
      'file with no version line is; its fixture is v1/rim_glow.f3dmat',
  'packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart#materialLanguageStagesVersion':
      'the `.f3dmat` version that brought the stages, one `f3dmatFormat` '
      'already lists; its fixture is v2/rim_glow.f3dmat',
  'packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart#materialLanguageUpdatesVersion':
      'the `.f3dmat` version that brought a material\'s own version, one '
      '`f3dmatFormat` already lists; its fixture is v3/rim_glow.f3dmat',
  'packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart#materialLanguageStandardVersion':
      'the `.f3dmat` version that opened the standard model to a material, '
      'one `f3dmatFormat` already lists; its fixtures are v4/rim_glow.f3dmat '
      'and v4/sheen_standard.f3dmat',
  'packages/flutter3d_core/lib/src/formats/material_language/material_parser.dart#materialLanguageFrameVersion':
      'the `.f3dmat` version that brought the frame\'s time, the camera, '
      'globals and the five builtins, 5, which is `materialLanguageVersion` '
      'and one `f3dmatFormat` already lists; its fixtures are under v5/',
  'packages/flutter3d_core/lib/src/formats/material_language/material_ast.dart#materialLanguageVariantsVersion':
      'the `.f3dmat` version from which a vertex block has its instanced '
      'and lightmapped halves, 3, one `f3dmatFormat` already lists; its '
      'fixture is v3/rim_glow.f3dmat',
  'packages/flutter3d_core/lib/src/formats/material_language/material_ast.dart#firstMaterialVersion':
      'a material\'s own version counts its parameters\' changes, written '
      'inside the `.f3dmat` file and beside an instance in a level, and is '
      'no file a reader opens',
  'packages/flutter3d_foundation/lib/src/expressions/expression_bytecode.dart#expressionBytecodeVersion':
      'the version of an internal bytecode no file carries in 1.0: it is '
      'compiled in memory and run there, and becomes a format, with '
      'fixtures, only when a minor publishes it',
  'packages/flutter3d_sim/lib/src/ecs/snapshots.dart#changesVersion':
      'a part version inside a run\'s snapshot, not a file: the run format '
      '(`f3d.run`) is the file, and its v5 fixture carries a capture at this '
      'part version while v1 to v4 carry the older one',
  'packages/flutter3d_editor_widgets/lib/src/dock_layout.dart#formatVersion':
      'the editor\'s panel arrangement, a per-person convenience file: one '
      'that does not read, or is newer, is the default layout, so there is '
      'no older file a release has to go on opening',
  'packages/flutter3d_build/lib/src/pipeline_version.dart#'
          'assetPipelineVersion':
      'a cache stamp: a mismatch reconverts the asset from its source, and '
      'there is no file of its own to read',
  'packages/flutter3d_core/lib/src/formats/splat/splat_spz.dart#'
          'spzLatestVersion':
      'SPZ is another project\'s format; the number is the newest of its '
      'versions this decoder knows, and its own suite reads each of them',
  'packages/flutter3d_shaders/lib/src/wgsl_section.dart#sectionVersion':
      'a section inside an F3SB bundle, a build artifact: flutter3d_build '
      'puts the number in the stamp it rebuilds bundles on, and a newer one '
      'is refused as stale',
  'packages/flutter3d_webgpu/lib/src/webgpu_loaded_shaders.dart#'
          'sectionVersion':
      'the reader of the section above, held equal to it by '
      '`wgsl_section_test.dart`; refused as stale, never kept',
  'packages/flutter3d_build/lib/src/cli_contract.dart#cliJsonVersion':
      'the shape of what `flutter3d --json` prints, read off stdout by a '
      'script and never opened as a file; it is written in the envelope '
      'every document carries, and the keys it covers are snapshotted in '
      '`api/flutter3d_build.cli` (`cliJsonBodies`)',
  'packages/flutter3d_build/lib/src/migrate/project.dart#lintsMigrateJsonVersion':
      'the newest shape of what `flutter3d_lints:migrate --json` prints that '
      '`flutter3d migrate` reads off its stdout, never a file; it is the '
      'envelope\'s `version`, and the keys are snapshotted in '
      '`flutter3d_lints/api/flutter3d_lints.cli`',
  'packages/flutter3d_lints/lib/src/migration/migrate_cli.dart#migrateJsonVersion':
      'the shape of what `flutter3d_lints:migrate --json` prints, read off '
      'stdout by `flutter3d migrate` and never opened as a file; it is '
      'written in the envelope, and the keys it covers are snapshotted in '
      '`api/flutter3d_lints.cli` (`migrateJsonBody`)',
  'packages/flutter3d_voxel/lib/src/voxel_terrain.dart#generatorVersion':
      'the version of the drawing seeded terrain is made with, saved inside '
      'a voxel world beside the seed; the world document is the format '
      '(`VoxelWorld.format`, with its fixture), and a newer drawing is '
      'refused because its edits would land on other blocks',
  'packages/flutter3d_hardware/lib/src/shader_bundle.dart#'
          'materialSectionVersion':
      'a section inside an F3SB bundle; the bundle\'s own fixture carries it '
      'at version 1, and the build stamp rebuilds a bundle when it moves',
  'packages/flutter3d_hardware/lib/src/shader_bundle.dart#'
          'kernelSectionVersion':
      'a section inside an F3SB bundle, versioned inside it as the material '
      'section is; a newer one is refused as stale, and a bundle is a build '
      'artifact the build remakes',
};

// ------------------------------------------------------- 1.0: base classes

/// The fake each edge seam ships, as `<package>:<class>`: the class a
/// test makes in place of what stands behind the seam.
///
/// **An edge is where the engine waits on the world**: a seam with a member
/// answering a `Future` or a `Stream`, or one over `PlatformInterface`
/// (`edgeSeamsIn`). The simulation itself is `final` and is tested for
/// real, on a tape; an edge is `abstract base`, so a test cannot `implements`
/// it, and a mocking library cannot either. So the engine ships the
/// stand-in, beside the seam where its package is above the test kit or a
/// plugin of its own, and in `flutter3d_testing` for the seams a game's
/// simulation meets. A seam can be named here without being found by shape,
/// as `EduDataSource` is: a sensor read synchronously, once a step.
const Map<String, String> edgeFakes = <String, String>{
  'OpenXrRuntime': 'flutter3d_openxr:FakeOpenXrRuntime',
  'HubTransport': 'flutter3d_hub:MemoryHubTransport',
  'HubCache': 'flutter3d_hub:MemoryHubCache',
  'SimulationHandle': 'flutter3d_testing:ScriptedSimulation',
  'TelemetrySink': 'flutter3d_testing:RecordingTelemetrySink',
  'EduDataSource': 'flutter3d_testing:ScriptedDataSource',
  'AssetSource': 'flutter3d_testing:MemoryAssetSource',
  'HubServer': 'flutter3d_testing:FakeHubServer',
  'AudioBackend': 'flutter3d_audio_core:SilentBackend',
  'GraphicsDevice': 'flutter3d_hardware:FakeBackend',
  'DeviceClassMemory': 'flutter3d_core:InMemoryDeviceClassMemory',
  'PluginSource': 'flutter3d_plugin_runtime:MemoryPluginSource',
  'PeerWire': 'flutter3d_net:LoopbackWire',
  'Storage': 'flutter3d_app:MemoryStorage',
  'BinaryStorage': 'flutter3d_app:MemoryBinaryStorage',
  'PhotoShelf': 'flutter3d_app:MemoryPhotoShelf',
  'XrSession': 'flutter3d_app:FakeXrSession',
  'XrSwapchain': 'flutter3d_app:FakeXrSwapchain',
  'CloudSaveStore': 'flutter3d_game:MemoryCloudSaves',
  'MouseCapture': 'flutter3d_game:ScriptedMouseCapture',
  'GamepadPlatform': 'pad_input:ScriptedGamepad',
  'PointerLockPlatform': 'flutter3d_pointer_lock:ScriptedPointerLock',
  'HeadTracker': 'flutter3d_stereo:ScriptedHeadTracker',
  'PlayedGame': 'flutter3d_editor_play:ScriptedPlayedGame',
  'LoopRegistry': 'flutter3d_plugin_api:TestLoop',
  'EventRegistry': 'flutter3d_plugin_api:TestEvents',
  'ComponentRegistry': 'flutter3d_plugin_api:TestComponents',
};

/// Published packages whose `lib/` may throw a bare `FormatException` (the
/// rule `the engine refuses bytes with its own format exceptions`), each
/// with why.
const Map<String, String> bareFormatThrowsAllowed = <String, String>{
  'flutter3d_build':
      'the command-line tool: a bad option, a define or a report file is '
      'refused with a sentence the command prints, and no caller catches it '
      'by type',
  'flutter3d_conformance':
      'the conformance harness reading its own report files in a test run, '
      'where the failure is the test\'s',
};

/// Packages, or `package:Name`, whose main library may declare a
/// `Scripted…` or `Fake…` class (the rule `a stand-in lives in
/// testing.dart, not in the main library`), each with why.
const Map<String, String> standInInMainLibraryAllowed = <String, String>{
  'flutter3d_testing':
      'the test kit itself: every class it ships is a stand-in, and a game '
      'takes it as a dev dependency',
  'flutter3d_editor_play:ScriptedPlayedGame':
      're-exported from `attach.dart`, the library with no `dart:io` a '
      'browser test imports; `testing.dart` imports `dart:io`, and the '
      'package is outside the 1.0 promise',
};

/// Seams `edgeSeamsIn` finds by shape that ship no fake, each with why a
/// test needs none.
///
/// Keep this to seams whose waiting is the engine's own work rather than
/// the world's: a decoder that answers later because it decodes on another
/// isolate is tested on real bytes, read through a fake source.
const Map<String, String> edgesWithoutFakes = <String, String>{
  'PadDevice':
      'an edge only since `rumble` answers later; `PadDevice.platform` reads '
      'and rumbles through `pad_input`\'s `GamepadPlatform`, whose '
      '`ScriptedGamepad` stands in for the controller, and a test that '
      'drives a pad extends `PadDevice` with a `read` of its own',
  'ModelDecoder':
      'decodes bytes it is handed, later only because it may decode on '
      'another isolate; a test decodes real bytes, read through '
      '`MemoryAssetSource`',
  'TextureCodec':
      'decodes an image it is handed, on another isolate when it can; a test '
      'decodes real bytes',
  'CheckedModelWriter':
      'encodes a model to bytes in memory, and writes no file; a test reads '
      'its output back',
  'ComputeStep':
      'a render node that records work on a device; the device is the edge, '
      'and `FakeBackend` or `cpuTestDevice` stands in for it',
  'Flutter3dPlugin':
      'the plugin contract: a test installs the plugin into a real '
      '`EngineLoop` and steps it, which is the point of the contract',
  'SimulationBakeRequest':
      'bakes a simulation on the processor, later only because it is long; '
      'a test runs the bake',
  'EditorImporter':
      'turns bytes it is handed into a model; a test imports real bytes',
  'RunSession':
      'a game extends it with its own levels; what it waits on is `SaveFile` '
      'over a `Storage`, and `MemoryStorage` stands in for that',
  'PhotoSaving':
      'opened by a `PhotoShelf` and never made by a caller; '
      '`MemoryPhotoShelf` hands out the one a test needs',
};

/// `interface class` types that stay interfaces, by name, with the reason.
///
/// Decision 5 of `tasks/1.0-api-review.md`: a type somebody outside
/// implements is an `abstract base class` with default bodies, so a member
/// added in a minor release breaks nobody. The exceptions are pure markers
/// and value shapes, which have nothing to add and have to be implementable
/// beside a base class the implementer already extends. Keep this short:
/// every entry is a type that can never grow, or one whose every member
/// has a body and which a mixin has to `implements`.
///
/// The to-do list the rule started with (every interface on 2026-10-08) is
/// gone: its last three, `Bridged3d`, `Drawn3d` and `StepFollower`, are
/// base mixin classes now.
const Map<String, String> interfaceClassAllowed = <String, String>{
  'StepClock':
      'a mixin class without base, because `HasFixedStep` is a clock and a '
      'mixin, which can only write `implements StepClock`; a base clock '
      'would make every game that mixes it in base or final. Every member '
      'has a body, so a clock mixed in keeps compiling when one is added; '
      '`HasFixedStep` is in this package and moves with it',
  'WgpuSurface':
      'flutter3d_wgpu: a handle the drawing device hands out from `createSurface` and implements itself, in the library that holds its images; an application calls it and never writes one, so a member added later breaks no implementation outside the package',
};

/// The bases code outside this repository implements, by name, with the
/// package whose snapshot declares each and the seam it is.
///
/// **Decision 6 of `tasks/1.0-stability.md`, one list.** Outside code may
/// implement the HAL, physics backends, audio, decoders and writers, network
/// transports, storage and plugins, and new members on these arrive only
/// with a default. Each is an `abstract base class` an outside class
/// `extends`, so a member added with a body breaks nobody and one added
/// without a body breaks every implementation. The rule `a base implemented
/// outside gains a member only with a body` reads this list against the
/// snapshots at the newest release tag, and `examples/outside_bases` holds
/// one minimal implementation of each, written as from outside, which the
/// `analyze` step of CI compiles.
///
/// `StepClock` is not one of decision 6's seams: it is the Flame bridge's
/// clock, a mixin class a game mixes in. It is listed because a game outside
/// writes `with StepClock` as it writes `extends` against the rest, and
/// `interfaceClassAllowed` lets it stay a mixin class on the promise that
/// every member it has carries a body; this is what holds that promise.
const Map<String, ({String package, String seam})> implementedOutside =
    <String, ({String package, String seam})>{
      'GraphicsDevice': (
        package: 'flutter3d_hardware',
        seam: 'the HAL: a drawing device',
      ),
      'PhysicsBackend': (
        package: 'flutter3d_physics',
        seam: 'a physics backend',
      ),
      'AudioBackend': (
        package: 'flutter3d_audio_core',
        seam: 'audio: a mixer behind the engine',
      ),
      'ModelDecoder': (package: 'flutter3d_core', seam: 'a model decoder'),
      'ModelWriter': (package: 'flutter3d_core', seam: 'a model writer'),
      'PeerWire': (
        package: 'flutter3d_net',
        seam: 'a network transport between peers',
      ),
      'HubTransport': (
        package: 'flutter3d_hub',
        seam: 'a network transport to the model hub',
      ),
      'Storage': (package: 'flutter3d_app', seam: 'storage for documents'),
      'TelemetrySink': (
        package: 'flutter3d_sim',
        seam: 'a network transport: where telemetry uploads go',
      ),
      'Flutter3dPlugin': (package: 'flutter3d_plugin_api', seam: 'a plugin'),
      'GenrePlugin': (package: 'flutter3d_sim', seam: 'a plugin: a genre'),
      'LightingModelAddon': (
        package: 'flutter3d_core',
        seam: 'a plugin: lighting models',
      ),
      'RenderStepAddon': (
        package: 'flutter3d_core',
        seam: 'a plugin: render steps',
      ),
      'StepClock': (
        package: 'flame_flutter3d',
        seam: 'not decision 6: the Flame clock a game mixes in',
      ),
    };

/// Exceptions not yet named `…Exception`, by name, with who renames them.
///
/// **A to-do list, not an exemption**, like the interface list the
/// base-class rule started with: decision
/// H of `tasks/1.0-arch-review.md` names every thrown type `…Exception`, and
/// the last two (`GpuUnavailable`, `RenderRefusal`) are `…Exception` now.
/// The entry goes when its type is renamed (the rule fails on an entry no
/// snapshot declares), and a new exception is named `…Exception` from the
/// start, so the list stays empty.
const Map<String, String> exceptionNamePending = <String, String>{};

// ------------------------------------------------- 1.0: closed sets

/// Public enums and sealed types that stay closed, by name, with the reason
/// no member can ever be added to them.
///
/// **Item 5 of what a 1.x minor cannot fix** (`tasks/1.0-stability.md`): a
/// value added to a public `enum`, or a subtype to a public `sealed` class,
/// breaks every exhaustive `switch` somebody wrote against it, so it can only
/// come in a major. Under strict semver that freezes the type for the life of
/// 1.x. A type earns a place here only when a new member would change what
/// the type means: a direction, a sign, the two answers of a yes or a no, a
/// fixed mathematical set, a specification's own frozen list with its own
/// version. Everything that names a kind, a tier, a reason, a phase, a mode,
/// a refusal, a placement, a backend, a format or a policy is open, and is in
/// [openedSets] instead. Each type here says the same in its own doc.
const Map<String, String> closedForGood = <String, String>{
  'AgsActivityProgress':
      'the five values of IMS Assignment and Grade Services 2.0: the '
      'specification carries its own version, and another value is another '
      'version of it',
  'AgsGradingProgress':
      'the five values of IMS Assignment and Grade Services 2.0: the '
      'specification carries its own version, and another value is another '
      'version of it',
  'CaptureState':
      'captured or released: a yes or a no, kept as two states for who '
      'released it',
  'CompareFunction':
      'never, always and the six comparisons: every function from less, equal '
      'and greater to pass or fail',
  'DemoRead':
      'found or not read: the two answers to whether a document holds a run, '
      'with the reason inside the refusal, as `SaveRead`',
  'FramebufferOrigin':
      'whether row zero is the top or the bottom: the sign of the y axis',
  'GltfAccessorType':
      "glTF 2.0's own accessor types: the specification is versioned, and a "
      'file naming another is not glTF 2.0',
  'GltfComponentType':
      "glTF 2.0's own component types: the specification is versioned, and a "
      'file naming another is not glTF 2.0',
  'GltfPrimitiveMode':
      "glTF 2.0's seven primitive modes, numbered by the format: the "
      'specification is versioned, and a file naming an eighth is not glTF '
      '2.0',
  'GridHeading':
      'the four ways out of a square cell, and standing still: a square has '
      'no fifth side to leave by',
  'LevelPatchResult':
      'patched or refused: the two answers to whether a patch applies, with '
      'the reason inside the refusal',
  'PadConnection':
      'connected or not: a yes or a no, kept as two states for which way it '
      'changed',
  'ProjectRead':
      'opened or refused: the two answers to whether a file could be read, '
      'with the reason inside the refusal',
  'RecoveryDecision':
      'open the saved file or offer the autosave: the two answers to whether '
      'the autosave is newer',
  'SaveRead':
      'found or not read: the two answers to whether a document holds a save, '
      'with the reason inside the refusal',
  'SaveUpgrade':
      'upgraded or refused: the two answers to whether a save can be carried '
      'forward, with the reason inside the refusal',
  'ScrubAnswer':
      'moved or refused: the two answers to whether a scrub landed, with the '
      'reason inside the refusal',
  'ServiceAnswer':
      'done or refused: the two answers a service gives, with the reason '
      'inside the refusal',
  'ShadowCasterFaces':
      "front, back or both: every non-empty set of a triangle's two faces",
  'StorageTextureAccess':
      'read, write, or both: every non-empty set of the two ways to touch a '
      'texel',
  'SyncDirection':
      "which of the two engines writes the other's transform: a bridge has "
      'two ends, and a write comes from one of them',
  'TapeBisection':
      'agree or diverge: the two answers to whether two tapes play alike, '
      'with where inside the divergence',
  'TextureChannel': 'r, g, b and a: the four channels of an RGBA colour',
  'WedgeUphill':
      'the four horizontal directions of the grid a wedge rises towards: a '
      'grid has no fifth',
  'WindingOrder':
      'clockwise or counter-clockwise: the two orientations a triangle has',
};

/// Public types that were an `enum` or a `sealed` class and were opened
/// before 1.0, by name, with the package and the shape they took.
///
/// **A record of a decision, and a guard on it.** Each was decided open: an
/// enum became a class with `static const` members and a private constructor
/// (the shape `DeviceFeature` has, keeping `values`, `name`, `byName` and the
/// enum's `toString`), a sealed result or command became an `abstract final`
/// hierarchy this package alone grows, and the texture graph's nodes an
/// `abstract base class` with a visitor. The rule fails on a name here that a
/// snapshot declares as an `enum` or `sealed` again, and on a name no
/// snapshot declares at all.
const Map<String, String> openedSets = <String, String>{
  'ActionKind': 'flutter3d_sim: a class with constants',
  'AnimationCondition': 'flutter3d_core: an abstract final hierarchy',
  'AnimationGoal': 'flutter3d_core: an abstract final hierarchy',
  'AnimationInterpolation': 'flutter3d_core: a class with constants',
  'AnimationPath': 'flutter3d_core: a class with constants',
  'AnimationPointerProperty': 'flutter3d_core: a class with constants',
  'AnimationPointerTarget': 'flutter3d_core: a class with constants',
  'AnimationWrap': 'flutter3d_core: a class with constants',
  'AuditCheck': 'flutter3d_model_core: a class with constants',
  'BehaviorStatus': 'flutter3d_sim: a class with constants',
  'BlendFactor': 'flutter3d_hardware: a class with constants',
  'BlendOperation': 'flutter3d_hardware: a class with constants',
  'CloudFetch': 'flutter3d_game: an abstract final hierarchy',
  'CloudPut': 'flutter3d_game: an abstract final hierarchy',
  'CompositePart': 'flutter3d_game: a class with constants',
  'ConflictPolicy': 'flutter3d_game: a class with constants',
  'CsgOperation': 'flutter3d_mesh: a class with constants',
  'CullMode': 'flutter3d_hardware: a class with constants',
  'DebrisStatic': 'flutter3d_physics_native: an abstract final hierarchy',
  'DepthRange': 'flutter3d_hardware: a class with constants',
  'DiagnosticView': 'flutter3d_sim_mcp: a class with constants',
  'DocumentCommand': 'flutter3d_editor_core: an abstract final hierarchy',
  'EditorCommand': 'flutter3d_editor_core: an abstract final hierarchy',
  'ElementLevel': 'flutter3d_mesh: a class with constants',
  'ExportFormat': 'flutter3d_model_core: a class with constants',
  'ExportResult': 'flutter3d_model_core: an abstract final hierarchy',
  'FeatureStability': 'flutter3d_hardware: a class with constants',
  'FuzzTransform': 'flutter3d_conformance: an abstract final hierarchy',
  'Geometry': 'flutter3d_model_core: an abstract final hierarchy',
  'GeometryUsage': 'flutter3d_hardware: a class with constants',
  'IndexType': 'flutter3d_hardware: a class with constants',
  'InputAction': 'flutter3d_sim: an abstract final hierarchy',
  'LoadAction': 'flutter3d_hardware: a class with constants',
  'LtiLaunchException': 'flutter3d_education_lti: an abstract final hierarchy',
  'LtiMessageType': 'flutter3d_education_lti: a class with constants',
  'MapMode': 'flutter3d_hardware: a class with constants',
  'MaterialHintKind': 'flutter3d_core: an abstract final hierarchy',
  'MaterialMap': 'flutter3d_core: a class with constants',
  'MaterialStatement': 'flutter3d_core: an abstract base class with a visitor',
  'MeshAttribute': 'flutter3d_mesh: a class with constants',
  'MeshDomain': 'flutter3d_mesh: a class with constants',
  'MinMagFilter': 'flutter3d_hardware: a class with constants',
  'MipFilter': 'flutter3d_hardware: a class with constants',
  'ModelCameraProjection': 'flutter3d_core: an abstract final hierarchy',
  'ModelCommand': 'flutter3d_model_core: an abstract final hierarchy',
  'ModelWriteFormat': 'flutter3d_core: a class with constants',
  'Modifier': 'flutter3d_mesh: an abstract final hierarchy',
  'NumberUnit': 'flutter3d_editor_widgets: a class with constants',
  'ObjNormals': 'flutter3d_core: a class with constants',
  'OriginPlacement': 'flutter3d_model_core: a class with constants',
  'PadAxis': 'pad_input: a class with constants',
  'ParamHint': 'flutter3d_model_core: an abstract final hierarchy',
  'ParametricShape': 'flutter3d_mesh: an abstract final hierarchy',
  'Piece': 'flutter3d_editor_core: a class with constants',
  'PipelineStatistic': 'flutter3d_hardware: a class with constants',
  'PlaneAxis': 'flame_flutter3d: a class with constants',
  'PlayState': 'flutter3d_editor_play: an abstract final hierarchy',
  'PlaytestOutcome': 'flutter3d_sim_mcp: a class with constants',
  'PolygonMode': 'flutter3d_hardware: a class with constants',
  'PrimitiveType': 'flutter3d_hardware: a class with constants',
  'ProfileTarget': 'flutter3d_model_core: a class with constants',
  'RagdollJoint': 'flutter3d_physics_native: an abstract final hierarchy',
  'ReactiveShape': 'flutter3d_core: a class with constants',
  'ReadingPredicate': 'flutter3d_sim_mcp: an abstract final hierarchy',
  'RecipeCategory': 'flutter3d_mesh: a class with constants',
  'Resimulation': 'flutter3d_sim: an abstract final hierarchy',
  'ResizeFilter': 'flutter3d_model_core: a class with constants',
  'ResourceOrigin': 'flutter3d_core: a class with constants',
  'ResourceSize': 'flutter3d_core: an abstract base class with a visitor',
  'RunStatus': 'flutter3d_game: an abstract final hierarchy',
  'SamplerAddressMode': 'flutter3d_hardware: a class with constants',
  'SamplerBorderColor': 'flutter3d_hardware: a class with constants',
  'SaveResolution': 'flutter3d_sim: a class with constants',
  'SelectionMode': 'flutter3d_model_core: a class with constants',
  'ShadowCasting': 'flutter3d_sim: a class with constants',
  'SplatColorSpace': 'flutter3d_core: a class with constants',
  'SplatComposite': 'flutter3d_core: a class with constants',
  'StencilOperation': 'flutter3d_hardware: a class with constants',
  'StepAuthor': 'flutter3d_model_core: a class with constants',
  'StlNormals': 'flutter3d_core: a class with constants',
  'StorageMode': 'flutter3d_hardware: a class with constants',
  'StoreAction': 'flutter3d_hardware: a class with constants',
  'StrategyOrder': 'flutter3d_game_strategy: an abstract final hierarchy',
  'SurfaceAlphaMode': 'flutter3d_core: a class with constants',
  'TemporalClip': 'flutter3d_core: a class with constants',
  'TextureBlendMode': 'flutter3d_model_core: a class with constants',
  'TextureDimension': 'flutter3d_hardware: a class with constants',
  'TextureEncoding': 'flutter3d_model_core: a class with constants',
  'TextureFileFormat': 'flutter3d_model_core: a class with constants',
  'TextureNode': 'flutter3d_model_core: an abstract base class with a visitor',
  'TextureSampleKind': 'flutter3d_hardware: a class with constants',
  'TextureType': 'flutter3d_hardware: a class with constants',
  'TextureValueType': 'flutter3d_model_core: a class with constants',
  'TransformPivot': 'flutter3d_model_core: a class with constants',
  'TransformSpace': 'flutter3d_model_core: a class with constants',
  'UpAxis': 'flutter3d_model_core: a class with constants',
  'VertexStepMode': 'flutter3d_hardware: a class with constants',
  'WgpuWindowHandle': 'flutter3d_wgpu: an abstract final hierarchy',
  'WindowEvent': 'flutter3d_window: an abstract final hierarchy',
};

/// Sealed types whose conversion belongs to a later step, by name, with who
/// converts them.
///
/// **A to-do list, not an exemption**, like the base-class rule's was: the rule
/// passes these while they are sealed and fails on an entry once its type is
/// not, so the list only shrinks. A new closed set is not added here.
const Map<String, String> closedSetPending = <String, String>{};

/// Hooks whose methods take more than one parameter, each with why
/// (amendment 2 of the field review). Keyed `Class.member`, or `Class` for
/// every member of a class.
///
/// **A list of reasons, not a list of debts.** A hook's method takes one
/// context object that can gain members; an entry here is a class whose
/// methods are a fixed shape no minor will grow, or that nobody outside the
/// engine implements. [hookParametersPending] holds the debts.
const Map<String, String> hookParametersAllowed = <String, String>{
  'HubCache.write':
      'flutter3d_hub: a cache keeps a file under its hash, the shape of a key-value store\'s put; a later minor adds members with default bodies',
  'HubTransportRequest.onProgress':
      'flutter3d_hub: bytes so far and bytes in all, as `HttpClientResponse`\'s progress and `AssetRead`\'s callback are',
  'CellStreamer.cellsWithin':
      'flutter3d_core: the cells within a radius of a point, a function of the two, the shape `WorldCellGrid.cellsWithin` has as a tear-off',
  'CellStreamer.distanceTo':
      'flutter3d_core: a cell\'s distance from a point, a function of the two, the shape `WorldCellGrid.distanceTo` has as a tear-off',
  'GrassGround.mask':
      'flutter3d_game_kit: a painted mask\'s value at x and z, a function of the point, as a heightfield\'s sample',
  'GrassGround.slope':
      'flutter3d_game_kit: the ground\'s slope at x and z, a function of the point, as a heightfield\'s sample',
  'OpenXrRuntime.waitFrame':
      'flutter3d_openxr: `xrWaitFrame`, which takes nothing the session knows',
  'OpenXrRuntime.pollEvents':
      'flutter3d_openxr: `xrPollEvent`, which takes nothing',
  'OpenXrRuntime.beginSession':
      'flutter3d_openxr: `xrBeginSession`, whose view configuration the runtime chose when the session was made',
  'OpenXrRuntime.dispose':
      'flutter3d_openxr: ends the instance it holds; there is nothing a caller could hand it',
  'OpenXrRuntime.endSession':
      'flutter3d_openxr: `xrEndSession`, which takes nothing',
  'OpenXrRuntime.requestExit':
      'flutter3d_openxr: `xrRequestExitSession`, which takes nothing',
  'ModelViewer3D.errorBuilder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`, as `Model3D.errorBuilder`; the failure is the object that grows',
  'ModelViewer3D.progressBuilder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`; `ModelViewerProgress` is the object that grows',
  'ModelViewer3D.arButtonBuilder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`; what is handed is the object that grows',
  'FakeXrSession.hitTest':
      'flutter3d_app: a test\'s scripted answer to a ray, the session\'s last frame and the request, the two things a hit is worked out from',
  'FakeXrSession.hitsFor':
      'flutter3d_app: a test\'s scripted answer, for FakeXrSession.hitTest\'s reason',
  'BothSidesShade':
      'flutter3d_cpu: the shading of one light on both sides of a surface, in the shape of the GLSL function it transcribes',
  'DeviceReadings.sample':
      'flutter3d_app: the platform call it mirrors, which takes nothing',
  'ActionBinding.withSource':
      'flutter3d_game: a binding copied with another source and part, a value\'s own copyWith',
  'AnimationPointerSink':
      'flutter3d_core: a pointer track\'s path and its sampled values, set per channel per frame, for AnimationTarget\'s reason',
  'AnimationTarget':
      'flutter3d_core: a node\'s transform as a player drives it, set per channel per frame as a vector\'s three components so a sampled frame allocates nothing',
  'BackendOpener':
      'flutter3d_hardware: opening a backend at a surface\'s size, the one shape every backend\'s `open` has; the hardware interface, for GraphicsDevice\'s reason',
  'BinaryStorage': 'flutter3d_app: a key and its bytes, for Storage\'s reason',
  'LiquidPairLoops':
      'flutter3d_physics_native: a loop over pairs of neighbours as flat buffers and their lengths, the shape the kernels bind and the C lanes take, called several times a substep; a context object each call would be an allocation in the hottest loop the liquid has, and an executor is the engine\'s own',
  'BridgeSpace':
      'flame_flutter3d: a Flame point to a scene position (and an angle to a rotation), written into the caller\'s vector per component per frame: a coordinate transform whose inputs are the coordinates',
  'CollisionShape':
      'flutter3d_physics: the geometric queries a narrow phase asks per pair per step (a support point along a direction at a pose, an overlap of two posed shapes, a ray against one), whose inputs are the mathematics of the query; a context per call would be an allocation per pair in the hottest loop the physics has, and a new query arrives as a new member with a default body',
  'ComponentRegistry':
      'flutter3d_plugin_api: a registry the engine implements and a plugin calls, for LoopRegistry\'s reason',
  'ComputeEncoder':
      'flutter3d_hardware: the hardware interface, for GraphicsDevice\'s reason',
  'CpuComputeShader':
      'flutter3d_cpu: the per-workgroup call, for CpuVertexShader\'s reason',
  'CpuFragmentShader':
      'flutter3d_cpu: the per-fragment call, for CpuVertexShader\'s reason',
  'CpuMaterialCompiler':
      'flutter3d_cpu: a test seam with the shape of the compiler it stands in for (stage, source)',
  'CpuVertexShader':
      'flutter3d_cpu: the software rasteriser\'s per-vertex call, where a context object made per call would be an allocation in the hottest loop the backend has',
  'CpuVertexShaderByIndex':
      'flutter3d_cpu: the per-vertex call, for CpuVertexShader\'s reason',
  'CustomShape':
      'flutter3d_physics: CollisionShape\'s queries derived from one support function, for CollisionShape\'s reason',
  'DeviceFactory':
      'flutter3d_conformance: a device at a size, BackendOpener\'s shape',
  'ElementBodyEvent.codecOf':
      'flutter3d_elements: a codec for the package\'s own body events, made from each event\'s constructor `(body, made)`; nobody outside makes one',
  'ElementFields':
      'flutter3d_elements: the world\'s fields as the core that steps them implements them and an element calls them; it grows by members with defaults, and its calls by named parameters a caller may leave out',
  'EncodedImageUpload':
      'flutter3d_hardware: a capability of the hardware interface, for GraphicsDevice\'s reason',
  'PlatformTextures':
      'flutter3d_hardware: a capability of the hardware interface, for GraphicsDevice\'s reason; the image and a label, as `decodeTexture` takes the bytes and its options',
  'EntityKind.place':
      'flutter3d_sim: a helper a kind calls from its spawn to place its collider, not a hook it overrides; it grows by named parameters a caller may leave out',
  'EntityKind.requireKeyExists':
      'flutter3d_sim: a check a kind calls from its validate, not a hook it overrides, for EntityKind.place\'s reason',
  'EntityKind.requireSize':
      'flutter3d_sim: a check a kind calls from its validate, not a hook it overrides, for EntityKind.place\'s reason',
  'EntityKind.requireTarget':
      'flutter3d_sim: a check a kind calls from its validate, not a hook it overrides, for EntityKind.place\'s reason',
  'EntityKind.requireText':
      'flutter3d_sim: a check a kind calls from its validate, not a hook it overrides, for EntityKind.place\'s reason',
  'EntityKind.requireTravel':
      'flutter3d_sim: a check a kind calls from its validate, not a hook it overrides, for EntityKind.place\'s reason',
  'EventRegistry':
      'flutter3d_plugin_api: a registry the engine implements and a plugin calls, for LoopRegistry\'s reason',
  'FormatDocument':
      'flutter3d_foundation: `write` is the helper a document calls to put its body in the envelope, not a hook it overrides',
  'FrameContext':
      'flutter3d_core: a context the engine makes and hands to every node and contributor; nobody outside implements it',
  'FramePresenter':
      'flutter3d_app: the backend packages register presenters of this shape through `DeviceRegistry.addPresenter` as closures, and cannot import a context from this package, which depends on them; the shape is shared structurally or not at all',
  'GameAsk':
      'flutter3d_mcp: a test seam with the shape of `callGameExtension` it stands in for',
  'GraphicsDevice':
      'flutter3d_hardware: the hardware interface mirrors the call shapes of the GPU APIs it wraps, and grows by a member with a default body (D25), never by a parameter',
  'GroundField':
      'flutter3d_game_racing: what is under a wheel, asked per wheel per step with a position and a hint and written into the caller\'s GroundSample, which is where the answer grows',
  'GroundHeight':
      'flutter3d_game_kit: a height field over the ground, a function of x and z',
  'HasFlutter3d.open3d':
      'flame_flutter3d: a method the mixin gives a game to call, not one it overrides; it grows by named parameters a caller may leave out',
  'JetObstacle':
      'flutter3d_physics: whether a drop of a stream, at a point and of a radius, reaches or touches a wall: a geometric query per drop per step, for CollisionShape\'s reason',
  'JetReceiver.catches':
      'flutter3d_physics: whether a drop, at a point and of a radius, lands in a vessel, for JetObstacle\'s reason',
  'JsonPost':
      'flutter3d_sim: an HTTP POST of a JSON body to a URL, the shape of the client call it wraps',
  'KernelImage':
      'flutter3d_shaders: the kernel language\'s store(i, x, y, v), one call per texel, mirroring the shader builtin it runs in place of',
  'KernelTexture':
      'flutter3d_shaders: the kernel language\'s load(t, x, y), one call per texel, mirroring the shader builtin it runs in place of',
  'LevelKit':
      'flutter3d_sim: a kit of the engine\'s own table of level recipes (room, corridor, scatter), `(sketch, recipe)`; a recipe names one of those kits and nobody outside adds one',
  'LightBehavior':
      'flutter3d_sim: a light\'s brightness as a function of time and a seed, a curve with nothing else to be handed',
  'LoopRegistry':
      'flutter3d_plugin_api: a registry the engine implements and a plugin calls; it grows by a member with a default, `addSystem` by a field of `SystemSettings`, and its other calls by named parameters a caller may leave out',
  'MaskRead':
      'flutter3d_model_core: a mask\'s value at a texel, a function of x and y',
  'NewRun':
      'flutter3d_mcp: a test seam with the shape of `FlutterRun`\'s constructor (project root, device) it stands in for',
  'ParameterType':
      'flutter3d_core: one value laid out as the floats a uniform block reads, per parameter per draw: a layout kernel whose inputs are the value and the floats it writes',
  'ParticleEmitter.randomDirection':
      'flutter3d_particles: a uniform unit vector written into the caller\'s vector, a maths helper an emitter calls per particle, not a hook it overrides',
  'PassEncoder':
      'flutter3d_hardware: the hardware interface, for GraphicsDevice\'s reason',
  'RenderCheckRegistries':
      'flutter3d_conformance_render: the renderer a check made and the device it draws on, the two things a registry an application hands is built over; a check grows by a named parameter of `checkPluginRender`',
  'ResourceSize.resolve':
      'flutter3d_core: a size worked out from the frame\'s width and height in '
      'pixels, the whole of what a frame-relative size is relative to; seen '
      'once its answer was a class rather than a record',
  'WgslModuleCompiler':
      'flutter3d_webgpu: WGSL text and the name to refuse it under, '
      'the shape of `GPUDevice.createShaderModule` it stands for, for '
      'GraphicsDevice\'s reason; mixed into the backend\'s own device',
  'PluginProcessRunner':
      'flutter3d_build: `Process.run`\'s shape (executable, arguments, working directory), for ProcessProbe\'s reason',
  'ProcessProbe':
      'flutter3d_build: `Process.run`\'s shape (executable, arguments), mirrored so a test hands a canned answer',
  'Projection':
      'flutter3d_core: a camera\'s projection maths, an eye-space point to normalized device coordinates at an aspect, whose inputs the maths fixes',
  'RunFlutterIn':
      'flutter3d_mcp: `Process.run`\'s shape (arguments, working directory), for ProcessProbe\'s reason',
  'RunSession.load':
      'flutter3d_game: the session\'s driver, which a game calls and nobody overrides; it grows by named parameters a caller may leave out',
  'SimCommands':
      'flutter3d_plugin_api: the simulation\'s own command buffer, which the engine implements and a system calls',
  'SimWorld':
      'flutter3d_plugin_api: the simulation\'s world, which the engine implements and a system calls',
  'SimulationHandle':
      'flutter3d_sim: what the engine hands the view, implemented by the engine in this isolate or another, for LoopRegistry\'s reason',
  'SimulationQueryRegistry':
      'flutter3d_sim: a registry the engine implements and a plugin calls, for LoopRegistry\'s reason',
  'SixWayField':
      'flutter3d_particles: a density field over the cube and the animation\'s time, a function of x, y, z and t',
  'SizedImageDecoder':
      'flutter3d_core: an `ImageDecoder` with one optional cap, so the same function serves wherever an `ImageDecoder` is asked for (`uploadEncodedImage` tests `is SizedImageDecoder`); the decoding seam that grows is `TextureCodec.decode`, which takes one context',
  'SpatialRenderer':
      'flutter3d_audio_core: the query it reads and the result it writes are both objects that grow by fields, reused per voice per frame, so the call already takes its context and its answer',
  'SplatRangeReader':
      'flutter3d_core: a byte range of a file, an offset and a length, the shape of the range read it wraps (`RandomAccessFile`, an HTTP range request)',
  'StartFlutter':
      'flutter3d_editor_play: `Process.start`\'s shape (arguments, working directory), for ProcessProbe\'s reason',
  'Storage':
      'flutter3d_app: a key and its document, the shape of every store it wraps (localStorage, a file, shared preferences); a store grows by members with defaults, never by a parameter',
  'SynchronousBufferReadback':
      'flutter3d_hardware: a capability of the hardware interface, for GraphicsDevice\'s reason',
  'TileDevice':
      'flutter3d_model_core: a device for one tile at its size, BackendOpener\'s shape, a top-level function so it crosses an isolate',
  'ToolEventPoster':
      'flutter3d_game: `dart:developer`\'s `postEvent(kind, data)`, mirrored so a test hears what a tool would',
  'TransferEncoder':
      'flutter3d_hardware: the hardware interface, for GraphicsDevice\'s reason',
  'UnitPace':
      'flutter3d_game_strategy: a unit\'s pace along a ground direction, asked per unit per step, a function of the unit and the direction\'s two components',
  'VesselShape':
      'flutter3d_physics: the volume of a vessel below a plane, a function of the plane fixed by the geometry, asked per vessel per step',
  'VmExtensionHandler':
      'flutter3d_plugin_api: `dart:developer`\'s `ServiceExtensionHandler`, (method, parameters), mirrored so a handler registers unchanged',
  'WasmImports':
      'flutter3d_plugin_runtime: the module\'s imports as the ABI declares them (`field_get(field, index)`), mirrored one to one; an import arrives with an ABI version as a member with a default body, never as a parameter',
  'WgslStageCompiler':
      'flutter3d_build_hooks: a test seam with the shape of `compileStage` it stands in for',
  'WorkloadRecorder':
      'flutter3d_hardware: the recorder the engine implements and a workload calls by a buffer\'s or a kernel\'s name, for ComputeEncoder\'s reason; it grows by named parameters a caller may leave out',
  // Callbacks a `final class` holds, read since the rule reads them: each a
  // function of its inputs, Flutter's builder shape, or a test seam.
  'AudioScene.occlusion':
      'flutter3d_audio_core: how much of a sound is blocked between two points, a function of the points',
  'ElementHeightfield.heightAt':
      'flutter3d_elements: the ground\'s height at x and z, a function of them, as GroundHeight',
  'FakeBackend.answerReadback':
      'flutter3d_hardware: a test seam with the shape of the readback it answers (texture, region)',
  'FakeXrSession.frameAt':
      'flutter3d_app: a test seam, the frame a fake session answers at an index',
  'GridMover.passable':
      'flame_flutter3d: whether a cell can be entered, a function of its column and row',
  'MaterialSurfaceValues.sample':
      'flutter3d_core: a texture slot sampled at u and v, the shape of the shader builtin it runs in place of, as KernelTexture',
  'OverheadFraming.groundHeight':
      'flutter3d_camera: the ground\'s height at x and z, as GroundHeight',
  'Model3D.errorBuilder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`, as `Image.errorBuilder`; the failure is the object that grows',
  'ViewSettings.errorBuilder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`, as `Model3D.errorBuilder`; `Flutter3dViewFailure` is the object that grows',
  'PendulumLabRun.lengthAt':
      'flutter3d_education: the pendulum\'s length at a step from the length before, a function of the two',
  'PlaySession.push':
      'flutter3d_mcp: a test seam with the shape of the VM service call it stands in for (service, level)',
  'ProbeBuilder.builder':
      'flutter3d_app: Flutter\'s builder shape, `(BuildContext, T)`, which every Flutter developer writes',
  'SpatialQuery.occlusion':
      'flutter3d_audio_core: as AudioScene.occlusion, read per voice per frame',
  'StereoHudPanel.builder':
      'flutter3d_game_ui: Flutter\'s builder shape, as ProbeBuilder.builder',
  'UniversalTarget.encodeBlock':
      'flutter3d_core: a test seam with the shape of the block encoder it stands in for (blocks, index)',
  'ViewCamera.view':
      'flame_flutter3d: whether an eye sees a target, a line-of-sight test of the two points',
  'ViewFraming.view': 'flame_flutter3d: as ViewCamera.view',
  // Hooks handed nothing at all, read since the rule reads them: each ends
  // what it began, writes or reads its own state, looks up by a type
  // argument, mirrors a call that takes nothing, or is a command with
  // nothing to say beyond its name. A minor that needs to hand one more
  // adds a member with a default body that calls it.
  'ActionBinding.toJson': 'flutter3d_game: $_writesItself',
  'ActorCorpses.dispose': 'flutter3d_game: $_endsItself',
  'ClothSystem.dispose': 'flutter3d_physics_native: $_endsItself',
  'CommandEncoder.submit':
      'flutter3d_hardware: the GPU APIs\' own submit, which takes nothing; the hardware interface, for GraphicsDevice\'s reason',
  'DebrisSystem.dispose': 'flutter3d_physics_native: $_endsItself',
  'DeviceClassMemory.read': 'flutter3d_core: $_readsItself',
  'FluidSystem.dispose': 'flutter3d_physics_native: $_endsItself',
  'HeadlessGame.registry':
      'flutter3d_game_racing: the registry a headless game was built with, handed back; $_engineImplementsNothing',
  'HeadlessRun.save': 'flutter3d_sim: $_writesItself',
  'LoopChange.toJson': 'flutter3d_sim: $_writesItself',
  'MappedBuffer.unmap':
      'flutter3d_hardware: the GPU APIs\' own unmap, which takes nothing; the hardware interface, for GraphicsDevice\'s reason',
  'Mechanism.save': 'flutter3d_game_platformer: $_writesItself',
  'MouseCapture.capture': 'flutter3d_game: $_platformCall',
  'MouseCapture.drainDelta': 'flutter3d_game: $_platformCall',
  'MouseCapture.release': 'flutter3d_game: $_platformCall',
  'NativeParticleCloud.dispose': 'flutter3d_physics_native: $_endsItself',
  'NativeParticleCloud.read': 'flutter3d_physics_native: $_readsItself',
  'PhotoSaving.close': 'flutter3d_app: $_endsItself',
  'PlayedGame.close': 'flutter3d_editor_play: $_endsItself',
  'PlayedGame.hotRestart': 'flutter3d_editor_play: $_command',
  'PlayedGame.hotSwap': 'flutter3d_editor_play: $_command',
  'PlayedGame.start': 'flutter3d_editor_play: $_command',
  'PlayedGame.stop': 'flutter3d_editor_play: $_command',
  'PluginChange.toJson': 'flutter3d_plugin_api: $_writesItself',
  'PluginHost.maybeRegistry': 'flutter3d_plugin_api: $_byTypeArgument',
  'PluginHost.registry': 'flutter3d_plugin_api: $_byTypeArgument',
  'PointerLockPlatform.capture': 'flutter3d_pointer_lock: $_platformCall',
  'PointerLockPlatform.release': 'flutter3d_pointer_lock: $_platformCall',
  'PointerLockPlatform.reset': 'flutter3d_pointer_lock: $_platformCall',
  'ProceduralTexture.encode': 'flutter3d_core: $_writesItself',
  'PropertyGroup.toJson': 'flutter3d_matter: $_writesItself',
  'PropertyLaw.lawJson': 'flutter3d_matter: $_writesItself',
  'RenderProgramFrame.draw':
      'flutter3d_plugin_api: the step drawn this frame with its parameters as set; $_command',
  'SimQuery.having': 'flutter3d_plugin_api: $_byTypeArgument',
  'SimQuery.without': 'flutter3d_plugin_api: $_byTypeArgument',
  'SimulationBakeRequest.bake':
      'flutter3d_model_core: a request that holds everything it bakes, run; $_command',
  'SnapshotPart.capture':
      'flutter3d_plugin_api: $_writesItself, as `hookValueParameters` decided at rc.1',
  'SnapshotRegistry.capture': 'flutter3d_plugin_api: $_writesItself',
  'SnapshotRegistry.digest': 'flutter3d_plugin_api: $_writesItself',
  'TextureNode.toJson': 'flutter3d_model_core: $_writesItself',
  'ToolContent.toJson': 'flutter3d_mcp: $_writesItself',
  'VehicleController.save': 'flutter3d_game_racing: $_writesItself',
  'WasmInstance.save': 'flutter3d_plugin_runtime: $_writesItself',
  'WorldMirror.mirror':
      'flutter3d_physics_native: the native world copied into its Dart mirror as it stands; $_command',
  'XrSession.end': 'flutter3d_app: $_endsItself',
  'XrSession.waitFrame':
      'flutter3d_app: the runtime\'s own frame wait (`xrWaitFrame`, `requestAnimationFrame`), which takes nothing; what grows is the `XrFrame` it answers',
  'XrSwapchain.release':
      'flutter3d_app: the runtime\'s own release of an image (`xrReleaseSwapchainImage`); $_endsItself',
  'WgpuAdapterExtension.surfaceOf':
      'flutter3d_wgpu: the constructor is `@internal`, and only the drawing device hands it this, its own `createSurface` as a tear-off; no outside author writes one, and the window, the size and the pacing are what `createSurface` itself takes',
  'NativeWindow.dispose': 'flutter3d_window: $_endsItself',
  'WindowSystem.dispose': 'flutter3d_window: $_endsItself',
  'NativeWindow.poll':
      'flutter3d_window: `glfwPollEvents`, which takes nothing; what grows is `WindowEvent`, a hierarchy a minor adds kinds to',
  'NativeWindow.requestClose': 'flutter3d_window: $_command',
  'WindowSystem.gamepads':
      'flutter3d_window: every pad as it stands, which takes nothing; what grows is `GamepadState`',
};

/// Hooks whose methods still take a list of parameters, by class, with the
/// package whose owner converts each to one context object.
///
/// **A to-do list, not an exemption**, like [closedSetPending]: the rule
/// passes these while they take more than one parameter and fails on an
/// entry once no method of its class does, so the list only shrinks. A new
/// hook is not added here; it takes one context from the start.
///
/// **The callbacks a `final class` holds** joined the rule late: its first
/// version read only types an outside author extends, so a field or a
/// constructor parameter of a function type of two values (`Model3D.onTap`,
/// `Flutter3dView.onFrame`) passed unread. Those that are events an outside
/// author hears, and so grow, are listed here with the package whose owner
/// gives each one event object; the ones that are a function of their
/// inputs have their reason in [hookParametersAllowed].
///
/// **Empty at 1.0.0-rc.1**: every callback that was here takes one event or
/// context object. It stays so a later finding has its place, never as a
/// home for a new hook.
const Map<String, String> hookParametersPending = <String, String>{};

/// The packages whose whole public API a plugin is written against, and so
/// what `PluginApiVersion.current` versions with every registry elsewhere
/// (`docs/CONTRACTS.md`, "The plugin API's number").
const Set<String> pluginApiPackages = <String>{
  'flutter3d_fields',
  'flutter3d_plugin_api',
  'flutter3d_plugin_runtime',
};

// The reasons a hook may be handed one value, shared by the entries below.
const String _stepLength =
    'the step\'s or the frame\'s length in seconds, the one input of an '
    'integrator or a clock; what else a step knows arrives as a member of '
    'the type that is handed it';
const String _ownState =
    'its own saved state handed back, what its own capture wrote; a later '
    'shape is told apart by the version saved beside it, never by a second '
    'parameter';
const String _codec =
    'the value a codec writes or the document it reads, the one input of a '
    'conversion; what a later minor hands it (a target version, an entity '
    'remap) arrives as a member with a default body that calls this one, '
    'or as a named parameter of the factory';
const String _ofItsInput =
    'a function of one number, vector or name with nothing else to be '
    'handed: a curve, a test, a lookup';
const String _engineImplements =
    'a registry, a context or a sink the engine implements and a plugin '
    'calls by a name or a value; nobody outside implements it';
const String _valueChanged =
    'Flutter\'s `ValueChanged` shape: the new value of a control, a progress '
    'or a flag, heard by the widget that owns it';
const String _endsItself =
    'ends or releases what it began, which it holds; there is nothing a '
    'caller could hand it';
const String _writesItself =
    'its own state written out, or a digest of it: what it writes is what '
    'it holds, and a later shape is told apart by the version inside it, '
    'never by a parameter';
const String _readsItself =
    'its own state read back, from where it alone keeps it';
const String _byTypeArgument =
    'a lookup by its type argument, which is the whole question';
const String _platformCall =
    'the platform call it mirrors, which takes nothing';
const String _command =
    'a command with nothing to say beyond its name; one that needs more is '
    'a new member';
const String _engineImplementsNothing =
    'nobody outside the engine implements it';
const String _ioSeam =
    'a file, a URL or a process stood in for by a test, in the shape of the '
    'call it wraps';
const String _serverEmbedding =
    'how a host embeds the server: what the server calls back with its own '
    'answer, refusal or client name, not a hook a tool implements';

// The reasons a hook may be handed one object of the engine's that is not
// a context of its own: a handle the application holds too, so what it
// gains is never the hook's to choose.
const String _onTheDevice =
    'the device it makes its resources on or draws with, the hardware '
    'interface\'s own handle, as a constructor would be handed it; what a '
    'later minor tells it beside the device is a member of the type that '
    'is handed it';
const String _halHandle =
    'a handle or a descriptor of the hardware interface, which mirrors the '
    'shape of the GPU APIs it wraps, for GraphicsDevice\'s reason';
const String _builtIn =
    'the vertex layout a shape is built in, the whole question of a build';
const String _whatWasMade =
    'a creation callback handed what was created, the one thing it is '
    'called to hear';
const String _installsInto =
    'the loop, the world or the simulation it installs into or asks, which '
    'it reads every other thing from';
const String _platformValue =
    'a value of the platform\'s, in the shape of the call it wraps';
const String _aRecord =
    'one record of what happened, made for the listener, whose own members '
    'a later minor adds to';
const String _engineImplementsKey =
    'a registry or a host the engine implements: its call takes what is '
    'added or kept';
const String _publishes =
    'an event published onto the bus, the thing a publish is for';
const String _askedAboutKey =
    'the thing it is asked about, whose own members it reads';
const String _ownStateKey =
    'a document, a state or a choice applied or restored whole, told apart '
    'by its own version or its own members';

/// Hooks, callbacks and typedefs handed one value that cannot gain members
/// — a number, a string, a `Map`, a list, bytes, a vector, a type
/// parameter — each with why it needs no context. Keyed as
/// [hookParametersAllowed] is.
///
/// **Reviewed one by one, not a default.** A hook handed one value grows
/// only by a second parameter, which breaks it; so the shape that cannot
/// grow is the exception, and each entry says why that is right here. The
/// one-parameter hooks that take a type of the engine's own (`LoopContext`,
/// `Activation`, `Mind`) are not listed: those types grow.
///
/// **Decided at rc.1, by the second plugin audit:** `ComponentCodec.encode`
/// and `EventCodec.encode` stay handed the value, and `SnapshotPart.capture`
/// and `digest` (handed nothing, which the rule does not read) stay as they
/// are: a minor that needs to say what a capture is for adds a member with a
/// default body that calls the old one, which breaks nobody. `PluginSource.read`
/// stays the path it reads. `ProjectToolRun` and `OfferedTool.run` were
/// given a `ToolCall`.
const Map<String, String> hookValueParameters = <String, String>{
  'PadDevice.rumble':
      'flutter3d_game: the command itself, as `read` is handed the reading '
      'it writes: a final value class of the two motors\' strengths and a '
      'duration, which a later motor (a trigger\'s) joins as an optional '
      'field rather than a parameter',
  'PluginCommand.apply':
      'flutter3d_editor_core: inherited from DocumentCommand and kept for a command written against 1.0.0-rc.2; the editor calls PluginCommand.applyIn, which is handed an EditorCommandContext',
  'WgpuAdapterExtension.metalTextureOf':
      'flutter3d_wgpu: not a hook: a final class whose constructor is '
      '`@internal`, made only by the package\'s two devices, and asked by a '
      'caller about one of the device\'s own textures',
  'RenderServices.reportOverflow':
      'flutter3d_core: a record a contributor makes and hands in, which the renderer implements; the caller is the plugin, so the record grows by its own optional fields',
  'RenderProgramFrame.reportOverflow':
      'flutter3d_plugin_api: a record a render program makes and hands in, which the host implements; the caller is the plugin, so the record grows by its own optional fields',
  'HubCache.model':
      'flutter3d_hub: the reference it is asked about, whose own members it reads',
  'HubCache.read':
      'flutter3d_hub: the hash of the file asked for, the key of a key-value store',
  'HubCache.keepModel':
      'flutter3d_hub: the resolved model kept whole, a document with its own members',
  'HubCache.remove':
      'flutter3d_hub: the hash of the file to drop, the key of a key-value store',
  'CellStreamer.priorityOf':
      'flutter3d_core: a cell\'s distance from the viewer turned into a priority, a function of one number',
  'CellStreamer.expectedSize':
      'flutter3d_core: the bytes a cell is expected to take, asked of the cell\'s key',
  'ValueTracer.readFloats':
      'flutter3d_core: the texture whose texels are read back, a handle of the hardware interface',
  'ValueTracer.onTrace':
      'flutter3d_core: one record of what a frame\'s trace found, made for the listener',
  'ValidatingDevice.onViolation':
      'flutter3d_hardware: one record of a broken rule, made for the listener',
  'CaptionTable.translate':
      'flutter3d_game: a caption key turned into words, a function of one name',
  'ChunkGrid.build':
      'flutter3d_game_kit: a request object that grows by members '
      '(`ChunkGridBuild`), as `ChunkGridDrop` is',
  'ChunkGrid.drop':
      'flutter3d_game_kit: the cell let go with what it built, made for the call',
  'OpenXrRuntime.swapchainFence':
      'flutter3d_openxr: a request object that grows by members, the one input of OpenXR\'s call',
  'OpenXrRuntime.createSwapchain':
      'flutter3d_openxr: a request object that grows by members, the one input of OpenXR\'s call',
  'OpenXrRuntime.createSession':
      'flutter3d_openxr: a request object that grows by members, the one input of OpenXR\'s call',
  'OpenXrRuntime.acquireImage':
      'flutter3d_openxr: a request object that grows by members, the one input of OpenXR\'s call',
  'OpenXrRuntime.destroySwapchain':
      'flutter3d_openxr: a swapchain\'s handle, in the shape of the C call it wraps',
  'OpenXrRuntime.endFrame':
      'flutter3d_openxr: the frame\'s end, an object that grows by members, the one input of `xrEndFrame`',
  'OpenXrRuntime.vibrate':
      'flutter3d_openxr: a request object that grows by members, the one input of OpenXR\'s haptics',
  'FakeOpenXrRuntime.depthAt':
      'flutter3d_openxr: a test\'s scripted room depth for a frame number, a function of one number',
  'FakeOpenXrRuntime.frameAt':
      'flutter3d_openxr: a test\'s scripted frame for a frame number, a function of one number',
  'GameStrings.translatorFor':
      'flutter3d_game_ui: a key turned into words, a function of one name',
  'PhysicsCheck.check':
      'flutter3d_physics: the backend a check is asked of, the one thing it is about',
  'Environment3D.onLoaded':
      'flutter3d_app: a creation callback handed the cube it built, as `Model3D.onLoaded`',
  'EnvironmentSource.load':
      'flutter3d_app: the device the cube is made on, as a constructor would be handed it',
  'ModelViewer3D.onLoaded':
      'flutter3d_app: a creation callback handed the model it loaded, as `Model3D.onLoaded`',
  'ModelViewer3D.onProgress':
      'flutter3d_app: Flutter\'s `ValueChanged` shape, the load\'s progress heard by the widget that owns it',
  'ModelViewer3D.onTap':
      'flutter3d_app: one record of a tap, made for the listener, whose own members a later minor adds to',
  'ViewerAr.launch':
      'flutter3d_app: one record of the launch, the address with the route and the title, an object that grows by members',
  'Announce': 'flutter3d_game_ui: a sentence to say aloud, $_valueChanged',
  'AssetSourceFactory':
      'flutter3d_core: a source made from the rest of a URI after its scheme, $_ioSeam',
  'AssimilationContext': 'flutter3d_plugin_api: $_engineImplements',
  'RenderProgramFrame.lightCode':
      'flutter3d_plugin_api: a light type\'s code looked up by its name; $_engineImplements',
  'Attenuation.carriesTo':
      'flutter3d_audio_core: gain as a function of distance, $_ofItsInput',
  'Attenuation.gainAt':
      'flutter3d_audio_core: gain as a function of distance, $_ofItsInput',
  'AuthorityServer.encode': 'flame_multiplayer: $_codec',
  'AudioBackend.preload':
      'flutter3d_audio_core: a sound loaded by its path, $_ioSeam',
  'BakeParticleSystemJobRequest.advancePerFrame':
      'flutter3d_model_core: $_stepLength',
  'BatonStream':
      'flame_multiplayer: one decoded wire message, whose shape is the wire\'s, versioned by the protocol',
  'BestRun': 'flutter3d_game_kit: $_codec',
  'Binding3D.materials':
      'flutter3d_app: a material looked up by its id, $_ofItsInput',
  'BlendCurve': 'flutter3d_camera: a blend\'s weight at a time, $_ofItsInput',
  'BridgeClock.onTick': 'flame_flutter3d: $_stepLength',
  'BusEffect.atWeight':
      'flutter3d_audio_core: an effect at a mix weight, $_ofItsInput',
  'CharacterBodyComponent.drive': 'flame_flutter3d: $_stepLength',
  'ChunkStreamer.build':
      'flame_flutter3d: a chunk made for its index, $_ofItsInput',
  'ClothSystem': 'flutter3d_physics_native: $_engineImplements',
  'ColorSwatchField.onWrite': 'flutter3d_editor_widgets: $_valueChanged',
  'CommandReader': 'flutter3d_editor_core: $_codec',
  'ComponentCodec.encode': 'flutter3d_plugin_api: $_codec',
  'ConnectVmService':
      'flutter3d_editor_play: a VM service at its URI, $_ioSeam',
  'DataPluginLoader': 'flutter3d_plugin_runtime: $_ioSeam',
  'DataSection.resources':
      'flutter3d_plugin_api: a section\'s own body, asked for the files it names; $_codec',
  'DataSection.write':
      'flutter3d_plugin_api: a section\'s own body, written back; $_codec',
  'DataSectionContext':
      'flutter3d_plugin_api: the reads a section is handed, filled in by the engine that builds the context; $_engineImplements',
  'DebrisSystem': 'flutter3d_physics_native: $_engineImplements',
  'DepthRules':
      'flutter3d_game_kit: a rule for a depth of the dungeon, $_ofItsInput',
  'DeterminismCheck.restore': 'flutter3d_sim: $_ownState',
  'DeviceClassMemory.write':
      'flutter3d_core: a device class remembered by its name, $_ioSeam',
  'EduDataSource.sample': 'flutter3d_sim: a sample by its index, $_ofItsInput',
  'EditorPanelContext':
      'flutter3d_editor_widgets: what a panel may do to the document, filled in by the editor that builds the context; $_engineImplements',
  'EffectAffectorReader': 'flutter3d_particles: $_codec',
  'EffectEmitterReader': 'flutter3d_particles: $_codec',
  'ElementHook.restore': 'flutter3d_elements: $_ownState',
  'EngineLoop.drainLook':
      'flutter3d_sim: the look delta a frame gathered, written into the caller\'s vector, $_ofItsInput',
  'EnumField.unknownLabel':
      'flutter3d_editor_widgets: a label for a name, $_ofItsInput',
  'EnvironmentBuild': 'flutter3d_app: an asset built from its bytes, $_codec',
  'EventCodec.encode': 'flutter3d_plugin_api: $_codec',
  'EventCodec.encodeAny': 'flutter3d_plugin_api: $_codec',
  'EventDigestSink': 'flutter3d_plugin_api: $_engineImplements',
  'ExpressionBuiltin':
      'flutter3d_foundation: a builtin\'s value of its arguments, $_ofItsInput',
  'FieldRegistry': 'flutter3d_fields: $_engineImplements',
  'FieldRow': 'flutter3d_editor_widgets: $_valueChanged',
  'FixedStepUpdate.fixedUpdate': 'flame_flutter3d: $_stepLength',
  'Flutter3dFlameWidget.onTick': 'flame_flutter3d: $_stepLength',
  'Flutter3dView.onPausedChanged': 'flutter3d_app: $_valueChanged',
  'Flutter3dView.restoreState': 'flutter3d_app: $_ownState',
  'FluidSystem': 'flutter3d_physics_native: $_engineImplements',
  'FormatMigration': 'flutter3d_foundation: $_codec',
  'FormatRefusal':
      'flutter3d_foundation: a format\'s own exception made from its sentence, $_codec',
  'GeneratorSource.list': 'flutter3d_editor_core: $_ioSeam',
  'GeneratorSource.read': 'flutter3d_editor_core: $_ioSeam',
  'GenrePlugin.captureSimulation':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'GenrePlugin.declareEvents':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'GenrePlugin.digestSimulation':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'GenrePlugin.loopStateOf':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'GenrePlugin.publishedWorldOf':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'GenrePlugin.runStateOf':
      'flutter3d_sim: the genre\'s own simulation captured, digested or published, $_ownState',
  'HasFixedStep.fixedUpdate': 'flame_flutter3d: $_stepLength',
  'HasFixedStep.follow': 'flame_flutter3d: $_stepLength',
  'HasFixedStep.installStepSystems': 'flame_flutter3d: $_stepLength',
  'HasFixedStep.unfollow': 'flame_flutter3d: $_stepLength',
  'HasFixedStep.update': 'flame_flutter3d: $_stepLength',
  'HeadlessRun.aim':
      'flutter3d_sim: a run stepped by a length or aimed at a point, the driver a test calls; $_stepLength',
  'HeadlessRun.step':
      'flutter3d_sim: a run stepped by a length or aimed at a point, the driver a test calls; $_stepLength',
  'HintTextBox.onWrite': 'flutter3d_editor_widgets: $_valueChanged',
  'ImageDecoder': 'flutter3d_core: $_codec',
  'ImpulseRule': 'flutter3d_camera: a shake for an event, $_ofItsInput',
  'InPlaceCodec.of': 'flutter3d_plugin_api: $_codec',
  'InstancedPoseComponent.place':
      'flame_flutter3d: a pose at a point, $_ofItsInput',
  'KeyEase': 'flutter3d_particles: an easing curve, $_ofItsInput',
  'Launchable.launch':
      'flutter3d_game_platformer: a launch at a speed, $_ofItsInput',
  'LayerImages.image':
      'flutter3d: a layer texture\'s image read for its binding, $_ioSeam',
  'LoadedShaderLibrary.refresh':
      'flutter3d_hardware: a shader bundle reloaded from its bytes, the hardware interface; $_codec',
  'LoopChange.at':
      'flutter3d_sim: the same change at another step, a value\'s own copy',
  'LoopSettings.drainLook':
      'flutter3d_app: the look delta a frame gathered, as EngineLoop.drainLook',
  'MaterialUpdate.apply':
      'flutter3d_core: a material\'s parameters by name, the shape its document writes; $_codec',
  'Mechanism.activate':
      'flutter3d_sim: stepped by a length and restored from its own state; $_stepLength',
  'Mechanism.collect':
      'flutter3d_sim: stepped by a length and restored from its own state; $_stepLength',
  'Mechanism.restore':
      'flutter3d_sim: stepped by a length and restored from its own state; $_stepLength',
  'Mechanism.step':
      'flutter3d_sim: stepped by a length and restored from its own state; $_stepLength',
  'ModelBuild': 'flutter3d_app: an asset built from its bytes, $_codec',
  'ModelDocument.maskUnder':
      'flutter3d_core: a mask looked up by name or index, $_ofItsInput',
  'ModelDocument.maskUnderIndex':
      'flutter3d_core: a mask looked up by name or index, $_ofItsInput',
  'ModelMcpServer.onInitialize': 'flutter3d_mcp: $_serverEmbedding',
  'ModelProjectView.holds':
      'flutter3d_model_core: a test of an object id, $_ofItsInput',
  'ModelVisuals.source': 'flutter3d_app: a source for a path, $_ioSeam',
  'MomentHint.when': 'flutter3d_game_ui: a test of an event, $_ofItsInput',
  'MorphSink.setWeights':
      'flutter3d_core: a frame\'s morph weights, set per frame, for AnimationTarget\'s reason',
  'Mover.collect': 'flutter3d_sim: for Mechanism\'s reason',
  'Mover.restore': 'flutter3d_sim: for Mechanism\'s reason',
  'Mover.schedule': 'flutter3d_sim: for Mechanism\'s reason',
  'Mover.step': 'flutter3d_sim: for Mechanism\'s reason',
  'NativeForceField.restoreState': 'flutter3d_physics_native: $_ownState',
  'NativeParticleCloud.emit': 'flutter3d_physics_native: $_engineImplements',
  'NumbersRow.onWrite': 'flutter3d_editor_widgets: $_valueChanged',
  'PartyTape': 'flame_multiplayer: $_codec',
  'PartyTapeWatcher.decode': 'flame_multiplayer: $_codec',
  'PartyTapeWatcher.restore':
      'flame_multiplayer: the state the host sent, put back; $_ownState',
  'PathOffers':
      'flutter3d_editor_widgets: the paths a field offers, $_ofItsInput',
  'PeerWire.listen':
      'flutter3d_net: one decoded wire message, as BatonStream\'s; `listenFrom` hands a PeerMessage that grows',
  'PhotoSaving.add': 'flutter3d_app: a photo\'s bytes, $_ioSeam',
  'PhotoShelf.open': 'flutter3d_app: a shelf at a path, $_ioSeam',
  'PlatformerHeadlessGame.dress': 'flutter3d_game_platformer: $_stepLength',
  'PluginSettings.readBundle':
      'flutter3d_app: a compiled plugin material\'s bytes by its asset key, '
      'the application\'s bundle read, $_ioSeam',
  'PlatformerSnapshotPart': 'flutter3d_game_platformer: $_ownState',
  'PlaySession.projectRootOf': 'flutter3d_mcp: a test seam, $_ioSeam',
  'PluginChange.at': 'flutter3d_plugin_api: for LoopChange.at\'s reason',
  'PluginHarness.registries':
      'flutter3d_conformance: the registries for a backend by its name, $_ofItsInput',
  'PluginSource.read':
      'flutter3d_plugin_runtime: a plugin\'s file by its path, $_ioSeam',
  'PngStripWriter.sink': 'flutter3d_cpu: the bytes of a strip, $_ioSeam',
  'PredictingClient.decode': 'flame_multiplayer: $_codec',
  'PredictingClient.restore':
      'flame_multiplayer: the authority\'s state, put back; $_ownState',
  'PropertyGroup.writeGroup': 'flutter3d_matter: $_codec',
  'ResourceCache':
      'flutter3d_core: a cache\'s key and value types, its load, size and dispose a function of one; $_ofItsInput',
  'RigidDynamics.add':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.bodyOf':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.bodyOfId':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.push':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.remove':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.restoreState':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RigidDynamics.step':
      'flutter3d_physics: stepped by a length and restored from its own state; $_stepLength',
  'RollbackSession':
      'flutter3d_net: the game\'s own state handed back to `restore`; $_ownState',
  'RunFlutter': 'flutter3d_editor_play: `flutter run`\'s arguments, $_ioSeam',
  'RunSession.RunSession':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.beforeNext':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.disposeLevel':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.listen':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.loadLevel':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.nextOf':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.onLost':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.outcomeOf':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.replaceLevel':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.snapshotOf':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RunSession.stepOf':
      'flutter3d_game: a session over a level type it is generic in, each member a function of the level or its name; $_ofItsInput',
  'RuntimeShaders': 'flutter3d_core: shaders from bytes or by name, $_codec',
  'SamplerDataSource.sample':
      'flutter3d_sim: a sample by its index, as EduDataSource.sample; $_ofItsInput',
  'SaveMigration': 'flutter3d_sim: $_codec',
  'Scene3D.onPausedChanged': 'flutter3d_app: $_valueChanged',
  'Scene3D.restoreState': 'flutter3d_app: $_ownState',
  'SceneBindingRegistry': 'flutter3d_plugin_api: $_engineImplements',
  'SettingsSlot': 'flutter3d_core: $_codec',
  'ShareStrip.onOpen': 'flutter3d_game_ui: a link opened, $_valueChanged',
  'Signal.fire': 'flutter3d_sim: $_ownState',
  'Signal.restore': 'flutter3d_sim: $_ownState',
  'SimQuery': 'flutter3d_plugin_api: $_engineImplements',
  'SimulationFactory':
      'flutter3d_sim: a simulation made from its configuration document, $_codec',
  'SimulationObserver.onReadings':
      'flutter3d_net: one step\'s readings, $_valueChanged',
  'SnapshotRegistry': 'flutter3d_plugin_api: $_engineImplements',
  'Spoken': 'flutter3d_game_ui: a sentence for an event, $_ofItsInput',
  'StrategySimulation': 'flutter3d_game_strategy: $_stepLength',
  'SubsystemContext': 'flutter3d_fields: $_engineImplements',
  'Takeable.activate':
      'flutter3d_sim: stepped by a length, offered to a taker and restored from its own state; for Mechanism\'s reason',
  'Takeable.collect':
      'flutter3d_sim: stepped by a length, offered to a taker and restored from its own state; for Mechanism\'s reason',
  'Takeable.offerTo':
      'flutter3d_sim: stepped by a length, offered to a taker and restored from its own state; for Mechanism\'s reason',
  'Takeable.restore':
      'flutter3d_sim: stepped by a length, offered to a taker and restored from its own state; for Mechanism\'s reason',
  'Takeable.step':
      'flutter3d_sim: stepped by a length, offered to a taker and restored from its own state; for Mechanism\'s reason',
  'Tap3dCallbacks.onLongTap3d':
      'flame_flutter3d: Flame\'s tap callbacks hand the point in the canvas; `hitAt3d` takes the Tap3dProbe that grows',
  'Tap3dCallbacks.onTap3d':
      'flame_flutter3d: Flame\'s tap callbacks hand the point in the canvas; `hitAt3d` takes the Tap3dProbe that grows',
  'Tap3dCallbacks.onTapUp3d':
      'flame_flutter3d: Flame\'s tap callbacks hand the point in the canvas; `hitAt3d` takes the Tap3dProbe that grows',
  'TextureBuild': 'flutter3d_app: an asset built from its bytes, $_codec',
  'TextureCodec.sniff':
      'flutter3d_core: whether bytes are this codec\'s, $_codec',
  'TexturePathField.onWrite': 'flutter3d_editor_widgets: $_valueChanged',
  'ToolTableServer': 'flutter3d_mcp: $_serverEmbedding',
  'UpdatesAtRoot.rootUpdate': 'flame_flutter3d: $_stepLength',
  'UpdatesAtRoot.update': 'flame_flutter3d: $_stepLength',
  'VehicleController.restore': 'flutter3d_game_racing: $_ownState',
  'ViewSettings':
      'flutter3d_app: a warm-up\'s progress and a failure heard by the view, $_valueChanged',
  'WasmInstance.restore':
      'flutter3d_plugin_runtime: a module\'s memory and globals as its own capture wrote them; $_ownState',
  'WorkloadRecorder.readback':
      'flutter3d_hardware: a buffer\'s bytes as a device read them back, the whole answer to the read asked for; a later read is a new member',
  'WorkloadRecorder.readbackRange':
      'flutter3d_hardware: a range of a buffer\'s bytes as a device read them back, the whole answer to the read asked for, as `readback`',
  'XrSession.restoreAnchor':
      'flutter3d_app: an anchor restored by its id, $_ofItsInput',
  'RenderBundleEncoder.finish':
      'flutter3d_hardware: a bundle finished under a label, the hardware interface, for GraphicsDevice\'s reason',
  'Brain.restore': 'flutter3d_sim: $_ownState',
  'ActorCorpses.step': 'flutter3d_game: $_stepLength',
  'ReplaySubject.frame': 'flutter3d_testing: the frame at a step, $_ofItsInput',
  // Handed one object of the engine's that is not a context of its own,
  // which [hookContextTypes] does not list.
  'ActionBinding.partOf': 'flutter3d_game: $_askedAboutKey',
  'ActionBinding.sourceAt': 'flutter3d_game: $_askedAboutKey',
  'ActionBindingsSection.actionLabel': 'flutter3d_game_ui: $_askedAboutKey',
  'AudioBackend.isAlive': 'flutter3d_audio_core: $_askedAboutKey',
  'AudioBackend.stop': 'flutter3d_audio_core: $_askedAboutKey',
  'BakeRigidBodyJobRequest.dynamicsFor': 'flutter3d_model_core: $_installsInto',
  'Breaches.breakable': 'flutter3d_sim: $_askedAboutKey',
  'CollisionBridge.resolveOther': 'flame_flutter3d: $_askedAboutKey',
  'ConformanceCheck.run': 'flutter3d_conformance: $_onTheDevice',
  'ControlsSection.actionLabel': 'flutter3d_game_ui: $_askedAboutKey',
  'DataSectionRegistry.add': 'flutter3d_plugin_api: $_engineImplementsKey',
  'DerivedShape.build': 'flutter3d_core: $_builtIn',
  'DeviceSettings.onDeviceRestored': 'flutter3d_app: $_whatWasMade',
  'EditorHintRegistry.addComponent':
      'flutter3d_plugin_api: $_engineImplementsKey',
  'EditorHintRegistry.addEntityKind':
      'flutter3d_plugin_api: $_engineImplementsKey',
  'EditorHintRegistry.addMaterial':
      'flutter3d_plugin_api: $_engineImplementsKey',
  'EffectPlacer': 'flutter3d_particles: $_publishes',
  'ElementStep.publish': 'flutter3d_elements: $_publishes',
  'EngineRollback.endsAt': 'flutter3d_net: $_ownStateKey',
  'FakeBackend.onBeginRenderPass': 'flutter3d_hardware: $_halHandle',
  'FakePass.links': 'flutter3d_hardware: $_halHandle',
  'Flutter3dFlameWidget.buildScene': 'flame_flutter3d: $_onTheDevice',
  'Flutter3dFlameWidget.onCreated': 'flame_flutter3d: $_whatWasMade',
  'Flutter3dView.onCreated': 'flutter3d_app: $_whatWasMade',
  'Flutter3dView.onKeyEvent': 'flutter3d_app: $_platformValue',
  'Flutter3dView.onListenerMoved': 'flutter3d_app: $_aRecord',
  'FrameCaptureBuilder.readFloats': 'flutter3d_core: $_halHandle',
  'FrameResources.onRetire': 'flutter3d_core: $_halHandle',
  'FrameTextureSource.acquire': 'flutter3d_core: $_halHandle',
  'FrameTextureSource.release': 'flutter3d_core: $_halHandle',
  'GameSettingsController.apply': 'flutter3d_game: $_ownStateKey',
  'HasFixedStepCollisions.installStepSystems':
      'flame_flutter3d: $_installsInto',
  'HasFlutter3d.attachRenderer': 'flame_flutter3d: $_whatWasMade',
  'HasFlutter3d.onRenderer3d': 'flame_flutter3d: $_whatWasMade',
  'HasFlutter3d.replaceScene3d': 'flame_flutter3d: $_whatWasMade',
  'IssueSink': 'flutter3d_foundation: $_aRecord',
  'KillFlutter': 'flutter3d_editor_play: $_platformValue',
  'LevelGenerator': 'flutter3d_editor_core: $_ownStateKey',
  'LiveLevel.prepare': 'flutter3d_game: $_ownStateKey',
  'LiveLevel.rebuild': 'flutter3d_game: $_ownStateKey',
  'LogListener': 'flutter3d_foundation: $_aRecord',
  'LoopContext.publish': 'flutter3d_plugin_api: $_publishes',
  'Material3D.onCreated': 'flutter3d_app: $_whatWasMade',
  'MeshWork': 'flutter3d_mesh: $_askedAboutKey',
  'Model3D.load': 'flutter3d_app: $_onTheDevice',
  'Model3D.onLoaded': 'flutter3d_app: $_whatWasMade',
  'PadDevice.setDeadZones': 'flutter3d_game: $_ownStateKey',
  'PhysicsBackend.attach': 'flutter3d_physics: $_installsInto',
  'PhysicsBackend.cloth': 'flutter3d_physics: $_askedAboutKey',
  'PhysicsBackend.release': 'flutter3d_physics: $_installsInto',
  'PluginHarness.setUp': 'flutter3d_conformance: $_installsInto',
  'PluginScope.track': 'flutter3d_plugin_api: $_engineImplementsKey',
  'ProceduralTexture.upload': 'flutter3d_core: $_onTheDevice',
  'PropertyLaw.at': 'flutter3d_matter: $_askedAboutKey',
  'QualityScene': 'flutter3d_testing: $_onTheDevice',
  'RenderCheckMaterials': 'flutter3d_conformance_render: $_onTheDevice',
  'RenderListener.onRefused': 'flutter3d_core: $_aRecord',
  'ReplaySide.restore': 'flutter3d_sim: $_ownStateKey',
  'RestorableRun.restore': 'flutter3d_sim: $_ownStateKey',
  'RunStats': 'flutter3d_sim: $_publishes',
  'Scene3D.onCreated': 'flutter3d_app: $_whatWasMade',
  'Scene3D.onKeyEvent': 'flutter3d_app: $_platformValue',
  'Scene3D.onListenerMoved': 'flutter3d_app: $_aRecord',
  'SettingsSection.standard': 'flutter3d_game_ui: $_askedAboutKey',
  'Shape.build': 'flutter3d_core: $_builtIn',
  'SimCommands.run': 'flutter3d_plugin_api: $_installsInto',
  'SimulationHandle.query': 'flutter3d_sim: $_installsInto',
  'SkyColor': 'flutter3d_core: $_askedAboutKey',
  'SoundOcclusion.stateOf': 'flutter3d_game: $_askedAboutKey',
  'StepClock.follow': 'flame_flutter3d: $_askedAboutKey',
  'StepClock.unfollow': 'flame_flutter3d: $_askedAboutKey',
  'StereoSurface.onListenerMoved': 'flutter3d_stereo: $_aRecord',
  'SubsystemRegistry.add': 'flutter3d_fields: $_engineImplementsKey',
  'TelemetrySink.deliver': 'flutter3d_sim: $_ownStateKey',
  'TextureAllocator.createTexture': 'flutter3d_hardware: $_halHandle',
  'TextureAllocator.releaseTexture': 'flutter3d_hardware: $_halHandle',
  'TiledWorld3d.material': 'flame_flutter3d: $_askedAboutKey',
  'WorldStep.raise': 'flutter3d_sim: $_publishes',
  'XrSession.refusal': 'flutter3d_app: $_aRecord',
  'XrSwapchain.acquire': 'flutter3d_app: $_onTheDevice',
  // W2: the members the type-wide entries of the hooks outsiders extend
  // used to excuse, keyed one by one (the one-context rule refuses a hook
  // type named whole).
  'ComponentCodec.of':
      'flutter3d_plugin_api: the encode callback of a codec made from functions; $_codec',
  'EventCodec.of':
      'flutter3d_plugin_api: the encode callback of a codec made from functions; $_codec',
  'DataSection.read': 'flutter3d_plugin_api: $_dataSectionStep',
  'DataSection.load': 'flutter3d_plugin_api: $_dataSectionStep',
  'DataSection.install': 'flutter3d_plugin_api: $_dataSectionStep',
  // 1.0.0-rc.3.
  'ModelAssetCache.load':
      'flutter3d_app: a model read by its source path, $_ioSeam',
  'ModelAssetCache.sizeOf':
      'flutter3d_app: the bytes a loaded model holds, $_ofItsInput',
  'Model3D.onLoadState':
      'flutter3d_app: the cache\'s own `AssetLoadTransition`, keyed by the '
      'source, an object that grows by members; $_valueChanged',
  'RootMotion.onDelta':
      'flutter3d_app: what a frame\'s root motion made (`RootMotionDelta`: '
      'the travel, the turn and the seconds), an object that grows by '
      'members; $_valueChanged',
  'WindowSystem.createWindow':
      'flutter3d_window: the window\'s settings themselves, a final value class a later option joins as an optional field rather than a parameter',
};

const String _dataSectionStep =
    'the step object the engine makes for the call (`DataSectionRead`, '
    '`DataSectionLoad`, `DataSectionInstall`), a final class that grows by '
    'members as a context does, named for what the section is asked to do';

/// The reason that lets a hook type stand in [hookValueParameters] whole:
/// the engine implements it and nobody outside does, so a member a minor
/// adds to it is the engine's own. Every other hook type is keyed there
/// member by member.
const String hookValueEngineImplements = _engineImplements;

// The reasons a type is the object a hook is handed, shared below.
const String _madeEvent =
    'an event made for the listener it is handed to, one object an '
    'occurrence that can gain members';
const String _madeForCall =
    'made by the engine for the one call, the object every hook of its kind '
    'is handed, which a later minor adds members to';
const String _askedAbout =
    'the thing every hook of its kind answers about, whose own members it '
    'reads and which a later minor adds to (`Mind` for a brain)';
const String _visited =
    'the node a visitor visits: a new kind of node is a new visit method '
    'with a default body, not a new parameter';
const String _handedSink =
    'a writer or a recorder made for the call, which a later minor gives '
    'more to write with';
const String _hostMade =
    'made by the plugin host for the plugin it installs, which a later '
    'minor adds members to';

/// The types a hook, a callback or a typedef may be handed as its one
/// parameter beside the ones whose name says they are made for the call
/// (`…Context`, `…Frame`, `…Request`, `…Probe`, `…Builder`, `…Call`),
/// each with why it is one. Type name to reason.
///
/// **Declared, not inferred.** The first version took any type of the
/// engine's own as a context, so `ShadowTechnique.kernelFor` was handed
/// the application's `ShadowSettings`, `PassContributor.boundsFor` a
/// `CameraView` and `ComputeStep.prepare` the `GraphicsDevice`: types
/// that can gain members, and not the hook's to grow — a member added to
/// `ShadowSettings` so a technique can learn more becomes a setting, one
/// added to `GraphicsDevice` part of the hardware interface. A type is a
/// context because the engine makes it for the call; one it is not is a
/// key in [hookValueParameters], with its reason. An entry no hook is
/// handed fails.
const Map<String, String> hookContextTypes = <String, String>{
  'AbsolutePixels': _visited,
  'Actor': _askedAbout,
  'ActorAnimationWrite': _madeForCall,
  'ActorGesture': _madeForCall,
  'ActorStride': _madeForCall,
  'ActorStridesRestore': _madeForCall,
  'AssetPlacement': _madeForCall,
  'AssetProgress': _madeEvent,
  'AssetRead': _madeForCall,
  'BehaviorCompositeTick': _madeForCall,
  'BehaviorParameters': _madeForCall,
  'BehaviorView': _madeForCall,
  'BlendTextureNode': _visited,
  'BrainHurt': _madeEvent,
  'BrainNoise': _madeEvent,
  'BusMix': _madeForCall,
  'CellChange': _madeEvent,
  'ChannelsTextureNode': _visited,
  'CharacterMove': _madeForCall,
  'ChaseFraming': _madeForCall,
  'CheckerTextureNode': _visited,
  'ChunkDrop': _madeForCall,
  'ClothStep': _madeForCall,
  'ColorTextureNode': _visited,
  'ConstraintForce': _madeForCall,
  'Damage': _madeEvent,
  'Delivered': _madeEvent,
  'DeviceLostEvent': _madeEvent,
  'Drag3DEnd': _madeEvent,
  'Drag3DUpdate': _madeEvent,
  'EditorCommandContext': _madeForCall,
  'EditorDocumentClosed': _madeEvent,
  'EditorDocumentOpened': _madeEvent,
  'EditorDocumentSaved': _madeEvent,
  'EditorDocumentSaving': _madeEvent,
  'EditorEvent': _madeEvent,
  'EditorPlayStarted': _madeEvent,
  'EditorPlayStopped': _madeEvent,
  'EditorRedone': _madeEvent,
  'EditorSelectionChanged': _madeEvent,
  'EditorUndone': _madeEvent,
  'EffectRender': _madeForCall,
  'ElementBurnerOut': _madeEvent,
  'ElementBurntOut': _madeEvent,
  'ElementCaught': _madeEvent,
  'ElementExploded': _madeEvent,
  'ElementFireLost': _madeEvent,
  'ElementFireSeen': _madeEvent,
  'ElementOut': _madeEvent,
  'ElementStep': _madeForCall,
  'ElementWetted': _madeEvent,
  'ElementsOverBudget': _madeEvent,
  'EntityCheck': _madeForCall,
  'EntitySpawn': _madeForCall,
  'EventDigestSink': _handedSink,
  'Expression': _visited,
  'ExpressionBinary': _visited,
  'ExpressionConditional': _visited,
  'ExpressionConstant': _visited,
  'ExpressionConstruct': _visited,
  'ExpressionNegate': _visited,
  'ExpressionNot': _visited,
  'ExpressionSwizzle': _visited,
  'ExpressionVariable': _visited,
  'ExpressionVisitor': _visited,
  'FirstPersonFraming': _madeForCall,
  'Fixture': _askedAbout,
  'FloatPush': _madeForCall,
  'FrameFraction': _visited,
  'FrameInfo': _madeEvent,
  'FrameOverTime': _madeEvent,
  'FrameResult': _madeEvent,
  'FrameSpan': _madeForCall,
  'FramingStep': _madeForCall,
  'FullscreenDraw': _madeForCall,
  'GameEffectsChange': _madeEvent,
  'GiftAnnounce': _madeEvent,
  'GiftGrant': _madeEvent,
  'GizmoDrag': _madeForCall,
  'GridArrival': _madeEvent,
  'HeadlessStart': _madeEvent,
  'Hover3D': _madeEvent,
  'ImageTextureNode': _visited,
  'ImportSettingsQuery': _madeForCall,
  'InvertTextureNode': _visited,
  'JetLanding': _madeEvent,
  'JointMotorChange': _madeForCall,
  'JointRelease': _madeEvent,
  'LevelCheck': _madeForCall,
  'LevelPresent': _madeEvent,
  'LevelSwapped': _madeEvent,
  'LevelsTextureNode': _visited,
  'LightFixtureBuild': _madeForCall,
  'MaterialArrayRead': _visited,
  'MaterialInputRef': _visited,
  'MaterialLet': _visited,
  'MaterialLocalRef': _visited,
  'MaterialOutput': _visited,
  'MaterialParamRef': _visited,
  'MaterialReturn': _visited,
  'MaterialSample': _visited,
  'MaterialStatement': _visited,
  'MaterialStatementVisitor': _visited,
  'Mind': _askedAbout,
  'ModeRinging': _madeForCall,
  'Model3DFailure': _madeEvent,
  'Environment3DFailure': _madeEvent,
  'ModelDressed': _madeEvent,
  'ModelWrite': _madeForCall,
  'NoiseTextureNode': _visited,
  'NormalFromHeightTextureNode': _visited,
  'ObserverRestore': _madeEvent,
  'OpenXrImageRef': _madeForCall,
  'OpenXrImageRelease': _madeForCall,
  'OpenXrImageWrite': _madeForCall,
  'OrbitFraming': _madeForCall,
  'OutputTextureNode': _visited,
  'OverheadFraming': _madeForCall,
  'PadReading': _madeForCall,
  'PadSnapshot': _madeForCall,
  'ParcelFlight': _madeForCall,
  'ParticleBirth': _madeForCall,
  'ParticleCloudStep': _madeForCall,
  'ParticleMotion': _madeForCall,
  'ParticleStep': _madeForCall,
  'PartyStep': _madeForCall,
  'PassedMarker': _madeEvent,
  'PeerBytes': _madeEvent,
  'PeerBytesDelivery': _madeForCall,
  'PeerDelivery': _madeForCall,
  'PeerMessage': _madeEvent,
  'PeerSend': _madeForCall,
  'PeerSendBytes': _madeForCall,
  'PipeFlow': _madeForCall,
  'PipelineStall': _madeEvent,
  'PluginFaulted': _madeEvent,
  'PluginHost': _hostMade,
  'PluginScope': _hostMade,
  'PredictedStep': _madeForCall,
  'ProbeSample': _madeForCall,
  'PublishedState': _madeEvent,
  'RayQuery': _madeForCall,
  'RenderParameterWrite': _madeForCall,
  'ReplayStart': _madeEvent,
  'ResourceSize': _visited,
  'ResourceSizeVisitor': _visited,
  'RollbackStep': _madeForCall,
  'SeatInput': _madeForCall,
  'SettledStep': _madeEvent,
  'SimSpawned': _madeForCall,
  'SimulationQuestion': _madeForCall,
  'SkippedPass': _madeEvent,
  'StepDivergence': _madeEvent,
  'SweepQuery': _madeForCall,
  'SweptContact': _madeForCall,
  'Tap3D': _madeEvent,
  'TextureNode': _visited,
  'TextureNodeVisitor': _visited,
  'TiledSpawn': _madeForCall,
  'TimelineBranch': _madeEvent,
  'ToolModeInput': _madeForCall,
  'TraceBlobWriter': _handedSink,
  'TuningChange': _madeEvent,
  'UvTransformTextureNode': _visited,
  'VehiclePlacement': _madeForCall,
  'VehicleStep': _madeForCall,
  'VoicePlacement': _madeForCall,
  'VoiceRoute': _madeForCall,
  'VoiceStart': _madeForCall,
  'VoiceUpdate': _madeForCall,
  'WasmInstantiation': _madeForCall,
  'WasmStep': _madeForCall,
  'WeaponShot': _madeEvent,
  'WorkloadBinding': _madeForCall,
  'WorkloadRecorder': _handedSink,
  'XrFrameEnd': _madeEvent,
  'XrHaptic': _madeEvent,
};

// ------------------------------------------------------------ 1.0: naming

/// Names the naming rules of item 28 let stand, each with the reason. Keyed
/// by the subject a finding names (`Type.member`, or a bare name).
const Map<String, String> britishSpellingAllowed = <String, String>{};

/// Lines of a base under `tool/api/abi_base/` that the release candidate
/// after the tag changes on purpose, by the base's file name, each with
/// why: a line of the base the package's file no longer holds, or a
/// vocabulary line new under a version the base already read.
///
/// **Only while the base is rc.1's.** The bases are the published tag's,
/// and two changes made after it were decided before 1.0 and are kept:
/// the shader ABI spells its scene colour copy in American, and the
/// material language takes every GLSL keyword from a source in every
/// version. Recording the bases at the next tag empties this table; the
/// rules refuse an entry whose line is no longer a difference.
///
/// Emptied at v1.0.0-rc.3, whose bases hold both changes.
final Map<String, Map<String, String>> abiBaseBreaks =
    <String, Map<String, String>>{};

/// Public types named as a library in `tool/structure/sdk_names.txt` names
/// one, with why each stays (A.8 of the API review).
///
/// **Only names a first game does not meet.** A name any `package:flutter/`
/// library or `dart:core` exports is never listed, and the rule refuses an
/// entry for one: a program that imports a facade beside `widgets.dart`,
/// `material.dart` or the libraries they are built from would read it as
/// ambiguous, which is the failure the rule exists for. What is here
/// collides with `dart:ui` or `dart:io`, which a game imports only to reach
/// the engine underneath Flutter or the file system, and there a `prefix`
/// is the usual way in.
///
/// `RenderView`, `LicenseEntry` and `AssetManifest` were listed here, each
/// "renamed before 1.0.0 if a game is seen importing both", a trigger no
/// rule could see. They are `CameraView`, `LicenseSection` and
/// `AssetBuildManifest`.
const Map<String, String> nameCollisionAllowed = <String, String>{
  'Scene':
      'the engine\'s scene graph, its first type; `dart:ui`\'s is a '
      'compositor layer tree that a widget never names',
  'FrameInfo':
      'what a view hands each frame\'s handler; `dart:ui`\'s is a decoded '
      'image codec\'s frame, reached only through `instantiateImageCodec`',
  'ResourceHandle':
      'a borrowed reference to a cached resource; `dart:io`\'s is a socket '
      'or file handle passed between processes',
  'Link':
      'the texture graph command that wires one node into another; '
      '`dart:io`\'s is a symbolic link, in code that already prefixes '
      '`dart:io` beside Flutter',
  'Pipe':
      'a pipe a liquid flows along between two vessels; `dart:io`\'s is an '
      'anonymous pipe between processes',
};

/// Readers that answer null for "not there", as `Type.member` or
/// `function`, each with what absent means (E.7).
///
/// **Absent, skipped, or a word that is not one.** A field a file need not
/// have, a part a newer build wrote that this one skips rather than refuse
/// the whole document over, or text a person typed that `double.tryParse`
/// would answer null for too.
const Map<String, String> nullAsErrorAllowed = <String, String>{
  'NavLinkDef.fromEntity':
      'absent: the entity is not a `nav_link`, or names no `to`; a level keeps every other entity, and a link it cannot read is one it does not have',
  'HubCache.read':
      'absent: the file is not in the cache, which the client then fetches; a file that is there and short fails the hash the client checks',
  'MemoryHubCache.read': 'absent: as HubCache.read',
  'DirectoryHubCache.read': 'absent: as HubCache.read',
  'SaveFile.read':
      'absent: nothing saved in the slot; a document that is there and does '
      'not read is a SaveNotRead, the sealed answer, with its reason',
  'DemoFile.read':
      'absent: no demo kept; a document that is there and does not read is '
      'a DemoNotRead, the sealed answer, with its reason',
  'Storage.read':
      'absent: a key-value store has no document by that name; one it '
      'could not read is reported by the store, and a document\'s reader '
      'above it (SaveFile, SettingsFile) answers its own refusals',
  'MemoryStorage.read': 'absent, as Storage.read',
  'FileStorage.read': 'absent, as Storage.read',
  'BinaryStorage.read': 'absent, as Storage.read',
  'MemoryBinaryStorage.read': 'absent, as Storage.read',
  'FileBinaryStorage.read': 'absent, as Storage.read',
  'DeviceClassMemory.read':
      'absent: no device class remembered yet, so the picker measures one',
  'InMemoryDeviceClassMemory.read': 'absent, as DeviceClassMemory.read',
  'readPluginStage':
      'absent: the build hook compiled no stage of that name, which '
      'RuntimeShaders turns into its typed MissingShaderStageException; a '
      'bundle that is there and does not load is the device\'s refusal',
  'ConformanceReportFile.readIn':
      'absent: a plugin whose suite has not run, or does not call '
      'runPluginConformance, has no report; a file that is there and does '
      'not read throws',
  'parseChunkThreshold':
      'a command-line word that is not a count; the command throws its '
      'usage exception',
  'parseDeviceClasses':
      'a command-line word that names no class; the command falls back to '
      'every class',
  'AnimationPath.fromGltf':
      'a glTF channel path this build does not animate, which a model skips',
  'readSurface':
      'a software shader stage, not a reader: null discards the '
      'fragment',
  'uploadCoatMap': 'absent: a material with no coat maps binds white',
  'uploadSheenMap': 'absent: a material with no sheen maps binds white',
  'uploadSpecularMap': 'absent: a material with no specular map binds white',
  'EditorCommand.fromJson':
      'an agent\'s command whose arguments do not read is refused whole, as '
      'a value the server answers with',
  'SetLights.fromArguments':
      'an agent\'s command whose arguments do not read is refused whole',
  'ExperimentEdit.fromJson':
      'an agent\'s edit whose arguments do not read is refused whole',
  'ColorField.parseHex': 'text a person typed that is not six hex digits',
  'NumberField.parse': 'text a person typed that is not a finite number',
  'CheckQuestion.fromStepProperties':
      'the lenient reading of a hand-authored step: no question is a step '
      'without one; `fromJson` is the strict reader',
  'HarvestJob.fromSnapshot':
      'a save must load: a worker whose seam is gone comes back idle',
  'ActionBinding.fromJson':
      'a binding shape a newer build wrote, kept by the map rather than read',
  'ModifierSlot.fromJson':
      'a modifier kind a newer build wrote, skipped rather than the project '
      'refused',
  'ProjectSelection.fromJson':
      'a stale selection is skipped, not a reason to lose the document',
  'decodeSectionJson':
      'answers the JSON value, which may be null; it throws for bytes that '
      'are not JSON',
  'EngineBundleStamp.decode':
      'absent: a bundle written by a build that does not stamp has none',
  'PublishedActor.read': 'absent: an actor that published no body',
  'ShadowCasting.fromWireName':
      'a word that names no mode, as `byName` answers',
};

/// The packages a user imports instead of the ones beneath them, each with
/// the imports it is meant to be read with: together they export every type
/// their API names (the rule `a facade exports every type its API names`).
/// `flutter3d_app` is the quickstart's, beside `flutter3d`.
final Map<String, List<String>> facadePackages = <String, List<String>>{
  'flutter3d': <String>['flutter3d'],
  'flutter3d_game': <String>['flutter3d_game'],
  'flutter3d_app': <String>['flutter3d', 'flutter3d_app'],
  // A kit is read beside the game facade, which its README tells a game to
  // import with it: together they name every type the kit's API names.
  for (final kit in _gameKits) kit: <String>['flutter3d_game', kit],
  // Not `flutter3d_education`: a lab is written with `lab.dart`,
  // `flutter3d_app` and `flutter3d`, and read beside those two the
  // education libraries reach the whole simulation through the loop and the
  // level, which `flutter3d_app` leaves to `flutter3d_sim` on purpose. Its
  // libraries re-export by name what a lab and an experiment write (`Demo`,
  // `DigestTrace`, `DataSourceTrace`, `Divergence`, `Probe`); the rest a
  // laboratory that steps its own world imports from `flutter3d_sim`.
};

const List<String> _gameKits = <String>[
  'flutter3d_game_kit',
  'flutter3d_game_physics',
  'flutter3d_game_platformer',
  'flutter3d_game_racing',
  'flutter3d_game_shooter',
  'flutter3d_game_strategy',
  'flutter3d_game_ui',
];

/// The facades whose `show` lists are held against the main libraries under
/// them (the rule `a facade names what it leaves out of the library under
/// it`): each public name of those libraries is on the list or in
/// [facadeLeavesOut].
const Map<String, List<String>> facadeShowListsHeld = <String, List<String>>{
  'flutter3d': <String>[
    'flutter3d_core',
    'flutter3d_hardware',
    'flutter3d_foundation',
    'flutter3d_fields',
    'flutter3d_hub',
    'flutter3d_plugin_api',
    'flutter3d_matter',
  ],
};

/// Public names of a library under a facade that its `show` list leaves
/// out, as `facade:Name`, each with why a caller of the facade never writes
/// it: they stay public in the package that declares them, one import away.
final Map<String, String> facadeLeavesOut = <String, String>{
  'flutter3d:expressionLanguageVersion':
      'the expression language\'s version, which each format embedding '
      'the language carries for itself; a tool that checks a vocabulary '
      'against it imports `flutter3d_foundation`, and nothing a caller of '
      'the facade writes takes it',
  for (final name in _halValidation) 'flutter3d:$name': _halValidationReason,
  for (final name in _hubClient) 'flutter3d:$name': _hubClientReason,
  for (final name in <String>[..._computePlacement, ..._computeDoor])
    'flutter3d:$name': _placementReason,
  for (final name in _computeKernelFacts) 'flutter3d:$name': _kernelFactsReason,
  'flutter3d:ComputeRequirement': _requirementReason,
  for (final name in _computeWorkload)
    'flutter3d:$name':
        'a simulation\'s compute handed to the engine (`RendererSteps.addWorkload`), written by the author of a physics core\'s fluid or of its view, who imports `flutter3d_hardware` and `flutter3d_core`; an application adds the view, which adds the workload',
  for (final name in _coreFormatInternals)
    'flutter3d:$name':
        'a file format\'s internals (record layouts, magic numbers, versions, block codecs and sniffers) that the readers and writers this facade exports apply (`F3dDecoder`, `GltfLoader`, `writeKtx2`, `readFmat`, `parseSplatPly`); a tool that reads the bytes itself imports `flutter3d_core`',
  for (final name in _coreMaterialLanguage)
    'flutter3d:$name':
        'the material language\'s tables, expression tree, emitters and evaluators, which a compiler of the language reads (the build hook, a backend, `flutter3d_app/software.dart`); a material author writes source, and an application loads it through `loadMaterial` and `bindMaterial`; a tool that parses or lowers it imports `flutter3d_core`',
  for (final name in _coreRendererInternals)
    'flutter3d:$name':
        'the renderer\'s own bookkeeping (cluster and shadow slots, sort keys, splat and probe constants, packed maps, field uploads, the scene\'s change epoch), public so the engine\'s other packages and tests reach it; an application drives the frame through `Renderer` and never writes these',
  for (final name in _coreHelpers)
    'flutter3d:$name':
        'a helper the engine\'s readers and passes share (a colour channel\'s curve, a slerp, an eigen solve, a neutral vertex value, a bake check): the facade gives the values they work on and the operations a caller writes (`LinearColor`, `Quaternion`, `withTextureTransform`, `safeRelativeAssetPath`)',
  for (final name in _hardwareBackendSide)
    'flutter3d:$name':
        'the backend\'s side of the hardware layer (an optional upload capability and its sizes, the shader bundle\'s kernel section, the format tables beyond flutter_gpu\'s, which readbacks convert, how a renderer stacks shader libraries): what a backend implements or reads, from `flutter3d_hardware`; an application hands the engine a device and never writes these',
  for (final name in _foundationBeneath)
    'flutter3d:$name':
        'the foundation\'s, beneath what the facade hands a caller: the base a placed event of the elements implements, the deterministic transcendentals the simulation\'s maths is written in, and the registry `migrate --data` fills (an engine registers its formats through `FormatRegistry`, which the facade exports)',
  for (final name in _pluginApiPlumbing)
    'flutter3d:$name':
        'the plugin contract\'s own plumbing: the order a registry sorts systems into, and the VM service extension a host registers and the schema it answers with; a plugin is written against the registries and the host, which the facade exports',
  for (final name in _matterPhysics)
    'flutter3d:$name':
        'the physical constants and the standard atmosphere a world\'s properties are worked out from; a caller reads them off `WorldProperties`, which the facade exports, so a number a world overrides is the one it gets',
  for (final name in _matterDocument)
    'flutter3d:$name':
        'the catalog\'s document sections, its checker and its table of units: what a loader and the editor read; a caller adds a substance through `MaterialCatalog` and reads its numbers off `PhysicalMaterial`',
  for (final name in _hubProtocol)
    'flutter3d:$name':
        'the model hub\'s wire protocol, for a server and the client\'s own reader: an application loads a model through `HubAssetSource` with a `HubReference`, and meets the protocol only as a `HubRefusal`',
  // W3: the facade is the application's surface. What a renderer extension,
  // a backend or a tool writes is imported from the package that declares
  // it; what a kept signature names stays (the rule `a facade exports every
  // type its API names` put those back).
  for (final name in _hardwareExtensionSide)
    'flutter3d:$name':
        'the hardware layer\'s for a renderer extension or a backend (shared and indirect buffers, mip chains, readback tables, a material section\'s codec, view passes, pipeline statistics) that no kept signature names: an application never writes them, and an extension imports `flutter3d_hardware`',
  for (final name in _materialLanguageTools)
    'flutter3d:$name':
        'the material language\'s parser, specializer, lowering, evaluator and its exceptions, which the build hook, a backend and an editor call; an application loads a material through `loadMaterial` and `bindMaterial`, and a tool that parses source imports `flutter3d_core`',
  for (final name in _offlineEncoders)
    'flutter3d:$name':
        'an offline encoder or optimiser the build tools run (block compression, KTX2 and PNG writing, vertex-cache ordering, splat packing): an application loads what they wrote, and a tool imports `flutter3d_core`',
};

const List<String> _hardwareExtensionSide = <String>[
  'MipChain',
  'PipelineStatistic',
  'SharedBuffer',
  'SharedTexture',
  'SharingException',
  'SharingMode',
  'ViewPass',
  'ViewPasses',
  'decodeMaterialSection',
  'dispatchIndirectArguments',
  'drawIndexedIndirectArguments',
  'encodeMaterialSection',
  'hardwareFormats',
  'indexWindow',
  'checkReadbackLevel',
  'floatReadbackFormats',
  'readbackFormats',
  'readbackRegionOf',
];

const List<String> _materialLanguageTools = <String>[
  'ExpressionCodec',
  'ExpressionSyntax',
  'MaterialComputeKernel',
  'MaterialComputePlacement',
  'MaterialSortIds',
  'MaterialSurfaceValues',
  'MaterialSyntaxException',
  'MaterialVariant',
  'MaterialVersionException',
  'describeMaterial',
  'emitMaterialFragment',
  'evaluateMaterial',
  'lowerMaterialCompute',
  'parseExpression',
  'parseMaterial',
  'specializeMaterial',
];

const List<String> _offlineEncoders = <String>[
  'VkFormat',
  'averageCacheMissRatio',
  'buildIdentityLut',
  'defaultVertexCacheSize',
  'encodeAstc4x4',
  'encodeBc1',
  'encodeBc3',
  'encodeCompressedPng',
  'encodeEtc2Rgb8',
  'encodeUastc',
  'encodeUastcBlock',
  'inflate',
  'optimizeTriangleOrder',
  'optimizeVertexCache',
  'optimizeVertexFetch',
  'payloadBits',
  'sortPackedKeys',
  'splatGpuSortLimit',
  'splatShC0',
  'splatVerticesPerSplat',
  'textureBytes',
  'uastcDataFormatDescriptor',
  'writeKtx2',
  'writeKtx2WithMips',
];

const List<String> _coreFormatInternals = <String>[
  // The `requires` entry `PipelineDocument` writes for itself.
  'pipelineConditionsRequirement',
  'F3dAttributeFlags',
  'F3dExtrasOwner',
  'F3dMorphFlags',
  'F3dRecord',
  'F3dSamplingFlags',
  'F3dSection',
  'GltfAccessorReader',
  'GltfAccessorType',
  'GltfFilters',
  'GltfPrimitiveMode',
  'Ktx2ColorModel',
  'Ktx2Container',
  'Ktx2GlobalDataField',
  'Ktx2HeaderField',
  'Ktx2ImageDescField',
  'Ktx2IndexField',
  'Ktx2SupercompressionScheme',
  'UniversalBlockFormat',
  'UsdzZip',
  'chooseUniversalTarget',
  'decodeImagePure',
  'decodeSplatPage',
  'decodeUniversalBlock',
  'encodeAstc4x4Block',
  'encodeEtc2Rgb8Block',
  'encodeSplatOctree',
  'encodeUniversalBlock',
  'encodeUniversalBlocks',
  'f3dFormat',
  'f3dHeaderBytes',
  'f3dMagic',
  'f3dSectionEntryBytes',
  'f3dSectionEntryBytesV2',
  'f3dVersion',
  'f3dWideMagic',
  'f3dmatFormat',
  'f3dsplatFormat',
  'fmatFormat',
  'fmatVersion',
  'hdrSizeOf',
  'isBasisUniversalKtx2',
  'isBinaryStl',
  'isKtx2BasisUniversal',
  'isKtx2File',
  'isPng',
  'ktx2HeaderBytes',
  'ktx2HeaderOffset',
  'ktx2Identifier',
  'ktx2IndexBytes',
  'ktx2IndexOffset',
  'ktx2LevelIndexEntryBytes',
  'ktx2LevelIndexOffset',
  'looksLikeAsciiStl',
  'looksLikeSpz',
  'materialExtensionsFromJson',
  'materialExtensionsToJson',
  'mergeSplats',
  'parseMtl',
  'parseSplatOctree',
  'parseSplatOctreeIndex',
  'pipelineFormat',
  'pipelineVersion',
  'sniffImageMimeType',
  'splatChannel',
  'splatColor',
  'splatOctreeExtension',
  'splatOctreeHeaderBytes',
  'splatOctreeIndexBytes',
  'splatOctreeNodeBytes',
  'splatOctreeVersion',
  'splatOpacity',
  'splatPageBytesPerSplat',
  'spzLatestVersion',
  'surfaceMaterialFromJson',
  'surfaceMaterialToJson',
  'toGltfFilters',
  'transcodeUniversal',
  'universalBlockFormat',
  'universalBlockKey',
  'universalBlockRgb',
  'universalBlockRgba',
  'zlibCompress',
  'zlibInflate',
];

const List<String> _coreMaterialLanguage = <String>[
  'MaterialArrayRead',
  'MaterialExpressionVisitor',
  'MaterialInputRef',
  'MaterialLocalRef',
  'MaterialParamRef',
  'MaterialSample',
  'applyBinary',
  'broadcastArguments',
  'checkMaterialSurface',
  'composeMaterialLit',
  'emitMaterialDebugStages',
  'emitMaterialVertex',
  'emitMaterialVertexStages',
  'evaluateMaterialAmbient',
  'evaluateMaterialComposite',
  'evaluateMaterialLight',
  'evaluateMaterialSurface',
  'evaluateMaterialVertex',
  'firstMaterialVersion',
  'isEngineBlockName',
  'materialAmbientInputs',
  'materialArrayLimit',
  'materialBuiltinVersions',
  'materialBuiltins',
  'materialCameraInputs',
  'materialCameraMembers',
  'materialCompositeInputs',
  'materialComputeInputs',
  'materialComputeParameters',
  'materialComputeTarget',
  'materialCross',
  'materialDebugStageName',
  'materialDepthCompareWire',
  'materialDepthCompares',
  'materialDepthLayerLimit',
  'materialFragCoordInput',
  'materialFrameInputs',
  'materialFrameMember',
  'materialFullscreenInputs',
  'materialGlobalPrefix',
  'materialInputs',
  'materialLanguageFirstVersion',
  'materialLanguageFrameVersion',
  'materialLanguageStagesVersion',
  'materialLanguageUpdatesVersion',
  'materialLanguageStandardVersion',
  'materialLanguageVariantsVersion',
  'materialLanguageVersion',
  'materialLightInputs',
  'materialLightTypeInput',
  'materialLightTypeMember',
  'materialLitInput',
  'materialNothingBehind',
  'materialOwnTexturePrefix',
  'materialParametersBlock',
  'materialReflect',
  'materialRefract',
  'materialReservedBlockNames',
  'materialSceneInputs',
  'materialStageIn',
  'materialStandardLightInput',
  'materialStandardLighting',
  'materialSurfaceDepthSlot',
  'materialSurfaceOutputs',
  'materialSyntax',
  'materialTextureBindings',
  'materialVertexInputs',
  'materialVertexOutputs',
  'materialVertexVariantStages',
  'materialVertexVariants',
  'renameMaterialSource',
];

const List<String> _coreRendererInternals = <String>[
  'BufferField',
  'ClusterDraws',
  'ClusterIndices',
  'FrameCaptureBuilder',
  'FramePassNames',
  'MeshVertexLayouts',
  'PackedLane',
  'PackedMap',
  'ProbeFace',
  'SceneShadows',
  'ShadowAssignment',
  'ShadowCandidate',
  'ShadowFaceScheduler',
  'ShadowSlotAllocator',
  'Texture3DField',
  'captureTextureFormats',
  'captureWordFor',
  'clusterEye',
  'decodeOctahedral',
  'encodeOctahedral',
  'ensureSphereCapacity',
  'fitRgba8Image',
  'gatherProbe',
  'impostorDecode',
  'impostorEncode',
  'irradianceReach',
  'jitterOffset',
  'lookAtRightHanded',
  'maxPayload',
  'mirrorAcrossPlane',
  'obliqueNearPlane',
  'packLanes',
  'packSceneSpheres',
  'payloadMask',
  'planeInEyeSpace',
  'probeFaceIsMirrored',
  'probeFaceViewProjection',
  'radixSortPackedKeys',
  'radixThreshold',
  'selectVisibleClusters',
  'sortKeyBits',
  'sortSplatKeys',
  'splatFloatsPerVertex',
  'splatKeyMax',
  'splatLeanLimit',
  'splatLowPass',
  'splatReach',
  'splatSortStages',
  'textureDecodeCap',
  'uploadCoatMap',
  'uploadSheenMap',
  'uploadSpecularMap',
];

const List<String> _coreHelpers = <String>[
  'SymmetricEigen',
  'animationTrackKey',
  'escapesAssetBase',
  'hasConflictingTextureTransforms',
  'isOrthographic',
  'linearToSrgb',
  'neutralColor',
  'neutralJoints',
  'neutralTangent',
  'neutralWeights',
  'noHit',
  'sharedTextureTransform',
  'shortestArcSlerp',
  'srgbToLinear',
  'symmetricEigen3',
];

const List<String> _hardwareBackendSide = <String>[
  'DeclaredUseChecks',
  'EncodedImageUpload',
  'ImageExtent',
  'LayeredShaderLibrary',
  'PlatformImageCopy',
  'PlatformImageKind',
  'PlatformTextures',
  'ShaderLibraryStack',
  'cappedImageSize',
  'decodeKernelSection',
  'encodeKernelSection',
  'encodedImageSize',
  'extendedBlendFactors',
  'extendedBlendOperations',
  'extendedTextureFormats',
  'kernelSectionVersion',
  'materialSectionVersion',
  'readbackConverts',
];

const List<String> _foundationBeneath = <String>[
  'FormatSpecs',
  'PlacedEvent',
  'Portable',
  'SinCos',
];

const List<String> _pluginApiPlumbing = <String>[
  'orderByConstraints',
  'vmSchemaVersion',
  'vmVersionExtension',
];

const List<String> _matterPhysics = <String>[
  'airDensityAt',
  'airHeatCapacityRatio',
  'boltzmannConstant',
  'lorenzNumber',
  'molarGasConstant',
  'molarMassOfDryAir',
  'speedOfSoundAt',
  'standardAirDensity',
  'standardAirTemperature',
  'standardAtmosphere',
  'standardGravity',
  'standardGravityVector',
  'standardRelativeHumidity',
  'standardSpeedOfSound',
  'stefanBoltzmann',
  'zeroCelsius',
];

const List<String> _matterDocument = <String>[
  'checkMaterialCatalog',
  'materialPairsSection',
  'physicalMaterialsRequirement',
  'physicalMaterialsSection',
  'propertyUnits',
];

const List<String> _hubProtocol = <String>[
  'HubEndpoint',
  'HubHello',
  'HubHelloRequest',
  'HubModel',
  'HubProtocol',
  'HubProtocolVersion',
  'HubResolveRequest',
  'HubServer',
  'hubRefusalFromJson',
  'hubRefusalToJson',
];

/// Packages whose types a facade's API names and the facade leaves to that
/// package, as `facade: {package: why}`: every type the package declares is
/// excused, with why a caller of the facade that writes one depends on it.
///
/// **For a package the facade is written over, not beside.** A kit whose
/// ragdoll is given the native core's world names the whole of that core's
/// API through it; listing each of its types by name would say the same
/// thing fifty times.
const Map<String, Map<String, String>>
facadeGapFromAllowed = <String, Map<String, String>>{
  'flutter3d_game_physics': <String, String>{
    'flutter3d_physics_native':
        'the native physics core\'s: a ragdoll is given the `NativeWorld` '
        'a game opened from it, and a game that uses one depends on it to '
        'choose that core (the README\'s ragdoll section)',
    'flutter3d_effects':
        'the elements\' fires and water, which `elements.dart` hears and '
        'lights: a game that adds elements imports them',
    'flutter3d_elements':
        'the elements\' bodies, steps and events under `flutter3d_effects`\' '
        '`Elements`, which `elements.dart` hears and lights: a game that '
        'adds elements imports them',
    'flutter3d_net':
        'the relay\'s transport and wire, under a party\'s seat: a game '
        'that plays over its own socket imports it; a party seated by '
        '`PartySession` needs only the seat, which `party.dart` exports',
    'flutter3d_foundation':
        'the base of the elements\' events, `PlacedEvent`, read through '
        'the elements a game imports from `flutter3d_effects`',
    'flutter3d_game_kit':
        'the world\'s daylight, which `DaylightOnWater` lights the water '
        'by: the README\'s elements section imports `flutter3d_game_kit/'
        'world.dart` beside it',
  },
};

/// Types a facade's API names and the facade leaves to the package that
/// declares it, as `facade:Type`, each with why a caller of the facade never
/// writes it.
final Map<String, String> facadeGapAllowed = <String, String>{
  for (final facade in facadePackages.keys)
    for (final name in _halValidation) '$facade:$name': _halValidationReason,
  for (final facade in facadePackages.keys)
    for (final name in _computePlacement) '$facade:$name': _placementReason,
  for (final facade in facadePackages.keys)
    '$facade:ComputeRequirement': _requirementReason,
  for (final facade in facadePackages.keys)
    for (final name in _computeWorkload)
      '$facade:$name':
          'a simulation\'s compute handed to the engine '
          '(`RendererSteps.addWorkload`): written by the author of a physics '
          'core\'s fluid or of its view, who imports `flutter3d_hardware` '
          'and `flutter3d_core`, never by a game a facade serves',
  for (final facade in facadePackages.keys)
    '$facade:WorkgroupSize':
        'read off a parsed compute stage (`MaterialProgram.workgroupSize`), '
        'which `parseMaterial` builds and a caller never writes by hand; a '
        'kernel author imports `flutter3d_shaders/kernel.dart`',
  for (final facade in facadePackages.keys)
    '$facade:PlatformTextures':
        'a capability a backend mixes into its device and a widget drawn '
        'into a texture asks of one (`flutter3d_app`\'s `textureFromImage`): '
        'a backend author imports `flutter3d_hardware`, and an application '
        'hands the engine a device and never writes it',
  for (final facade in facadePackages.keys)
    '$facade:DeclaredUseChecks':
        'what a `ValidatingDevice` lists among its extensions, asked for by '
        'the renderer; a backend or plugin author who validates imports '
        '`flutter3d_hardware`, and a game never writes it',
  for (final facade in facadePackages.keys)
    for (final name in const <String>['PlatformImageCopy', 'PlatformImageKind'])
      '$facade:$name':
          'what a `PlatformTextures` device takes and where it copies it, '
          'named by that capability\'s members: written by a backend author '
          'or by `flutter3d_app`\'s `VideoTexture`, who import '
          '`flutter3d_hardware`, for `PlatformTextures`\' reason',
  for (final facade in facadePackages.keys)
    for (final name in <String>['LayeredShaderLibrary', 'ShaderLibraryStack'])
      '$facade:$name':
          'how a renderer stacks the shader libraries it was handed, so the '
          'last added wins a name: `Renderer.renderSteps.addMaterials` keeps '
          'the stack, and a caller hands it a library and never builds one; '
          'a backend author imports `flutter3d_hardware`',
  for (final facade in facadePackages.keys)
    for (final name in _kernelLanguage)
      '$facade:$name':
          'the kernel language\'s (`package:flutter3d_shaders/kernel.dart`), '
          'named by `SkinningHook.kernels` and a compute step: the author of '
          'a compute kernel imports the language itself, which the facades '
          'do not depend on outside their tests',
  for (final name in <String>[
    'Rule',
    'RuleBook',
    'RuleIndicator',
    'RuleInput',
    'RuleState',
  ])
    'flutter3d_game_strategy:$name':
        'the rule language of `flutter3d_sim` (`rules.dart`) that '
        '`ObjectiveRules` shows a ridge through: a game that only shows the '
        'ridge reads `ObjectiveRules.noticeOf` and the marker\'s colour, and '
        'one that writes rules of its own imports the rule language itself, '
        'as the lesson pages do',
  for (final name in _simulationBehindTheView)
    'flutter3d_app:$name':
        'the simulation\'s, reached through the loop, the level and the '
        'input the view names: code that writes it steps a world, and '
        'imports `flutter3d_game`, which exports it, or `flutter3d_sim` '
        'itself, as the modeller and the lessons do (`flutter3d_education`\'s '
        '`lab.dart` re-exports what a lab names)',
  for (final facade in <String>[
    'flutter3d_app',
    'flutter3d_game',
    'flutter3d_game_kit',
    'flutter3d_game_physics',
    'flutter3d_game_platformer',
    'flutter3d_game_racing',
    'flutter3d_game_shooter',
    'flutter3d_game_strategy',
    'flutter3d_game_ui',
  ])
    for (final name in <String>[
      'FluidAir',
      'LiquidShapeSolver',
      'MeniscusRequest',
      'SolidSurface',
      'SurfaceModes',
      'SurfaceModesRequest',
      'TubeMeniscus',
      if (facade != 'flutter3d_app') ...<String>['Puddle', 'PuddleSurface'],
    ])
      '$facade:$name':
          'a liquid\'s air, its puddles, what a wall is made of and where '
          'its shapes are solved, which a bench or a laboratory builds from '
          '`flutter3d_physics` itself: a game a facade serves hands its '
          'world a floor (`PlaneObstacle`) and leaves the air its world\'s, '
          'the surface the default and the shapes solved at once',
  for (final name in _physicsBehindTheView)
    'flutter3d_app:$name':
        'the physics a loaded level\'s collision world is made of, its stock '
        'backend and the obstacles and liquid a jet meets: a simulation\'s, '
        'exported by `flutter3d_game`',
  for (final facade in <String>[
    'flutter3d_app',
    'flutter3d_game',
    ..._gameKits,
  ])
    for (final name in _runtimeShadersBehindTheView)
      '$facade:$name':
          'the run-time shaders a view builds for its data plugins, read off '
          '`Flutter3dEngine.runtimeShaders` to say which is in use and why a '
          'material is off: an engine wired by hand builds its own and '
          'imports `flutter3d_core/data_plugins.dart`, which declares them',
  for (final name in <String>['CombineRule', 'QueryFilter'])
    'flutter3d_app:$name':
        'how a body combines its contacts and which colliders a query meets, '
        'set on the simulation\'s bodies and queries: exported by '
        '`flutter3d_game`',
  'flutter3d_game_physics:JointMotor':
      'the motor of a native joint, named by the `NativeWorld` a ragdoll is '
      'given: a game that drives one imports `flutter3d_physics_native`, '
      'which still exports it',
};

const List<String> _runtimeShadersBehindTheView = <String>[
  'MaterialCompileRequest',
  'MaterialCompileResult',
  'MaterialCompiler',
  'MaterialCompilerRegistry',
  'MaterialStageSource',
  'PackedStage',
  'PreparedAttribute',
  'PreparedBlock',
  'PreparedMember',
  'PreparedSampler',
  'PreparedStage',
  'RuntimeRenderStep',
  'RuntimeShaders',
];

const List<String> _simulationBehindTheView = <String>[
  'ActionDeclaration',
  'ActionKind',
  'ActionSet',
  'Activation',
  'ActivationOutcome',
  'Actor',
  'ActorDied',
  'ActorDirector',
  'ActorGesture',
  'ActorStride',
  'ActorStrides',
  'ActorStridesRestore',
  'ActorSystem',
  'AtLeastOne',
  'Avoidance',
  'AxisAction',
  'BehaviorChildren',
  'BehaviorComposite',
  'BehaviorCompositeTick',
  'BehaviorContext',
  'BehaviorKinds',
  'BehaviorLeaf',
  'BehaviorParameters',
  'BehaviorStatus',
  'BehaviorView',
  'BehaviorsRead',
  'Blackboard',
  'Brain',
  'BrainHurt',
  'BrainNoise',
  'BrushSurface',
  'ButtonKind',
  'ButtonPair',
  'CatchUp',
  'CompositeBuilder',
  'Consideration',
  'ConsiderationBuilder',
  'CutsceneKind',
  'Damage',
  'Damageable',
  // A recorded run, named by the checked `InputTapePlayback` the loop's
  // `playback` holds, and what a run file is made of: read and replayed by
  // `flutter3d_game`, which exports them.
  'DataSourceTrace',
  'Demo',
  'DemoLevelSwap',
  'DigestTrace',
  'Divergence',
  'EventDivergence',
  'EventTrace',
  'GhostFrame',
  'PoseRecord',
  'PoseRecordFrame',
  'GhostTape',
  'DeterminismCheck',
  'DoorKind',
  'DualAxisAction',
  'EcsWorld',
  'EntityCheck',
  'EntitySpawn',
  'EventBus',
  'ExactlyOne',
  'ExitKind',
  'ExitReachable',
  'Facing',
  'Fixture',
  'FlowField',
  'FrameSpan',
  'GameAction',
  'GameRandom',
  'Health',
  'Heightfield',
  'JumpLink',
  'JumpReach',
  'LeafBuilder',
  'LevelScope',
  'LiftKind',
  'LightBehavior',
  'LightFixtureKind',
  'LightmapFace',
  'LoopChange',
  'Mechanism',
  'MechanismEvents',
  'MechanismWorld',
  'Mind',
  'NavArea',
  'NavGrid',
  'NavLattice',
  'NavMesh',
  'NavMeshRoute',
  'NavMeshSettings',
  'Navigation',
  'OpenKind',
  'PlatformKind',
  'PlayerSpawnKind',
  'Probe',
  'ProbeRegion',
  'ProbeSample',
  'ProbeSampler',
  'ProbeSamplers',
  'PublishedWorlds',
  'ReflectionProbeKind',
  'RenderSettingsPatch',
  'Rider',
  'SequenceSignal',
  'SimQueries',
  'SimulationAnswer',
  'SimulationQueryRegistry',
  'Snapshot',
  'Snapshots',
  'SpawnContext',
  'StepDivergence',
  'StepEventSummary',
  'TriggerKind',
];

const List<String> _physicsBehindTheView = <String>[
  'CharacterController',
  'CharacterMove',
  'CharacterMoved',
  'CharacterMover',
  'CharacterPush',
  'ClothMesh',
  'ClothSettings',
  'ClothSimulation',
  'ClothStep',
  'Collider',
  'ColliderKind',
  'CollisionBox',
  'CollisionCapsule',
  'CollisionContext',
  'CollisionHeightfield',
  'CollisionListener',
  'CollisionShape',
  'CollisionSphere',
  'CollisionWedge',
  'ContactFilter',
  'CustomShape',
  'DartPhysics',
  'DynamicsRequest',
  'FloatPush',
  'FluidMedium',
  'FluidSolver',
  'FreeSurface',
  'InsideWalls',
  'JetLanding',
  'JetReceiver',
  'LiquidBody',
  'LiquidLayer',
  'ModeRinging',
  'MovementSettings',
  'OutsideWalls',
  'ParcelFlight',
  'ParticleMotion',
  'PipeFlow',
  'PlaneObstacle',
  'RayHit',
  'RayQuery',
  'RigidBody',
  'RigidDynamics',
  'Spill',
  'SweepHit',
  'SweepQuery',
  'VesselShape',
  'VesselSpan',
  'WedgeUphill',
  'WindSettings',
  'WorldRays',
  'WorldSweeps',
];

/// A compute workload's types (`flutter3d_hardware`, `flutter3d_core`),
/// which `RendererSteps.addWorkload` names.
/// Where compute runs: the hardware layer's and the backends' alone, which
/// nothing above them names (`only the hardware layer and the backends say
/// where compute runs`).
const List<String> _computePlacement = <String>[
  'ComputeExecutor',
  'ComputeExecutors',
  'ComputePlacement',
];

/// The hardware layer's door to where compute runs, which the engine's
/// steps use and nothing a facade serves calls.
const List<String> _computeDoor = <String>[
  'ComputeFallback',
  'ComputeFallbackError',
  'ComputeNeeds',
  'FrameCompute',
  'HostedWork',
  'NativeLanes',
  'PassedOver',
  'PlacedWork',
];

/// What a kernel's author and the conformance suite read in the hardware
/// layer: the portable profile and the tolerances, which no game writes.
/// The HAL's contract held to a caller on any backend, which a test or a
/// tool wraps a device in.
const List<String> _halValidation = <String>[
  'HalContractViolation',
  'HalRule',
  'ValidatingDevice',
];

const String _halValidationReason =
    'a test\'s or a tool\'s wrapper that holds a caller to the HAL\'s '
    'contract (`ValidatingDevice`), which a game a facade serves never '
    'writes; a test imports `flutter3d_hardware`';

/// The hub's client and its seams.
const List<String> _hubClient = <String>[
  'HttpHubServer',
  'HubCache',
  'HubClient',
  'HubTransport',
  'HubTransportRequest',
  'HubTransportResponse',
  'MemoryHubCache',
  'MemoryHubTransport',
];

const String _hubClientReason =
    'the hub\'s client and its seams, which an application meets only to '
    'point the client somewhere else (a cache directory, a test\'s fake hub) '
    'and imports `flutter3d_hub` for; it loads a model through '
    '`HubAssetSource` or a `hub:` path, which the facade gives';

const List<String> _computeKernelFacts = <String>[
  'KernelTolerance',
  'PortableComputeProfile',
  'kernelTolerances',
  'ulpsBetween',
];

const String _kernelFactsReason =
    'what a kernel\'s author reads about the kernel language (the portable '
    'profile, the tolerance of each inexact operation) and the conformance '
    'suite holds a device to; a game a facade serves writes none of it, and '
    'a kernel\'s author imports `flutter3d_hardware`';

const String _requirementReason =
    'what a compute step or a workload requires, written by the author of '
    'one, who imports `flutter3d_hardware` beside `flutter3d_core` as the '
    'author of a workload does; a game a facade serves never states one';

const String _placementReason =
    'where compute runs, which the hardware layer decides and a backend '
    'registers a device for; nothing a facade serves may name it, so a '
    'caller of the facade never writes it';

const List<String> _computeWorkload = <String>[
  'ComputeWorkload',
  'WorkloadBinding',
  'WorkloadBuffer',
  'WorkloadRecorder',
  'WorkloadStep',
];

const List<String> _kernelLanguage = <String>[
  'ComputeKernel',
  'DartKernel',
  'KernelBinding',
  'KernelBindingKind',
  'KernelImage',
  'KernelInputs',
  'KernelTexture',
  'KernelUniformBlock',
  'KernelUniformMember',
  'WgslKernel',
  'WorkgroupId',
];

/// Third-party types a published package names in its API, as
/// `package:Type`, each with why the type belongs in the contract and its
/// package's major may become ours (A.5).
final Map<String, String> thirdPartyTypeAllowed = <String, String>{
  // The bridges: a package whose whole point is another package's types.
  for (final type in <String>[
    'Broadphase',
    'ButtonComponent',
    'CollisionCallbacks',
    'Component',
    'ComponentEffect',
    'DragCallbacks',
    'DragCancelEvent',
    'DragEndEvent',
    'DragStartEvent',
    'DragUpdateEvent',
    'FlameGame',
    'HasCollisionDetection',
    'HasGameReference',
    'HasVisibility',
    'JoystickComponent',
    'OpacityProvider',
    'OverlayWidgetBuilder',
    'PointerMoveCallbacks',
    'PositionComponent',
    'ReadOnlyPositionProvider',
    'ShapeHitbox',
    'Sprite',
    'SpriteAnimation',
    'SpriteAnimationTicker',
    'TapCallbacks',
    'TapCancelEvent',
    'TapDownEvent',
    'TapUpEvent',
    'TextPaint',
    'Viewfinder',
    'World',
  ])
    'flame_flutter3d:$type':
        'Flame\'s, and the package is the bridge to Flame: its components '
        'extend Flame\'s and take Flame\'s events, so its major follows '
        'Flame\'s by design',
  for (final type in <String>['TiledMap', 'TiledObject', 'TileLayer'])
    'flame_flutter3d:$type':
        'the Tiled map `flame_tiled` reads, which `TiledWorld3d` raises into '
        '3D; the bridge takes the map a Flame game already loaded',
  'flame_flutter3d_audio:Component':
      'Flame\'s: the package is the bridge between Flame\'s components and '
      'the engine\'s sound',
  'flame_multiplayer_dashwire:WireConnection':
      'dashwire\'s: the package is the adapter from dashwire\'s connection '
      'to the engine\'s transport, and dashwire is before 1.0; it is why the '
      'package is outside the 1.0 promise (SUPPORT.md)',
  // Another package's.
  'flutter3d_app:Clock':
      '`package:clock`\'s, the Dart team\'s injectable wall clock, which a '
      'test of a frame clock overrides; a 1.x major of it is not expected',
  'flutter3d_audio:SoLoud':
      'the engine instance of `flutter_soloud` a game already holds, handed '
      'to `adoptSoLoud` in `package:flutter3d_audio/soloud.dart` alone, the '
      'library that follows `flutter_soloud`\'s major (SUPPORT.md); the main '
      'library names no `flutter_soloud` type',
  'flutter3d_build:BuildInput':
      'the build hook\'s input, `package:hooks`\' type: a build hook is '
      'written against the SDK\'s hook protocol, which defines it',
  'flutter3d_build:BuildOutputBuilder':
      'the build hook\'s output, `package:hooks`\' type, as `BuildInput`',
  'flutter3d_build:Glob':
      'an asset rule\'s pattern, `package:glob`\'s, the Dart tooling\'s own '
      'pattern type that `build.yaml` patterns are read with',
  'flutter3d_build:OS':
      'the target operating system of `package:code_assets`, the SDK\'s '
      'hook protocol, which the device classes are chosen by',
  'flutter3d_editor_play:Event':
      '`package:vm_service`\'s: the editor\'s play tooling reads a running '
      'game through the VM service protocol, and is a tool, not a runtime; it is why the package is outside the 1.0 promise (SUPPORT.md)',
  'flutter3d_editor_play:RPCError': '`package:vm_service`\'s, as `Event`',
  'flutter3d_editor_play:VmService': '`package:vm_service`\'s, as `Event`',
  'flutter3d_education_lti:Client':
      'the HTTP client of `package:http`, which an LMS client takes so a '
      'test or a platform with its own client passes one',
  'flutter3d_education_lti:RSAPrivateKey':
      '`pointycastle`\'s: an LTI tool signs with the key its platform '
      'registered, read from a PEM it already holds; it is why the package is outside the 1.0 promise (SUPPORT.md)',
  'flutter3d_education_lti:RSAPublicKey':
      '`pointycastle`\'s, as `RSAPrivateKey`',
  'flutter3d_game:Client':
      'the HTTP client of `package:http`, which the cloud save takes so a '
      'test or a platform with its own client passes one',
  'flutter3d_lints:CompilationUnit': 'the analyzer\'s syntax tree a lint reads',
  'flutter3d_lints:Plugin':
      'the analyzer plugin API\'s: `main.dart`\'s `plugin` is what the '
      'analyzer loads, and the rule classes it registers are the package\'s '
      'own; it is why the package is outside the 1.0 promise (SUPPORT.md)',
  'flutter3d_mcp:StreamChannel':
      '`package:stream_channel`\'s, the Dart team\'s two-way channel the MCP '
      'transport is written over',
  'flutter3d_pointer_lock:PlatformInterface':
      'the federated plugin base of `plugin_platform_interface`, which every '
      'platform implementation of a Flutter plugin extends',
  'pad_input:PlatformInterface':
      'the federated plugin base, as in `flutter3d_pointer_lock`',
  'flutter3d_net:WebSocketChannel':
      'the channel `web_socket_channel` opens, which `WebSocketTransport` '
      'wraps so a caller with its own (a test, a proxy) passes it; the Dart '
      'team\'s package',
};

/// A 1.x package whose signatures name a type of a third-party package
/// resolved at 0.x, as `'<package> -> <dependency>'`, each with how the
/// package's own version follows that dependency's (CONTRACTS, "A bridge to
/// a package at 0.x"). A 0.x minor may change the type, so a 1.x signature
/// that names it breaks with it unless the package's release follows; an
/// entry here is the promise that it does. One no longer needed is a
/// finding.
const Map<String, String> zeroThirdPartyFollows = <String, String>{
  'flame_flutter3d -> tiled':
      'the bridge takes the Tiled map a Flame game already loaded through '
      '`flame_tiled`, which pins `tiled` to one 0.x minor; a minor of this '
      'package follows a minor of `tiled` the way it follows Flame\'s',
  'flame_multiplayer_dashwire -> dashwire':
      'an adapter over `dashwire`\'s connection and nothing else: its '
      'constraint is one 0.x minor of `dashwire`, and a minor of this '
      'package follows each minor of it',
  'flutter3d_lints -> analysis_server_plugin':
      'the analyzer loads `main.dart`\'s `plugin`, a `Plugin`; nothing else '
      'names the plugin API, and a minor of this package follows each minor '
      'of `analysis_server_plugin` the analyzer ships',
};

/// Public types a published package throws and exports from no library, as
/// `package:Type`, each with why no caller catches it by name.
const Map<String, String> thrownTypeAllowed = <String, String>{
  'flutter3d_build:BuildError':
      '`package:hooks`\' own failure, thrown from the build hook to the SDK\'s '
      'hook runner, which reports it; no code of a caller\'s catches it',
};

/// Public plain classes, each with why it says nothing about who extends
/// it. Empty: every public class is `final`, `base`, `sealed` or
/// `interface`.
const Map<String, String> plainClassAllowed = <String, String>{};

/// Types the open-set rule reads as sets and that are not, each with why.
/// Every one of the hundred and three sets that predated the rule has
/// `values` and `byName` now, and the types that only looked like sets (a
/// colour's presets, a sampler, a usage bit set, a unit that `*` and `/`
/// compose) are no longer read as sets. Empty.
const Map<String, String> openSetShapePending = <String, String>{};

/// Constructors that keep optional positional parameters, as `Type.Type`
/// or `Type.named`, each with why it never grows (E.5).
///
/// **A value that is its numbers, or a registry seeded with its first
/// entries.** A colour's alpha after its three channels is `Color`'s own
/// shape and no fifth channel comes; a registry grows by `add` or
/// `register`, never by its constructor; a wrapper of one number has no
/// second one to take.
const Map<String, String> optionalPositionalAllowed = <String, String>{
  'LinearColor.LinearColor': 'r, g, b and an alpha: a colour has no fifth',
  'LinearColor.fromSrgb': 'r, g, b and an alpha: a colour has no fifth',
  'SrgbColor.SrgbColor': 'r, g, b and an alpha: a colour has no fifth',
  'FormatSpecs.FormatSpecs':
      'a registry seeded with its first specs; it grows by `add`',
  'FormatRegistry.FormatRegistry':
      'a registry seeded with its first specs; it grows by `add`',
  'DataSections.DataSections':
      'a registry seeded with its first sections; it grows by `register`',
  'WorldFields.WorldFields':
      'a registry seeded with its first fields; it grows by `add`',
  'MaterialCompilerRegistry.MaterialCompilerRegistry':
      'a registry seeded with its first compilers; it grows by `register`',
  'EntityKinds.EntityKinds':
      'a registry seeded with its first kinds; it grows by `add`',
  'AssetSources.AssetSources':
      'a registry seeded with its first schemes; it grows by `add`',
  'Bindings.Bindings':
      'a table seeded with its first bindings; it grows by `bind`',
  'Mixer.Mixer':
      'a table seeded with its first bus volumes; it grows by '
      'setting one',
  'MemoryStorage.MemoryStorage':
      'a store seeded with its first documents; it grows by writing one',
  'EntityLayout.ecs': 'the path the layout is, segment by segment',
  'FrameFraction.FrameFraction': 'the one divisor the size is',
  'InterpolatedAngle.InterpolatedAngle': 'the one angle it starts at',
  'Stockpile.Stockpile': 'the one amount it holds',
  'InMemoryDeviceClassMemory.InMemoryDeviceClassMemory':
      'a test double of one value, the class it answers',
  // Methods and functions, since the rule read them (S10).
  'Vector3Foundation.toLinearColor':
      'a colour\'s alpha after its three channels, as `LinearColor` takes it',
  'ComputeEncoder.dispatch':
      'a workgroup count\'s y and z after its x: a dispatch has three '
      'dimensions, as every GPU API spells it',
  'DartKernel.dispatch': 'a workgroup count\'s y and z, as `dispatch`',
  'WorkloadRecorder.dispatch':
      'a workgroup count\'s y and z after the kernel and its x, as '
      '`ComputeEncoder.dispatch` takes them',
  'FakeComputePass.dispatch':
      'the fake\'s override of `ComputeEncoder.dispatch`, whose shape it keeps',
  'dispatchIndirectArguments': 'a workgroup count\'s y and z, as `dispatch`',
  'BoundTexture.sampleCube':
      'the CPU shading language\'s mirror of GLSL\'s `textureLod`, whose '
      'level is GLSL\'s own optional argument',
  'BoundTexture.sampleCubeLayer': 'GLSL\'s `textureLod` on a cube array',
  'CpuStorageTexture.load': 'GLSL\'s `imageLoad`, whose layer is optional',
  'CpuStorageTexture.store': 'GLSL\'s `imageStore`, as `load`',
  'CpuTexture.planeCount': 'a level of a texture, as GLSL\'s `textureSize`',
  'shadowFactor':
      'a shading helper the CPU stages call as GLSL\'s would, with the '
      'fragment context last and optional',
  'SplatCloud.covarianceOf':
      'where in the caller\'s output buffer to write: the `out` idiom\'s '
      'offset',
  'FakeFlutterTool.kill':
      'a fake process, which mirrors `Process.kill([signal])` as it '
      'stands in for one',
  'PluginDependency.PluginDependency':
      'the plugin contract\'s own: made named with the dependency ranges '
      'in that package, which owns the migration',
  'PluginFormatException.PluginFormatException':
      'the plugin contract\'s own: made named in that package with its '
      'other exceptions',
};

/// British words a tool still takes beside the American one, as
/// `server/tool/word`, each with why: a word an agent written against an
/// earlier version sends, which the tool goes on reading so that no caller
/// breaks, as an `alias` keeps an old tool name.
const Map<String, String> britishSchemaAllowed = <String, String>{
  'flutter3d.model/paint.stroke/colour':
      'the argument before `color`; read when `color` is not given',
  'flutter3d.model/paint.stroke/centre':
      'a sample\'s point before `center`; read when `center` is not given',
  'flutter3d.model/paint.vertexColor/colour':
      'the argument before `color`; read when `color` is not given',
  'flutter3d.model/paint.vertexColor/centre':
      'a sample\'s point before `center`; read when `center` is not given',
  'flutter3d.model/object.setOrigin/boundsCentre':
      'the placement before `boundsCenter`, and the word a journal writes',
};

/// Verbs the creation and teardown rule lets stand.
const Map<String, String> verbAllowed = <String, String>{
  'SimWorld.get':
      'the ECS pair `get`/`set` the review names for `SimWorld` (§C): a '
      'component is got and set, and neither is a creation',
  'EcsWorld.get': 'the implementation of `SimWorld.get`',
  'ResourceHandle.release':
      'a borrowed reference handed back to its cache, not the end of an '
      'object: the resource goes when its last holder releases it, and a '
      'handle is the half of a pair whose other half is `acquire`',
  'SceneTurn.release':
      'a turn handed on to the next load, as a lock is released: the scene '
      'the turn belongs to lives on',
  'SaveResolution.takeRemote':
      'a value of an open set, not a call: the answer "take the remote copy" '
      'a comparison gives, named as the enum value it was, beside '
      '`keepLocal`',
  // A synchronous `open` that stays: a session over a document already in
  // memory, which a tool opens and closes as it would one read from disk.
  'SimSession.open': 'a session made at once over a world in memory',
  'EditorSession.open': 'a session made at once over a document in memory',
  'EditorSession.openExperiment':
      'a session made at once over an experiment in memory',
  'ModelSession.open': 'a session made at once over a model in memory',
  'HasFlutter3d.open3d':
      'a step of Flame\'s own lifecycle, paired with `close3d` and the '
      '`onOpen3d` hook a game overrides: the device it opens on is already '
      'open, handed in by the widget',
};

/// Amounts of light outside the core's light and camera types, each with
/// the photometric unit it is in (`lightValuesIn`).
const Map<String, String> lightUnitsAllowed = <String, String>{
  'LevelLight.sunIlluminance':
      'lux: what a directional level light made without an intensity '
      'shines with, as `LightNode.sunIlluminance`',
  'Daylight.sunIntensity':
      'lux: the sun at noon before the air takes its share',
  'SceneLighting.exposure':
      'a linear exposure, as `RenderSettings.exposure` takes it (CONTRACTS, '
      '"Light"); EV100 is `PhysicalCamera`\'s',
  'SceneLighting.copyWith(exposure)': 'a linear exposure, as above',
  'LightShading.displayOf(exposure)':
      'a linear exposure, as `RenderSettings.exposure` takes it',
  'Light3D.sunColor':
      'a colour, unitless: the chromaticity a sun shines with, its amount '
      'being `sunIlluminance`',
  'Light3D.sunIlluminance': 'lux: the illuminance a default sun gives',
  'SkyPreset.sunColor':
      'a colour, unitless: the chromaticity `sunIlluminance` gives the amount '
      'of',
  'SkyPreset.sunIlluminance': 'lux, on a surface facing the sun',
  'SkyPreset.zenith':
      'a colour of the gradient the renderer draws, relative luminance where '
      'one is `RenderMaterial.defaultEmissiveStrength` nits, as the sky '
      'settings\' colours are',
  'SkyPreset.horizon': 'as `SkyPreset.zenith`: nits over 1843.2',
  'Elements.sky(zenith)':
      'a colour, unitless: the hue, and how much brighter the horizon is; '
      'the amount is `luminance`, in nits',
  'Elements.sky(horizon)':
      'as `Elements.sky(zenith)`: unitless, nits given apart',
  'Elements.sky(luminance)': 'nits, the sky overhead',
  'LiquidLook.sky(zenith)':
      'as `Elements.sky(zenith)`: unitless, nits given apart',
  'LiquidLook.sky(horizon)':
      'as `Elements.sky(zenith)`: unitless, nits given apart',
  'LiquidLook.sky(luminance)': 'nits, the sky overhead',
  'SkyPreset.exposure':
      'a linear exposure, as `RenderSettings.exposure` takes it',
  'Elements.sun(illuminance)': 'lux, on a surface facing the sun',
  'LiquidLook.sun(illuminance)': 'lux, on a surface facing the sun',
  'SeabedLook.sun(illuminance)': 'lux, on a surface facing the sun',
  'Liquid.glow': 'nits, each channel\'s luminance',
  'Liquid.copyWith(glow)': 'nits, each channel\'s luminance',
  'LiquidLook.glow=': 'nits, each channel\'s luminance',
};

/// Parameters the world-defaults rule lets default to a standard constant,
/// each with why it is a formula and not a type living in a world.
const Map<String, String> worldDefaultAllowed = <String, String>{
  'fallTime(g)':
      'a formula of physics, the time a body takes to fall under `g`: the '
      'caller with a world passes its gravity, and one asking about the '
      'Earth need not',
  'mistShare(g)':
      'a formula of physics, the share of a stream torn into mist at a '
      'speed under `g`, as fallTime',
  'MistSettings.shareAt(g)':
      'the same formula as mistShare, at the settings\' own viscosity',
};

/// `on…` callback names the one-shape rule lets have two shapes, each with
/// why the two are one meaning.
const Map<String, String> callbackShapeAllowed = <String, String>{
  'onTap':
      'Flutter\'s own: a button\'s `onTap` is a `VoidCallback`, and a tap on '
      'a 3D object hands where it landed (`Tap3D`); both are "it was '
      'tapped", the second with the point a 2D tap has no need of',
  // W3: the rule compares the types handed, by name, and reads named
  // parameters as well as fields. The names below hand the value of what
  // the widget or the call holds, which is one meaning whatever its type.
  'onChanged':
      'Flutter\'s own: a field hands the value it edits (a number, a '
      'colour\'s channels, a layout), as a `TextField`\'s hands its text',
  'onCreated':
      'hands what was created, which is what the widget makes: an engine, '
      'a material, a scene\'s controller, a Flame game\'s renderer',
  'onWrite': 'an editor field hands the value it writes, of the type it edits',
  'onPreview':
      'an editor field hands the value it previews, of the type it edits',
  'onProgress':
      'hands how far the work is in the unit it counts: bytes as an '
      '`AssetProgress` for a read, steps as a `MeshWorkProgress` for a mesh '
      'operation, a share from nought to one for a photo\'s tiles or a '
      'warm-up; each is one value',
  'onError':
      'hands what failed: a model widget\'s one `Model3DFailure`, an '
      'environment\'s `Environment3DFailure`, and a wardrobe that loads many '
      'models the key that failed beside the error',
  'onLoaded':
      'hands what a widget loaded once it is ready to draw: a model widget '
      'its `ModelInstance`, an environment its `EnvironmentCube`; one '
      'meaning, the asset the widget was given is in',
};

/// Listener-typed and function-typed fields and setters the event-style
/// rule lets stand, each with why it holds no subscriber.
const Map<String, String> listenerSlotAllowed = <String, String>{
  'SpatialQuery.listener':
      'the ears a query is answered for, an `AudioListener` pose: a '
      'position, not a callback, and a query has one pair',
  'SpatialQuery.occlusion':
      'a strategy the query consults for a number, the game\'s raycast: '
      'one answer per question, no event and no subscriber',
  'ActorVisuals.outlineOf':
      'a strategy asked for each actor\'s ring colour every sync: one '
      'answer per actor, which a second function could not add to',
  'FixtureVisuals.outlineOf':
      'a strategy asked for each fixture\'s ring colour, as '
      'ActorVisuals.outlineOf',
  'FakeBackend.answerReadback':
      'a test fake\'s scripted answer to a readback, set by the one test '
      'that owns the fake: a strategy, not an event',
  'FakeBackend.onBeginRenderPass':
      'a test fake\'s scripted failure, set by the one test that owns the '
      'fake: what it throws is what the pass throws, so one owner is the '
      'meaning',
};

/// Names the one-spelling rule (`refusedSpellings`) lets stand, as the
/// subject it reports, each with why the word means something else there.
const Map<String, String> spellingAllowed = <String, String>{
  'ParticleSystem.followOrigin':
      'the receiver follows its argument\'s origin, the one direction '
      '`followOrigin` names: a system follows a scene',
  'AnimationLayer.advance':
      'playback: moves a layer along its clip\'s own timeline, wrapped at '
      'the clip\'s length',
  'AnimationPlayer.advance':
      'playback: moves the base clip, a crossfade and the layers along their '
      'clips\' own timelines',
  'SequencePlayer.advance': 'playback: moves a sequence along its timeline',
  'ManualTime.advance':
      'playback: a time source a person or a test moves by hand along the '
      'loop\'s timeline',
  'RunSession.advance':
      'moves a run on to its next level, a stage of the run and no clock',
  'SceneWidgetsMount.advance':
      'moves the mounted widgets\' animations along by a frame; the mount\'s '
      '`update` is the widget list\'s, as an element\'s is in Flutter',
  'PipelineNode.options':
      'a pipeline node\'s open map of a plugin\'s own keys, as the document '
      'writes them: no `…Settings` type, and not the engine\'s to name',
  'PipelineNode.PipelineNode(options)': 'as PipelineNode.options',
  'MaterialCompileRequest.options':
      'a backend compiler\'s open map of its own switches, as the build '
      'hands them on: no `…Settings` type',
  'MaterialCompileRequest.MaterialCompileRequest(options)':
      'as MaterialCompileRequest.options',
  'EnumField.options':
      'the choices an enum field offers a person, a list of hint values: '
      'options in the word\'s plain sense, not settings',
  'EnumField.EnumField(options)': 'as EnumField.options',
};

/// Parameters the IssueSink rule lets stand, as the subject it reports,
/// each with why the strings are not a caller's warnings.
const Map<String, String> stringWarningsAllowed = <String, String>{
  'bakeImpostors(report)':
      'a build step\'s progress, the lines the command line prints as it '
      'goes, not a warning about the input',
  'convertDocument(report)': 'as bakeImpostors(report)',
  'encodeDocumentTextures(report)': 'as bakeImpostors(report)',
  'fitDocumentTextures(report)': 'as bakeImpostors(report)',
  'LightmapBaker.bake(log)':
      'each stage of the bake as it completes, a progress line, not a '
      'warning about the level',
};

/// Members named for the world that the world-names rule lets stand, as
/// the subject it reports, each with the space or the thing its word means.
const Map<String, String> worldNameAllowed = <String, String>{
  'CausticInfoBlock.worldToClip':
      'a uniform block\'s member, named for the shader\'s `world_to_clip`, '
      'which three backends bind by name',
  'CausticInfoBlock.worldToMap': 'as CausticInfoBlock.worldToClip',
  'CausticInfoBlock.worldToTile': 'as CausticInfoBlock.worldToClip',
  'OriginPlacement.worldOrigin':
      'the model editor\'s choice of pivot, the origin of the file a model '
      'is exported to; its name is the journal\'s wire value',
  'SetRestPose.worldTransform':
      'the model editor\'s journal command, in the model\'s frame, which the '
      'editor calls world; its name is the journal\'s wire key',
  'SetRestPose.SetRestPose(worldTransform)': 'as SetRestPose.worldTransform',
  // W3: the names the widened rule (bare `world`, `…World` suffixes, a
  // top-level function's parameters) found that do not name a position.
  'ParticleGravity.world':
      'a constructor that takes the world\'s gravity, the one the particle '
      'system is handed; it names no space',
  'ToolHints.openWorld':
      'the Model Context Protocol\'s `openWorldHint` annotation: a tool that '
      'reaches outside the server, not a space',
  'ToolHints.ToolHints(openWorld)': 'as ToolHints.openWorld',
  'CollisionLayers.world':
      'the collision layer of the level\'s static geometry, a bit mask, not '
      'a space',
  'ShooterPhases.afterWorld':
      'the loop phase after the level\'s triggers and doors have answered; '
      'it names a phase, not a space',
  'CausticInfoBlock.mapToWorld': 'as CausticInfoBlock.worldToClip',
  'CpuMeshLayout.varyingWorld':
      'a varying slot of the CPU backend, named for the shaders\' '
      '`v_world_position` varying it mirrors by index',
  'NativeDynamics.mirrorWorld':
      'a verb: mirrors the native physics world object into Dart; it names '
      'no space',
  'buildSkeleton(meshWorld)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(rootWorldPosition)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(midWorldPosition)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(tipWorldPosition)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(rootParentWorldRotation)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(rootWorldRotation)': 'as SetRestPose.worldTransform',
  'solveTwoBoneIk(midWorldRotation)': 'as SetRestPose.worldTransform',
};

/// Unit-suffixed names the units rule lets stand.
const Map<String, String> unitSuffixAllowed = <String, String>{
  // Measurements the engine reports, which docs/CONTRACTS.md ("Time") lets
  // be integral microseconds; what a caller sets is a `Duration`.
  'cpuMicros':
      'a frame\'s CPU time the engine measured (`FrameResult`, '
      '`AdaptiveQuality.recordFrame`): a measurement',
  'gpuMicros': 'a pass\'s GPU time a device reported: a measurement',
  'submitMicros': 'the time a frame took to submit, as measured',
  'estimateMicros':
      'a quality row\'s frame time estimated from measurements, not a setting',
  'measuredMicros':
      'the probe frame\'s measured time `DeviceClassSelector.choose` reads',
  'measureFrameMicros': 'answers a measured frame time: a measurement',
  'micros':
      'a time the engine measured (`GpuPassTiming`, `FramePass`, '
      '`CapturedPass`, a frame handed to `recordFrame`): a measurement',
  'degrees':
      'a value of the editor\'s `NumberUnit`: the widget that shows an angle '
      'to a person in degrees, which is where the contract says the '
      'conversion belongs',
  'meters':
      'a value of the editor\'s `NumberUnit`, the length shown to a person '
      'beside `degrees`: a display unit, not a number\'s name',
  'kelvin':
      '`Unit.kelvin`, the unit itself among the dimensioned units a quantity '
      'carries: the one place a unit is the thing named',
  'celsius':
      '`Unit.celsius`, a unit a quantity converts from at the edge, as '
      '`Unit.kelvin`: the unit itself, not a number in it',
  'zeroCelsius':
      'the constant 273.15 K, a fixed point a conversion reads, named for '
      'what it is',
  'percent':
      '`Unit.percent`, a unit a quantity converts from; a conformance '
      'fuzzer\'s whole-number chance; and `FrameDifference.percent`, the '
      'share of pixels a golden report prints for a person',
};

/// Booleans the boolean rule lets stand.
const Map<String, String> booleanAllowed = <String, String>{
  'AnimationParameters.setBool':
      'the value written, as `setFloat` writes a `double`: the parameter is '
      'the datum, not a switch',
  'require':
      'an assertion: the condition is the subject of the call, as in '
      '`expect` and `assert`',
};

/// Time names the time-vocabulary rule lets stand, each with why it is not
/// seconds in a `double` or not the engine's clock.
const Map<String, String> timeNameAllowed = <String, String>{
  'AnimationGraph.normalizedTime':
      'a count of clip lengths, unitless: how far into the state, which an '
      'exit time is compared against',
  'AnimationTransition.exitTime':
      'a fraction of the clip\'s length, nought to one, as the state '
      'machines it is read from name it',
  'AtmosphereCycle.period':
      'in the cycle\'s own unit, which the caller chooses: seconds only for '
      'a clock that adds its `dt`, hours for one that keeps the time of day',
  'AtmosphereKey.time':
      'in the unit of its cycle\'s `period`, whatever the caller chose',
  'AtmosphereComponent.time':
      'in the unit of its cycle\'s `period`, as `AtmosphereKey.time`',
  // A number called `step` that is an increment of a control, not time.
  'AdaptiveScaleSettings.AdaptiveScaleSettings(step)':
      'how much the render scale moves at a time, a fraction of the full '
      'resolution: an increment, no time',
  'AdaptiveScaleSettings.copyWith(step)': 'as its constructor\'s `step`',
  'AdaptiveScaleSettings.step': 'as its constructor\'s `step`',
  'RangeHint.RangeHint(step)': _controlIncrement,
  'RangeHint.step': _controlIncrement,
  'NumberField.NumberField(step)': _controlIncrement,
  'NumberField.step': _controlIncrement,
  'RangeSliderField.RangeSliderField(step)': _controlIncrement,
  'RangeSliderField.step': _controlIncrement,
  'DoubleHint.DoubleHint(step)': _controlIncrement,
  'DoubleHint.step': _controlIncrement,
  'Vector3Hint.Vector3Hint(step)': _controlIncrement,
  'Vector3Hint.step': _controlIncrement,
  'FieldHint.FieldHint(step)': _controlIncrement,
  'FieldHint.FieldHint.number(step)': _controlIncrement,
  'FieldHint.step': _controlIncrement,
  'RenderProgramFrame.time':
      'the clock a render program reads, named as the `time` input a '
      'shader\'s own programs read; the frame says seconds in its doc',
  'ribbon(step)':
      'the distance between a ribbon\'s rings along its path, in metres: a '
      'step along a curve, as a mesh generator names it, no time',
};

const String _controlIncrement =
    'the increment an editor\'s control moves its value by, as a slider\'s '
    'or a number field\'s step: in the value\'s own unit, no time';

/// Members whose doc says seconds and whose name does not, which the time
/// rule's doc reading lets stand, each with why.
const Map<String, String> timeDocAllowed = <String, String>{
  'PhysicalCamera.shutter':
      'a camera\'s shutter time, named as photography names it beside '
      '`aperture` and `iso`, the three exposure settings a photographer sets',
  'ProjectProfile.fps':
      'frames per second, a rate: its doc names seconds for the key times it '
      'converts, not for itself',
  'PacingReport.limit':
      'a field of a report of frame times, all in seconds as the report\'s '
      'doc says once: the percentiles and the limit are named as statistics '
      'names them',
  'PacingReport.max': 'as `PacingReport.limit`',
  'PacingReport.p50': 'as `PacingReport.limit`',
  'PacingReport.p99': 'as `PacingReport.limit`',
};

/// Times a caller sets that the settings-time rule lets stay `double`
/// seconds, each with why.
const Map<String, String> settingsTimeAllowed = <String, String>{};

/// The process-wide singletons of the published packages, each with why
/// the engine cannot own it. Each one's doc says "process-wide"; the
/// engine reaches each through a reference a game or a test can replace
/// (`PadDevice`, `MouseCapture`, `replayAfterHotSwap(hotSwap:)`).
const Map<String, String> processWideSingletons = <String, String>{
  'DeviceReadings.instance':
      'the platform\'s own thermal and power readings, one per process; a test sets it to a ScriptedDeviceReadings and puts it back',
  'Gamepad.instance':
      'the platform plugin\'s channel to the controllers, one per process; '
      'the game reads it through `PadDevice`, which a test replaces',
  'GamepadPlatform.instance':
      'the federated plugin\'s platform interface, which the platform '
      'package sets once at registration',
  'PointerLock.instance':
      'the platform plugin\'s channel to the pointer, one per process; the '
      'game reads it through `MouseCapture`, which a test replaces',
  'PointerLockPlatform.instance':
      'the federated plugin\'s platform interface, which the platform '
      'package sets once at registration',
  'HotSwap.instance':
      'hot reload is process-wide, and so is what it reloads; a replay reads '
      'it through `replayAfterHotSwap(hotSwap:)`, which a test replaces',
};

/// Settings-like types the settings rule lets stand.
const Map<String, String> settingsAllowed = <String, String>{
  'PlayerSettings':
      'not a value but the live object behind a small game\'s settings: '
      'the file it reads and writes, the panel\'s controller, the quality '
      'it drives and the captions log, with a `load` and a `dispose`; the '
      'values it holds are `GameSettings`, which is one',
  'FormatSpec':
      'a declaration made to the `FormatRegistry`, named in docs/CONTRACTS.md '
      '— it describes a format, it does not tune one',
  'ToolSpec':
      'an MCP tool\'s declaration (decision 10 names it), not a setting',
  'WasmSystemSpec': 'a script system\'s declaration to the Wasm host',
  'WasmRenderSpec':
      'a render module\'s declaration to the Wasm host, read from a '
      '`.f3dplugin`\'s `wasmRender`, as a step system\'s is',
  'ExpressionSystemSpec':
      'an expression system\'s declaration to the runtime, read from a '
      '`.f3dplugin`',
  'WasmFieldSpec': 'a field\'s declaration to the Wasm host',
  'SceneBindingSpec':
      'a declaration made to the `SceneBindingRegistry` (D37): how a '
      'component is shown, as a `.f3dplugin`\'s `bindings:` writes it, not a '
      'setting',
  'DebrisSettings':
      'the core\'s step block as the C side lays it out: its gravity is a '
      '`Vector3`, which has no `const` constructor, and `of(world)` reads '
      'it from a `NativeWorld`',
  'FluidSettings': 'as `DebrisSettings`: a `Vector3` gravity and tank',
  'CoreClothSettings':
      'as `DebrisSettings`: a `Vector3` gravity and wind, read from a '
      '`NativeWorld` by `of(world)`',
};

/// Each published package's public `double` fields and getters whose doc
/// names no unit, counted on the day the rule landed (1113 in all) and
/// written down since to five. The rule holds each package at or under its
/// number, so the table only shrinks. The five left are the `float` uniforms
/// of `flutter3d_effects`'s generated `materials.g.dart` (the package's own,
/// not exported): what unit they have is written, where at all, in the
/// `.f3dmat` comment above each uniform, and the accessor generator does not
/// carry that comment into the doc yet.
const Map<String, int> unitsUndocumentedPending = <String, int>{
  'flutter3d_effects': 5,
};

// --------------------------------------------------------- a test's minute

/// Test files that give a test, or themselves, longer than a minute, each
/// with the reason and the time it was measured at.
///
/// **A test that runs longer than a minute is a bug until proven otherwise.**
/// Every package's `dart_test.yaml` says `timeout: 1m`, and a `testWidgets`
/// is held to it by `test/flutter_test_config.dart`. A test that genuinely
/// needs longer says so where it is declared — a `timeout:` on the test or a
/// `@Timeout` on its file, with the reason and the measured time in a comment
/// beside it — and is listed here, keyed by its path from the repository
/// root. The rule fails on a longer timeout that is not listed, and on a
/// listed file that no longer has one.
///
/// The slow tests found when the rule arrived were fixed rather than listed:
/// a share server built inside a test, ninety frames rasterised and never
/// looked at, a sun map reset tile by tile on every frame of a bake, a
/// screenshot pumping twenty-four full-window frames per JSON-RPC call.
const Map<String, String> slowTestsAllowed = <String, String>{
  'apps/flutter3d_demo_strategy/test/objectives_test.dart':
      'the recorded ridge match replayed on the shipped map with its water '
      'and fires: 4768 steps at about 23 ms a step in the test VM, 175 s on '
      'an M3 Pro on 2026-10-28',
  'packages/flutter3d/test/render_benchmark_test.dart':
      'a benchmark, tagged and skipped outside tool/benchmarks.sh: three '
      'frames up to 7680x4320 on the software rasteriser, 139.6 s together '
      'on an M3 Pro on 2026-09-25',
  'packages/flutter3d/test/sculpt_budget_benchmark_test.dart':
      'a benchmark, tagged and skipped outside tool/benchmarks.sh: a '
      '1.2-million-triangle mesh uploaded, a BVH built over it and a stroke '
      'repeated three times — 3.35 s of setup and about 306 ms a stroke on '
      'an M3 Pro on 2026-09-13',
  'packages/flutter3d_app/test/widget_surface_pipeline_benchmark_test.dart':
      'a benchmark, tagged and skipped outside tool/benchmarks.sh: sixty '
      '512x512 frames rasterised and read back, twice, to time a redraw '
      'against a skip',
  'packages/flutter3d_build/test/create_project_kinds_test.dart':
      'tagged slow: every kind `create project` makes, scaffolded, resolved, '
      'analysed and its own widget test run by `flutter test` in a process '
      'of its own, which runs the build hooks first (the C physics core and '
      'the shader bundle): 2 to 4.5 min a kind the first time on an M3 Pro '
      'on 2026-10-12, 10 to 75 s once the hooks are built; and the '
      'analysis of each, a cold analysis server, 1 to 7 min a kind under a '
      'CI run\'s load on 2026-10-19',
  'packages/flutter3d_build/test/migration_kinds_passes_test.dart':
      'two passes of the migrator over its fixture, each analysing it in a '
      'process of its own: 83 s on an M3 Pro under a CI run\'s load on '
      '2026-10-19, under the minute on an idle one',
  'packages/flutter3d_demo_content/test/sim_mcp/sim_mcp_test.dart':
      'starts the MCP server once, in `setUpAll`, as a `flutter test` of its '
      'own that compiles every genre: 45 s for the file alone on an M3 Pro '
      'on 2026-10-13, and past the minute in `setUpAll` under a full CI run',
  'packages/flutter3d_effects/test/visual_workloads_test.dart':
      'a thousand balls poured for 240 steps by the core and by the wgpu '
      'sidecar: 8 s on an M3 Pro through Metal and 21 s in an x86-64 Linux '
      'container on lavapipe on 2026-10-23, past the minute on the Linux '
      'runner with no GPU under a `fast` run',
  'packages/flutter3d_physics_native/test/c_unit_test.dart':
      'the fast mode\'s bits with and without vectors: the core compiled '
      'once more without them and the fast scene run twice under the '
      'sanitisers, 18 s on an M3 Pro and about two minutes in an x86-64 '
      'Linux container on 2026-10-23, past the minute on the Linux runner '
      'under a `fast` run',
};

/// The widget test that checks `test/flutter_test_config.dart` still does what
/// it says: holds a widget test to a factor of one, through an order inside
/// flutter_test that an upgrade could change, and leaves the binding's HTTP
/// stub where it was. Every suite's configuration is held identical to the
/// one beside it, so this one test speaks for all of them.
const String minuteConfigGuard =
    'packages/flutter3d_editor_widgets/test/minute_config_test.dart';

/// Longer timeouts that were in the tree before the minute was the rule,
/// with what each one is for as its own comment or test says it.
///
/// **A to-do list, not an exemption**, like the base-class rule's was: none of
/// these has been timed against the minute yet. When a test here is timed,
/// it is made to fit the minute and its timeout removed, or it moves to
/// [slowTestsAllowed] with the measurement beside its reason. A new long
/// timeout is not added here.
const Map<String, String> slowTestsPending = <String, String>{
  'apps/flutter3d_demo_dungeon/test/frame_test.dart':
      'walks the crypt\'s whole five-level chain on the software rasteriser; '
      'its comment calls two minutes three times the measurement',
  'apps/flutter3d_demo_dungeon/test/headless_verify_test.dart':
      'a recorded run verified by playing the crypt blind, fire and water '
      'included',
  'apps/flutter3d_demo_dungeon/test/replay_video_test.dart':
      'a .f3drun rendered to a video with no GPU, through ffmpeg',
  'apps/flutter3d_demo_strategy/test/demo_test.dart':
      'a whole match recorded and replayed twice, once from a bare match',
  'apps/flutter3d_demo_strategy/test/map_world_test.dart':
      'a match on the map world saved, restored and stepped on beside the '
      'original',
  'packages/flame_multiplayer/test/party_relay_test.dart':
      'a party of four over real sockets on the relay, rolling back into '
      'agreement',
  'packages/flutter3d_build/test/lights_test.dart':
      'the light optimizer from a command line, once per device class',
  'packages/flutter3d_build/test/migrate_fixture_test.dart':
      'the 0.8 fixture project migrated and then `flutter analyze`d in a '
      'process of its own',
  'packages/flutter3d_build/test/migration_kinds_enum_to_class_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_hook_context_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_internal_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_null_to_throw_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_parameters_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_record_to_class_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_subscription_test.dart':
      'a migration kind applied to its fixture twice, as `migrate` runs it, '
      'so a rule that matches its own result shows: 2 min 43 s measured',
  'packages/flutter3d_build/test/migration_kinds_regroup_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_build/test/migration_kinds_subclass_modifier_test.dart':
      'a migration kind applied to its fixture and the result analysed',
  'packages/flutter3d_demo_content/test/sim_mcp/fixtures/sim_mcp_server.dart':
      'the server the suite starts once in a process of its own, alive long '
      'enough for each of its tests to connect, open a level and step it; '
      'killed before this runs out',
  'packages/flutter3d_game/test/run_timeline_extensions_test.dart':
      'a fixture game started under `flutter run` and driven through its '
      'VM service',
  'packages/flutter3d_impeller/test/metal_bindings_test.dart':
      'every stage compiled by impellerc and its Metal reflection read',
  'packages/flutter3d_impeller/test/shader_bundle_build_test.dart':
      'a real impellerc build of the shader bundle: 7 min 19 s on the '
      'forge\'s Linux runner',
  'packages/flutter3d_impeller/test/stage_bindings_test.dart':
      'every stage compiled by impellerc and compared with the committed '
      'table',
  'packages/flutter3d_mcp/test/editor/dungeon_frame_test.dart':
      'runs only with FLUTTER3D_RUN_GAMES=1: the dungeon under `flutter run` '
      'with an agent driving it from a cold session',
  'packages/flutter3d_mcp/test/model/phase_four_scenario_test.dart':
      'the phase-four scenario end to end over MCP: subdivided, sculpted, '
      'retopologised, unwrapped, baked, painted and exported',
  'packages/flutter3d_mesh/test/bake_test.dart':
      'a 256x256 bake, timed and printed',
  'packages/flutter3d_mesh/test/multires_test.dart':
      'a multiresolution stack built over a dense mesh, timed and printed',
  'packages/flutter3d_mesh/test/ux39_fuzz_test.dart':
      'five hundred insets, slides and bridges over three seeds, validated '
      'after each',
  'packages/flutter3d_sim_mcp/test/fixtures/render_mcp_server.dart':
      'the server a test starts in a process of its own; killed before '
      'this runs out',
  'packages/flutter3d_testing/test/flip_test.dart':
      'runs only with FLIP_IMAGES set: FLIP over full reference images',
};

// ------------------------------------------------- 1.0: problems are Issues

/// The `on…` callbacks handed one `String` that the rule "a problem is
/// handed over as an `Issue`, not a string" lets stand, by `Type.name`,
/// each with why.
const Map<String, String> messageCallbackAllowed = <String, String>{
  'HintTextBox.onWrite':
      'the text the person typed, which is the value the box exists to '
      'hand back, not a message about a problem',
  'ModelHttpServer.onInitialize': _clientName,
  'ModelMcpServer.onInitialize': _clientName,
  'ToolTableServer.onInitialize': _clientName,
};

const String _clientName =
    'the name the MCP client gave in its `initialize` request, a value '
    'the caller shows or logs, not a message about a problem';
