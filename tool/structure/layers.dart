/// The package layers of `tasks/1.0-boundaries.md`, and the detectors the
/// rules about them run.
///
/// **A layer is a promise about what a package may need.** Each package
/// stands in one layer and depends at run time only on packages in layers
/// below it, so the foundation knows nothing of the plugin contract, the
/// physics nothing of the renderer, and the simulation nothing of a screen.
/// The publishing order in ARCHITECTURE.md §16 is a different list with a
/// different numbering: its steps are turns of the upload, each after
/// everything its packages need, while a layer here is where a package is
/// meant to stand. Every dependency goes down in both, and the numbers
/// differ for many packages; neither is the other's.
///
/// **What the target map leaves to a sentence is said here as a number.**
/// The map in the task names the layers of the packages the boundary work
/// moves; every other package is placed one layer past the deepest package
/// it needs once the pending moves are done, and a package that is added
/// later is placed by hand, here, with the rest. A package missing from the
/// map is a finding: a new package is placed on purpose or not at all.
///
/// Plain Dart over strings, like `api.dart`: the detectors take the facts as
/// arguments, so `proveDetectorsWork` can run them on a made-up tree before
/// the real one is read.
library;

/// The layer each package stands in, from 0 (the foundation, under
/// everything) up.
///
/// Every name here is a package: `flutter3d_elements`, the last one placed
/// ahead of its move (the elements' simulation, split out of
/// `flutter3d_effects`, move 8), is one now.
const Map<String, int> packageLayers = <String, int>{
  // L0: nothing of the engine's beneath them.
  'flutter3d_foundation': 0,
  'flutter3d_lints': 0,
  'flutter3d_samples': 0,
  'pad_input': 0,
  'flutter3d_pointer_lock': 0,
  // L1: the plugin contract and the graphics vocabulary, side by side, and
  // the model hub's client contract, which the renderer's core names.
  'flutter3d_plugin_api': 1,
  'flutter3d_hardware': 1,
  'flutter3d_hub': 1,
  // L2: what a world is made of, the shaders' text, and the fields and
  // subsystems the simulation, the renderer and audio share.
  'flutter3d_matter': 2,
  'flutter3d_shaders': 2,
  'flutter3d_fields': 2,
  // L3: the physics, the audio's mix, the renderer's core and the backends.
  'flutter3d_physics': 3,
  'flutter3d_audio_core': 3,
  'flutter3d_core': 3,
  'flutter3d_cpu': 3,
  'flutter3d_impeller': 3,
  'flutter3d_webgl': 3,
  'flutter3d_webgpu': 3,
  'flutter3d_wgpu': 3,
  // L4: the native core with no renderer under it, the simulation, and what
  // stands on the core alone.
  'flutter3d_physics_native': 4,
  'flutter3d_physics_rapier': 4,
  'flutter3d_sim': 4,
  'flutter3d_particles': 4,
  'flutter3d_audio': 4,
  'flutter3d_build_hooks': 4,
  'flutter3d_editor_widgets': 4,
  'flutter3d_mesh': 4,
  'flutter3d_post': 4,
  // L5: the elements' simulation, the level as a scene, the engine's shell,
  // and what stands on the simulation.
  'flutter3d_elements': 5,
  'flutter3d_level_scene': 5,
  'flutter3d': 5,
  'flutter3d_camera': 5,
  'flutter3d_conformance': 5,
  'flutter3d_editor_play': 5,
  'flutter3d_education': 5,
  'flutter3d_model_core': 5,
  'flutter3d_net': 5,
  'flutter3d_plugin_runtime': 5,
  'flutter3d_voxel': 5,
  'flutter3d_viewer_kit': 5,
  // A window of its own in plain Dart: the renderer and the wgpu device it
  // draws with, under the simulation's loop.
  'flutter3d_window': 5,
  // L6: the views of the elements, the application and the editor's core,
  // both over the level scene.
  'flutter3d_effects': 6,
  'flutter3d_app': 6,
  'flutter3d_editor_core': 6,
  'flutter3d_testing': 6,
  'flutter3d_conformance_render': 6,
  'flutter3d_net_webrtc': 6,
  'flame_multiplayer': 6,
  // The LTI side of education, over the experiment it reports on.
  'flutter3d_education_lti': 6,
  // L7: the game facade, the kits, the genres, and the tools over the
  // editor's core.
  'flutter3d_game': 7,
  'flutter3d_game_kit': 7,
  'flutter3d_game_platformer': 7,
  'flutter3d_game_racing': 7,
  'flutter3d_game_shooter': 7,
  'flutter3d_game_strategy': 7,
  'flutter3d_mcp': 7,
  'flutter3d_stereo': 7,
  'flutter3d_openxr': 7,
  'flame_multiplayer_dashwire': 7,
  // L8: what stands on the game or on the tools.
  'flutter3d_game_ui': 8,
  'flutter3d_game_physics': 8,
  'flutter3d_build': 8,
  'flutter3d_sim_mcp': 8,
  'flame_flutter3d': 8,
  'flutter3d_demo_content': 8,
  // L9
  'flame_flutter3d_audio': 9,
};

