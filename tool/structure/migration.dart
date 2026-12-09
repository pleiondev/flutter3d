/// Whether every break since the last published release has a migration
/// entry: the reading of `packages/flutter3d_build/lib/migrations/*.yaml`
/// that the structure rule and `tool/api`'s `migration_seed` share.
///
/// **Plain Dart over text, like `api.dart`.** The table is YAML, and the
/// package that reads it properly (`flutter3d_build`, through `package:yaml`)
/// needs `pub get`; this needs nothing. So the table keeps one layout — each
/// entry a `  - id: …` line followed by its keys at four spaces — and this
/// reads only the scalar keys at that depth. `flutter3d_build`'s generator
/// reads the same file with the real parser and refuses one whose entries the
/// two readers see differently, so the layout cannot drift from under this.
///
/// **What counts as covered.** A break is a [Bump.major] change from
/// `classifyApi` between the release's snapshot of a package and its
/// snapshot now. An entry covers it when the entry's `package` is that
/// package or one it re-exports (the facade `flutter3d` breaks whenever
/// `flutter3d_core` does, through the same names), and its `symbol` is the
/// break's top-level name — which covers every member of it — or
/// `Name.member`, which covers that member alone. A removed library is
/// covered by an entry whose `symbol` is its URI.
///
/// Two breaks the classifier reports are not breaks to a caller, and are
/// left out here rather than written down by hand by the dozen:
///
///  * a member gone from a type whose supertype, mixin or interface now
///    declares it — the capability getters every backend moved into
///    `DeviceCapabilityForwarders` are still there to call;
///  * a declaration gone from a library that now re-exports the same name
///    from another package — `Portable` moved from `flutter3d_sim` into
///    `flutter3d_physics`, and `flutter3d_sim` still hands it out.
library;

import 'api.dart';

/// The kinds of entry, and the scalar key each one cannot do without.
///
/// What each kind becomes is `flutter3d_build`'s business — `rename`,
/// `moved` and `parameters` turn into `lib/fix_data.yaml` for `dart fix`;
/// `rewrite`, `implementsToWith` and `manual` into the `flutter3d_lints`
/// migration diagnostics and their fixes; `import` into the `migrate`
/// command's own import rewrite — and `none` into nothing but a line in the
/// guide, with the reason a caller has nothing to do. `regroup`,
/// `enumToClass`, `recordToClass`, `nullToThrow`, `argument`,
/// `hookContext`, `subclassModifier` and `subscription` are carried out by
/// the lints with the resolved code;
/// `internal` is one diagnostic per import and one line per package in the
/// guide.
const Map<String, String?> migrationKinds = <String, String?>{
  'hookContext': 'context',
  'rename': 'to',
  'moved': 'to',
  'parameters': 'changes',
  'rewrite': 'template',
  'implementsToWith': null,
  'subclassModifier': 'to',
  'regroup': 'into',
  'enumToClass': null,
  'recordToClass': 'fields',
  'nullToThrow': 'exception',
  'argument': 'arguments',
  'internal': null,
  'manual': 'guidance',
  'none': 'reason',
  'import': 'to',
  'subscription': 'to',
};

/// The keys a kind needs beside the one [migrationKinds] names.
const Map<String, List<String>> migrationKindsAlsoNeed = <String, List<String>>{
  'regroup': <String>['options', 'arguments'],
  'hookContext': <String>['fields'],
};

/// **The ceiling on `manual` entries.** What is left once the colour
/// arguments, the renamed parameters, the gone statics and the positional
/// arguments that became named became kinds the tools apply (`argument`,
/// `rewrite`, `rename`, `parameters` with `toNamed`): every one of them,
/// with nothing allowlisted past it. A `manual` entry is a TODO in
/// somebody's code; a break the kinds above can carry out uses them, and
/// one that cannot is named in [manualAllowlist] with the reason, or the
/// ceiling moves in a commit that says why.
const int manualCeiling = 308;

