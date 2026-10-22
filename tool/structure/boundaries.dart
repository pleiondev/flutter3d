/// Two rules about where a public name lives and who may reach a library
/// that is not the package's public face: the detectors, and the lists of
/// what is allowed on purpose.
///
/// Plain Dart over strings, like `layers.dart`: the detectors take the facts
/// as arguments, so `proveDetectorsWork` can run them on a made-up tree
/// before the real one is read.
library;

import 'api.dart';

/// Every public name the snapshots in [snapshots] (each package's
/// `api/<package>.api`, by package) declare, with the packages declaring
/// it. A name a package re-exports is not a declaration of that package's,
/// and a name declared in two libraries of one package is one home.
Map<String, Set<String>> publicNameHomes(Map<String, String> snapshots) {
  final homes = <String, Set<String>>{};
  for (final MapEntry(key: package, value: text) in snapshots.entries) {
    for (final library in parseApi(text).values) {
      for (final name in library.declarations.keys) {
        if (name.isEmpty || name.startsWith('_')) continue;
        (homes[name] ??= <String>{}).add(package);
      }
    }
  }
  return homes;
}

/// The names [source], one of a package's top-level libraries, takes out of
/// an `export` with `hide`, which [library] (that library's part of the
/// package's snapshot) still declares.
///
/// **A `hide` is a decision, and a second path undoes it silently.**
/// `flutter3d_core.dart` hid `SceneRegistry` from `scene.dart`, and the
/// scene-graph barrel it also exported re-exported `scene.dart` whole, so
/// the extension the doc called unexported shipped in rc.1 and in both
/// facades. The snapshot is what a caller sees: a hidden name in it is a
/// name the hide did not hide.
Set<String> hiddenNamesStillExportedIn(String source, ApiLibrary library) {
  final hidden = <String>{
    for (final match in RegExp(
      r"""^\s*export\s+['"][^'"]+['"]([^;]*);""",
      multiLine: true,
    ).allMatches(source))
      if (RegExp(r'\bhide\b([^;]*)').firstMatch(match.group(1)!)
          case final hide?)
        for (final name
            in hide.group(1)!.split(RegExp(r'\bshow\b')).first.split(','))
          if (name.trim().isNotEmpty) name.trim(),
  };
  return hidden.intersection(library.declarations.keys.toSet());
}

/// The names declared twice with different declarations across the
/// libraries of one package's snapshot [text], each with the libraries.
///
/// **Two types under one name in one package is a `hide` waiting to be
/// forgotten.** `flutter3d_core` had a decoded `Ktx2Texture` in its main
/// library and a parsed container of the same name in `formats.dart`, kept
/// apart by four `hide` clauses; a file importing both libraries met an
/// ambiguity it had to `hide` its way out of too. A type re-exported by a
/// second library of its own package is the same declaration twice, which
/// is fine.
List<(String, List<String>)> namesDeclaredTwiceIn(String text) {
  final seen = <String, Map<String, String>>{};
  for (final library in parseApi(text).values) {
    for (final MapEntry(key: name, value: block)
        in library.declarations.entries) {
      (seen[name] ??= <String, String>{})[library.uri] =
          '${block.header}\n${block.members.join('\n')}';
    }
  }
  return <(String, List<String>)>[
    for (final MapEntry(key: name, value: byLibrary) in seen.entries)
      if (byLibrary.values.toSet().length > 1)
        (name, byLibrary.keys.toList()..sort()),
  ]..sort(
    ((String, List<String>) a, (String, List<String>) b) =>
        a.$1.compareTo(b.$1),
  );
}

/// The stand-ins (`Scripted…` and `Fake…` classes) the main library of
/// [package] declares in its snapshot [text].
///
/// **Three conventions for where a fake lives were two too many.** The
/// editor's fakes sat in its `testing.dart`, the hardware's `FakeBackend`
/// in its own, and five stand-ins in the main libraries of the game, the
/// gamepad, the pointer lock and the stereo view, where every app that
/// imported the package for the real thing got the fake beside it and the
/// promise covered both. A stand-in is a test's, so it is in `testing.dart`.
List<String> standInsInMainLibraryIn(String text, String package) => <String>[
  for (final library in parseApi(text).values)
    if (library.uri == 'package:$package/$package.dart')
      for (final MapEntry(key: name, value: block)
          in library.declarations.entries)
        if (RegExp(r'^(?:Scripted|Fake)[A-Z]').hasMatch(name) &&
            RegExp(r'\b(?:class|mixin)\s').hasMatch(block.header))
          name,
]..sort();

