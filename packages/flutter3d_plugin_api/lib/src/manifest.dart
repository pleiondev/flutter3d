import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show BackendId, PluginException;

import 'host.dart';
import 'manifest_keys.dart';
import 'plugin_ids.dart';
import 'plugin_version.dart';
import 'version.dart';

/// Whether a plugin changes what the simulation computes, or only what is
/// shown of it.
///
/// **The line replays are drawn on.** Switching a simulation plugin on at
/// step 300 changes every step after it, so the switch is written into the
/// run and a replay makes it at the same step. Switching a view plugin —
/// bloom, a debug overlay, a sound pack — changes nothing a replay checks,
/// and an older build may open the run regardless.
///
/// The host holds a view plugin to its word: it may not add a step phase,
/// a system to a step phase, or a subscriber to the step channel. A
/// [tooling] plugin is held to the same, and further: it registers no
/// subsystem and no render step, node or shader stage, since a game ships
/// without it.
///
/// An open value class rather than an enum (ARCHITECTURE.md §13.1), so a
/// later minor may name another kind; anything that is not [view] or
/// [tooling] is treated as touching the simulation, the safe reading of a
/// kind this build does not know.
final class PluginTouches {
  const PluginTouches._(this.name);

  /// Runs inside the fixed step: phases, systems, step subscriptions.
  static const PluginTouches simulation = PluginTouches._('simulation');

  /// Runs only in the frame: frame phases, frame subscriptions, render steps,
  /// editor pieces.
  static const PluginTouches view = PluginTouches._('view');

  /// Runs only in the tools around a game: the editor's pieces, panels and
  /// hints, and the tools it offers an agent. Leaves `SimulationVersion`
  /// alone, as a [view] plugin does, and adds no subsystem, render step,
  /// node or shader stage, so an application that is not an editor need not
  /// install it at all: nothing a game draws or steps depends on it.
  static const PluginTouches tooling = PluginTouches._('tooling');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<PluginTouches> values = <PluginTouches>[
    simulation,
    view,
    tooling,
  ];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static PluginTouches? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// Reads a name back. A name this build does not know is kept as it was
  /// written, so a manifest read and written again says what it said, and
  /// it is treated as [simulation] — the kind held to every rule — until a
  /// build that knows it reads it.
  static PluginTouches named(String name) => switch (name) {
    'view' => view,
    'simulation' => simulation,
    'tooling' => tooling,
    _ => PluginTouches._(name),
  };

  /// The kind's name, as a manifest's `touches` writes it. A name this build
  /// does not know is kept as written ([isKnown] is false then).
  final String name;

  /// Whether this build knows the kind: [simulation], [view] or [tooling].
  bool get isKnown =>
      name == simulation.name || name == view.name || name == tooling.name;

  /// Whether a plugin of this kind may change the simulation: every kind but
  /// [view] and [tooling], an unknown one included.
  bool get simulates => this != view && this != tooling;

  @override
  bool operator ==(Object other) =>
      other is PluginTouches && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

/// Something a plugin says it will reach for beyond the engine's own API.
///
/// **Declared rather than enforced, for a Dart plugin.** A Dart plugin is
/// compiled into the application and trusted as any dependency is; nothing
/// in a Dart process can stop it opening a socket. What the declaration buys
/// is that the engine refuses access *where it hands access out* — to a
/// Wasm module, a data plugin, an interpreted script — and that a person
/// installing a plugin reads what it asks for. Open, like `GameAction`: a
/// host may name its own.
final class PluginPermission {
  /// A permission named [name]: one of the constants here, or a host's own.
  const PluginPermission(this.name);

  /// Talks to the network.
  static const PluginPermission network = PluginPermission('network');

  /// Reads or writes files outside the application's assets.
  static const PluginPermission files = PluginPermission('files');

  /// Offers tools to an agent through the project's MCP servers. Checked by
  /// `McpTools.addTool`, and by the editor's MCP server before it offers a
  /// plugin's editor commands as tools: a plugin that did not ask for it is
  /// refused there, and its commands stay the editor's own, so a person
  /// installing a plugin sees that it talks to agents.
  static const PluginPermission tools = PluginPermission('tools');

  /// Takes over a step or a shader stage the engine draws: provides a
  /// built-in render step, or hands the renderer a stage under one of the
  /// engine's names. Checked by the renderer: a plugin from outside the
  /// engine takes over only what its `RenderStepAddon` declares in
  /// `replaces` and `replacesStages`, and only with this permission, so a
  /// person installing it sees that it changes what the engine draws, and
  /// everything else it adds stays in its namespace.
  static const PluginPermission replace = PluginPermission('replace');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<PluginPermission> values = <PluginPermission>[
    network,
    files,
    tools,
    replace,
  ];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static PluginPermission? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The permission's name, as a manifest's `permissions` writes it and a
  /// person installing the plugin reads it.
  final String name;

  @override
  bool operator ==(Object other) =>
      other is PluginPermission && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name;
}

/// Something a plugin needs of the device beyond a backend that runs it: a
/// feature the device reports, or one of its limits at least so high.
///
/// **Names, not the hardware's types.** The plugin API sees nothing of
/// `flutter3d_hardware`, so a feature is named as `DeviceFeature.name`
/// spells it (`compute`, `3d-textures`) and a limit as `DeviceLimits`
/// writes it (`maxColorAttachments`), the words a device report and a
/// refusal already use. A manifest writes a feature by its name and a limit
/// as `maxColorAttachments>=4`.
///
/// Read by the host before `install` runs, against the [PluginDevice] it
/// was handed: a plugin whose requirement the device does not meet is
/// installed switched off, with the requirement named in its status. A
/// host that names no device (a server, a test) holds nobody to one.
final class PluginRequirement {
  /// The device reports the feature [name] (`DeviceFeature.name`).
  const PluginRequirement.feature(this.name) : minimum = null;