/// The names in [packageLayers] that are not packages yet, placed ahead of
/// the move that makes them. Empty since `flutter3d_elements` came out of
/// the effects (move 8).
const Set<String> plannedPackages = <String>{};

/// Dependencies a package may not have although the layers would allow
/// them, each with the sentence of the target map that forbids it.
const Map<String, Map<String, String>> layerForbidden =
    <String, Map<String, String>>{
      'flutter3d_physics_native': <String, String>{
        'flutter3d_core':
            'the native physics core names no renderer: the ragdoll a '
            'skeleton goes limp into belongs to the game layer',
      },
      'flutter3d': <String, String>{
        'flutter3d_sim':
            'the engine\'s shell is over the core; a game that wants the '
            'simulation names it, or `flutter3d_game`',
        'flutter3d_physics':
            'the engine\'s shell is over the core and re-exports no physics',
        'flutter3d_audio_core':
            'the engine\'s shell is over the core and re-exports no audio',
      },
    };

/// What is wrong with [dependencies] (each package's run-time sibling
/// dependencies) against [layers] and [forbidden], as
/// `(package, dependency, why)`: a package with no layer, a dependency on a
/// package in the same layer or above, or one the map forbids.
///
/// A dependency on something that is not a package of the repository (a
/// pub.dev package) is not this detector's business.
List<(String, String?, String)> layerProblems(
  Map<String, Set<String>> dependencies, {
  required Map<String, int> layers,
  required Map<String, Map<String, String>> forbidden,
}) => <(String, String?, String)>[
  for (final package in dependencies.keys.toList()..sort())
    if (layers[package] == null)
      (
        package,
        null,
        'has no layer: place it in `packageLayers` '
            '(tool/structure/layers.dart), one past the deepest package it '
            'needs',
      )
    else
      for (final dependency in dependencies[package]!.toList()..sort())
        if (dependencies.containsKey(dependency))
          if (forbidden[package]?[dependency] case final String why)
            (package, dependency, 'is forbidden: $why')
          else if (layers[dependency] case final int at
              when at >= layers[package]!)
            (
              package,
              dependency,
              'is in L$at, and $package in L${layers[package]} may depend '
                  'only on layers below it',
            ),
];

/// The names of the phases [loopSource] (the plugin API's `loop.dart`)
/// declares, `LoopPhase.step('<name>')` and `LoopPhase.frame('<name>')`.
Set<String> declaredLoopPhases(String loopSource) => <String>{
  for (final match in RegExp(
    r"""LoopPhase\.(?:step|frame)\(\s*'([^']+)'\s*\)""",
  ).allMatches(loopSource))
    match.group(1)!,
};

/// The phases among [phases] named after one package of [packageNames]: the
/// phase `x` and the package `flutter3d_x`.
///
/// **A phase named for a package reads as that package's**, and a phase in
/// the plugin API is the engine's: every plugin may put a system in it. The
/// `elements` phase was named after the one package that filled it, and
/// would have been named after `flutter3d_elements` once that existed.
Set<String> phasesNamedForAPackage(
  Iterable<String> phases,
  Iterable<String> packageNames,
) {
  final subjects = <String>{
    for (final name in packageNames)
      if (name.startsWith('flutter3d_')) name.substring('flutter3d_'.length),
  };
  return <String>{
    for (final phase in phases)
      if (subjects.contains(phase)) phase,
  };
}