/// The 1-based lines of [source] that throw a bare `FormatException`, one
/// of the SDK's, where the engine has its own family.
///
/// **A caller catches the engine's refusals by family.**
/// `Flutter3dFormatException` implements `FormatException`, so code that
/// caught the bare one keeps catching a leaf; a bare one in the engine's
/// libraries is the one refusal a caller who catches the family misses, and
/// it carries no type to tell what was refused. A comment showing the
/// throw is prose.
List<int> bareFormatThrowsIn(String source) {
  final lines = source.split('\n');
  return <int>[
    for (var i = 0; i < lines.length; i++)
      if (!lines[i].trimLeft().startsWith('//') &&
          RegExp(
            r'\bthrow\s+(?:const\s+)?FormatException\(',
          ).hasMatch(lines[i]))
        i + 1,
  ];
}

/// The names of [homes] declared by more than one package, each with its
/// packages in order, leaving out those [allowed] names.
///
/// **A public name has one home across the published packages.** Two
/// `Brush`es, two `EnumHint`s, two `engineShaders` made every file that
/// needed both write `hide` or `as`, and made a reader of one package's
/// documentation meet the other's type under the same word. The more
/// specific of the two takes a name that says what it is.
List<(String, List<String>)> namesWithTwoHomes(
  Map<String, Set<String>> homes, {
  required Map<String, String> allowed,
}) => <(String, List<String>)>[
  for (final name in homes.keys.toList()..sort())
    if (homes[name]!.length > 1 && !allowed.containsKey(name))
      (name, homes[name]!.toList()..sort()),
];

/// Names more than one published package may declare, each with why.
///
/// Empty: every duplicate the boundary work found was renamed or given one
/// home (move 13 of `tasks/1.0-boundaries.md`). A name goes here only when
/// two packages that are never imported together must both use it, and the
/// reason says so; an entry no longer declared twice is a finding.
const Map<String, String> publicNameSharedOnPurpose = <String, String>{};

/// The libraries named `internal.dart`, `builtin.dart` or `testing.dart`
/// that [source] imports or exports, as their `package:` URIs. Only
/// directives at the start of a line count; a doc comment showing one is
/// prose.
Set<String> restrictedLibrariesIn(String source) => <String>{
  for (final match in RegExp(
    r"""^\s*(?:import|export)\s+['"](package:\w+/(?:internal|builtin|testing)\.dart)['"]""",
    multiLine: true,
  ).allMatches(source))
    match.group(1)!,
};

/// The package a `package:` [uri] is in.
String packageOfUri(String uri) =>
    uri.substring('package:'.length, uri.indexOf('/'));

/// What is wrong with [uses] (each package's shipped code — `lib/` and
/// `bin/` — with the restricted libraries it reaches) against [allowed], as
/// `(package, library, why)`.
///
/// **`internal.dart`, `builtin.dart` and `testing.dart` are not a package's
/// public face.** They are there so the engine's own packages can share
/// what a game should not build on: the shader sources the renderers
/// compile, the software device's built-in stages, a device set up the way
/// a test wants one. A test may import any of them; shipped code imports
/// one only when [allowed] names its package for that library, with the
/// reason. A package importing its own is its own business.
List<(String, String, String)> restrictedLibraryProblems(
  Map<String, Set<String>> uses, {
  required Map<String, Map<String, String>> allowed,
}) => <(String, String, String)>[
  for (final package in uses.keys.toList()..sort())
    for (final library in uses[package]!.toList()..sort())
      if (packageOfUri(library) != package &&
          allowed[library]?[package] == null)
        (
          package,
          library,
          'is not the public face of ${packageOfUri(library)}: shipped code '
              'reaches it only when `restrictedLibraryUsers` '
              '(tool/structure/boundaries.dart) names the package, with its '
              'reason; a test may import it anywhere',
        ),
];

