/// `ap-04`: the default directory convention, and the optional manifest
/// that overrides it per file.
///
/// **Without a manifest, everything under `assets_src/` maps to
/// `flutter3d_generated/` with the same relative path** (extension
/// swapped to `.f3d`) — no configuration is the whole point, and an empty
/// `assets_src/` (or none at all) plans nothing rather than erroring.
///
/// **With `flutter3d_assets.yaml`**, a list of rules, each a glob and the
/// options it overrides — texture family, mips, how an OBJ without normals
/// gets them, or a flat exclusion. The last matching rule wins, so a broad
/// rule near the top and a narrower exception below it behave the way a
/// `.gitignore` override would.
///
/// **`classes:` beside `rules:`** (`N7`) writes one `.f3d` per device class
/// instead of one per source — `chair.phone.f3d`, `chair.web.f3d`,
/// `chair.desktop.f3d` — each cut to its class's `DeviceClassBudget`. A
/// manifest without it builds what it always built.
///
/// **Materials (`*.f3dmat`, P8) are matched by the same rules**, and only
/// `glob` and `exclude` mean anything to them. A material has no textures to
/// compress and no levels of detail, so `exclude: true` is the one thing a
/// rule can say about one. `AssetLayout.materialPlan` reads it.
///
/// **`"**/*.obj"` matches a root-level `a.obj` too.** That is
/// `package:glob`'s rule since 2.2.0, where `**` at the start of a pattern
/// may match no directory at all; before it, the same pattern skipped every
/// source sitting directly under `assets_src/`, and a manifest for a project
/// with no subdirectories excluded nothing. A test holds the current rule,
/// so a later `glob` that changes it again fails there first.
///
/// **`format: 1` names the manifest's version**, the YAML spelling of the
/// envelope every flutter3d document carries. A manifest without it is
/// version 1, which is every manifest written before the key existed; a
/// newer one is refused with the version that reads it, rather than read
/// with keys this build would misunderstand.
///
/// **`format: 2` lets a rule carry a plugin's settings**, keys spelt
/// `<pluginId>.<setting>` (`acme_boats.hullDetail: high`), which the build
/// keeps for that plugin's importer and reads none of. Under format 1 such
/// a key is refused with the version that reads it, so a build that cannot
/// read it says to update rather than "unknown key". One whose plugin is
/// not installed is a warning in the build's log.
library;

import 'dart:io';

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_mcp/kit.dart'
    show ImportSettingsLookup, ImportSettingsQuery;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show Flutter3dFormatException, FormatSpec;
import 'package:flutter3d_shaders/flutter3d_shaders.dart' show ShaderStageNeed;
import 'package:glob/glob.dart';
import 'package:yaml/yaml.dart';

import 'chunk_generate.dart';
import 'convert.dart';
import 'device_classes.dart';
import 'layout.dart';

/// Thrown by [AssetBuildManifest.parse] — always names the line the problem is
/// on, because a manifest's own author is the one who reads this, not a
/// user of the finished game.
final class ManifestFormatException extends Flutter3dFormatException {
  /// The problem [message], found on the manifest's [line].
  const ManifestFormatException(this.message, this.line);

  @override
  final String message;

  /// 1-indexed, the way an editor's own gutter counts.
  final int line;

  @override
  String toString() => 'flutter3d_assets.yaml:$line: $message';
}

/// What one glob in the manifest overrides for the files it matches.
final class AssetRule {
  /// The rule for files [glob] matches; every override left out keeps what
  /// the build does without a rule.
  AssetRule({
    required this.glob,
    this.textures,
    this.mips,
    this.objNormals,
    this.lods,
    this.impostor = false,
    this.chunks,
    this.exclude = false,
    this.settings = const <String, Object?>{},
  });

  /// The rule's `glob:`, matched against a path relative to `assets_src/`;
  /// the last rule whose glob matches is the one that applies.
  final Glob glob;

  /// The rule's `textures:`, the compression family of a matched model's
  /// images; null when the rule does not say. The asset build applies it
  /// over its own family since 1.0.0-rc.3; `auto` is the build's own.
  final TextureFamily? textures;

  /// The rule's `mips:`, whether compressed images keep mip chains; null
  /// when the rule does not say. The asset build does not apply it yet.
  final bool? mips;