  /// The device's limit [name] (a `DeviceLimits` key) is at least
  /// [minimum].
  const PluginRequirement.limit(this.name, int this.minimum);

  /// At least [count] colour targets in one pass: `maxColorAttachments`,
  /// what a deferred plugin's G-buffer needs.
  const PluginRequirement.colorAttachments(int count)
    : name = 'maxColorAttachments',
      minimum = count;

  /// Reads `name` or `name>=n`, as a manifest's `requires` writes it. Throws
  /// a [PluginFormatException] for anything else.
  factory PluginRequirement.parse(String text) {
    final match = _pattern.firstMatch(text.trim());
    if (match == null) {
      throw PluginFormatException(
        '"$text" is not a requirement: a device feature by name '
        '("compute") or a limit with its least value '
        '("maxColorAttachments>=4")',
      );
    }
    final least = match.group(2);
    return least == null
        ? PluginRequirement.feature(match.group(1)!)
        : PluginRequirement.limit(match.group(1)!, int.parse(least));
  }

  static final RegExp _pattern = RegExp(
    r'^([A-Za-z0-9][A-Za-z0-9_-]*)(?:\s*>=\s*([0-9]+))?$',
  );

  /// Compute passes: `DeviceFeature.compute`.
  static const PluginRequirement compute = PluginRequirement.feature('compute');

  /// Three-dimensional textures: `DeviceFeature.texture3D`.
  static const PluginRequirement texture3D = PluginRequirement.feature(
    '3d-textures',
  );

  /// The requirements named here. Any other feature or limit is written
  /// with [PluginRequirement.feature], [PluginRequirement.limit] or read
  /// with [PluginRequirement.parse].
  static const List<PluginRequirement> values = <PluginRequirement>[
    compute,
    texture3D,
  ];

  /// The one of [values] called [name], or null for a name none has.
  static PluginRequirement? byName(String name) {
    for (final requirement in values) {
      if (requirement.name == name) return requirement;
    }
    return null;
  }

  /// The feature's or the limit's name, as the device reports it.
  final String name;

  /// The least value of the limit [name]; null for a feature.
  final int? minimum;

  /// Whether this is a limit rather than a feature.
  bool get isLimit => minimum != null;

  /// Why [device] does not meet this, or null when it does. A limit the
  /// device does not report is not met.
  String? refusalOn(PluginDevice device) {
    final least = minimum;
    if (least == null) {
      return device.features.contains(name)
          ? null
          : 'the device does not report $name';
    }
    final has = device.limits[name];
    if (has != null && has >= least) return null;
    return has == null
        ? 'the device reports no $name'
        : 'the device\'s $name is $has, fewer than $least';
  }

  @override
  bool operator ==(Object other) =>
      other is PluginRequirement &&
      other.name == name &&
      other.minimum == minimum;

  @override
  int get hashCode => Object.hash(name, minimum);

  /// As a manifest's `requires` writes it: `compute`,
  /// `maxColorAttachments>=4`.
  @override
  String toString() => minimum == null ? name : '$name>=$minimum';
}

/// What the host knows of the device the engine draws with, by the names a
/// [PluginRequirement] and a manifest's `nativeApis` use.
///
/// Handed to the `PluginManager` by whoever opened the device; a manager
/// without one checks no requirement and no native API.
final class PluginDevice {
  /// A device reporting [features] and [limits], over [nativeApi] when it
  /// says which.
  const PluginDevice({
    this.features = const <String>{},
    this.limits = const <String, int>{},
    this.nativeApi,
  });

  /// The features it reports, by `DeviceFeature.name`.
  final Set<String> features;

  /// Its limits, by the keys `DeviceLimits` writes.
  final Map<String, int> limits;

  /// The API under the backend, lower case — `vulkan`, `metal`, `dx12`,
  /// `gles` — when the backend says; null when it does not, which every
  /// plugin's `nativeApis` accepts.
  final String? nativeApi;
}

/// What a plugin says about itself before it is installed.
///
/// Read by the host before `install` runs: the version is checked, the
/// dependencies ordered, the backend matched, so a plugin that cannot run
/// is refused with a sentence instead of failing halfway through
/// registering.
///
/// **Grows by optional fields, and keeps what it does not know.** A
/// manifest read from a document — a data plugin's, a Wasm module's, a
/// catalogue's — may carry keys a later minor added; [extra] holds them as
/// they were and [toJson] writes them back, so a tool that reads and writes
/// a manifest does not strip what it did not understand.
final class PluginManifest {
  /// A manifest for the plugin [id] written against [apiVersion].
  ///
  /// Checks nothing here: a malformed id is refused when the plugin is
  /// installed ([idProblem]). Without [version] the plugin is
  /// [PluginVersion.none]; without [touches] it is held to every rule of
  /// [PluginTouches.simulation].
  ///
  /// [backends] are [BackendId]s (`{BackendId.webgpu}`). The parameter
  /// takes the `Set<String>` it took in 1.0.0-rc.1, so a manifest written
  /// then still compiles: a [BackendId] is a `String` at run time, and
  /// [runsOn] reads each entry through [BackendId.normalize].
  ///
  /// **`const` only without [permissions].** [PluginPermission] compares by
  /// name (a host may name its own), and a constant set cannot hold a value
  /// with an `==` of its own, so a manifest that lists permissions is built
  /// at run time: the plugin's `manifest` getter returns
  /// `PluginManifest(..., permissions: {PluginPermission.tools})` without
  /// `const`.
  const PluginManifest({
    required this.id,
    required this.apiVersion,
    this.version = PluginVersion.none,
    this.simulationVersion = 1,
    this.dependsOn = const <String>[],
    Set<String> backends = const <BackendId>{},
    this.touches = PluginTouches.simulation,
    this.permissions = const <PluginPermission>{},
    this.description,
    this.extra = const <String, Object?>{},
    this.optionalDependsOn = const <String>[],
    this.conflicts = const <String>[],
    this.requires = const <PluginRequirement>[],
    this.permissionReasons = const <String, String>{},
    this.nativeApis = const <String>{},
  }) : backends = backends as Set<BackendId>;