/// Who outside the package may reach each restricted library from shipped
/// code, and why.
const Map<String, Map<String, String>> restrictedLibraryUsers =
    <String, Map<String, String>>{
      'package:flutter3d_foundation/internal.dart': <String, String>{
        'flutter3d_core':
            'the material language extends the expression language\'s '
            'parser and evaluates through its operator arithmetic',
        'flutter3d_physics_native':
            'the C core runs laws and expressions compiled to the internal '
            'bytecode, so the Dart side compiles them to it',
      },
      'package:flutter3d_physics_native/internal.dart': <String, String>{
        'flutter3d_effects':
            'the liquid\'s placement builds the native lanes once '
            '`FrameCompute.placeHosted` answers that they run the work',
      },
      'package:flutter3d_plugin_api/internal.dart': <String, String>{
        'flutter3d_app':
            'the render diagnostics and hot swap register the engine\'s own '
            '`ext.flutter3d.render.*` and `material.*` extensions',
        'flutter3d_game':
            'the run timeline and the live level register the engine\'s own '
            '`ext.flutter3d.timeline.*` and `level.*` extensions',
      },
      'package:flutter3d_shaders/internal.dart': <String, String>{
        'flutter3d_core':
            'the renderer fills the engine\'s own uniform blocks, typed',
      },
      'package:flutter3d_cpu/builtin.dart': <String, String>{
        'flutter3d_app':
            'the material language previews a material on the software '
            'device through its built-in stages',
      },
      'package:flutter3d_cpu/testing.dart': <String, String>{
        'flutter3d_testing':
            'the test harness: a frame rendered the way a test wants one',
        'flutter3d_editor_core':
            'the light optimiser shades a level on a software device set up '
            'as a headless one is',
        'flutter3d_mcp':
            'an agent\'s view of a level is drawn headless, on the software '
            'device',
        'flutter3d_sim_mcp':
            'the diagnostic frame an agent asks for is drawn headless, on '
            'the software device',
      },
      'package:flutter3d_plugin_api/testing.dart': <String, String>{
        'flutter3d_testing':
            'the test kit exports the plugin host and the registry fakes, so '
            'a game\'s tests reach every fake through the one dev dependency',
      },
      'package:flutter3d_hardware/testing.dart': <String, String>{
        'flutter3d_build':
            'the plugin template writes a render test that imports it; the '
            'import is in the template\'s text, not in the tool',
      },
    };

// ------------------------------------------------------------- re-exports