  /// The rule's `objNormals:`, how an OBJ without normals gets them; null
  /// when the rule does not say. The asset build does not apply it yet.
  final ObjNormals? objNormals;

  /// `C5`: the triangle ratios of the levels of detail a matched model gains
  /// — `lods: [0.5, 0.25, 0.1]`, the manifest's spelling of `convert
  /// --lods`. Null leaves the model's own levels, if it has any, alone.
  final List<double>? lods;

  /// `C4`: whether a matched model's chains end in a baked impostor —
  /// `impostor: true`, the manifest's spelling of `convert --impostor`.
  final bool impostor;

  /// `C9`: the triangle count above which a matched model's static meshes are
  /// split into clusters — `chunks: true` for the default, `chunks: 200000`
  /// for another, the manifest's spelling of `convert --chunks`. Null splits
  /// nothing.
  final int? chunks;

  /// The rule's `exclude: true`: a matched model or material is not
  /// converted at all.
  final bool exclude;

  /// The rule's plugin settings, `<pluginId>.<setting>` keys with their
  /// values as YAML gave them (maps, lists, text, numbers, booleans): what
  /// a plugin's importer reads for a matched file, so a plugin's import
  /// settings need no new manifest format. The build reads none of them.
  final Map<String, Object?> settings;

  /// [settings] that [plugin] claims, by setting name without the id:
  /// `acme.detail` is `detail` to `acme`.
  Map<String, Object?> settingsOf(String plugin) => <String, Object?>{
    for (final MapEntry(:key, :value) in settings.entries)
      if (key.startsWith('$plugin.')) key.substring(plugin.length + 1): value,
  };
}

/// The keys the manifest reads, at the top, under a class and in a rule.
///
/// **A key added to any of the three moves [AssetBuildManifest.formatVersion]
/// with it.** A released build refuses a key it does not know and says
/// "update flutter3d_build" only for a newer `format:`, so a new key within
/// a format gives a team on two releases the wrong sentence. A structure
/// rule compares these sets and the version with the last release's.
const Set<String> _topLevelKeys = <String>{
  'format',
  'rules',
  'classes',
  'shaders',
};

/// What a project's `shaders:` says about the engine's stages it carries
/// (D15): the needs beyond the base it declares, or every stage.
///
/// ```yaml
/// shaders: [toon, pbrLayered]   # the engine's needs, or a plugin's by id
/// shaders: full                 # every stage, as the editor carries
/// ```
final class ShaderSelection {
  /// The selection of [needs], or of every stage when [full].
  const ShaderSelection({this.needs = const <String>[], this.full = false});

  /// Nothing declared: the base, and what materials and plugins bring.
  static const ShaderSelection none = ShaderSelection();

  /// The needs named, by `ShaderStageNeed.name`.
  final List<String> needs;

  /// Every stage, whatever is declared — `--full-shaders`.
  final bool full;
}

const Set<String> _classKeys = <String>{
  'lods',
  'impostor',
  'impostorCell',
  'maxTextureSide',
  'lightDifference',
};
const Set<String> _ruleKeys = <String>{
  'glob',
  'textures',
  'mips',
  'objNormals',
  'lods',
  'impostor',
  'chunks',
  'exclude',
};

/// The family of rule keys a plugin reads, beside [_ruleKeys]: a plugin's
/// id, a dot, and the setting's name. Counted with the sets above.
const String _ruleKeyPattern = '<pluginId>.<setting>';

/// [_ruleKeyPattern] as the reader matches it: a package name, then an
/// setting name.
final RegExp _pluginSettingKey = RegExp(
  r'^([a-z][a-z0-9_]*)\.([A-Za-z][A-Za-z0-9_]*)$',
);

/// The format that first reads [_ruleKeyPattern].
const int _pluginSettingsSince = 2;

/// A parsed `flutter3d_assets.yaml`, or the empty manifest a project without
/// one gets — the same object either way, so nothing downstream branches on
/// whether a file existed.
final class AssetBuildManifest {
  /// The manifest of [rules], [classes] and [shaders]; all empty by
  /// default, which is [empty].
  const AssetBuildManifest({
    this.rules = const <AssetRule>[],
    this.classes = const <DeviceClassBudget>[],
    this.shaders = ShaderSelection.none,
  });

