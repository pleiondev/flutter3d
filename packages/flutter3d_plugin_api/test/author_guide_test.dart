/// What the plugin author's guide promises and what an example shows are the
/// engine's own numbers.
///
///     dart test test/author_guide_test.dart
///
/// Two checks the guide's sentences could not make. Every version API.md
/// quotes beside the constant that holds it (`` `materialLanguageVersion`
/// (5) ``) is that constant's value, so the guide cannot go on saying 4
/// after the language moved to 5. And no example, template or code block a
/// plugin author copies writes `PluginApiVersion.current`, which CONTRACTS
/// forbids a plugin: `current` is whatever engine the plugin is built with,
/// so a plugin written that way claims every minor it never saw.
library;

import 'dart:io';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:test/test.dart';

/// The repository's root, from this package's directory.
final Directory _root = Directory('../..');

/// Every `.dart` file under [directory], skipping what a build left there.
Iterable<File> _dartFiles(Directory directory) sync* {
  if (!directory.existsSync()) return;
  for (final entity in directory.listSync(recursive: true)) {
    final path = entity.path;
    if (entity is File &&
        path.endsWith('.dart') &&
        !path.contains('/.dart_tool/') &&
        !path.contains('/build/')) {
      yield entity;
    }
  }
}

/// A version constant's name quoted in backticks and the number after it,
/// in brackets or not: `` `kernelLanguageVersion` 3 ``,
/// `` `PluginApiVersion.current` (1.0) ``.
final RegExp _quoted = RegExp(
  r'`(PluginApiVersion\.current|[a-z]\w*Version)`\s*\(?(\d+(?:\.\d+)?)\)?',
);

/// The value of every top-level or static `const int <name> = N;` in the
/// published packages' libraries, by name; a name declared twice with two
/// values is left out, since a quote of it cannot be checked.
Map<String, int> _intConstants() {
  final found = <String, Set<int>>{};
  final declaration = RegExp(r'\bconst\s+int\s+(\w+)\s*=\s*(\d+)\s*;');
  for (final package in Directory('${_root.path}/packages').listSync()) {
    if (package is! Directory) continue;
    for (final file in _dartFiles(Directory('${package.path}/lib'))) {
      for (final match in declaration.allMatches(file.readAsStringSync())) {
        found.putIfAbsent(match[1]!, () => <int>{}).add(int.parse(match[2]!));
      }
    }
  }
  return <String, int>{
    for (final MapEntry(:key, :value) in found.entries)
      if (value.length == 1) key: value.single,
  };
}

/// What API.md's [text] quotes against the constants it names, as one line
/// a mismatch, empty when every quote is right.
List<String> _misquoted(String text, Map<String, int> constants) {
  final current = PluginApiVersion.current;
  final values = <String, String>{
    for (final MapEntry(:key, :value) in constants.entries) key: '$value',
    'PluginApiVersion.current': '${current.major}.${current.minor}',
  };
  return <String>[
    for (final match in _quoted.allMatches(text))
      if (values[match[1]] case final String value when value != match[2])
        '`${match[1]}` is quoted as ${match[2]} and is $value',
  ];
}

/// The lines of [text]'s fenced code blocks.
Iterable<String> _codeLines(String text) sync* {
  var inside = false;
  for (final line in text.split('\n')) {
    if (line.trimLeft().startsWith('```')) {
      inside = !inside;
      continue;
    }
    if (inside) yield line;
  }
}

void main() {
  group('the versions API.md quotes', () {
    test('are the constants\' values', () {
      // Mutation: write `materialLanguageVersion` (4) in API.md, as the
      // guide said while the code read 5, and this names it.
      final text = File('API.md').readAsStringSync();
      expect(_misquoted(text, _intConstants()), isEmpty);
    });

    test('cover the languages and the API a plugin is written against', () {
      // The check is only as good as what it finds: the three numbers the
      // guide got wrong before are quoted where it can see them.
      final text = File('API.md').readAsStringSync();
      final names = <String>{
        for (final match in _quoted.allMatches(text)) match[1]!,
      };
      expect(
        names,
        containsAll(<String>[
          'materialLanguageVersion',
          'kernelLanguageVersion',
          'PluginApiVersion.current',
        ]),
      );
    });

    test('a wrong quote is named', () {
      final constants = <String, int>{'materialLanguageVersion': 5};
      expect(
        _misquoted('reads up to `materialLanguageVersion` (4).', constants),
        <String>['`materialLanguageVersion` is quoted as 4 and is 5'],
      );
      expect(
        _misquoted('`PluginApiVersion.current` (9.9) here', constants),
        hasLength(1),
      );
      expect(
        _misquoted('reads up to `materialLanguageVersion` (5).', constants),
        isEmpty,
      );
    });
  });

  group('PluginApiVersion.current', () {
    const current = 'PluginApiVersion.current';

    test('is in no example or plugin template', () {
      // Mutation: write `apiVersion: PluginApiVersion.current` in
      // flutter3d_game's example, as it once did, and this names the file.
      final examples = <Directory>[
        Directory('${_root.path}/examples'),
        for (final package in Directory('${_root.path}/packages').listSync())
          if (package is Directory) Directory('${package.path}/example'),
      ];
      final templates = <File>[
        for (final file in _dartFiles(
          Directory('${_root.path}/packages/flutter3d_build/lib/src'),
        ))
          if (file.path.contains('template')) file,
      ];
      final offenders = <String>[
        for (final directory in examples)
          for (final file in _dartFiles(directory))
            if (file.readAsStringSync().contains(current)) file.path,
        for (final file in templates)
          if (file.readAsStringSync().contains(current)) file.path,
      ];
      expect(offenders, isEmpty, reason: 'write PluginApiVersion(1, 0)');
    });

    test('is in no code block of a guide', () {
      // Mutation: copy `apiVersion: PluginApiVersion.current` into API.md's
      // first plugin, and this names the guide.
      final guides = <File>[
        for (final directory in <String>['packages', 'docs', 'examples'])
          for (final entity in Directory(
            '${_root.path}/$directory',
          ).listSync(recursive: true))
            if (entity is File &&
                entity.path.endsWith('.md') &&
                !entity.path.contains('/build/') &&
                !entity.path.contains('/.dart_tool/') &&
                !entity.path.endsWith('CHANGELOG.md'))
              entity,
      ];
      expect(guides, isNotEmpty);
      final offenders = <String>[
        for (final guide in guides)
          if (_codeLines(
            guide.readAsStringSync(),
          ).any((String line) => line.contains(current)))
            guide.path,
      ];
      expect(offenders, isEmpty, reason: 'write PluginApiVersion(1, 0)');
    });
  });
}