/// `manual` entries past [manualCeiling], each with why no kind carries it
/// out. Entry id to reason. Empty: the ceiling holds the whole count.
const Map<String, String> manualAllowlist = <String, String>{
  'flutter3d-ModelInstance-new':
      'a public constructor becomes the engine\'s: an application\'s '
      'instances already come from `ModelAsset.instantiate`, and only a test '
      'built one by hand, which moves to `ModelInstance.forTesting` with '
      'arguments a rewrite cannot derive from the old call',
  'shaders-SceneColourCopy':
      'names in the shader ABI, written in a plugin\'s GLSL or `.f3dmat` or '
      'baked into a prebuilt stage: the tools rewrite Dart, and a prebuilt '
      'stage is rebuilt by its author',
  'core-capturePhoto-onRows-PhotoRows':
      'a callback\'s three positional parameters become one `PhotoRows`: '
      'the closure the caller wrote is rewritten in its parameters and in '
      'every read of them in its body, which no automatic kind follows',
  'core-LightNode-default-by-type':
      'a default that changed for a light made without the argument: the '
      'call compiles and runs as written, so no tool sees it, and whether '
      'the old brightness was meant is the caller\'s to say',
  'core-RendererSteps-addContributor-registration':
      'the answer changes type, from the contributor to the `Registration` '
      'that takes it out: where a caller used the answer as the contributor '
      'is the caller\'s, which no kind follows',
  'core-RendererSteps-removeContributor':
      'a call becomes a cancel of the `Registration` that `addContributor` '
      'answered, which the caller kept or did not, somewhere no kind can '
      'find',
  'core-RendererSteps-placeSkinningHook-addSkinningHook':
      'the call moves to another object, `renderer.hooks` for '
      '`renderer.renderSteps` or another registry in a plugin: a rename '
      'keeps the receiver, and no kind rewrites it',
  'x3-game-replayAfterHotSwap-registration':
      'a function kept and called later is a Registration cancelled there: '
      'where the answer was kept, and where it is called, is the '
      'caller\'s, which no kind follows',
  'x3-game-captureToolEvents-registration':
      'the same change as `x3-game-replayAfterHotSwap-registration`, kept '
      'wherever the caller kept it',
  'x3-flame-overrideSharedDeviceOpener-opener':
      'the opener a test hands in is a closure of its own, whose two named '
      'parameters become reads of one request inside its body, and its '
      'answer is kept as `x3-game-replayAfterHotSwap-registration` says',
  'hardware-GraphicsDevice-backendId':
      'an override\'s return type, `String` to `BackendId`, in an outside '
      'backend: no kind rewrites a declaration\'s type, and the string it '
      'returns is the backend\'s own name, which only its author knows',
  'shaders-MaterialCompiler-backend':
      'an override\'s return type, `String` to `BackendId`, in an outside '
      'backend\'s compiler, as hardware-GraphicsDevice-backendId\'s: no kind '
      'rewrites a declaration\'s type',
  'cpu-CpuDevice-new-standInForGpu':
      'a device made to stand in for a GPU is made by another function, '
      '`cpuComputeDeviceStandingInForGpu` in `testing.dart`, and which one '
      'a call means is its argument\'s value, which no rewrite can read',
  'cpu-cpuComputeDevice-standInForGpu':
      'the same choice as `cpu-CpuDevice-new-standInForGpu`, made by the '
      'value of `standInForGpu:`, which no rewrite can read',
  'build-pluginConformanceChecks':
      'nothing replaces it by design: the build keeps no copy of the '
      'suite\'s checks, which a test library the build may not depend on '
      'owns',
  'build-ConformanceRun-missing':
      'nothing replaces it by design: what did not run is read from the '
      'suite\'s report, a file, not a getter a rewrite can name',
  'build-ConformanceTest-check':
      'nothing replaces it by design: which check an outcome is lives in '
      'the suite\'s report, not in a test\'s name',
  'x4-game-DemoFile-read':
      'a result\'s type changed under the same name, `Demo?` to `DemoRead?`: '
      'a rewrite to `read().then((r) => r?.demo)` would match its own '
      'output and apply again, and a caller that switches over the answer '
      'is what the change is for',
  'x4-physics-FluidWorld-FluidWorld-world':
      'the gravity a call passed moves inside the `WorldProperties` it now '
      'makes, an argument of another constructor, which no kind writes; a '
      'default world in its place would pour a lab on the Moon at the '
      'Earth\'s gravity',
  'x4-effects-Elements-sky-luminance':
      'the luminance that keeps a call\'s look is computed from the zenith '
      'colour it passes, an expression over another argument no kind '
      'writes; a constant in its place would light every sky alike',
  'x4-effects-LiquidLook-sky-luminance':
      'as `x4-effects-Elements-sky-luminance`',
  'x4-game_racing-SkyPreset-lux':
      'a value changes its unit with its name, lux where it was the format\'s '
      'scale: a rename alone would keep the old number under a name that '
      'says lux, and a multiplied constructor argument is an expression no '
      'kind writes',
  'sim-InputTapePlayback':
      'which of the two constructors a call means depends on where its '
      'tape came from, a recording or the run itself, which no kind can '
      'read off the call',
  'game_strategy-OrderTapePlayback':
      'which of the two constructors a call means depends on where its '
      'tape came from, a recording or the match itself, which no kind can '
      'read off the call',
  'core-ComputeStep-demand':
      'an override to delete: no kind removes a member a class declares',
  'core-SkinningHook-demand':
      'an override to delete: no kind removes a member a class declares',
  'core-ComputeContext-placement':
      'nothing replaces it by design: a step is told a device, not a '
      'placement, and what it did with one is its own to rewrite',
  'core-RendererSteps-skinningPlacement':
      'nothing replaces it by design: no layer above the hardware reports '
      'where a hook runs',
  'core-RendererSteps-skinningRefusal':
      'nothing replaces it by design: a hook demands nothing, so there is no '
      'refused demand to read',
  'core-BufferField-new':
      'the third argument changes type, to a site only a placement makes',
  'hardware-BackendOpener':
      "a function literal's parameter list: no kind rewrites the parameters "
      'of a closure, and the body reads them by name',
  'hardware-ComputeOpener':
      "a function literal's parameter list, as hardware-BackendOpener's",
  'game-SaveFile-read':
      'the same name answers another type: what a caller does with a save '
      'that is there and not readable is its own choice, and `?.record` '
      'is only the answer for a caller that starts fresh either way',
  'game-SaveFile-parse':
      'the same name answers another type, as game-SaveFile-read\'s',
  'physics-Collider-listener':
      'a slot read becomes a list read or a kept subscription, which only '
      'the caller knows it wants',
  'physics-Collider-listener-setter':
      'an assignment becomes a call whose `Registration` has to be kept '
      'where the slot was cleared, a statement no kind can find',
  'physics-Collider-Collider-listener':
      'a constructor argument becomes a cascade after the construction, '
      'which no kind writes',
  'elements-ElementsSimulation-listener':
      'an assignment becomes a call whose `Registration` has to be kept, as '
      'physics-Collider-listener-setter\'s',
  'effects-Elements-listener':
      'a slot read becomes a list read or a kept subscription, as '
      'physics-Collider-listener\'s',
  'elements-SmokePlume-centerlineSpeed-watts':
      'the same call takes the same number in another unit: only the caller '
      'knows whether it holds a fire\'s watts or its own kilowatts',
  'elements-SmokePlume-depth-watts':
      'the unit of an argument, as elements-SmokePlume-centerlineSpeed-watts',
  'elements-SmokePlume-halfWidth-watts':
      'the unit of an argument, as elements-SmokePlume-centerlineSpeed-watts',
  'elements-SmokePlume-virtualOrigin-watts':
      'the unit of an argument, as elements-SmokePlume-centerlineSpeed-watts',
  'effects-FireView-plumeDepth-watts':
      'the unit of an argument, as elements-SmokePlume-centerlineSpeed-watts',
  'physics-ClothSettings-ClothSettings-world':
      'the arguments a call adds are its world\'s gravity and air, which only '
      'the caller holds; a literal of the standard world would be the '
      'default the change took out',
  'physics-WindSettings-WindSettings-airDensity':
      'the air a wind blows in is its world\'s, as '
      'physics-ClothSettings-ClothSettings-world',
  'physics-ClothStep-ClothStep-settings':
      'the settings a step takes carry the world\'s gravity and air, as '
      'physics-ClothSettings-ClothSettings-world',
  'effects-Liquid-glow-nits':
      'the same field takes the same colour in another unit: only the caller '
      'knows whether its number was the scene\'s light or nits',
  'effects-LiquidLook-glow-nits':
      'the unit of a value, as effects-Liquid-glow-nits',
  'particles-ParticleSystem-shiftOrigin':
      'the same call takes a place where it took an offset, which only the '
      'caller holds the origin to turn into',
  'stereo-LessonStereoView-onTick':
      'the closure a caller passes changes its parameter list, which no kind '
      'rewrites, as hardware-BackendOpener\'s',
  'education-PendulumSimulation-lengthMeters-setter':
      'an assignment to a renamed setter, which no `dart fix` transform '
      'names apart from its getter: the snapshot keeps the pair as one',
  'effects-Elements-listener-setter':
      'an assignment becomes a call whose `Registration` has to be kept, as '
      'physics-Collider-listener-setter\'s',
  'game-DemoRecording-detach':
      'a call of a gone method becomes a cancel of the `Registration` an '
      'earlier `attach` answered, which the caller has to keep, as '
      'effects-Elements-listener-setter\'s',
  'physics_native-CoreClothMesh':
      'an edge was a bare `(int, int)` with no name of its own for '
      '`recordToClass` to follow: each literal and each pattern over one is '
      'the caller\'s to rewrite',
  'physics_native-CoreClothSettings':
      'gravity becomes required where it came from an optional `world:` or '
      'the Earth\'s: which world a caller meant is theirs to say, as '
      'physics-ClothSettings-ClothSettings-world\'s',
  'physics_native-DebrisSettings':
      'gravity becomes required where it came from an optional `world:` or '
      'the Earth\'s, as physics_native-CoreClothSettings\'s',
  'physics_native-FluidSettings':
      'gravity becomes required where it came from an optional `world:` or '
      'the Earth\'s, as physics_native-CoreClothSettings\'s',
  'physics_native-ParticleForces':
      'gravity becomes required where it came from an optional `world:` or '
      'the Earth\'s, as physics_native-CoreClothSettings\'s',
  'physics_native-NativeWorld-castShape-sweepHit':
      'a cast answers another type whose `fraction` is the `at` a ray\'s '
      'hit calls `distance` now: no rename tells a cast\'s `at` from a '
      'ray\'s',
  // W1: backend identity.
  'hardware-DeviceRegistry-addBackend-id':
      'the display name a backend was added under is not its id: which '
      '`BackendId` its device answers only the backend\'s author knows, so '
      'no template turns the string into it',
  'hardware-DeviceRegistry-open-onIssue':
      'the callback takes an `Issue` where it took a `String`: the closure '
      'is rewritten in its parameter and in every read of it in its body, '
      'which no automatic kind follows',
  'hardware-DeviceRegistry-computeExecutors-onIssue':
      'the callback takes an `Issue` where it took a `String`, as '
      'hardware-DeviceRegistry-open-onIssue\'s',
  'plugin_api-PluginManifest-backends':
      'a behaviour break with nothing to rewrite: a view enforces the '
      'manifest\'s backends, and whether the list names every backend the '
      'plugin is meant for is its author\'s to check',
  'plugin_api-PluginManifest-runsOn':
      'the argument becomes a `BackendId` from a `String?`: a null stays '
      'null and a name is normalised, which no one template writes for a '
      'nullable and a non-null argument alike',
  // W2: plugin namespaces and permissions.
  'plugin_api-PluginManifest-idProblem':
      'an id refused at install is a string in a manifest, a dependsOn and '
      'a recorded run; which new name the plugin takes is its author\'s',
  'plugin_api-PluginManifest-isEngine':
      'the refusal is of a plugin\'s id against the package that marks it, '
      'read at install from plugins.g.dart; no code at a call site changes',
  'plugin_runtime-DataPluginLoader-pins':
      'the pins go into a .f3dplugin document, as hashes of files only the '
      'author holds; no Dart call changes',
  'shaders-MaterialCompiler-bundleSection':
      'the section is a string an override returns, a device reads and a '
      'pubspec names; the dotted name is the backend author\'s choice',
  'plugin_api-LoopRegistry-subclass-SystemSettings':
      'an override\'s parameter list changes, and its body reads '
      '`options.after` where it read `after`: no kind rewrites a '
      'declaration\'s parameters and every read of them in its body',
  // W3: the public surface.
  'core-Ktx2Texture-formats-Ktx2Container':
      'one name stood for two classes, told apart only by which library a '
      'file imported it from: a rename would rename the engine\'s '
      '`Ktx2Texture` too, and which one a use means is the import\'s',
  'sim-LevelLight-default-by-type':
      'a default that changed for a light made without the argument, as '
      'core-LightNode-default-by-type\'s: the call compiles and runs as '
      'written, and whether the old brightness was meant is the caller\'s',
  'mesh-simplifyMesh-isCanceled-cancel':
      'a polled function becomes a signal object the caller keeps and '
      'cancels where the function would have answered true, somewhere in '
      'the caller\'s code no kind can find',
  'mesh-simplifyMeshWithAttributes-isCanceled-cancel':
      'a polled function becomes a signal object the caller keeps and '
      'cancels where the function would have answered true, somewhere in '
      'the caller\'s code no kind can find',
  'mesh-simplifyMeshWithAttributesMeasured-isCanceled-cancel':
      'a polled function becomes a signal object the caller keeps and '
      'cancels where the function would have answered true, somewhere in '
      'the caller\'s code no kind can find',
  'audio-SoLoudBackend-soloud-adoptSoLoud':
      'a constructor argument becomes a call of another function in another '
      'library, `adoptSoLoud`, only where the argument was passed: no kind '
      'rewrites a creation into a function call by the arguments it has',
  'app-SceneSurface-onFrame-onFrameDrawn':
      'a rename by name also rewrote a project\'s own class called '
      '`SceneSurface` (the 0.8 example\'s spike has one, with an `onFrame` '
      'of its own), which the tools cannot tell from the engine\'s',
  'flame-StepClock-follow-registration':
      'an override\'s return type, `void` to `Registration`, in a clock of '
      'the game\'s own, as hardware-GraphicsDevice-backendId\'s: no kind '
      'rewrites a declaration\'s type',
  'mesh-unwrapMesh-isCanceled-cancel':
      'a polled function becomes a signal object the caller keeps and '
      'cancels where the function would have answered true, somewhere in '
      'the caller\'s code no kind can find',
};