/// Phases named like a package that every package may still call its own,
/// with why: the name is the subsystem's, and more than one package fills
/// it.
const Map<String, String> loopPhaseSharesAPackageName = <String, String>{
  'physics':
      'the bodies of both backends step here, `flutter3d_physics`\' and '
      '`flutter3d_physics_native`\'s, and every genre\'s rules for them',
  'audio':
      'the mix of `flutter3d_audio_core` runs here, and any backend\'s or '
      'game\'s sound',
  'camera':
      'every genre places its own camera here, `flutter3d_camera`\'s '
      'virtual cameras among them',
  'fields':
      'the world\'s fields spread here (heat, water, wind, fire): the '
      'elements\' and every subsystem `flutter3d_fields` registers, a '
      'plugin\'s among them',
};

/// The types [apiText] (a package's `api/<package>.api`) declares in its
/// main library [library] that nothing in the contract names: not
/// reachable from [roots] through a signature, a supertype, or a name the
/// library re-exports.
///
/// **What a contract package declares is what its signatures need.** A type
/// no root reaches is a type a plugin cannot be handed or asked for, so it
/// is somebody else's: a host's handle, a registry nothing in the contract
/// fills. Reachable means: a root; a name in the declaration line or a
/// member line of a reachable type; a type whose own declaration line (its
/// `extends`, `implements`, `with`) names a reachable one, because a
/// subtype of a contract type is handed out as that type; and every name the
/// library re-exports. Functions and constants are not types and are not
/// asked about.
Set<String> unreachableContractTypes(
  Map<String, ({String header, List<String> members})> declarations, {
  required Set<String> roots,
  required Set<String> reexported,
}) {
  bool names(String text, String name) =>
      RegExp('(?<![\\w\$])${RegExp.escape(name)}(?![\\w\$])').hasMatch(text);
  final reached = <String>{...roots, ...reexported};
  var grew = true;
  while (grew) {
    grew = false;
    for (final MapEntry(key: name, value: block) in declarations.entries) {
      if (reached.contains(name)) continue;
      final header = block.header.replaceFirst(name, '');
      final byHeader = reached.any((String r) => names(header, r));
      final byUse = declarations.entries.any(
        (MapEntry<String, ({String header, List<String> members})> other) =>
            reached.contains(other.key) &&
            other.key != name &&
            <String>[
              other.value.header,
              ...other.value.members,
            ].any((String line) => names(line, name)),
      );
      if (byHeader || byUse) {
        reached.add(name);
        grew = true;
      }
    }
  }
  return <String>{
    for (final MapEntry(key: name, value: block) in declarations.entries)
      if (!reached.contains(name) && isTypeDeclaration(block.header)) name,
  };
}

/// Whether a snapshot's declaration line declares a type: a class, a mixin,
/// an enum, an extension type or a typedef.
bool isTypeDeclaration(String header) => RegExp(
  r'^(?:@\S+\s+)*(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
  r'(?:class|mixin|enum|typedef|extension\s+type)\b',
).hasMatch(header.trimLeft());

/// Where the plugin contract starts: what a plugin is, what it is handed,
/// and the host that runs it. Everything else the plugin API declares is
/// reached from these.
const Set<String> pluginContractRoots = <String>{
  'Flutter3dPlugin',
  'PluginHost',
  'PluginManager',
};