  /// Reads a manifest, or throws a [PluginFormatException] saying why not. Keys
  /// it does not know go to [extra], except the [reservedKeys], which it
  /// refuses; so does a key [manifestKeysSince] gives a later [apiVersion]
  /// than the manifest's.
  factory PluginManifest.fromJson(Map<String, Object?> json) =>
      PluginManifest._read(json, manifestKeysSince);

  /// [fromJson] with [since] in place of [manifestKeysSince].
  factory PluginManifest._read(
    Map<String, Object?> json,
    Map<String, PluginApiVersion> since,
  ) {
    final declared = json['apiVersion'];
    // A key a later minor gives meaning to is read only from a manifest
    // written against that minor or later; an older one keeps it in
    // `extra`, unread, with whatever it meant to its author.
    final later = declared is String
        ? laterManifestKeys(json, declared, since)
        : const <String>{};
    final read = <String, Object?>{
      for (final entry in json.entries)
        if (!later.contains(entry.key)) entry.key: entry.value,
    };
    List<String> names(String key) => switch (read[key]) {
      null => const <String>[],
      final List<Object?> list when list.every((e) => e is String) =>
        List<String>.unmodifiable(list.cast<String>()),
      _ => throw PluginFormatException('"$key" is not a list of names', json),
    };
    final id = read['id'];
    if (id is! String) {
      throw PluginFormatException('the manifest names no plugin id', json);
    }
    final version = read['apiVersion'];
    if (version is! String) {
      throw PluginFormatException(
        'the manifest of "$id" names no plugin API version',
        json,
      );
    }
    for (final key in reservedKeys) {
      if (read.containsKey(key)) {
        throw PluginFormatException(
          'the manifest of "$id" carries "$key", a key a later version of '
          'the plugin API gives a meaning to; this one refuses it rather '
          'than keep it unread',
          json,
        );
      }
    }
    final touches = read['touches'];
    final description = read['description'];
    final own = read['version'];
    final simulation = read['simulationVersion'] ?? 1;
    if (own != null && own is! String) {
      throw PluginFormatException(
        'the manifest of "$id" gives its version as $own, not as text',
        json,
      );
    }
    if (simulation is! int || simulation < 0) {
      throw PluginFormatException(
        'the manifest of "$id" names simulation version $simulation',
        json,
      );
    }
    final permissions = names('permissions');
    final reasons = switch (read['permissionReasons']) {
      null => const <String, String>{},
      final Map<Object?, Object?> map
          when map.entries.every((e) => e.key is String && e.value is String) =>
        Map<String, String>.unmodifiable(map.cast<String, String>()),
      _ => throw PluginFormatException(
        'the manifest of "$id" gives "permissionReasons" as something other '
        'than a permission\'s name to a sentence',
        json,
      ),
    };
    for (final permission in reasons.keys) {
      if (!permissions.contains(permission)) {
        throw PluginFormatException(
          'the manifest of "$id" gives a reason under "permissionReasons" for '
          '$permission, which its "permissions" do not ask for',
          json,
        );
      }
    }
    final requiresText = names('requires');
    final List<PluginRequirement> requires;
    try {
      requires = List<PluginRequirement>.unmodifiable(<PluginRequirement>[
        for (final text in requiresText) PluginRequirement.parse(text),
      ]);
    } on PluginFormatException catch (refused, stack) {
      Error.throwWithStackTrace(
        PluginFormatException(
          'the manifest of "$id" has under "requires" ${refused.message}',
          json,
        ),
        stack,
      );
    }
    final manifest = PluginManifest(
      id: id,
      apiVersion: PluginApiVersion.parse(version),
      version: own is String ? PluginVersion.parse(own) : PluginVersion.none,
      simulationVersion: simulation,
      // A dependency on an engine plugin by its id from before 1.0 is on
      // the plugin of that id now.
      dependsOn: List<String>.unmodifiable(<String>[
        for (final entry in names('dependsOn')) liftPluginDependency(entry),
      ]),
      // As a person writes them: `WebGL2`, `webgl2` and `webgl` are one.
      backends: <BackendId>{
        for (final name in names('backends')) BackendId.normalize(name),
      },
      touches: touches is String
          ? PluginTouches.named(touches)
          : PluginTouches.simulation,
      permissions: <PluginPermission>{
        for (final name in permissions) PluginPermission(name),
      },
      description: description is String ? description : null,
      extra: Map<String, Object?>.unmodifiable(<String, Object?>{
        for (final entry in json.entries)
          if (!_known.contains(entry.key) || later.contains(entry.key))
            entry.key: entry.value,
      }),
      optionalDependsOn: List<String>.unmodifiable(<String>[
        for (final entry in names('optionalDependsOn'))
          liftPluginDependency(entry),
      ]),
      conflicts: names('conflicts'),
      requires: requires,
      permissionReasons: reasons,
      nativeApis: Set<String>.unmodifiable(<String>{
        for (final name in names('nativeApis')) name.toLowerCase(),
      }),
    );
    // Read now, so a range that is not one is refused with the manifest.
    manifest
      ..dependencies
      ..optionalDependencies
      ..conflictingPlugins;
    return manifest;
  }