/// The re-exports of another package of the repository a package may make,
/// as `'<package> -> <re-exported package>'`, each with why (rule 3 of
/// `tasks/1.0-boundaries.md`).
///
/// **A re-export is a dependency the reader does not see.** `flutter3d_sim`
/// re-exported about eighty-five names of the physics, so some two hundred
/// files in twenty packages named `CollisionWorld` through the simulation,
/// and nine packages used the physics without depending on it. Step C took
/// every such re-export out but these: the one facade a game is written
/// against, the shell over the core it was split from, and three packages
/// whose own API is the other's. A new entry is a decision taken in review,
/// with its sentence; an entry nothing re-exports any more is a finding.
const Map<String, String> reexportsAllowed = <String, String>{
  'flutter3d_game -> flutter3d':
      'the one facade: a first game takes two imports, Flutter\'s and this',
  'flutter3d_game -> flutter3d_app':
      'the one facade: the view a game opens a window with, by name',
  'flutter3d_game -> flutter3d_sim':
      'the one facade: the level, the step loop and its input, by name',
  'flutter3d_game -> flutter3d_physics':
      'the one facade: the collision world a first game walks, by name',
  'flutter3d_game -> flutter3d_camera':
      'the one facade: the rig and the framings every genre kit\'s camera '
      'hands a game, by name',
  'flutter3d_education -> flutter3d_sim':
      'a lab\'s and an experiment\'s recording types and probe (`Demo`, '
      '`DigestTrace`, `DataSourceTrace`, `Divergence`, `Probe`), by name: a '
      'lab is written with the lab library, `flutter3d_app` and `flutter3d`',
  'flutter3d_game_racing -> flutter3d_sim':
      'the ghost tools a lap is recorded and played with (`GhostRecorder`, '
      '`GhostTape`, `GhostPlayback`), by name: the kit\'s '
      '`recordVehicle` and its lap document are written over them',
  'flutter3d_game_physics -> flutter3d_net':
      'a party\'s seat, which the game\'s `stage` callback is handed: the '
      'seat alone, by name, and the relay stays `flutter3d_net`\'s',
  'flutter3d_game -> flutter3d_audio_core':
      'the one facade: the listener, the emitters and the sound bank, by '
      'name',
  'flutter3d_testing -> flutter3d_plugin_api':
      'the plugin host and the registry fakes (`PluginTestHost`, `TestLoop`, '
      '`TestEvents`, `TestComponents`) from its testing library, so a game\'s '
      'tests reach every fake through the one dev dependency',
  'flutter3d -> flutter3d_core':
      'the Flutter shell over the core split out of it: its barrel names '
      'what an application spells of the core, so the two are one API',
  'flutter3d -> flutter3d_hardware':
      'the shell\'s API is written in the graphics vocabulary (a '
      '`RenderMaterial` holds a `SamplerDescriptor`), named, and never a '
      'backend',
  'flutter3d -> flutter3d_foundation':
      'the colour, the position and the exception roots the shell\'s API '
      'and the core\'s are written in, named',
  'flutter3d -> flutter3d_hub':
      'the hub reference, its refusals and its cache policy that the core\'s '
      '`HubAssetSource` is written in, named, so loading a model from the '
      'hub takes the one import loading it from a bundle does',
  'flutter3d -> flutter3d_plugin_api':
      'the contract types the engine\'s own extension points are written in '
      '(a registration, a scope, an event, a binding), named, so a hook is '
      'written with the one import that registers it',
  'flutter3d -> flutter3d_fields':
      'the field declarations `RendererSteps.addFieldUpload` takes, named',
  'flutter3d -> flutter3d_matter':
      'the physical materials and world properties the engine\'s materials '
      'and worlds name, named',
  'flutter3d_app -> flutter3d_particles':
      'the effect `Particles3D` takes, and what it is made of, named',
  'flutter3d_app -> flutter3d_sim':
      'the loop, the time source, the input and the level a view and a level '
      'loader are written in, named; the rest of the simulation is '
      '`flutter3d_game`\'s to export',
  'flutter3d_app -> flutter3d_physics':
      'the physics backend and collision world a loaded level hands back, '
      'named',
  'flutter3d_app -> flutter3d_level_scene':
      'the batching a loaded level carries, named',
  'flutter3d_game -> flutter3d_particles':
      'the one facade: the particle effects a game spawns, by name',
  'flutter3d_plugin_api -> flutter3d_foundation':
      'the value types the contract\'s signatures name, so a plugin sees '
      'the contract from one import',
  'flutter3d_audio -> flutter3d_audio_core':
      'the documented facade over the audio model: the SoLoud backend and '
      'the model it plays are one import, named',
  'flame_multiplayer -> flutter3d_net':
      'the wire, the room and the rollback moved from here to the network '
      'core before 1.0, and are still named from here',
  'flutter3d_mcp -> flutter3d_plugin_api':
      'the tools\' contract (`tools.dart`), which moved from here to the '
      'plugin API so a plugin brings tools without the servers; `kit.dart` '
      'and `project_tools.dart` still name it, so a server written against '
      'them keeps its one import',
  'flutter3d_hardware -> flutter3d_foundation':
      '`BackendId`, by name: it moved down to the foundation in rc.2 so the '
      'manifest could name it, and a backend author still finds the id its '
      'device answers beside `GraphicsDevice`',
};

/// Allowed re-exports that admit a whole library rather than a `show`
/// list, each with why. Every other allowed re-export names what it
/// admits, so a name added to the package underneath is not the facade's
/// until somebody lists it.
const Map<String, String> reexportedWhole = <String, String>{};