/// Words in what a person reads that belong to the work behind the release,
/// not to the user: a wave, a plan file, a review's decision number.
final RegExp _planWords = RegExp(
  r'\(wave \w+\)|\bwave \d\b|tasks/|\bdecision \d|\bAPI review\b|'
  r'\brc1-plan\b|\breadiness review\b',
  caseSensitive: false,
);

/// What a person reads of an entry.
const List<String> _readKeys = <String>['guidance', 'reason', 'instead'];

/// One entry of a migration table, as far as this reader sees it.
final class MigrationEntry {
  const MigrationEntry(this.line, this.fields);

  /// The 1-based line its `- id:` is on.
  final int line;

  /// Its scalar keys at entry depth. A key whose value is a block (a list,
  /// a `>-` paragraph) holds the block's lines folded into one, which is
  /// what `>-` means and enough to check a list is there.
  final Map<String, String> fields;

  String get id => fields['id'] ?? '';
  String get kind => fields['kind'] ?? '';
  String get package => fields['package'] ?? '';
  String get symbol => fields['symbol'] ?? '';
}

/// A migration table as this reader sees it.
final class MigrationTable {
  const MigrationTable({
    required this.from,
    required this.to,
    required this.entries,
    required this.renamedPackages,
    required this.removedPackages,
    required this.constraint,
    required this.versions,
  });

  /// `packages: constraint:` — what a dependency on the engine moves to.
  final String constraint;

  /// `packages: versions:` — a package not on the engine's number, and the
  /// constraint a dependency on it moves to.
  final Map<String, String> versions;

  /// The release it migrates from, as `0.8.5`.
  final String from;

  /// The release it migrates to.
  final String to;
  final List<MigrationEntry> entries;

  /// `packages: renamed:` — old name to new.
  final Map<String, String> renamedPackages;

  /// `packages: removed:` — each name, with its guidance.
  final Map<String, String> removedPackages;
}

/// [text] read as a migration table.
MigrationTable readMigrationTable(String text) {
  final lines = text.split('\n');
  final entries = <MigrationEntry>[];
  final renamed = <String, String>{};
  final removed = <String, String>{};
  final versions = <String, String>{};
  String? constraint;
  String? from;
  String? to;
  String? section;
  String? subsection;
  Map<String, String>? current;
  var currentLine = 0;
  void flush() {
    final open = current;
    if (open != null) entries.add(MigrationEntry(currentLine, open));
    current = null;
  }

  String unquote(String v) {
    final t = v.trim();
    if (t.length >= 2 &&
        ((t.startsWith("'") && t.endsWith("'")) ||
            (t.startsWith('"') && t.endsWith('"')))) {
      return t.substring(1, t.length - 1);
    }
    return t;
  }

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) continue;
    final top = RegExp(r'^([A-Za-z_]+):\s*(.*)$').firstMatch(line);
    if (top != null) {
      flush();
      section = top.group(1);
      subsection = null;
      if (section == 'from') from = unquote(top.group(2)!);
      if (section == 'to') to = unquote(top.group(2)!);
      continue;
    }
    if (section == 'packages') {
      final sub = RegExp(r'^  ([A-Za-z_]+):\s*$').firstMatch(line);
      if (sub != null) {
        subsection = sub.group(1);
        continue;
      }
      final scalar = RegExp(r'^  constraint:\s*(\S+)').firstMatch(line);
      if (scalar != null) {
        constraint = unquote(scalar.group(1)!);
        continue;
      }
      final item = RegExp(r'^    ([\w]+):\s*(.*)$').firstMatch(line);
      if (item != null) {
        final into = switch (subsection) {
          'renamed' => renamed,
          'removed' => removed,
          'versions' => versions,
          _ => null,
        };
        into?[item.group(1)!] = unquote(item.group(2)!);
      }
      continue;
    }
    if (section != 'entries') continue;
    final start = RegExp(r'^  - id:\s*(.*)$').firstMatch(line);
    if (start != null) {
      flush();
      currentLine = i + 1;
      current = <String, String>{'id': unquote(start.group(1)!)};
      continue;
    }
    final key = RegExp(r'^    ([A-Za-z_]+):\s*(.*)$').firstMatch(line);
    if (key != null && current != null) {
      var value = unquote(key.group(2)!);
      if (value.isEmpty || value == '>-' || value == '|' || value == '>') {
        // A block: its lines, folded, stand for it.
        final block = <String>[
          for (
            var j = i + 1;
            j < lines.length && lines[j].startsWith('      ');
            j++
          )
            lines[j].trim(),
        ];
        value = block.join(' ');
      }
      current![key.group(1)!] = value;
    }
  }
  flush();
  return MigrationTable(
    from: from ?? '',
    to: to ?? '',
    entries: entries,
    renamedPackages: renamed,
    removedPackages: removed,
    constraint: constraint ?? '',
    versions: versions,
  );
}