  /// The plugin's name, unique among the plugins of one engine: lower case
  /// letters, digits, `_` and `.`, starting with a letter. No `-`: the part
  /// before the first dot is a package name, and the id is spelled into
  /// shader identifiers and asset schemes, where `acme-ink` is no name and
  /// would meet `acme_ink`.
  ///
  /// Up to its first dot, also the [namespace] everything it registers is
  /// filed under, its MCP tools and editor pieces included, so it should be
  /// the package's name or start with it.
  final String id;

  /// The plugin API this plugin was written against. See [PluginApiVersion].
  final PluginApiVersion apiVersion;

  /// This plugin's own release, which another plugin's [dependsOn] range is
  /// held to. [PluginVersion.none] for a plugin that names none, which only
  /// a dependency accepting any version installs beside.
  final PluginVersion version;

  /// The number of this plugin's simulation, by `SimulationVersion`'s
  /// promise: bumped by a minor release that changes what a step computes,
  /// never by a patch. Read only for a plugin that [touches] the simulation;
  /// a run and a network hello carry it under the plugin's id.
  final int simulationVersion;

  /// The plugins that must be installed, and enabled, before this one, each
  /// as `'id'` or `'id <range>'` — `'heat'`, `'heat ^1.2.0'`,
  /// `'heat >=1.0.0 <3.0.0'` (see [PluginDependency]). A dependency is
  /// installed first, so what it registers is there when this plugin's
  /// `install` runs, and one whose [version] is outside the range is
  /// refused with both numbers named.
  final List<String> dependsOn;

  /// The graphics backends this plugin runs on, by [BackendId] —
  /// `BackendId.webgpu`, `BackendId.cpu`, any of `BackendId.values` or an
  /// outside backend's own id — or empty for all of them. A plugin that does
  /// not run on the engine's backend is installed switched off, with the
  /// reason in its status.
  ///
  /// **[BackendId]s, since 1.0.0-rc.2**, where they were strings compared
  /// as written: the manifest's `backends` key is read through
  /// [BackendId.normalize], so `WebGL2`, `webgl2` and `webgl` are one
  /// backend, the one whose device answers `webgl`.
  final Set<BackendId> backends;

  /// Whether it changes the simulation or only the view. Simulation by
  /// default, because that is the safe answer to get wrong: a view plugin
  /// mislabelled as simulation costs a line in a replay file, the other way
  /// round costs a replay that does not hold.
  final PluginTouches touches;

  /// What it reaches for beyond the engine's API. See [PluginPermission].
  final Set<PluginPermission> permissions;

  /// One sentence for a plugin list.
  final String? description;

  /// Keys this build does not know, kept as they were read.
  final Map<String, Object?> extra;

  /// The plugins this one works with when they are there, written as
  /// [dependsOn] writes them (`'heat'`, `'heat ^1.2.0'`).
  ///
  /// **Installed first when present, and nothing when absent.** One that is
  /// among the plugins is installed before this one, and held to its range
  /// as a dependency is (the set is refused with both numbers named); one
  /// that is missing, or switched off, leaves this plugin installed, and
  /// switching it off later strands nothing. Whether it is on is the
  /// plugin's to ask, through what that plugin registers. Since
  /// 1.0.0-rc.3, where 1.0.0-rc.2 refused the key.
  final List<String> optionalDependsOn;

  /// The plugins this one cannot run beside, as `'id'` or `'id <range>'`.
  ///
  /// **The plugin that names the conflict is the one refused.** Installed
  /// together, it is left switched off with `PluginStatus.refusedBy`
  /// `conflicts` and a reason naming the other plugin, whichever came first
  /// in the list, and the other installs; switching it on while the other
  /// is on, or the other on while it is, throws naming the key. A version
  /// outside the range is no conflict. Since 1.0.0-rc.3.
  final List<String> conflicts;

  /// What the plugin needs of the device beyond [backends]: a feature or a
  /// limit (see [PluginRequirement]). A plugin whose requirement the
  /// host's device does not meet is installed switched off, the
  /// requirement named. Since 1.0.0-rc.3.
  final List<PluginRequirement> requires;

  /// Why the plugin asks for each of its [permissions], by the permission's
  /// name: one sentence a person installing it reads beside the name ("to
  /// fetch the palette of the day"). A reason for a permission the plugin
  /// does not ask for is refused by [fromJson]. Since 1.0.0-rc.3.
  final Map<String, String> permissionReasons;

  /// The APIs under the backend this plugin runs on, lower case — `vulkan`,
  /// `metal`, `dx12`, `gles` — or empty for any of them.
  ///
  /// **Beside [backends], not new backend names.** `wgpu` is one backend
  /// over three native APIs, and a plugin that reaches past it (a Vulkan
  /// extension, a Metal capture) names the API here while [backends] keeps
  /// saying `wgpu`. Checked against `PluginDevice.nativeApi` when the host
  /// knows it; a device that does not say runs every plugin. Since
  /// 1.0.0-rc.3.
  final Set<String> nativeApis;