/// How many types the plugin API may declare. It was 77 before the boundary
/// work moved the foundation and the simulation host out; a type added to
/// the contract comes with its reason in review and this number raised by
/// hand, and a type that leaves lowers it.
///
/// 54 after the moves; 57 with `DataSection`, `DataSectionContext` and
/// `DataSectionRegistry` (move 14), so that a subsystem reads its own
/// section of a `.f3dplugin` and the runtime that reads the document
/// depends on none of them.
/// Two more since 1.0.0-rc.1: `PluginGroup`, the set a host installs in
/// order, and `SimulationProfile`, what a step promises about its numbers.
/// Four more with the frame's extension points (D37): `SceneBindingSpec`,
/// `BindingInterpolation`, `BindingLifetime` and `SceneBindingRegistry`, so
/// that a data plugin's `bindings:` section and a Dart plugin say how a
/// component is shown without naming the renderer's types.
/// Seven more with the simulation's boundary to the outside (D6, D7):
/// `ExternalStateInput`, `ReadingKind` and `ReadingQuality`, what a plugin
/// feeds a step and an `Assimilation` reads; `Assimilation` and
/// `AssimilationContext`, the hook a twin writes; `ProbeReading` and
/// `ProbeField`, what `PublishedState` carries of a probe, since the view
/// reads nothing else.
/// Eight more with one context per hook (amendment 2 of the field review):
/// `ComponentDecodeContext`, `ComponentRestoreContext`,
/// `EventDecodeContext` and `SnapshotRestoreContext`, what a codec and a
/// snapshot part are handed; `DataSectionRead`, `DataSectionLoad` and
/// `DataSectionInstall`, a data section's three steps; and `SimSpawned`,
/// what a queued spawn's builder is handed. Each is the one object those
/// hooks take, so a minor can hand them more without breaking a plugin.
/// One more with the refusal every registry throws for a name already
/// taken: `NameTakenException`, a `PluginException` a plugin's install
/// catches with the rest, where an `ArgumentError` read as a bug.
/// Two more with the Wasm render modules (D29): `RenderProgram`, what
/// drives a render step frame by frame, and `RenderProgramFrame`, the frame
/// it is handed, so that a data section hands a step its module without
/// the runtime naming the renderer's types.
/// One more with one object per hook parameter: `RenderParameterWrite`,
/// what a render program sets a parameter with, where the frame took a
/// parameter's index, a component and a value one by one; a write can gain
/// members, three scalars cannot.
/// One more with `SystemSettings`, what `LoopRegistry.addSystem` is told
/// about a system's order and state: the registry is the engine's to
/// implement, so its call grows by a field of this, never by a parameter
/// that breaks every subclass.
/// Seven more at 1.0.0-rc.3, each the contract of a key or a hook the
/// release added: `PluginRequirement` and `PluginDevice`, the manifest's
/// `requires` and the device a host holds it to; `SystemSetSettings` and
/// `RunCondition`, a set's order and a system's condition as settings
/// rather than parameters; `PluginFaulted`, `PluginFaultKind` and
/// `PluginFaultSource`, a node or a system that threw, reported as an event
/// rather than out of the frame. The editor's events live in `editor.dart`,
/// outside this count.
/// One more, also at 1.0.0-rc.3: `RenderProgramOverflow`, what a render
/// program reports when a resource of its own turns something away, so the
/// frame's overflow list reaches a Wasm module without the runtime naming
/// the renderer's `ResourceOverflow`.
const int pluginApiTypeBudget = 91;

/// The packages of the simulation stack: what steps a run, which a server
/// replays with no window and no GPU.
const Set<String> simulationStack = <String>{
  'flutter3d_sim',
  'flutter3d_physics',
  'flutter3d_physics_native',
  'flutter3d_elements',
  'flutter3d_matter',
  'flutter3d_foundation',
};

/// What the simulation stack may not import, each with why: the renderer's
/// core, the graphics vocabulary, the shaders and the particles, which are
/// all something drawn.
const Map<String, String> simulationMayNotImport = <String, String>{
  'flutter3d_core': 'the scene, the meshes and the renderer',
  'flutter3d_hardware': 'the graphics vocabulary a device speaks',
  'flutter3d_shaders': 'the shaders\' text',
  'flutter3d_particles': 'what is drawn of smoke, sparks and spray',
};

/// The imports among [imports] (each library of a package, as its path,
/// with the `package:` URIs it imports or exports) that reach a package of
/// [forbidden], as `(path, package)`.
///
/// **Rule 6 of `tasks/1.0-boundaries.md`: the simulation draws nothing.**
/// A step that imports the renderer's core has a scene node within reach,
/// and a server that replays the run resolves a renderer it never opens;
/// the elements' simulation was split from its views so that it does not.
/// This reads the sources; [simulationClosureProblems] reads the pubspecs'
/// closure, since the layers allow a dependency on a lower layer that draws.
List<(String, String)> simulationImportProblems(
  Map<String, List<String>> imports, {
  required Set<String> forbidden,
}) => <(String, String)>[
  for (final path in imports.keys.toList()..sort())
    for (final uri in imports[path]!)
      if (RegExp(r'^package:([a-z0-9_]+)/').firstMatch(uri)?.group(1)
          case final String package when forbidden.contains(package))
        (path, package),
];