  /// [yamlText] read as a manifest; an empty document, or one with no
  /// `rules:`, `classes:` or `shaders:`, is [empty].
  ///
  /// Throws a [ManifestFormatException] naming the line of a YAML error, a
  /// top level that is not a mapping, an unknown key, a `format:` that is
  /// not a whole number or is newer than [formatVersion], or a rule, class
  /// or shader need that does not read.
  factory AssetBuildManifest.parse(String yamlText) {
    final YamlNode document;
    try {
      document = loadYamlNode(yamlText);
    } on YamlException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        ManifestFormatException(
          error.message,
          (error.span?.start.line ?? 0) + 1,
        ),
        stackTrace,
      );
    }

    if (document is YamlScalar && document.value == null) return empty;
    if (document is! YamlMap) {
      throw ManifestFormatException(
        'expected a mapping at the top level',
        document.span.start.line + 1,
      );
    }

    for (final key in document.nodes.keys) {
      final name = _textOf(key as YamlNode, 'a top-level key');
      if (!_topLevelKeys.contains(name)) {
        throw ManifestFormatException(
          'unknown key "$name" — the ones this reads are '
          '${_topLevelKeys.join(', ')}',
          key.span.start.line + 1,
        );
      }
    }

    final formatNode = document.nodes['format'];
    final format = switch (formatNode?.value) {
      final int said => said,
      _ => 1,
    };
    if (formatNode != null) {
      final said = formatNode is YamlScalar ? formatNode.value : null;
      if (said is! int || said < 1) {
        throw ManifestFormatException(
          '"format" must be a whole number, the manifest\'s version',
          formatNode.span.start.line + 1,
        );
      }
      if (said > formatVersion) {
        throw ManifestFormatException(
          'format $said is newer than this build reads ($formatVersion): '
          'update flutter3d_build to read it',
          formatNode.span.start.line + 1,
        );
      }
    }

    final rulesNode = document.nodes['rules'];
    if (rulesNode != null && rulesNode is! YamlList) {
      throw ManifestFormatException(
        '"rules" must be a list',
        rulesNode.span.start.line + 1,
      );
    }
    final classesNode = document.nodes['classes'];
    final shadersNode = document.nodes['shaders'];
    if (rulesNode == null && classesNode == null && shadersNode == null) {
      return empty;
    }

    return AssetBuildManifest(
      rules: <AssetRule>[
        if (rulesNode is YamlList)
          for (final ruleNode in rulesNode.nodes) _parseRule(ruleNode, format),
      ],
      classes: classesNode == null
          ? const <DeviceClassBudget>[]
          : _parseClasses(classesNode),
      shaders: shadersNode == null
          ? ShaderSelection.none
          : _parseShaders(shadersNode),
    );
  }

  /// The manifest of a project without one: no rules, one `.f3d` per
  /// source, and only the stages materials and plugins bring.
  static const AssetBuildManifest empty = AssetBuildManifest();

  /// The manifest's version, read from `format:`; absent is 1. Version 2
  /// reads a plugin's `<pluginId>.<setting>` keys in a rule.
  static const int formatVersion = 2;

  /// `flutter3d_assets.yaml` among the engine's formats.
  static const FormatSpec spec = FormatSpec(
    id: 'f3d.assets',
    version: formatVersion,
    suffixes: <String>['flutter3d_assets.yaml'],
    fixture: 'test/fixtures/v<N>/flutter3d_assets.yaml',
  );

  /// The `rules:`, in file order; for a file, the last that matches wins.
  final List<AssetRule> rules;

  /// `N7`: the device classes a model is written for, one `.f3d` each —
  /// `classes: [phone, web, desktop]` for the presets, or a mapping from a
  /// class to the numbers it changes (`phone: {maxTextureSide: 512}`).
  /// Empty, the default, writes the single `.f3d` a project always had.
  final List<DeviceClassBudget> classes;

  /// D15: which of the engine's shader stages the project's bundle carries
  /// beyond the base — `shaders: [toon]`, or `shaders: full`.
  final ShaderSelection shaders;

  /// Reads a project's manifest if it has one, or [empty] if it does not —
  /// the "no configuration" half of `ap-04`'s own acceptance.
  static AssetBuildManifest readFrom(Directory projectRoot) {
    final file = File('${projectRoot.path}/flutter3d_assets.yaml');
    if (!file.existsSync()) return empty;
    return AssetBuildManifest.parse(file.readAsStringSync());
  }

  /// `shaders:` as the word `full` or a list of needs: the engine's by name,
  /// a plugin's by its id-prefixed name.
  static ShaderSelection _parseShaders(YamlNode node) {
    if (node is YamlScalar && node.value == 'full') {
      return const ShaderSelection(full: true);
    }
    if (node is! YamlList) {
      throw ManifestFormatException(
        '"shaders" is a list of needs, such as [toon, pbrLayered], or the '
        'word full',
        node.span.start.line + 1,
      );
    }
    return ShaderSelection(
      needs: <String>[
        for (final entry in node.nodes)
          switch (_textOf(entry, 'a shader need')) {
            final name
                when name.contains('.') ||
                    ShaderStageNeed.engine.any((need) => need.name == name) =>
              name,
            final name => throw ManifestFormatException(
              '"$name" is not a shader need: the engine\'s are '
              '${ShaderStageNeed.engine.map((n) => n.name).join(', ')}, and '
              'a plugin\'s is named after its id (acme.glow)',
              entry.span.start.line + 1,
            ),
          },
      ],
    );
  }

  /// `classes:` as a list of class names (their presets) or a mapping from
  /// a class name to the budget numbers it changes.
  static List<DeviceClassBudget> _parseClasses(YamlNode node) {
    DeviceClass classOf(YamlNode name) {
      final text = _textOf(name, 'a device class');
      return DeviceClass.tryParse(text) ??
          (throw ManifestFormatException(
            'unknown device class "$text" — expected one of '
            '${DeviceClass.values.join(', ')}',
            name.span.start.line + 1,
          ));
    }

    final budgets = switch (node) {
      final YamlList list => <DeviceClassBudget>[
        for (final entry in list.nodes)
          DeviceClassBudget.presetFor(classOf(entry)),
      ],
      final YamlMap map => <DeviceClassBudget>[
        for (final entry in map.nodes.entries)
          _parseBudget(
            DeviceClassBudget.presetFor(classOf(entry.key as YamlNode)),
            entry.value,
          ),
      ],
      _ => throw ManifestFormatException(
        '"classes" must be a list of classes or a mapping of them',
        node.span.start.line + 1,
      ),
    };
    final seen = <DeviceClass>{};
    for (final budget in budgets) {
      if (!seen.add(budget.deviceClass)) {
        throw ManifestFormatException(
          'device class "${budget.deviceClass}" is named twice',
          node.span.start.line + 1,
        );
      }
    }
    return budgets;
  }

  /// [preset] with the numbers [node] names replaced; an empty or null value
  /// keeps the preset whole.
  static DeviceClassBudget _parseBudget(
    DeviceClassBudget preset,
    YamlNode node,
  ) {
    if (node is YamlScalar && node.value == null) return preset;
    if (node is! YamlMap) {
      throw ManifestFormatException(
        'a device class takes a mapping of the numbers it changes',
        node.span.start.line + 1,
      );
    }
    for (final key in node.nodes.keys) {
      final name = _textOf(key as YamlNode, 'a device class key');
      if (!_classKeys.contains(name)) {
        throw ManifestFormatException(
          'unknown key "$name" in a device class — expected one of '
          '${_classKeys.join(', ')}',
          key.span.start.line + 1,
        );
      }
    }
    int? positive(String key) => switch (node.nodes[key]) {
      null => null,
      final YamlNode value => switch (value.value) {
        final int n when n > 0 => n,
        _ => throw ManifestFormatException(
          '$key must be a whole number above zero',
          value.span.start.line + 1,
        ),
      },
    };
    final lightDifference = switch (node.nodes['lightDifference']) {
      null => null,
      final YamlNode value => switch (value.value) {
        final num n when n >= 0 && n < 1 => n.toDouble(),
        _ => throw ManifestFormatException(
          'lightDifference must be a number from 0 up to 1',
          value.span.start.line + 1,
        ),
      },
    };
    return preset.copyWith(
      lods: switch (node.nodes['lods']) {
        null => null,
        final YamlNode value => _lodsOf(value),
      },
      impostor: switch (node.nodes['impostor']) {
        null => null,
        final YamlNode value => _boolOf(value, 'impostor'),
      },
      impostorCell: positive('impostorCell'),
      maxTextureSide: positive('maxTextureSide'),
      lightDifference: lightDifference,
    );
  }

  static AssetRule _parseRule(YamlNode node, int format) {
    if (node is! YamlMap) {
      throw ManifestFormatException(
        'each rule must be a mapping with at least "glob"',
        node.span.start.line + 1,
      );
    }

    Glob? glob;
    TextureFamily? textures;
    bool? mips;
    ObjNormals? objNormals;
    List<double>? lods;
    var impostor = false;
    int? chunks;
    var exclude = false;
    final settings = <String, Object?>{};

    for (final entry in node.nodes.entries) {
      final keyNode = entry.key as YamlNode;
      final key = _textOf(keyNode, 'a rule key');
      final valueNode = entry.value;
      if (!_ruleKeys.contains(key) && _pluginSettingKey.hasMatch(key)) {
        if (format < _pluginSettingsSince) {
          throw ManifestFormatException(
            '"$key" is a plugin\'s setting, read from format '
            '$_pluginSettingsSince: say `format: $_pluginSettingsSince` at the '
            'top, so a build that cannot read it says to update',
            keyNode.span.start.line + 1,
          );
        }
        settings[key] = _plainOf(valueNode);
        continue;
      }
      if (!_ruleKeys.contains(key)) {
        throw ManifestFormatException(
          'unknown key "$key" in a rule — expected one of '
          '${_ruleKeys.join(', ')}, or a plugin\'s $_ruleKeyPattern',
          keyNode.span.start.line + 1,
        );
      }
      switch (key) {
        case 'glob':
          final pattern = _textOf(valueNode, 'glob');
          try {
            glob = Glob(pattern);
          } on FormatException catch (error, stackTrace) {
            Error.throwWithStackTrace(
              ManifestFormatException(
                'bad glob "$pattern": ${error.message}',
                valueNode.span.start.line + 1,
              ),
              stackTrace,
            );
          }
        case 'textures':
          final text = _textOf(valueNode, 'textures');
          final family = TextureFamily.tryParse(text);
          if (family == null) {
            throw ManifestFormatException(
              'unknown texture family "$text" — expected one of '
              '${TextureFamily.values.join(', ')}',
              valueNode.span.start.line + 1,
            );
          }
          textures = family;
        case 'mips':
          mips = _boolOf(valueNode, 'mips');
        case 'objNormals':
          final text = _textOf(valueNode, 'objNormals');
          objNormals = ObjNormals.values
              .where((normals) => normals.name == text)
              .firstOrNull;
          if (objNormals == null) {
            throw ManifestFormatException(
              'unknown objNormals "$text" — expected one of '
              '${ObjNormals.values.map((n) => n.name).join(', ')}',
              valueNode.span.start.line + 1,
            );
          }
        case 'lods':
          lods = _lodsOf(valueNode);
        case 'impostor':
          impostor = _boolOf(valueNode, 'impostor');
        case 'chunks':
          chunks = switch (valueNode.value) {
            true => defaultChunkThreshold,
            false => null,
            final int threshold when threshold > 0 => threshold,
            _ => throw ManifestFormatException(
              'chunks must be true, false or a triangle count above zero',
              valueNode.span.start.line + 1,
            ),
          };
        case 'exclude':
          exclude = _boolOf(valueNode, 'exclude');
      }
    }

    if (glob == null) {
      throw ManifestFormatException(
        'a rule needs "glob"',
        node.span.start.line + 1,
      );
    }
    return AssetRule(
      glob: glob,
      textures: textures,
      mips: mips,
      objNormals: objNormals,
      lods: lods,
      impostor: impostor,
      chunks: chunks,
      exclude: exclude,
      settings: Map<String, Object?>.unmodifiable(settings),
    );
  }

  /// [node] as plain Dart: a mapping by text keys, a list, or its scalar.
  static Object? _plainOf(YamlNode node) => switch (node) {
    final YamlMap map => <String, Object?>{
      for (final MapEntry(:key, :value) in map.nodes.entries)
        '${(key as YamlNode).value}': _plainOf(value),
    },
    final YamlList list => <Object?>[for (final n in list.nodes) _plainOf(n)],
    _ => node.value,
  };

  /// A list of ratios, each strictly between zero and one — the same rule
  /// `convert --lods` holds, and refused on the line that broke it.
  static List<double> _lodsOf(YamlNode node) {
    if (node is! YamlList || node.nodes.isEmpty) {
      throw ManifestFormatException(
        'lods must be a list of ratios, e.g. [0.5, 0.25, 0.1]',
        node.span.start.line + 1,
      );
    }
    return <double>[
      for (final entry in node.nodes)
        switch (entry.value) {
          final num ratio when ratio > 0 && ratio < 1 => ratio.toDouble(),
          _ => throw ManifestFormatException(
            'a lods ratio must be a number strictly between 0 and 1',
            entry.span.start.line + 1,
          ),
        },
    ];
  }

  static String _textOf(YamlNode node, String what) {
    final value = node.value;
    if (value is String) return value;
    throw ManifestFormatException(
      '$what must be text',
      node.span.start.line + 1,
    );
  }

  static bool _boolOf(YamlNode node, String what) {
    final value = node.value;
    if (value is bool) return value;
    throw ManifestFormatException(
      '$what must be true or false',
      node.span.start.line + 1,
    );
  }

  /// A warning for each plugin setting in [rules] whose id is none of
  /// [plugins], the installed plugin packages: a misspelt id, or a plugin
  /// taken out, would otherwise be carried and read by nothing.
  List<String> unclaimedSettingWarnings(Set<String> plugins) => <String>[
    for (final rule in rules)
      for (final key in rule.settings.keys)
        if (key.substring(0, key.indexOf('.')) case final plugin
            when !plugins.contains(plugin))
          _unclaimed(key, rule, plugin),
  ];

  static String _unclaimed(String key, AssetRule rule, String plugin) =>
      'flutter3d_assets.yaml: "$key" in the rule for '
      '"${rule.glob.pattern}" is a setting of "$plugin", which no installed '
      'plugin package is';

  /// The rule that applies to [relativePath], or null when nothing does.
  ///
  /// **The last matching rule wins**, not the first: a broad rule near the
  /// top of the file and a narrower exception below it read the way a
  /// person writes them — general case first, its exceptions after.
  AssetRule? ruleFor(String relativePath) {
    AssetRule? matched;
    for (final rule in rules) {
      if (rule.glob.matches(relativePath)) matched = rule;
    }
    return matched;
  }

  /// What [plugin] is told about the source at [relativePath]: the
  /// `<plugin>.<setting>` keys of the rule [ruleFor] picks, by setting name
  /// without the id; empty when no rule matches or the rule says nothing to
  /// [plugin]. What a project's `BuildStep` that imports a kind of file
  /// reads, through `context.layout.manifest`, and what the editor's
  /// importers are handed as `ImportRequest.settings`.
  Map<String, Object?> settingsFor(String relativePath, String plugin) =>
      ruleFor(relativePath)?.settingsOf(plugin) ?? const <String, Object?>{};
}