/// The `export 'package:…'` directives of [source], as each one's URI and
/// whether it names what it admits (`show`). Only directives at the start
/// of a line count; a doc comment showing one is prose.
List<({String uri, bool named})> packageExportsIn(String source) =>
    <({String uri, bool named})>[
      for (final match in RegExp(
        r"""^export\s+['"](package:[^'"]+)['"]([^;]*);""",
        multiLine: true,
      ).allMatches(source))
        (
          uri: match.group(1)!,
          named: RegExp(r'\bshow\b').hasMatch(match.group(2)!),
        ),
    ];

/// What is wrong with [exports] (each package's `lib/` files, by package,
/// with the package exports each makes) against [allowed] and [whole], as
/// `(package, file, why)`: a re-export of another package of [repository]
/// that [allowed] does not name, or one it names that admits a whole
/// library [whole] does not allow. A package re-exporting its own libraries,
/// or one from pub.dev, is not asked about.
List<(String, String, String)> reexportProblems(
  Map<String, Map<String, List<({String uri, bool named})>>> exports, {
  required Set<String> repository,
  required Map<String, String> allowed,
  required Map<String, String> whole,
}) => <(String, String, String)>[
  for (final package in exports.keys.toList()..sort())
    for (final file in exports[package]!.keys.toList()..sort())
      for (final export in exports[package]![file]!)
        if (packageOfUri(export.uri) case final target
            when target != package && repository.contains(target))
          if (!allowed.containsKey('$package -> $target'))
            (
              package,
              file,
              're-exports $target: a package re-exports another\'s API only '
                  'where `reexportsAllowed` (tool/structure/boundaries.dart) '
                  'says so, with the reason; a caller that needs $target '
                  'imports it and depends on it',
            )
          else if (!export.named && !whole.containsKey('$package -> $target'))
            (
              package,
              file,
              're-exports the whole of ${export.uri}: an allowed re-export '
                  'names what it admits with `show`',
            ),
];

/// What is wrong with [exports] (each application's `lib/` files, by
/// application, with the package exports each makes) against [dependencies]
/// (each application's run-time ones), as `(application, file, why)`: a
/// re-export of a package of [repository] the application does not depend
/// on. A re-export of one it does depend on is its own files' plumbing.
List<(String, String, String)> applicationReexportProblems(
  Map<String, Map<String, List<({String uri, bool named})>>> exports, {
  required Set<String> repository,
  required Map<String, Set<String>> dependencies,
}) => <(String, String, String)>[
  for (final app in exports.keys.toList()..sort())
    for (final file in exports[app]!.keys.toList()..sort())
      for (final export in exports[app]![file]!)
        if (packageOfUri(export.uri) case final target
            when repository.contains(target) &&
                !(dependencies[app]?.contains(target) ?? false))
          (
            app,
            file,
            're-exports $target, which $app does not depend on: an '
                'application hands on only what its own pubspec lists',
          ),
];

/// Rule 2 of `tasks/1.0-boundaries.md`: the dependencies among
/// [dependencies] (each package's run-time sibling dependencies) that its
/// shipped code only re-exports — named by an `export` of [exported] and by
/// no `import` of [imported] — and that [allowed] does not name, as
/// `(package, dependency)`.
///
/// **A dependency held only to hand it on is the facade the rules forbid.**
/// `flutter3d` depended on the simulation, the physics and the audio's
/// model for nothing but three re-exports; a game reading its pubspec saw
/// an engine that needed all three.
List<(String, String)> reexportOnlyDependencies(
  Map<String, Set<String>> dependencies, {
  required Map<String, Set<String>> imported,
  required Map<String, Set<String>> exported,
  required Map<String, String> allowed,
}) => <(String, String)>[
  for (final package in dependencies.keys.toList()..sort())
    for (final dependency in dependencies[package]!.toList()..sort())
      if ((exported[package]?.contains(dependency) ?? false) &&
          !(imported[package]?.contains(dependency) ?? false) &&
          !allowed.containsKey('$package -> $dependency'))
        (package, dependency),
];

