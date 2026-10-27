// The transformer `pubspec.yaml` names on the shipped bundle: Flutter runs
// `dart run flutter3d_impeller:shipped_bundle --input=… --output=…` in the
// application's directory while it copies the asset, and this writes the
// bundle as it is, or empty when the application's own selected bundle
// replaces it. `lib/src/shipped_bundle_selection.dart` says why.
import 'dart:io';

import 'package:flutter3d_impeller/src/shipped_bundle_selection.dart';

void main(List<String> arguments) {
  String? valueOf(String name) => switch (arguments
      .where((String argument) => argument.startsWith('--$name='))
      .map((String argument) => argument.substring(name.length + 3))) {
    final Iterable<String> values when values.isNotEmpty => values.last,
    _ => null,
  };

  final input = valueOf('input');
  final output = valueOf('output');
  if (input == null || output == null) {
    stderr.writeln(
      'usage: dart run flutter3d_impeller:shipped_bundle '
      '--input=<bundle> --output=<file>',
    );
    exitCode = 64;
    return;
  }
  selectShippedBundle(
    input: File(input),
    output: File(output),
    project: Directory.current,
  );
}