/// What is wrong with the entries of [table] on their own, as (line, what).
List<(int, String)> migrationTableProblems(MigrationTable table) {
  final problems = <(int, String)>[];
  final seen = <String>{};
  for (final e in table.entries) {
    if (e.id.isEmpty) problems.add((e.line, 'an entry with no id'));
    if (!seen.add(e.id)) problems.add((e.line, 'the id `${e.id}` is taken'));
    if (!migrationKinds.containsKey(e.kind)) {
      problems.add((
        e.line,
        '`${e.id}` has kind `${e.kind}`, not one of '
            '${migrationKinds.keys.join(', ')}',
      ));
      continue;
    }
    for (final needs in <String>[
      ?migrationKinds[e.kind],
      ...?migrationKindsAlsoNeed[e.kind],
    ]) {
      if ((e.fields[needs] ?? '').isEmpty) {
        problems.add((e.line, '`${e.id}` is a ${e.kind} with no `$needs`'));
      }
    }
    if (e.kind == 'subclassModifier' &&
        !const <String>{'base', 'final'}.contains(e.fields['to'])) {
      problems.add((
        e.line,
        '`${e.id}` is a subclassModifier to `${e.fields['to']}`: the class '
            'became `base` or `final`',
      ));
    }
    // The import is what an internal entry's diagnostic stands on, so it
    // names what an import brings: a top-level name or a library.
    if (e.kind == 'internal' &&
        !e.symbol.contains(':') &&
        e.symbol.contains('.')) {
      problems.add((
        e.line,
        '`${e.id}` is internal but names the member `${e.symbol}`: an '
            'internal entry names a top-level name or a library',
      ));
    }
    for (final key in _readKeys) {
      final said = _planWords.firstMatch(e.fields[key] ?? '');
      if (said != null) {
        problems.add((
          e.line,
          '`${e.id}` says "${said.group(0)}" in `$key`: what a person reads '
              'lands in their TODO, and names no wave, plan or review',
        ));
      }
    }
    // `migration_seed` writes TODO where a person has to decide; a TODO
    // left in is a break nobody has thought about yet.
    for (final MapEntry(:key, :value) in e.fields.entries) {
      if (value.contains('TODO')) {
        problems.add((e.line, '`${e.id}` still says TODO in `$key`'));
      }
    }
    if (e.kind != 'import' && e.package.isEmpty) {
      problems.add((e.line, '`${e.id}` names no package'));
    }
    if (e.kind != 'import' && e.symbol.isEmpty) {
      problems.add((e.line, '`${e.id}` names no symbol'));
    }
  }
  // `none` says no caller has to act; beside another kind for the same
  // symbol it is false, and the guide shows both rows.
  final kinds = <String, Set<String>>{};
  for (final e in table.entries) {
    if (e.symbol.isEmpty) continue;
    (kinds['${e.package} ${e.symbol}'] ??= <String>{}).add(e.kind);
  }
  for (final e in table.entries) {
    if (e.kind != 'none') continue;
    final others = (kinds['${e.package} ${e.symbol}'] ?? const <String>{})
        .difference(const <String>{'none'});
    if (others.isEmpty) continue;
    problems.add((
      e.line,
      '`${e.id}` says no caller of `${e.symbol}` has to act, and the same '
          'symbol has a ${others.join(' and a ')} entry: take the `none` out, '
          'or fold its reason into the other entry\'s guidance',
    ));
  }
  return problems;
}

/// What `rename` and `moved` entries of [table] point at that a caller
/// cannot reach (S15): a `rename` whose `to:` names a type no published
/// snapshot declares, and a `moved` whose `to:` library is in no snapshot.
/// [declared] is every name the published snapshots declare, and
/// [libraries] every library URI they list.
///
/// **`dart fix` writes what the entry says.** A rename into a type nobody
/// exports writes a name that does not resolve, and the code it fixed no
/// longer compiles.
List<(int, String)> migrationTargetProblems(
  MigrationTable table, {
  required Set<String> declared,
  required Set<String> libraries,
}) => <(int, String)>[
  for (final e in table.entries)
    if (e.kind == 'rename' &&
        (e.fields['to'] ?? '').isNotEmpty &&
        !e.symbol.contains('.') &&
        !declared.contains(e.fields['to']!.split('.').first))
      (
        e.line,
        '`${e.id}` renames `${e.symbol}` to `${e.fields['to']}`, which no '
            'published library exports: export it, or the fix writes a name '
            'that does not resolve',
      )
    else if (e.kind == 'moved' &&
        (e.fields['to'] ?? '').startsWith('package:') &&
        !libraries.contains(e.fields['to']))
      (
        e.line,
        '`${e.id}` moves `${e.symbol}` to `${e.fields['to']}`, which is no '
            'published library',
      ),
];

/// What is wrong with the count of `manual` entries in [tables], as (entry
/// id or table, what): past [ceiling] with no reason in [allowlist], or an
/// allowlisted id that is not a `manual` entry any more.
///
/// The entries past the ceiling are the last ones appended, since the table
/// only grows at its end; each is named with the kind its text suggests
/// would carry it out, when one does.
List<(String, String)> manualCeilingProblems(
  List<MigrationTable> tables, {
  int ceiling = manualCeiling,
  Map<String, String> allowlist = manualAllowlist,
}) {
  final problems = <(String, String)>[];
  final manual = <MigrationEntry>[
    for (final t in tables)
      for (final e in t.entries)
        if (e.kind == 'manual') e,
  ];
  final counted = <MigrationEntry>[
    for (final e in manual)
      if (!allowlist.containsKey(e.id)) e,
  ];
  if (counted.length > ceiling) {
    for (final e in counted.skip(ceiling)) {
      final kind = automatableKind(e.fields['guidance'] ?? '');
      problems.add((
        e.id,
        'is manual entry ${counted.indexOf(e) + 1}, past the ceiling of '
            '$ceiling: '
            '${kind == null ? 'carry it out with a kind the tools apply' : 'its text reads like a `$kind`'}, '
            'or name it in `manualAllowlist` with the reason no kind can',
      ));
    }
  }
  final ids = <String>{for (final e in manual) e.id};
  for (final MapEntry(key: id, value: reason) in allowlist.entries) {
    if (!ids.contains(id)) {
      problems.add((id, 'is on `manualAllowlist` but is no manual entry'));
    } else if (reason.trim().isEmpty) {
      problems.add((id, 'is on `manualAllowlist` with no reason'));
    }
  }
  return problems;
}

/// The automatic kind a `manual` entry's [guidance] describes, or null.
String? automatableKind(String guidance) {
  final text = guidance.replaceAll(RegExp(r'\s+'), ' ');
  if (RegExp(
    r'has (?:a new case|new values|a new value)|An open set since|'
    r'is a class with constants|no longer (?:an enum|sealed)',
  ).hasMatch(text)) {
    return 'enumToClass';
  }
  if (RegExp(
    r'throws [^.]*(?:where|instead of|in place of) (?:it )?'
    r'(?:returned|returning|answered|answering) null',
  ).hasMatch(text)) {
    return 'nullToThrow';
  }
  if (RegExp(r'\.\$\d|\ba record\b').hasMatch(text)) return 'recordToClass';
  if (RegExp(r'moved into `\w+Options`|now in `\w+Options`').hasMatch(text)) {
    return 'regroup';
  }
  return null;
}

/// The counts of [tables] a person is told: every entry, and the ones left
/// by hand (`manual`).
({int entries, int byHand, int internal}) migrationCounts(
  List<MigrationTable> tables,
) => (
  entries: tables.fold(0, (int n, MigrationTable t) => n + t.entries.length),
  byHand: tables.fold(
    0,
    (int n, MigrationTable t) =>
        n + t.entries.where((MigrationEntry e) => e.kind == 'manual').length,
  ),
  internal: tables.fold(
    0,
    (int n, MigrationTable t) =>
        n + t.entries.where((MigrationEntry e) => e.kind == 'internal').length,
  ),
);