/// The build hooks' copies of the wgpu-native fetch, under `packages/`:
/// one release, its checksums and the unpacking, in each package that links
/// wgpu-native, so none depends on another for it. One since the physics
/// core's GPU passes went behind the hardware layer: the compute sidecar's.
const List<String> wgpuFetchCopies = <String>[
  'flutter3d_wgpu/tool/hook/wgpu_native.dart',
];

/// The packages of [forbidden] that a package of [stack] resolves at run
/// time through [dependencies] (each package's run-time `dependencies:`),
/// directly or through a dependency of a dependency, as `(package,
/// forbidden one, the path to it)`.
///
/// **The imports are not enough.** A package that imports nothing drawn
/// still makes a server that replays the run resolve, and build, whatever
/// its pubspec names: the physics core's hook once depended on the compute
/// sidecar, and through it on the graphics vocabulary and the shaders.
List<(String, String, List<String>)> simulationClosureProblems(
  Map<String, Set<String>> dependencies, {
  required Set<String> stack,
  required Set<String> forbidden,
}) {
  final problems = <(String, String, List<String>)>[];
  for (final start in stack.toList()..sort()) {
    // Breadth first, so the path named is a shortest one.
    final via = <String, List<String>>{
      start: <String>[start],
    };
    final queue = <String>[start];
    while (queue.isNotEmpty) {
      final at = queue.removeAt(0);
      for (final next
          in (dependencies[at] ?? const <String>{}).toList()..sort()) {
        if (via.containsKey(next)) continue;
        via[next] = <String>[...?via[at], next];
        if (forbidden.contains(next)) {
          problems.add((start, next, via[next]!));
        } else {
          queue.add(next);
        }
      }
    }
  }
  return problems;
}

/// Whether [package] is part of the runtime a player's game resolves:
/// every package that is not a tool ([runtimeMayNotDependOn]) or one of
/// [notRuntime].
///
/// **Every package unless it says otherwise.** This was a list of the
/// runtime's packages until 1.0.0-rc.1, so the stereo view, the Flame
/// bridges, the network and the demo content could have depended on an
/// editor with nothing to say so; a package added tomorrow is held to the
/// rule today.
bool isRuntimePackage(String package) =>
    !runtimeMayNotDependOn.containsKey(package) &&
    !notRuntime.containsKey(package);

/// Packages that are neither the runtime nor a tool it may not depend on,
/// each with why: what tests a backend or a game, and what a service runs.
const Map<String, String> notRuntime = <String, String>{
  'flutter3d_conformance':
      'the suite a backend and a plugin are tested against, a dev '
      'dependency of what it tests',
  'flutter3d_conformance_render':
      'the drawn half of the conformance suite, a dev dependency as well',
  'flutter3d_testing': 'a test helper, a dev dependency of a game',
  'flutter3d_lints': 'an analyzer plugin, run by the analysis server',
};

/// The layer every application stands in: one above the highest package's,
/// so an application may depend on any package and on no other application.
int get applicationLayer =>
    packageLayers.values.fold<int>(0, (int a, int b) => a > b ? a : b) + 1;

/// The applications that are tools rather than something a player or a
/// learner runs, each with why. Every other application is held to the
/// runtime's rule.
const Map<String, String> toolApplications = <String, String>{
  'flutter3d_editor':
      'the level editor: its document layer, its servers and its Play are '
      'what it is',
  'flutter3d_modeler':
      'the modeller: its document layer and its agent server are what it is',
};

/// Whether the application [app] is part of the runtime: a demo, a lesson
/// viewer, a laboratory or the showcase, anything not in [toolApplications].
bool isRuntimeApplication(String app) => !toolApplications.containsKey(app);