  static final RegExp _idPattern = RegExp(r'^[a-z][a-z0-9_.]*$');

  /// The namespaces of the engine's own plugins: every package this
  /// repository publishes on pub.dev, today or under the name it had at
  /// 0.8 (`pointer_lock` is `flutter3d_pointer_lock` now). pub.dev gives a
  /// package name to one publisher, so nobody else can ship a plugin under
  /// one of these.
  ///
  /// **Only names that were published.** The `flutter3d_addon_*` packages
  /// of 0.8 never were, and `flutter3d_demo_content` never will be, so
  /// anybody could publish one; none of them is here. The plugins the
  /// add-ons had are named after the packages that ship them now.
  ///
  /// Held to the repository's published packages and the 0.8.5 release's
  /// by a test, so a package added to the engine is added here, and a minor
  /// that adds one only adds to the list.
  static const Set<String> engineNamespaces = <String>{
    'flame_flutter3d',
    'flame_flutter3d_audio',
    'flame_multiplayer',
    'flame_multiplayer_dashwire',
    'flutter3d',
    'flutter3d_app',
    'flutter3d_audio',
    'flutter3d_audio_core',
    'flutter3d_build',
    'flutter3d_build_hooks',
    'flutter3d_camera',
    'flutter3d_conformance',
    'flutter3d_conformance_render',
    'flutter3d_core',
    'flutter3d_cpu',
    'flutter3d_editor_core',
    'flutter3d_editor_mcp',
    'flutter3d_editor_play',
    'flutter3d_editor_widgets',
    'flutter3d_education',
    'flutter3d_education_lti',
    'flutter3d_effects',
    'flutter3d_elements',
    'flutter3d_fields',
    'flutter3d_foundation',
    'flutter3d_game',
    'flutter3d_game_kit',
    'flutter3d_game_physics',
    'flutter3d_game_platformer',
    'flutter3d_game_racing',
    'flutter3d_game_shooter',
    'flutter3d_game_strategy',
    'flutter3d_game_ui',
    'flutter3d_hardware',
    'flutter3d_hub',
    'flutter3d_impeller',
    'flutter3d_lab',
    'flutter3d_level_scene',
    'flutter3d_lints',
    'flutter3d_lti',
    'flutter3d_matter',
    'flutter3d_mcp',
    'flutter3d_mcp_kit',
    'flutter3d_mesh',
    'flutter3d_model_core',
    'flutter3d_model_mcp',
    'flutter3d_net',
    'flutter3d_net_webrtc',
    'flutter3d_openxr',
    'flutter3d_particles',
    'flutter3d_physics',
    'flutter3d_physics_native',
    'flutter3d_physics_rapier',
    'flutter3d_plugin_api',
    'flutter3d_plugin_runtime',
    'flutter3d_pointer_lock',
    'flutter3d_post',
    'flutter3d_samples',
    'flutter3d_shaders',
    'flutter3d_sim',
    'flutter3d_sim_mcp',
    'flutter3d_stereo',
    'flutter3d_testing',
    'flutter3d_viewer_kit',
    'flutter3d_voxel',
    'flutter3d_webgl',
    'flutter3d_webgpu',
    'flutter3d_wgpu',
    'flutter3d_window',
    'pad_input',
    'pointer_lock',
  };

  /// The first segments the engine names its own areas by, which no plugin
  /// from outside may take as its [namespace]: the areas of its MCP tools
  /// (`light.add`), of its VM extensions (`ext.flutter3d.render.capture`)
  /// and of its events (`physics.contact`), and the areas a later minor is
  /// expected to bring.
  ///
  /// **Why a plugin may not be called `light`.** Its MCP tools are offered
  /// as `<namespace>.<name>` beside the server's own, and its VM extensions
  /// sit at `ext.flutter3d.<id>.<verb>` beside the engine's, so a plugin
  /// named after an area the engine adds in a minor would lose its tools to
  /// the server's, or stop the application at start with an extension
  /// registered twice. Refusing the name at install, before 1.0.0, is what
  /// lets a minor add to an area without breaking a plugin. Held to the
  /// `.mcp` and `.vm` snapshots and the engine's event names by a test;
  /// [reservedNamespace] is refused separately, for names as well.
  ///
  /// **Frozen at 1.0.0.** An area added here later would refuse a plugin
  /// already installed under that name, which is a break, so a test holds
  /// the set to the list 1.0.0 shipped. An area a 1.x minor brings goes
  /// under [reservedNamespace] (`f3d.<area>.<tool>` for an MCP tool,
  /// `f3d.<area>.<name>` for an event, `ext.flutter3d.f3d.<area>.` for a VM
  /// extension), or under a name with an upper-case letter, which no plugin
  /// id can have (`docs/CONTRACTS.md`, "Namespaces").
  static const Set<String> reservedAreas = <String>{
    // The MCP servers' areas.
    'animationGraph', 'asset', 'behavior', 'brush', 'capture', 'clip',
    'command', 'cutscene', 'experiment', 'game', 'history', 'image', 'joint',
    'key', 'kit', 'level', 'light', 'lod', 'material', 'mesh', 'modifier',
    'object', 'paint', 'play', 'plugin', 'prefab', 'project', 'render',
    'retopology', 'rig', 'run', 'scene', 'sculpt', 'selection', 'shapeDriver',
    'shapeKey', 'simulation', 'skeleton', 'skin', 'state', 'texture',
    'textureGraph', 'track', 'type', 'uv', 'view',
    // The VM extensions' areas.
    'assets', 'cvar', 'timeline', 'version',
    // The events' areas.
    'actor', 'animation', 'elements', 'origin', 'physics', 'platformer',
    'racing', 'sequence', 'shooter', 'strategy', 'wasm',
    // Areas the engine has as packages and may give tools or events.
    'audio', 'camera', 'editor', 'effects', 'fields', 'hub',
    'input', 'matter', 'net', 'particles', 'post', 'sim', 'voxel', 'xr',
  };