/// Where [text] — prose about the migration, such as the README's "Coming
/// from 0.8" — states a count the table does not: a round guess ("about two
/// hundred places"), or `N entries`, `N places`, `N changes`, `N by hand`
/// with N not the table's. Each as what it said and what the table says.
List<String> migrationNumberProblems(
  String text, {
  required ({int entries, int byHand, int internal}) counts,
}) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ');
  final problems = <String>[];
  for (final m in RegExp(
    r'\babout (?:a |an |one |two |three |four |five |six |seven |eight |nine |'
    r'several |a few )?(?:hundred|thousand|dozen)s? (?:places|changes|entries)',
    caseSensitive: false,
  ).allMatches(flat)) {
    problems.add(
      '"${m.group(0)}" is a guess: the table has ${counts.entries} entries, '
      '${counts.byHand} of them by hand',
    );
  }
  for (final m in RegExp(
    r'\b(\d[\d ,]*\d|\d) (entries|places|changes|by hand)\b',
  ).allMatches(flat)) {
    final n = int.parse(m.group(1)!.replaceAll(RegExp('[ ,]'), ''));
    final want = m.group(2) == 'by hand' ? counts.byHand : counts.entries;
    if (n != want) {
      problems.add(
        '"${m.group(0)}" is not the table\'s: it has ${counts.entries} '
        'entries, ${counts.byHand} of them by hand',
      );
    }
  }
  return problems;
}

/// One break and where it was found.
typedef MigrationBreak = ({String package, ApiChange change});

/// The member a break is about, `Name.member`, or the bare name when it is
/// about the whole declaration.
String breakSymbol(ApiChange change) {
  final prefix = '${change.subject}.';
  if (change.what.startsWith(prefix)) {
    final rest = change.what.substring(prefix.length);
    final end = rest.indexOf(' ');
    return '$prefix${end < 0 ? rest : rest.substring(0, end)}';
  }
  return change.subject;
}

/// Every break between [released] and [current] — package name to snapshot
/// text — that no entry of [table] covers and that is not one of the two
/// non-breaks the library comment describes.
///
/// A package in [released] with no snapshot in [current] is a package gone,
/// which `packages: removed:` or `renamed:` has to name; it is reported as a
/// break whose subject is the package.
List<MigrationBreak> uncoveredBreaks({
  required Map<String, String> released,
  required Map<String, String> current,
  required MigrationTable table,
}) {
  final parsedNow = <String, Map<String, ApiLibrary>>{
    for (final e in current.entries) e.key: parseApi(e.value),
  };
  // Every declaration now, by name, wherever it is.
  final declarations = <String, List<ApiBlock>>{};
  for (final libraries in parsedNow.values) {
    for (final library in libraries.values) {
      for (final d in library.declarations.entries) {
        (declarations[d.key] ??= <ApiBlock>[]).add(d.value);
      }
    }
  }

  Set<String> reexported(String package) {
    final out = <String>{package};
    final queue = <String>[package];
    while (queue.isNotEmpty) {
      final p = queue.removeLast();
      for (final text in <String?>[current[p], released[p]]) {
        if (text == null) continue;
        for (final m in RegExp(
          r'^export package:(\w+)/',
          multiLine: true,
        ).allMatches(text)) {
          if (out.add(m.group(1)!)) queue.add(m.group(1)!);
        }
      }
    }
    return out;
  }

  final covers = <String, Set<String>>{};
  for (final e in table.entries) {
    (covers[e.symbol] ??= <String>{}).add(e.package);
  }
  bool covered(String package, String symbol) {
    final reach = reexported(package);
    final top = symbol.contains(':') ? symbol : symbol.split('.').first;
    for (final s in <String>{symbol, top}) {
      if ((covers[s] ?? const <String>{}).any(reach.contains)) return true;
    }
    return false;
  }

  bool inherited(String type, String member, [int depth = 0]) {
    if (depth > 12) return false;
    for (final block in declarations[type] ?? const <ApiBlock>[]) {
      for (final parent in supertypeNames(block.header)) {
        for (final p in declarations[parent] ?? const <ApiBlock>[]) {
          if (p.members.any((String m) => memberName(m) == member)) {
            return true;
          }
        }
        if (inherited(parent, member, depth + 1)) return true;
      }
    }
    return false;
  }

  bool stillExported(String package, String library, String name) {
    final lib = parsedNow[package]?[library];
    if (lib == null) return false;
    for (final export in lib.exports.values) {
      if (export.members.any((String m) => m.split(' ').first == name)) {
        return true;
      }
      final show = RegExp(r' show ([\w$, ]+)').firstMatch(export.header);
      if (show != null &&
          show
              .group(1)!
              .split(',')
              .map((String s) => s.trim())
              .contains(name)) {
        return true;
      }
    }
    return false;
  }

  final out = <MigrationBreak>[];
  for (final package in released.keys.toList()..sort()) {
    final renamed = table.renamedPackages[package];
    final now = current.containsKey(package)
        ? _asReleased(null, current[package], table)
        : (renamed == null
              ? null
              : _asReleased(package, current[renamed], table));
    if (now == null) {
      if (!table.removedPackages.containsKey(package) &&
          !table.renamedPackages.containsKey(package)) {
        out.add((
          package: package,
          change: ApiChange(
            package,
            package,
            'the package is gone: name it under packages: removed: or '
            'renamed:',
            Bump.major,
          ),
        ));
      }
      continue;
    }
    for (final change in classifyApi(released[package]!, now)) {
      if (change.bump != Bump.major) continue;
      final symbol = breakSymbol(change);
      if (covered(package, symbol)) continue;
      if (symbol != change.subject &&
          change.what.endsWith(' is gone') &&
          inherited(
            change.subject,
            symbol.substring(change.subject.length + 1),
          )) {
        continue;
      }
      if (change.what == 'gone' &&
          stillExported(package, change.library, change.subject)) {
        continue;
      }
      if (onlyGainedSupertypes(change.what)) continue;
      if (constructorCalledTheSame(change.subject, change.what)) continue;
      out.add((package: package, change: change));
    }
  }
  return out;
}

/// [current] with the libraries that moved in this release read under the
/// URIs they were released with, so a package is measured against its
/// release and not against the move.
///
/// With a [package], [current] is the snapshot of the package it was merged
/// into, and only the libraries `import` entries say [package]'s became are
/// kept, under [package]'s own URIs. Null when no entry moves a library of
/// it there: a package renamed whole compares with nothing, as before.
/// Without one, every library is kept and only what it re-exports is read
/// back: `flutter3d_sim_mcp` re-exports the kit, released as
/// `package:flutter3d_mcp_kit/flutter3d_mcp_kit.dart` and
/// `package:flutter3d_mcp/kit.dart` now, and that is no break.
///
/// **Why measure a merged package at all.** `flutter3d_lti` went into
/// `flutter3d_education` with renames of its own (`LtiPlatformConfig` is
/// `LtiPlatformSettings`); skipping a renamed package would have let the
/// next break in it through with no entry, because the package it was
/// released as is no longer there to compare.
String? _asReleased(String? package, String? current, MigrationTable table) {
  if (current == null) return null;
  // Every library that moved, new URI to old: this package's, to pick its
  // libraries out, and its siblings', so a re-export of the kit
  // (`package:flutter3d_mcp/kit.dart`, released as
  // `package:flutter3d_mcp_kit/flutter3d_mcp_kit.dart`) reads as the one it
  // was.
  final back = <String, String>{
    for (final e in table.entries)
      if (e.kind == 'import' &&
          e.fields['from'] != null &&
          e.fields['to'] != null &&
          !e.fields['from']!.endsWith('/'))
        e.fields['to']!: e.fields['from']!,
  };
  final out = StringBuffer();
  var keep = false;
  for (final line in current.split('\n')) {
    if (line.startsWith('library ')) {
      final uri = line.substring('library '.length).trim();
      final was = back[uri];
      if (package == null) {
        keep = true;
        out.writeln(line);
        continue;
      }
      keep = was != null && was.startsWith('package:$package/');
      if (keep) out.writeln('library $was');
      continue;
    }
    if (!keep) continue;
    final export = RegExp(r'^export (\S+)(.*)$').firstMatch(line);
    final was = export == null ? null : back[export.group(1)];
    out.writeln(was == null ? line : 'export $was${export!.group(2)}');
  }
  return out.isEmpty ? null : out.toString();
}