/// The settings a plugin's importer is handed for a file, read from the
/// `flutter3d_assets.yaml` of [projectRoot]: what a project passes to the
/// editor's MCP server (`serveEditorMcp(importSettings: …)`), so an
/// importer run there reads the same rule a build would.
///
/// The returned lookup is asked with the file's path, absolute or relative
/// to [projectRoot], and the plugin's id (the namespace an importer is
/// published under, `acme_sample` of `acme_sample.embers`). A path under
/// the sources directory is matched as the build matches it, relative to
/// that directory; any other path relative to [projectRoot], and one
/// outside it by its name. The manifest is read on each call, so an edit
/// to it reaches the next import; a project without one says nothing.
ImportSettingsLookup manifestImportSettings(Directory projectRoot) {
  final root = projectRoot.absolute.path;
  return (ImportSettingsQuery query) {
    final ImportSettingsQuery(:path, :plugin) = query;
    final manifest = AssetBuildManifest.readFrom(Directory(root));
    final sources = AssetLayout(projectRoot: Directory(root)).sourcesDir.path;
    final absolute = File(path).isAbsolute ? path : '$root/$path';
    final relative = switch (absolute) {
      final p when p.startsWith('$sources/') => p.substring(sources.length + 1),
      final p when p.startsWith('$root/') => p.substring(root.length + 1),
      final p => p.split(RegExp(r'[\\/]')).last,
    };
    return manifest.settingsFor(relative, plugin);
  };
}
