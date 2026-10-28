// Writes `api/expression_language.vocabulary`, the expression language's
// words one a line with the version each arrived in; `--check` only says
// whether the committed file is current.
//
//     dart run tool/expression_vocabulary.dart [--check]
//
// The language is embedded in f3d.rule, physical laws, data plugins and
// experiments, and a builtin added under the current version reached a 1.0
// reader as an unknown name. The structure rule `a language's vocabulary
// grows only with its version` holds this file to the base recorded at the
// tag, and `test/expression_vocabulary_test.dart` holds it to the language.
import 'dart:io';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show ExpressionBuiltin, ExpressionType, expressionLanguageVersion;

/// Where the file lives, from the package's directory.
const String expressionVocabularyPath = 'api/expression_language.vocabulary';

/// The first lines of every language's vocabulary file.
const String vocabularyHeader =
    '# A language\'s vocabulary, one fact a line, each ending in the version\n'
    '# it arrived in; "<language> version <N>" is the newest this build\n'
    '# reads. Generated; a line new since the base recorded at the tag\n'
    '# carries a version above the base\'s newest (the rule `a language\'s\n'
    '# vocabulary grows only with its version`).';

/// The expression language's vocabulary: each builtin with its arity and
/// version, and each type a source can write, which arrived with the
/// language.
String expressionVocabularySnapshot() {
  final lines = <String>[
    'expression version $expressionLanguageVersion',
    for (final builtin in ExpressionBuiltin.values)
      'expression builtin ${builtin.name} ${builtin.arity} ${builtin.since}',
    for (final type in ExpressionType.values) 'expression type ${type.name} 1',
  ]..sort();
  return '$vocabularyHeader\n${lines.join('\n')}\n';
}

void main(List<String> args) {
  final file = File(expressionVocabularyPath);
  final text = expressionVocabularySnapshot();
  if (args.contains('--check')) {
    if (!file.existsSync() || file.readAsStringSync() != text) {
      stderr.writeln(
        '${file.path} is not what the language says; run '
        'dart run tool/expression_vocabulary.dart',
      );
      exit(1);
    }
    return;
  }
  file.writeAsStringSync(text);
  stdout.writeln('wrote ${file.path}');
}