  /// The engine's own namespace: `f3d.`, which no plugin from outside the
  /// engine may register a name in.
  static const String reservedNamespace = 'f3d';

  /// Keys a later minor of the plugin API is expected to give a meaning to,
  /// which [fromJson] refuses rather than keeping in [extra].
  ///
  /// **Why refuse what is only kept elsewhere.** A key kept in [extra] by a
  /// 1.0 reader and given a meaning by 1.x would change what an installed
  /// plugin does the day the engine is upgraded: a `conflicts` list that
  /// meant nothing would start switching plugins off. Refusing it keeps the
  /// meaning for the version that brings it, which takes the key out of
  /// this set as it starts reading it.
  ///
  /// **Empty since 1.0.0-rc.3**, which reads the four keys 1.0.0-rc.2
  /// reserved: [optionalDependsOn], [conflicts], [requires] and
  /// [permissionReasons].
  static const Set<String> reservedKeys = <String>{};

  /// Each manifest key a minor after 1.0 gives a meaning to, with the plugin
  /// API version that reads it: [fromJson] reads such a key only from a
  /// manifest whose [apiVersion] is that version or later, and keeps it in
  /// [extra], unread, in an older one.
  ///
  /// **The rule that lets the manifest grow in a minor.** A 1.0 manifest
  /// that carried a key with a meaning of its own (an outside tool's note,
  /// say) keeps that meaning when 1.N starts reading the same key, and a
  /// manifest 1.0 accepted is never refused for it. A key outside tools add
  /// is namespaced, `<package>.<key>`; `doctor` notes a bare one, which a
  /// later minor may come to read.
  ///
  /// **Empty in 1.0**: every key [fromJson] reads is a 1.0 key.
  static const Map<String, PluginApiVersion> manifestKeysSince =
      <String, PluginApiVersion>{};

  static const Set<String> _known = <String>{
    'id',
    'apiVersion',
    'version',
    'simulationVersion',
    'dependsOn',
    'backends',
    'touches',
    'permissions',
    'description',
    'optionalDependsOn',
    'conflicts',
    'requires',
    'permissionReasons',
    'nativeApis',
  };

  /// [dependsOn], read. Throws a [PluginFormatException] for an entry whose
  /// range is not one.
  List<PluginDependency> get dependencies => <PluginDependency>[
    for (final entry in dependsOn) PluginDependency.parse(entry),
  ];

  /// The ids [dependsOn] names, without their ranges.
  List<String> get dependencyIds => <String>[
    for (final dependency in dependencies) dependency.id,
  ];

  /// [optionalDependsOn], read. Throws a [PluginFormatException] for an
  /// entry whose range is not one.
  List<PluginDependency> get optionalDependencies => <PluginDependency>[
    for (final entry in optionalDependsOn) PluginDependency.parse(entry),
  ];

  /// The ids [optionalDependsOn] names, without their ranges.
  List<String> get optionalDependencyIds => <String>[
    for (final dependency in optionalDependencies) dependency.id,
  ];

  /// [conflicts], read: each a plugin id and the versions of it this plugin
  /// cannot run beside. Throws a [PluginFormatException] for an entry whose
  /// range is not one.
  List<PluginDependency> get conflictingPlugins => <PluginDependency>[
    for (final entry in conflicts) PluginDependency.parse(entry),
  ];

  /// Whether [conflicts] names [other] at its version.
  bool conflictsWith(PluginManifest other) => conflictingPlugins.any(
    (PluginDependency c) =>
        c.id == other.id && c.refusalOf(other.version) == null,
  );

  /// Why this plugin cannot run on [device] — a sentence naming `requires`
  /// or `nativeApis` and what is missing — or null when it can, or when
  /// [device] is null.
  String? deviceRefusal(PluginDevice? device) {
    if (device == null) return null;
    final unmet = <String>[
      for (final requirement in requires) ?requirement.refusalOn(device),
    ];
    if (unmet.isNotEmpty) {
      return 'its manifest\'s "requires" names '
          '${requires.join(', ')}, and ${unmet.join('; ')}';
    }
    if (!runsOnNativeApi(device.nativeApi)) {
      return 'its manifest\'s "nativeApis" names ${nativeApis.join(', ')}, '
          'and the device draws through ${device.nativeApi}';
    }
    return null;
  }

  /// Whether this plugin runs over the native API [api]; null asks about no
  /// API in particular, which every plugin answers yes to. Compared in
  /// lower case.
  bool runsOnNativeApi(String? api) =>
      api == null ||
      nativeApis.isEmpty ||
      nativeApis.any(
        (String named) => named.toLowerCase() == api.toLowerCase(),
      );

