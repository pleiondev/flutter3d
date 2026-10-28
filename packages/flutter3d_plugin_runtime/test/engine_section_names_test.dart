/// The engine's data-plugin sections keep the bare names of 1.0, and every
/// section the engine adds after it is `f3d.<name>`.
///
///     dart test test/engine_section_names_test.dart
library;

import 'dart:io';

import 'package:flutter3d_plugin_runtime/flutter3d_plugin_runtime.dart';
import 'package:test/test.dart';

/// Every `DataSection` an engine package declares in its `lib/`, by the
/// name it answers, read from source so a section in a package this one
/// does not depend on is found too.
Map<String, String> _engineSections() {
  final packages = Directory.current.parent;
  final found = <String, String>{};
  final declaration = RegExp(
    r"extends DataSection \{.*?String get name => '([^']+)'",
    dotAll: true,
  );
  for (final package in packages.listSync().whereType<Directory>()) {
    final lib = Directory('${package.path}/lib');
    if (!lib.existsSync()) continue;
    for (final file
        in lib
            .listSync(recursive: true)
            .whereType<File>()
            .where((File f) => f.path.endsWith('.dart'))) {
      for (final match in declaration.allMatches(file.readAsStringSync())) {
        found[match.group(1)!] = file.path.substring(packages.path.length + 1);
      }
    }
  }
  return found;
}

void main() {
  // Mutation: give a new engine section a bare name (`terrainLayers`), or
  // add one to `engineSectionNames`, and this names it.
  test('every engine section is one of the bare names of 1.0 or '
      'f3d.<name>', () {
    final sections = _engineSections();
    expect(sections, isNotEmpty);
    expect(<String, String>{
      for (final MapEntry(key: name, value: where) in sections.entries)
        if (!DataSections.engineSectionNames.contains(name) &&
            !name.startsWith(DataSections.enginePrefix))
          name: where,
    }, isEmpty);
    expect(DataSections.engineSectionNames, <String>{
      'entityKinds',
      'materials',
      'renderSteps',
      'bindings',
      'pipeline',
      'lightTypes',
      'lodTables',
      'effects',
      'physicalMaterials',
      'materialPairs',
      'editor',
    });
    expect(
      DataSections.engineSectionNames.difference(sections.keys.toSet()),
      isEmpty,
      reason: 'a frozen name no engine section answers',
    );
  });
}