/// The capitalised identifiers [source] names in code — not in a comment
/// and not in a string — and the ones it declares itself, as type names.
///
/// A plain scan, not a parser: a name in a string's interpolation is
/// skipped with the string, which only ever lets a use through.
({Set<String> named, Set<String> declared}) typeNamesIn(String source) {
  final code = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final c = source[i];
    final next = i + 1 < source.length ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      final end = source.indexOf('\n', i);
      i = end < 0 ? source.length : end;
      continue;
    }
    if (c == '/' && next == '*') {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    if (c == "'" || c == '"') {
      final triple = source.startsWith('$c$c$c', i);
      final quote = triple ? '$c$c$c' : c;
      final raw = i > 0 && source[i - 1] == 'r';
      var j = i + quote.length;
      while (j < source.length) {
        if (!raw && source[j] == r'\') {
          j += 2;
          continue;
        }
        if (source.startsWith(quote, j)) break;
        if (!triple && source[j] == '\n') break;
        j++;
      }
      code.write(' ');
      i = j + quote.length;
      continue;
    }
    code.write(c);
    i++;
  }
  final text = code.toString();
  return (
    named: <String>{
      for (final m in RegExp(r'(?<![\w$.])([A-Z][\w$]*)').allMatches(text))
        m.group(1)!,
    },
    declared: <String>{
      for (final m in RegExp(
        r'\b(?:class|mixin|enum|typedef|extension\s+type|extension)\s+([A-Z][\w$]*)',
      ).allMatches(text))
        m.group(1)!,
    },
  );
}

/// Rule 4 of `tasks/1.0-boundaries.md`, declare what you name: the type
/// names each file of [named] (by package, then file) names that another
/// package of [homes] declares, when the package declares no type of that
/// name itself ([declared]) and neither depends on that one
/// ([dependencies]) nor on a package whose allowed re-exports carry the
/// name ([carried]), as `(package, file, name, home)`. A name of [sdk] — a
/// package outside the repository declares one too — is not asked about.
///
/// **A name is reached through the pubspec, not around it.** A file that
/// spells `CollisionWorld` uses `flutter3d_physics`, whatever it imported
/// it through, and a package that does not say so resolves the physics by
/// luck — until the package it came through stops handing it on. A facade
/// on the allow list is the one way around: what `flutter3d_game` carries
/// is a game's to name.
List<(String, String, String, String)> undeclaredNames(
  Map<String, Map<String, Set<String>>> named, {
  required Map<String, Set<String>> declared,
  required Map<String, String> homes,
  required Map<String, Set<String>> dependencies,
  required Map<String, Set<String>> carried,
  required Map<String, String> sdk,
}) => <(String, String, String, String)>[
  for (final package in named.keys.toList()..sort())
    for (final file in named[package]!.keys.toList()..sort())
      for (final name in named[package]![file]!.toList()..sort())
        if (homes[name] case final home?
            when home != package &&
                !sdk.containsKey(name) &&
                !(declared[package]?.contains(name) ?? false) &&
                !(dependencies[package]?.contains(home) ?? false) &&
                !(dependencies[package] ?? const <String>{}).any(
                  (String via) => carried[via]?.contains(name) ?? false,
                ))
          (package, file, name, home),
];

/// Type names a package of the repository declares that the Dart or Flutter
/// SDK, or a package from pub.dev, declares too, each with where: a file
/// that names one is as likely to mean the other, and [undeclaredNames]
/// cannot tell which without the resolver. An entry no package declares any
/// more is a finding.
const Map<String, String> typeNamesDeclaredOutside = <String, String>{
  'Expression':
      '`package:analyzer`\'s AST node, which the lints\' migration scan reads',
  'Link': 'Flutter\'s `widgets.dart`, a link a screen reader announces',
  'PluginRegistry':
      '`analysis_server_plugin`, which the lints\' analyzer plugin registers '
      'its rules with',
};

// ------------------------------------------------------------------ hooks