/// Whether a break worded `the declaration changed: <was> -> <now>` only
/// moved supertypes between `implements`, `with` and `extends` or added
/// some, on a type nobody outside may implement (`final`, `sealed`, `base`)
/// and with its modifiers unchanged. Every caller still holds a value of
/// every type it held one of; what the classifier cannot tell from text is
/// that `final class A implements B` and `final class A with B` are the
/// same promise to everybody but A's author.
bool onlyGainedSupertypes(String what) {
  const prefix = 'the declaration changed: ';
  if (!what.startsWith(prefix)) return false;
  final parts = what.substring(prefix.length).split(' -> ');
  if (parts.length != 2) return false;
  String head(String h) {
    final bare = splitAnnotations(h).rest;
    final cut = RegExp(r' (extends|with|implements|on) ').firstMatch(bare);
    return cut == null ? bare : bare.substring(0, cut.start);
  }

  final was = parts[0];
  final now = parts[1];
  if (head(was) != head(now)) return false;
  if (!RegExp(r'^(abstract )?(final|sealed|base)\b').hasMatch(head(now)) &&
      !RegExp(r'^(abstract )?base mixin\b').hasMatch(head(now))) {
    return false;
  }
  return supertypeNames(now).containsAll(supertypeNames(was));
}

/// Whether a break worded `Type.Type changed: <was> -> <now>` (or a named
/// constructor) is one no call can see: every argument a caller passed it
/// still takes the same way, with the same default, and what it gained is
/// optional. Writing `this.width` as `int width` to forward it, renaming a
/// positional parameter, adding an optional named one: the classifier calls
/// each a changed signature, because a method someone overrides would break
/// on it; a constructor is never overridden.
///
/// A default that moved is not one of these: a call that leaves the argument
/// out gets something else, which a migration entry has to say.
bool constructorCalledTheSame(String type, String what) {
  final m = RegExp(
    '^${RegExp.escape(type)}\\.(${RegExp.escape(type)}|[\\w\$]+) changed: ',
  ).firstMatch(what);
  if (m == null) return false;
  final parts = what.substring(m.end).split(' -> ');
  if (parts.length != 2) return false;
  final was = parts[0];
  final now = parts[1];
  bool isConstructor(String sig) =>
      RegExp('^(const |factory )*${RegExp.escape(type)}(\\.[\\w\$]+)?\\(')
          .hasMatch(sig);
  if (!isConstructor(was) || !isConstructor(now)) return false;
  final p0 = _parameterList(was);
  final p1 = _parameterList(now);
  if (p0 == null || p1 == null) return false;
  if (p0.positional.length != p1.positional.length) return false;
  if (p0.optional.length > p1.optional.length) return false;
  for (var i = 0; i < p0.optional.length; i++) {
    if (p0.optional[i].$2 != p1.optional[i].$2) return false;
  }
  for (final MapEntry(key: name, value: (required, fallback))
      in p0.named.entries) {
    final after = p1.named[name];
    if (after == null || after.$1 != required || after.$2 != fallback) {
      return false;
    }
  }
  for (final MapEntry(key: name, value: (required, _)) in p1.named.entries) {
    if (!p0.named.containsKey(name) && required) return false;
  }
  return true;
}

/// A signature's parameters: positional names, optional positional (name,
/// default), and named ones as name to (required, default).
({
  List<String> positional,
  List<(String, String)> optional,
  Map<String, (bool, String)> named,
})?
_parameterList(String signature) {
  final open = signature.indexOf('(');
  if (open < 0 || !signature.endsWith(')')) return null;
  final inner = signature.substring(open + 1, signature.length - 1);
  final positional = <String>[];
  final optional = <(String, String)>[];
  final named = <String, (bool, String)>{};
  (String, String) read(String p) {
    var text = p.trim();
    var fallback = '';
    final eq = _topLevel(text, ' = ');
    if (eq >= 0) {
      fallback = text.substring(eq + 3).trim();
      text = text.substring(0, eq).trim();
    }
    final name = RegExp(r'([\w$]+)\s*$').firstMatch(text)?.group(1) ?? text;
    return (name, fallback);
  }

  for (final item in _splitTopLevel(inner)) {
    if (item.startsWith('[')) {
      for (final p in _splitTopLevel(item.substring(1, item.length - 1))) {
        optional.add(read(p));
      }
    } else if (item.startsWith('{')) {
      for (final p in _splitTopLevel(item.substring(1, item.length - 1))) {
        final required = p.trimLeft().startsWith('required ');
        final (name, fallback) = read(
          required ? p.trimLeft().substring('required '.length) : p,
        );
        named[name] = (required, fallback);
      }
    } else {
      positional.add(read(item).$1);
    }
  }
  return (positional: positional, optional: optional, named: named);
}

int _topLevel(String s, String needle) {
  var depth = 0;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if ('([{<'.contains(c)) depth++;
    if (')]}>'.contains(c)) depth--;
    if (depth == 0 && s.startsWith(needle, i)) return i;
  }
  return -1;
}

List<String> _splitTopLevel(String s) {
  final out = <String>[];
  var depth = 0;
  var start = 0;
  String? quote;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == quote) quote = null;
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if ('([{<'.contains(c)) {
      depth++;
    } else if (')]}>'.contains(c)) {
      depth--;
    } else if (c == ',' && depth == 0) {
      out.add(s.substring(start, i).trim());
      start = i + 1;
    }
  }
  final last = s.substring(start).trim();
  if (last.isNotEmpty) out.add(last);
  return out;
}

/// The type names a declaration header extends, mixes in, implements or is
/// `on`, without their type arguments.
Set<String> supertypeNames(String header) {
  final bare = splitAnnotations(header).rest;
  final out = <String>{};
  for (final word in const <String>[
    ' extends ',
    ' with ',
    ' implements ',
    ' on ',
  ]) {
    final at = bare.indexOf(word);
    if (at < 0) continue;
    var rest = bare.substring(at + word.length);
    for (final stop in const <String>[
      ' extends ',
      ' with ',
      ' implements ',
      ' on ',
    ]) {
      final s = rest.indexOf(stop);
      if (s >= 0) rest = rest.substring(0, s);
    }
    var depth = 0;
    final name = StringBuffer();
    for (final c in rest.split('')) {
      if (c == '<') depth++;
      if (c == '>') depth--;
      if (depth > 0 || c == '>' || c == '<') continue;
      if (c == ',') {
        out.add(name.toString().trim());
        name.clear();
      } else {
        name.write(c);
      }
    }
    if (name.toString().trim().isNotEmpty) out.add(name.toString().trim());
  }
  return out..removeWhere((String s) => s.isEmpty);
}

/// A 64-bit FNV-1a of [text], as 16 hex digits: the stamp a generated file
/// carries of the table it was generated from, so a structure rule can tell
/// a stale one without `package:crypto`.
String tableStamp(String text) {
  var hash = 0xcbf29ce484222325;
  const prime = 0x100000001b3;
  for (final unit in text.codeUnits) {
    hash ^= unit & 0xff;
    hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
    hash ^= unit >> 8;
    hash = (hash * prime) & 0xFFFFFFFFFFFFFFFF;
  }
  String half(int v) => (v & 0xFFFFFFFF).toRadixString(16).padLeft(8, '0');
  return '${half(hash >> 32)}${half(hash)}';
}

// ---------------------------------------------------------- closed tables

/// [tables] (file name to text) in the order a project crosses them, by
/// each one's `from`.
List<(String, MigrationTable)> _chained(Map<String, String> tables) =>
    <(String, MigrationTable)>[
      for (final MapEntry(:key, :value) in tables.entries)
        (key, readMigrationTable(value)),
    ]..sort(
      ((String, MigrationTable) a, (String, MigrationTable) b) =>
          compareVersionTexts(a.$2.from, b.$2.from) ?? a.$1.compareTo(b.$1),
    );

/// The table new breaks go into: the newest of [tables] (file name to
/// text) whose release, `v<to>`, is not among [tags]. Null when the newest
/// is tagged, and the next table has not been started.
String? openMigrationTable(
  Map<String, String> tables, {
  required Set<String> tags,
}) => switch (newestMigrationTable(tables)) {
  (final name, final newest) when !tags.contains('v${newest.to}') => name,
  _ => null,
};

