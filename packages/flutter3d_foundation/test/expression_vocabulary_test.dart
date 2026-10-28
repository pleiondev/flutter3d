/// The expression language's vocabulary file is what the language reads.
///
///     dart test test/expression_vocabulary_test.dart
library;

import 'dart:io';

import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:test/test.dart';

import '../tool/expression_vocabulary.dart';

void main() {
  test('api/expression_language.vocabulary is what the language reads', () {
    // Mutation: add a builtin to `ExpressionBuiltin.values` without running
    // tool/expression_vocabulary.dart, and the file is stale.
    expect(
      File(expressionVocabularyPath).readAsStringSync(),
      expressionVocabularySnapshot(),
      reason: 'run dart run tool/expression_vocabulary.dart',
    );
  });

  test('every line ends in a version this build reads', () {
    final lines = expressionVocabularySnapshot()
        .split('\n')
        .where((String line) => line.isNotEmpty && !line.startsWith('#'));
    expect(lines, contains('expression builtin smoothstep 3 1'));
    expect(lines, contains('expression version $expressionLanguageVersion'));
    for (final line in lines) {
      expect(
        int.parse(line.split(' ').last),
        inInclusiveRange(1, expressionLanguageVersion),
        reason: line,
      );
    }
  });

  test('a builtin says the version it arrived in, one by default', () {
    // Mutation: drop `since`, and a 1.x builtin has nowhere to say it is
    // newer than a 1.0 reader.
    expect(
      ExpressionBuiltin.values.map((ExpressionBuiltin b) => b.since).toSet(),
      <int>{1},
    );
    final later = ExpressionBuiltin(
      'later',
      arity: 1,
      apply: (List<List<double>> arguments) => arguments.first,
      dimension: (_) => null,
      units: 'takes nothing',
      since: 2,
    );
    expect(later.since, 2);
  });
}