/// The packages the build hook [source] imports that [dependencies] (its
/// package's `dependencies:`, the run-time ones) does not list, [own] and
/// the SDK's libraries aside.
///
/// **A hook is compiled against what the package depends on, and only
/// that.** The Flutter tool runs `hook/build.dart` in the package's own
/// resolution, where a dev dependency is not there for a package somebody
/// else depends on, and a package named nowhere is there only while some
/// other dependency happens to bring it. Three demos imported the build tool
/// (a dev dependency) and `hooks` (undeclared): they built in this
/// repository's workspace and would not have built anywhere else.
Set<String> undeclaredHookImports(
  String source, {
  required String own,
  required Set<String> dependencies,
}) => <String>{
  for (final match in RegExp(
    r"""^\s*import\s+['"]package:(\w+)/""",
    multiLine: true,
  ).allMatches(source))
    if (match.group(1)! != own && !dependencies.contains(match.group(1)))
      match.group(1)!,
};

/// Hook imports of a package its `dependencies:` does not list yet, as
/// `'<package> -> <imported>'`, each with why it waits. An entry no hook
/// imports that way any more is a finding, so the list only shrinks.
const Map<String, String> hookImportsPending = <String, String>{
  'flutter3d_demo_dungeon -> flutter3d_build':
      'the demo hooks move to `flutter3d_build_hooks`, with `hooks` '
      'declared, when each demo moves onto the 1.0 entry points',
  'flutter3d_demo_dungeon -> hooks': 'as the build tool above',
  'flutter3d_demo_platformer -> flutter3d_build': 'as the dungeon\'s',
  'flutter3d_demo_platformer -> hooks': 'as the dungeon\'s',
  'flutter3d_demo_racing -> flutter3d_build': 'as the dungeon\'s',
  'flutter3d_demo_racing -> hooks': 'as the dungeon\'s',
};

// ------------------------------------------------------- applications' copies

/// The types each application of [declared] (by application, the names its
/// shipped code declares) declares under a name a published package
/// declares ([homes], each name with its one package), as
/// `(application, name, package)`, leaving out those [allowed] names as
/// `'<application>: <name>'`.
///
/// **An application declaring a package's type is a copy of the engine.**
/// The demos carried their own `ElementSounds`, `OpenKind` and
/// `LessonPlayer` beside the packages' for as long as nothing compared
/// them, and a fix to the package's reached none of the copies. A name the
/// SDK or a pub.dev package also declares ([typeNamesDeclaredOutside]) is
/// not asked about: the application may well mean that one.
/// Copies of a package's type an application still declares, as
/// `'<application>: <Name>'`, each with why it waits. An entry that is no
/// longer such a copy is a finding, so the list only shrinks.
const Map<String, String> applicationCopiesPending = <String, String>{
  'flutter3d_demo_racing: ElementSounds':
      'the racing game\'s copy of the sounds folded into '
      '`flutter3d_game_physics`; it goes when the game moves onto the 1.0 '
      'entry points',
  'flutter3d_demo_racing: Looks':
      'the game\'s own materials under the name of the editor\'s look '
      'mapping: renamed when the game moves',
  'flutter3d_demo_river: Level':
      'the river\'s level table under the simulation\'s name for a level '
      'document: renamed when the game moves',
  'flutter3d_demo_river: RunState':
      'the river\'s run under the platformer genre\'s name: renamed when the '
      'game moves',
  'flutter3d_demo_sandbox: Facing':
      'a block face\'s step under the name of the simulation\'s actor '
      'heading: renamed when the game moves',
  'flutter3d_demo_sandbox: Surface':
      'a block\'s colour record under the name of the software shaders\' '
      'surface: renamed when the game moves',
  'flutter3d_lesson_viewer: OpenKind':
      'the viewer\'s copy of the open entity kind; it goes when the viewers '
      'come off their copies',
  'flutter3d_stereo_lesson_viewer: OpenKind': 'as the lesson viewer\'s',
};

List<(String, String, String)> applicationCopies(
  Map<String, Set<String>> declared, {
  required Map<String, String> homes,
  required Map<String, String> allowed,
}) => <(String, String, String)>[
  for (final app in declared.keys.toList()..sort())
    for (final name in declared[app]!.toList()..sort())
      if (homes[name] case final home?
          when !allowed.containsKey('$app: $name') &&
              !typeNamesDeclaredOutside.containsKey(name))
        (app, name, home),
];