/// The `to:` of the open table while the number of the next publication is
/// not chosen: the word `flutter3d_build`'s reader takes for the release
/// after the table's `from:`.
const String unchosenRelease = 'unchosen';

/// The release a [table] ends at as a version: its `to:`, or its `from:`
/// while that is [unchosenRelease], since the tree is still at that number.
String engineNumberOf(MigrationTable table) =>
    table.to == unchosenRelease ? table.from : table.to;

/// Why the open table of [tables] (file name to text) does not end at
/// [next], the number of the next publication (`nextPublication`), as
/// `(file, why)`; null when it does, or when the newest table is tagged
/// and so closed.
///
/// **The table's `to:` is the publication's number, and so it waits for
/// it.** While [next] is null it says [unchosenRelease]; once [next] is
/// set, it says [next].
(String, String)? unchosenTableProblem(
  Map<String, String> tables, {
  required Set<String> tags,
  required String? next,
}) {
  final newest = newestMigrationTable(tables);
  if (newest == null) return null;
  final (name, table) = newest;
  if (tags.contains('v${table.to}')) return null;
  final want = next ?? unchosenRelease;
  if (table.to == want) return null;
  return (
    name,
    next == null
        ? 'ends at ${table.to}, and the number of the next publication is '
              'not chosen (`nextPublication` is null): `to: $unchosenRelease`'
        : 'ends at ${table.to}, and the next publication is $next '
              '(`nextPublication`): `to: $next`',
  );
}

/// The last of [tables] (file name to text) in the chain, with its file
/// name; null when there are none.
(String, MigrationTable)? newestMigrationTable(Map<String, String> tables) =>
    _chained(tables).lastOrNull;

/// Each of [tables] (file name to text) whose release is tagged and whose
/// text is not the one the tag holds, as `(file, why)`. [atTag] reads a
/// table's file at a tag, null when the tag does not have it.
///
/// **A released table is closed.** A project on 1.0.0-rc.1 was migrated by
/// the table that went out with it; an entry added to that table later
/// never reaches the projects already across, and a changed one rewrites
/// what they were told. Once `v<to>` exists, new breaks go into the table
/// that starts at that release. Inert until the tag exists, so it can be
/// written before the release that closes the first table.
List<(String, String)> closedTableProblems({
  required Map<String, String> tables,
  required Set<String> tags,
  required String? Function(String tag, String file) atTag,
}) {
  final chained = _chained(tables);
  final problems = <(String, String)>[];
  for (final (name, table) in chained) {
    final tag = 'v${table.to}';
    if (!tags.contains(tag)) continue;
    final next = chained
        .where(((String, MigrationTable) t) => t.$2.from == table.to)
        .map(((String, MigrationTable) t) => '`${t.$1}`')
        .firstOrNull;
    final instead =
        'new breaks go into ${next ?? 'a table that starts at ${table.to}, '
                '`${table.to}_to_<next>.yaml`'}';
    final released = atTag(tag, name);
    if (released == null) {
      problems.add((
        name,
        'is not at $tag, so the release went out without it: $instead',
      ));
    } else if (tableStamp(released) != tableStamp(tables[name]!)) {
      problems.add((
        name,
        'was closed at $tag and has changed since: put it back as the tag '
            'has it (`git show $tag:packages/flutter3d_build/lib/migrations/'
            '$name`); $instead',
      ));
    }
  }
  return problems;
}

// ----------------------------------------------------------------- proofs