/// The tools no runtime package may depend on at run time, each with why:
/// the editors, the build tool, the agent servers and the modeller's core.
const Map<String, String> runtimeMayNotDependOn = <String, String>{
  'flutter3d_editor_core': 'the level editor\'s document layer',
  'flutter3d_editor_widgets': 'the editors\' widgets',
  'flutter3d_editor_play': 'the editor\'s Play, which runs a game',
  'flutter3d_build': 'the build tool and its servers',
  'flutter3d_build_hooks': 'the material compiler a build hook runs',
  'flutter3d_mcp': 'the agent servers',
  'flutter3d_sim_mcp': 'the server that plays a game for an agent',
  'flutter3d_model_core': 'the modeller\'s document layer',
};

/// Run-time dependencies of the runtime on a tool that are deliberate, as
/// `'<package> -> <tool>'`, each with why. An entry that is no longer a
/// dependency is a finding, so the list does not outlive its reason.
const Map<String, String> runtimeToolDependencyAllowed = <String, String>{
  'flutter3d_effects -> flutter3d_build_hooks':
      'the effects compile their own materials in `hook/build.dart`, a '
      'process the Flutter tool starts at build time, and a hook can import '
      'only the package\'s `dependencies:`; nothing under `lib/` names it, '
      'so no game\'s code is compiled against the material compiler',
  'flutter3d_showcase -> flutter3d_build':
      'the showcase\'s lightmap page bakes a lightmap in front of its viewer '
      'with the build tool\'s baker (`package:flutter3d_build/lightmap.dart`); '
      'the showcase is the engine\'s tour, and that page is the tour of a '
      'build step',
  'flutter3d_showcase -> flutter3d_model_core':
      'the showcase\'s transparent-stills page turns a sample model in a '
      '`ModelStudio` on the software device and writes it with '
      '`encodeTurntable`, what `flutter3d render --turntable` does for a '
      'catalogue; that page is the tour of the render command',
};

/// **Rule 7 of `tasks/1.0-boundaries.md`: the runtime is not a tool.** The
/// run-time dependencies, as `(package, tool)`, of every runtime package
/// ([runtime]) in [dependencies] on one of [tools]. A dev dependency is not
/// in [dependencies] and is not asked about: a test may drive an editor.
List<(String, String)> runtimeToolDependencies(
  Map<String, Set<String>> dependencies, {
  required bool Function(String package) runtime,
  required Set<String> tools,
}) => <(String, String)>[
  for (final package in dependencies.keys.toList()..sort())
    if (runtime(package))
      for (final dependency in dependencies[package]!.toList()..sort())
        if (tools.contains(dependency)) (package, dependency),
];

/// The run-time dependencies the plugin templates of `flutter3d create
/// plugin` write, read from [source] (`plugin_template.dart`): the entries
/// of `_pubspec`'s `dependencies` list, and each `dependencies:` section of
/// a pubspec written out whole (the backend's).
///
/// **A plugin made from a template is a dependency of a game**, so what its
/// pubspec asks for at run time is what the game resolves. Rule 7 holds the
/// templates to what it holds the runtime's own packages to.
Set<String> templateRuntimeDependencies(String source) {
  final found = <String>{};
  final list = RegExp(
    r'final dependencies = <String>\[(.*?)\n  \];',
    dotAll: true,
  ).firstMatch(source);
  if (list != null) {
    for (final m in RegExp(r"'  ([a-z0-9_]+):").allMatches(list.group(1)!)) {
      found.add(m.group(1)!);
    }
  }
  for (final section in RegExp(
    r'\ndependencies:\n((?:  [a-z0-9_]+:.*\n)+)',
  ).allMatches(source)) {
    for (final m in RegExp(
      r'^  ([a-z0-9_]+):',
      multiLine: true,
    ).allMatches(section.group(1)!)) {
      found.add(m.group(1)!);
    }
  }
  return found;
}

// ------------------------------------------------- a stable package's ground

/// Packages at 1.x whose API names a type of one of this repository's
/// packages at 0.x, as `'<package> -> <dependency>'`, each with why. Empty:
/// the game's pad and pointer types are its own since 1.0.0-rc.1. An entry
/// that no longer names one is a finding, so the list only shrinks.
const Map<String, String> unstableDependencyAllowed = <String, String>{};