  /// What the manifest declares, one line a key, as `doctor` and
  /// `plugin.report` show it: the backends, the native APIs, the device's
  /// requirements, the dependencies, optional ones and conflicts, and each
  /// permission with its reason. A key at its default says so in words
  /// ("every backend"), so the lines read the same for every plugin.
  List<String> get summary => <String>[
    'backends: ${backends.isEmpty ? 'every backend' : backends.join(', ')}',
    if (nativeApis.isNotEmpty) 'native APIs: ${nativeApis.join(', ')}',
    if (requires.isNotEmpty) 'requires: ${requires.join(', ')}',
    if (dependsOn.isNotEmpty) 'depends on: ${dependsOn.join(', ')}',
    if (optionalDependsOn.isNotEmpty)
      'works with, when present: ${optionalDependsOn.join(', ')}',
    if (conflicts.isNotEmpty) 'conflicts with: ${conflicts.join(', ')}',
    if (permissions.isEmpty)
      'permissions: none'
    else
      'permissions: ${<String>[for (final p in permissions) switch (permissionReasons[p.name]) {
          final String reason => '${p.name} ($reason)',
          null => '${p.name} (no reason given)',
        }].join(', ')}',
  ];

  /// Whether this plugin runs on [backend]; null asks about no backend in
  /// particular, which every plugin answers yes to.
  ///
  /// Both sides are compared normalised ([BackendId.normalize]), so a
  /// manifest made in code with `BackendId('WebGL2')` runs on `webgl` too.
  bool runsOn(BackendId? backend) {
    if (backend == null || backends.isEmpty) return true;
    final id = BackendId.normalize(backend);
    return backends.any((BackendId named) => BackendId.normalize(named) == id);
  }

  /// Why [id] is not a usable name, or null when it is: an id that is not
  /// lower case letters, digits, `_` and `.`, one with `__` in it, or, when
  /// the plugin is not the engine's own, whose [namespace] is the engine's
  /// [reservedNamespace] or one of its [reservedAreas], or the namespace of
  /// a 0.8 add-on whose plugins' ids readers lift to the engine's.
  ///
  /// **`__` is the dot of a shader's name.** A lighting model `acme.Ink` is
  /// compiled as the stage `acme__Ink`, and an id with `__` in it could
  /// spell another plugin's stage (`acme__ink` + `Glow` is `acme` +
  /// `ink__Glow`).
  String? get idProblem {
    if (!_idPattern.hasMatch(id)) {
      return 'a plugin id is lower case letters, digits, "_" and ".", '
          'starting with a letter, its namespace a package name; "$id" is '
          'not one';
    }
    if (id.contains('__')) {
      return 'a plugin id has no "__", which is how a shader spells the dot '
          'of a name in the plugin\'s namespace; "$id" has one';
    }
    if (isEngine) return null;
    if (namespace == reservedNamespace) {
      return 'plugin "$id" takes the namespace "$reservedNamespace", the '
          'engine\'s own, where the areas a later minor brings go; a plugin '
          'names itself after its package';
    }
    if (reservedAreas.contains(namespace)) {
      return 'plugin "$id" takes the namespace "$namespace", which names one '
          'of the engine\'s own areas (its MCP tools, VM extensions and '
          'events start with it); a plugin names itself after its package';
    }
    if (retiredPluginNamespaces.contains(namespace)) {
      return 'plugin "$id" takes the namespace "$namespace", which the '
          'engine\'s own plugins were named by before 1.0, and a recorded run '
          'that names them is read as naming the engine\'s; a plugin names '
          'itself after its package';
    }
    return null;
  }

  /// The namespace every name this plugin registers starts with, a dot after
  /// it: its [id] up to the first dot — the package that ships it, so the
  /// effects of one package (`acme_frost.frost`, `acme_frost.haze`) share
  /// `acme_frost.`.
  ///
  /// **What keeps a name of a plugin's from meeting one of the engine's, or
  /// another plugin's** (D23): a render step, a node, an anchor, a settings
  /// slot, a resource it makes, a light type, a format — each is
  /// `<namespace>.<name>`, so a name the engine adds in a minor (which never
  /// carries a plugin's namespace) cannot be one a plugin already took. `f3d`
  /// is the engine's own and no plugin from outside it may use it. Names are
  /// compared case-sensitively everywhere.
  String get namespace {
    final dot = id.indexOf('.');
    return dot < 0 ? id : id.substring(0, dot);
  }

  /// Whether this plugin ships with the engine — its [namespace] is one of
  /// [engineNamespaces] — and so registers the engine's own names, which
  /// carry no plugin's namespace. Every engine plugin is named after the
  /// package that ships it, as every other plugin is.
  ///
  /// Decided by the lists, never by a prefix: pub.dev reserves no
  /// `flutter3d_` prefix, so a package published as `flutter3d_frost` by
  /// somebody else is a plugin from outside and is held to its namespace.
  bool get isEngine => engineNamespaces.contains(namespace);

  /// Why this plugin may not register [name] as [what] — a sentence naming
  /// both — or null when it may: [name] is `<namespace>.<something>`, or the
  /// plugin is one of the engine's own ([isEngine]).
  String? nameProblem(String name, {required String what}) {
    if (isEngine) return null;
    if (namespace == reservedNamespace) {
      return 'plugin "$id" registered $what "$name": the namespace '
          '"$reservedNamespace" is the engine\'s own, and a plugin from outside '
          'it names itself after its package';
    }
    final prefix = '$namespace.';
    if (name.startsWith(prefix) && name.length > prefix.length) return null;
    return 'plugin "$id" registered $what "$name": every name a plugin '
        'registers is in its namespace, "$prefix<name>", so a name the engine '
        'or another plugin adds later cannot be one it already took';
  }

  /// [name] as this plugin publishes it: `<namespace>.<name>` for a bare
  /// name, [name] itself when it is already in the namespace. What the
  /// editor's pieces and panels and a plugin's MCP tools are filed under,
  /// so the editor half of a package (`acme_boats.editor`) and its runtime
  /// half (`acme_boats`) publish into one namespace, as their quantities,
  /// fields and render steps already are.
  ///
  /// Throws an [ArgumentError] for an empty name, and a [PluginException]
  /// naming both for a name outside the namespace ([nameProblem]).
  String qualify(String name, {required String what}) {
    if (name.isEmpty) throw ArgumentError.value(name, what, 'needs a name');
    final whole = name.contains('.') ? name : '$namespace.$name';
    if (nameProblem(whole, what: what) case final problem?) {
      throw PluginException(problem);
    }
    return whole;
  }

  /// The manifest as a document writes it, with [extra] first and its own
  /// keys over them. A field at its default is left out; [fromJson] reads it
  /// back.
  Map<String, Object?> toJson() => <String, Object?>{
    ...extra,
    'id': id,
    'apiVersion': apiVersion.toString(),
    if (version != PluginVersion.none) 'version': version.toString(),
    if (simulationVersion != 1) 'simulationVersion': simulationVersion,
    if (dependsOn.isNotEmpty) 'dependsOn': dependsOn,
    if (backends.isNotEmpty) 'backends': backends.toList(),
    'touches': touches.name,
    if (permissions.isNotEmpty)
      'permissions': <String>[for (final p in permissions) p.name],
    if (description != null) 'description': description,
    if (optionalDependsOn.isNotEmpty) 'optionalDependsOn': optionalDependsOn,
    if (conflicts.isNotEmpty) 'conflicts': conflicts,
    if (requires.isNotEmpty)
      'requires': <String>[for (final r in requires) '$r'],
    if (permissionReasons.isNotEmpty) 'permissionReasons': permissionReasons,
    if (nativeApis.isNotEmpty) 'nativeApis': nativeApis.toList(),
  };

  @override
  String toString() => version == PluginVersion.none
      ? '$id (plugin API $apiVersion)'
      : '$id $version (plugin API $apiVersion)';
}