/// The proof that the reader and the coverage check fire on what they must
/// and stay quiet on what only looks like it. Invented names, as in
/// `proveApiDetectorsWork`.
List<(String, String)> proveMigrationDetectorsWork() {
  final broken = <(String, String)>[];
  const table = '''
format: 1
from: 0.1.0
to: 1.0.0
packages:
  constraint: ^1.0.0
  versions:
    p_side: ^0.2.0
  renamed:
    p_old: p_new
  removed:
    p_gone: Use p instead.
entries:
  - id: p-ab-renamed
    package: p
    symbol: Ab
    kind: rename
    to: Cd
  - id: p-ef-g
    package: q
    symbol: Ef.g
    kind: manual
    guidance: >-
      Call h instead.
  - id: p-bad
    package: p
    symbol: Zz
    kind: rewrite
''';
  final read = readMigrationTable(table);
  if (read.entries.length != 3 ||
      read.from != '0.1.0' ||
      read.entries[1].fields['guidance'] != 'Call h instead.' ||
      read.renamedPackages['p_old'] != 'p_new' ||
      read.constraint != '^1.0.0' ||
      read.versions['p_side'] != '^0.2.0' ||
      read.removedPackages['p_gone'] != 'Use p instead.') {
    broken.add((
      'migration table reader',
      'read ${read.entries.length} entries from ${read.from} with '
          '${read.entries.map((MigrationEntry e) => e.fields)}',
    ));
  }
  final problems = migrationTableProblems(read);
  if (problems.length != 1 || !problems.single.$2.contains('no `template`')) {
    broken.add((
      'migration table reader',
      'found $problems where only the rewrite without a template is wrong',
    ));
  }

  // A `none` beside another kind, and targets nobody can reach.
  final contradicting = migrationTableProblems(
    readMigrationTable('''
format: 1
from: 0.1.0
to: 1.0.0
entries:
  - id: p-ab-none
    package: p
    symbol: Ab
    kind: none
    reason: >-
      Nothing to do.
  - id: p-ab-moved
    package: p
    symbol: Ab
    kind: moved
    to: package:p_new/p_new.dart
  - id: p-cd-none
    package: p
    symbol: Cd
    kind: none
    reason: >-
      Nothing to do.
  - id: p-cd-none-again
    package: p
    symbol: Cd
    kind: none
    reason: >-
      Nothing to do here either.
'''),
  );
  if (contradicting.length != 1 ||
      !contradicting.single.$2.contains('p-ab-none')) {
    broken.add((
      'contradicting migration rows',
      'found $contradicting where only `none` beside `moved` contradicts',
    ));
  }
  final targets = migrationTargetProblems(
    readMigrationTable('''
format: 1
from: 0.1.0
to: 1.0.0
entries:
  - id: p-error
    package: p
    symbol: GpuError
    kind: rename
    to: GpuException
  - id: p-old
    package: p
    symbol: Old
    kind: rename
    to: New
  - id: p-member
    package: p
    symbol: New.old
    kind: rename
    to: fresh
  - id: p-gone-lib
    package: p
    symbol: Moved
    kind: moved
    to: package:p/nowhere.dart
  - id: p-lib
    package: p
    symbol: Kept
    kind: moved
    to: package:p/p.dart
'''),
    declared: <String>{'New', 'Kept'},
    libraries: <String>{'package:p/p.dart'},
  ).map(((int, String) p) => p.$2).join('\n');
  if (!targets.contains('p-error') ||
      !targets.contains('p-gone-lib') ||
      targets.contains('p-old') ||
      targets.contains('p-member') ||
      targets.contains('`p-lib`')) {
    broken.add((
      'migration targets',
      'found "$targets" where only the rename into a type nobody exports and '
          'the move into a library that is not there are wrong',
    ));
  }

  const lib = 'library package:p/p.dart\n\n';
  const qlib = 'library package:q/q.dart\n\n';
  final released = <String, String>{
    'p':
        '${lib}final class Ab\n\nfinal class Gh\n  void k()\n\n'
        'final class Mn\n  void o()\n\nfinal class Portable\n\n'
        'final class Uv\n  void w()\n',
    'q': '${qlib}final class Ef\n  void g()\n  void x()\n',
    'p_gone': 'library package:p_gone/p_gone.dart\n\nfinal class Old\n',
    'p_away': 'library package:p_away/p_away.dart\n\nfinal class Away\n',
  };
  final current = <String, String>{
    'p':
        '${lib}final class Cd\n\nfinal class Gh with Base\n\n'
        'final class Mn\n\nfinal class Uv\n  void w(int a)\n\n'
        'export package:r/r.dart (whole library)\n  Portable from r\n',
    'q': '${qlib}final class Ef\n',
    'base': 'library package:base/base.dart\n\nmixin Base\n  void k()\n',
  };
  final left = uncoveredBreaks(
    released: released,
    current: current,
    table: read,
  ).map((MigrationBreak b) => '${b.package}:${breakSymbol(b.change)}').toSet();
  const want = <String>{'p:Mn.o', 'p:Uv.w', 'q:Ef.x', 'p_away:p_away'};
  if (left.length != want.length || !left.containsAll(want)) {
    broken.add((
      'migration coverage',
      'left $left uncovered, where only $want have no entry: a rename '
          'covers its old name, a member covers only itself, an inherited '
          'member and a re-exported move are no breaks, and a gone package '
          'needs naming',
    ));
  }
  for (final (what, want) in const <(String, bool)>[
    (
      'the declaration changed: final class A implements B -> '
          'final class A with B, C',
      true,
    ),
    (
      'the declaration changed: abstract base class G -> '
          'abstract base class G extends E',
      true,
    ),
    ('the declaration changed: class A implements B -> class A with B', false),
    (
      'the declaration changed: final class A implements B -> '
          'final class A with C',
      false,
    ),
    (
      'the declaration changed: final class A -> sealed class A extends B',
      false,
    ),
  ]) {
    if (onlyGainedSupertypes(what) != want) {
      broken.add((
        'migration supertypes',
        '${want ? 'missed' : 'took'} "$what" as only gaining supertypes',
      ));
    }
  }
  for (final (what, want) in const <(String, bool)>[
    ('Ab.Ab changed: Ab(this.x) -> Ab(int y)', true),
    (
      'Ab.Ab changed: const Ab({this.x = 1}) -> '
          'const Ab({int x = 1, bool y = false})',
      true,
    ),
    ('Ab.Ab changed: Ab({this.x = 1}) -> Ab({int x = 2})', false),
    ('Ab.Ab changed: Ab({this.x}) -> Ab({required int x})', false),
    ('Ab.Ab changed: Ab(this.x) -> Ab(this.x, this.y)', false),
    ('Ab.f changed: void f(int a) -> void f(int a, {int b = 0})', false),
  ]) {
    if (constructorCalledTheSame('Ab', what) != want) {
      broken.add((
        'migration constructors',
        '${want ? 'missed' : 'took'} "$what" as a constructor every call '
            'still fits',
      ));
    }
  }
  // The same call twice on purpose: a stamp read from anything but the text
  // (a clock, a counter) would differ between them.
  // ignore: avoid-self-compare
  if (tableStamp('a') == tableStamp('b') || tableStamp('') != tableStamp('')) {
    broken.add(('table stamp', 'is not a function of the text alone'));
  }

  // The kinds wave M added, and what an entry may not say.
  const kinds = '''
from: 0.1.0
to: 1.0.0
entries:
  - id: k-regroup
    package: p
    symbol: View
    kind: regroup
    into: view
    options: ViewOptions
    arguments: [fov]
  - id: k-regroup-bare
    package: p
    symbol: View
    kind: regroup
    into: view
  - id: k-internal
    package: p
    symbol: Stage
    kind: internal
    instead: >-
      Use `Kit`.
  - id: k-internal-member
    package: p
    symbol: Stage.run
    kind: internal
  - id: k-wave
    package: p
    symbol: Loop
    kind: manual
    guidance: >-
      `Loop` is gone (wave 3); use `EngineLoop`.
  - id: k-throw
    package: p
    symbol: load
    kind: nullToThrow
    exception: NotFound
  - id: k-base
    package: p
    symbol: Component
    kind: subclassModifier
    to: base
  - id: k-sealed
    package: p
    symbol: Badge
    kind: subclassModifier
    to: sealed
''';
  final readKinds = readMigrationTable(kinds);
  final kindProblems = migrationTableProblems(readKinds)
      .map(((int, String) p) => p.$2)
      .toList();
  final wantKinds = <String>[
    'k-regroup-bare` is a regroup with no `options`',
    'k-regroup-bare` is a regroup with no `arguments`',
    'names the member `Stage.run`',
    'says "(wave 3)"',
    'k-sealed` is a subclassModifier to `sealed`',
  ];
  if (kindProblems.length != wantKinds.length ||
      !wantKinds.every(
        (String w) => kindProblems.any((String p) => p.contains(w)),
      )) {
    broken.add((
      'migration kinds',
      'found $kindProblems where only $wantKinds are wrong',
    ));
  }
  final ceiling = manualCeilingProblems(
    <MigrationTable>[readKinds, read],
    ceiling: 1,
    allowlist: const <String, String>{'p-gone': 'no entry'},
  );
  if (ceiling.length != 2 ||
      ceiling.first.$1 != 'p-ef-g' ||
      ceiling.last.$1 != 'p-gone') {
    broken.add((
      'manual ceiling',
      'found $ceiling where the second manual entry is past a ceiling of 1 '
          'and the allowlist names an entry that is not there',
    ));
  }
  for (final (text, want) in const <(String, String?)>[
    ('`Kind` has a new case, `Other`: a `switch` …', 'enumToClass'),
    ('`load` throws `NotFound` where it returned null.', 'nullToThrow'),
    ('`size` is a class now: `.\$1` is `.width`.', 'recordToClass'),
    ('`fov` moved into `ViewOptions`.', 'regroup'),
    ('Call `h` instead.', null),
  ]) {
    if (automatableKind(text) != want) {
      broken.add((
        'manual ceiling',
        'read "$text" as ${automatableKind(text)}, not $want',
      ));
    }
  }
  const counts = (entries: 1538, byHand: 341, internal: 380);
  for (final (text, problems) in const <(String, int)>[
    ('1.0 changed the 0.8 API in about two\nhundred places.', 1),
    ('The table has 1 538 entries, 341 by hand.', 0),
    ('The table has 1538 entries, 720 by hand.', 1),
    ('Version 1.0 runs on 3 platforms.', 0),
  ]) {
    final found = migrationNumberProblems(text, counts: counts);
    if (found.length != problems) {
      broken.add((
        'migration numbers',
        'found $found in "$text", where $problems are wrong',
      ));
    }
  }

  // A closed table: quiet before its tag and when unchanged since, named
  // when it changed after it.
  const tagged = 'from: 0.1.0\nto: 1.0.0\nentries:\n';
  const appended = '$tagged  - id: late\n    kind: none\n';
  for (final (tags, now, problems) in const <(Set<String>, String, int)>[
    (<String>{'v0.1.0'}, appended, 0),
    (<String>{'v1.0.0'}, tagged, 0),
    (<String>{'v1.0.0'}, appended, 1),
  ]) {
    final found = closedTableProblems(
      tables: <String, String>{'0.1_to_1.0.yaml': now},
      tags: tags,
      atTag: (String tag, String file) => tagged,
    );
    if (found.length != problems) {
      broken.add((
        'closed tables',
        'found $found with tags $tags, where $problems are wrong',
      ));
    }
  }

  // The open table's `to:` waits for the next publication's number.
  for (final (to, tags, next, fires)
      in const <(String, Set<String>, String?, bool)>[
        (unchosenRelease, <String>{'v1.0.0'}, null, false),
        ('1.0.1', <String>{'v1.0.0'}, null, true),
        (unchosenRelease, <String>{'v1.0.0'}, '1.0.1', true),
        ('1.0.1', <String>{'v1.0.0'}, '1.0.1', false),
        ('1.0.1', <String>{'v1.0.0', 'v1.0.1'}, null, false),
      ]) {
    final found = unchosenTableProblem(
      <String, String>{'1.0_to_next.yaml': 'from: 1.0.0\nto: $to\nentries:\n'},
      tags: tags,
      next: next,
    );
    if ((found != null) != fires) {
      broken.add((
        'unchosen table',
        '${fires ? 'missed' : 'named'} `to: $to` with the next publication '
            '${next ?? 'not chosen'}',
      ));
    }
  }
  return broken;
}