/// The major version of a pubspec `version:` value: `1` for `1.0.0-rc.1`,
/// `0` for `0.5.0`, null for anything that is not a version.
///
/// A pre-release of 1.0.0 counts as 1.x: it is the 1.0 contract the day it
/// is published, and what it depends on is what 1.0.0 will.
int? majorVersionOf(String version) =>
    int.tryParse(RegExp(r'^\s*(\d+)\.\d+\.\d+').firstMatch(version)?[1] ?? '');

/// The version `pubspec.lock` ([lock]) resolves each package at, by name.
Map<String, String> lockedVersions(String lock) => <String, String>{
  for (final m in RegExp(
    r'^  ([a-z0-9_]+):\n(?:    .*\n)*?    version: "([^"]+)"',
    multiLine: true,
  ).allMatches(lock))
    m.group(1)!: m.group(2)!,
};

/// The names of the types [source] declares at its top level: classes,
/// mixins, enums, extension types and typedefs, private ones left out.
Set<String> declaredTypeNames(String source) => <String>{
  for (final m in RegExp(
    r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
    r'(?:class|mixin|enum|typedef|extension\s+type)\s+([A-Z]\w*)',
    multiLine: true,
  ).allMatches(source))
    m.group(1)!,
};

/// The types among [named] (each as `'<package>:<Type>'`, a third-party
/// type a published package's snapshot names) that a dependency of that
/// package resolved at 0.x declares, as `(key, '<package> -> <dependency>')`.
/// [dependencies] is each package's run-time dependencies, [versions] what
/// the lock resolves, and [typesOf] the types a third-party package
/// declares, or null when its source is not at hand.
List<(String, String)> zeroThirdPartyTypes(
  Iterable<String> named, {
  required Map<String, Set<String>> dependencies,
  required Map<String, String> versions,
  required Set<String>? Function(String package) typesOf,
}) => <(String, String)>[
  for (final key in named.toList()..sort())
    for (final dependency
        in (dependencies[key.split(':').first] ?? const <String>{}).toList()
          ..sort())
      if (versions[dependency] case final String version
          when majorVersionOf(version) == 0)
        if (typesOf(dependency)?.contains(key.split(':').last) ?? false)
          (key, '${key.split(':').first} -> $dependency'),
];

/// **S6 of `tasks/1.0-seams.md`: nothing at 1.x stands on 0.x.** The
/// run-time dependencies, as `(package, dependency)`, of every package in
/// [dependencies] whose version in [versions] is 1.x or later on one of
/// this repository's packages at 0.x: the candidates [unstableNamesIn] then
/// asks about. A 0.x package may break in any minor; a research package
/// (`flutter3d_lab_*`) stays 0.x and depends only on stable ground, never
/// the other way. A package outside [versions] (one from pub.dev) is not
/// asked about.
List<(String, String)> stableOnUnstable(
  Map<String, Set<String>> dependencies,
  Map<String, String> versions,
) {
  bool stable(String package) =>
      (majorVersionOf(versions[package] ?? '') ?? 0) >= 1;
  bool unstable(String package) =>
      versions.containsKey(package) && majorVersionOf(versions[package]!) == 0;
  return <(String, String)>[
    for (final package in dependencies.keys.toList()..sort())
      if (stable(package))
        for (final dependency in dependencies[package]!.toList()..sort())
          if (unstable(dependency)) (package, dependency),
  ];
}

/// The names of [unstableNames] — what a 0.x package declares — that
/// [stableSnapshot], a 1.x package's `api/<package>.api`, uses.
///
/// **What a 1.x package may not do is name one.** A 0.x dependency used
/// behind the package's own types is held to a minor by its caret, and a
/// break in it is mended in a release of the 1.x package without its users
/// seeing it; one named in a signature, or re-exported, is a break in the 1.x
/// API the day the 0.x package makes it. Only names that start with a
/// capital are asked about: a type, not a member that happens to share a
/// word.
Set<String> unstableNamesIn(String stableSnapshot, Set<String> unstableNames) =>
    <String>{
      for (final match in RegExp(r'\b[A-Z]\w*\b').allMatches(stableSnapshot))
        if (unstableNames.contains(match[0])) match[0]!,
    };