/// One plugin: a manifest, and what it registers when installed.
///
/// **The one unit everything outside the kernel is written as.** Effects,
/// elements, genres, formats, tools: each is a class like this, found by
/// discovery or handed to the engine in a list, and installed through the
/// same [PluginHost] the engine's own pieces use.
///
/// ```dart
/// final class TrailsPlugin extends Flutter3dPlugin {
///   @override
///   PluginManifest get manifest => const PluginManifest(
///     id: 'trails',
///     apiVersion: PluginApiVersion(1, 0),
///     touches: PluginTouches.view,
///   );
///
///   @override
///   void install(PluginHost host) {
///     host.events.onFrame<Landed>('trails.dust', (landed) => _puff(landed));
///   }
/// }
/// ```
///
/// **Everything [install] registers is withdrawn when the plugin is switched
/// off.** Each registry returns a `Registration`, and the host keeps them
/// for the plugin: disabling cancels them all, newest first, and enabling
/// runs [install] again. [uninstall] is for whatever the plugin holds that
/// is not a registration — a file it opened, a cache it filled.
///
/// `base`, so a member added in a later minor of the API arrives with a
/// default and every plugin keeps compiling: a plugin `extends` this and
/// is itself `final` or `base`.
abstract base class Flutter3dPlugin {
  /// For a plugin class, which supplies [manifest] and [install].
  const Flutter3dPlugin();

  /// What the plugin is and needs, read before it is installed: its id, the
  /// API it was written against, its dependencies and what it touches.
  PluginManifest get manifest;

  /// Registers this plugin's phases, systems, subscriptions and the rest.
  ///
  /// Called at a step boundary — once at start, and again each time the
  /// plugin is switched back on — never in the middle of a step.
  ///
  /// **Synchronous, and so is every registration it makes**: each returns
  /// its `Registration` at once. What has to load first — a kernel placed
  /// on a device, a pipeline — loads behind the registration, and the frame
  /// skips it as `PassSkip.pending` until it is there. What the plugin has
  /// to load itself goes in [ready].
  void install(PluginHost host);

  /// Loads what the plugin needs before it is whole — a shader library its
  /// lighting model draws with, a table its system reads — after [install]
  /// has registered everything, and completes when it has. Completes at
  /// once unless overridden.
  ///
  /// **Awaited by whoever wants the plugin whole, never by a frame or a
  /// step.** The engine calls it after each [install] and keeps going: what
  /// the plugin registered already stands, and a registration that waits
  /// on the load is pending meanwhile. `PluginManager.whenReady` completes
  /// once every installed plugin's [ready] has. One that throws switches
  /// the plugin off at the next step boundary, with its dependents, and
  /// the error as `PluginStatus.reason`.
  ///
  /// Registrations made from here, after an `await`, are the plugin's like
  /// those [install] made, and are withdrawn with them; one made after the
  /// plugin was switched off is withdrawn at once.
  Future<void> ready(PluginHost host) async {}

  /// Releases what [install] took that is not a registration. The
  /// registrations themselves are cancelled by the host after this returns.
  void uninstall(PluginHost host) {}

  @override
  String toString() => manifest.id;
}

/// [PluginManifest.fromJson] reading [json] with [since] in place of
/// `PluginManifest.manifestKeysSince`: how the package's tests prove the
/// gate before the engine's table has an entry. Not exported.
PluginManifest readPluginManifestWith(
  Map<String, Object?> json,
  Map<String, PluginApiVersion> since,
) => PluginManifest._read(json, since);
