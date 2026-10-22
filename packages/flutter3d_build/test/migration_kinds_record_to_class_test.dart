// The `recordToClass` kind: `.$1` and `.$2` of a record that became a class
// are the class's getters; a record built where the class is expected (a
// return, a closure's return, a variable, an argument, a list's element),
// with its fields, is a creation of it (a positional one by the names its
// `$1`, `$2` map to, and the class added to an import's `show` that leaves
// it out); a destructuring pattern (one over a conditional whose branch is
// the class too), and the project's own record type meeting the class (a
// parameter, a return type, a map's type argument, a list's element), are
// left to a person with a TODO.
import 'package:flutter3d_build/src/migrate/guide.dart';
import 'package:flutter3d_build/src/migrate/lints_table.dart';
import 'package:test/test.dart';

import 'migration_kinds_support.dart';

void main() {
  test('the plugin table and the guide carry it', () {
    final table = kindTable('recordToClass');
    final lints = generateLintsTable([table], stamp: 's');
    expect(lints, contains('kind: MigrationKind.recordToClass'));
    expect(lints, contains(r"fields: <String, String>{'\$1': 'start'"));
    expect(
      generateGuideTable([table]),
      contains(r'`Span` is a class: `.$1` is `.start`, `.$2` is `.end`'),
    );
  });

  test('positional fields become getters, a record where the class goes is '
      'a creation; destructuring gets a TODO', () async {
    final report = await migrateKindFixture('recordToClass');
    expect(appliedOf(report), <String>[
      'kinds-Span-class',
      'kinds-Span-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      // In a collection `for`, a collection `if` and a map's value.
      'kinds-Frame-class',
      'kinds-Frame-class',
      'kinds-Frame-class',
      // A method's record: the class it became, not the class it is on.
      'kinds-Ruler-measure-class',
      'kinds-Ruler-measure-class',
      // A positional record, made the class by name.
      'kinds-Spot-class',
      // Where the import shows other names only, shown there too.
      'kinds-Frame-class',
    ]);
    // Mutation: leave the project's own `(double, double)` meeting a `Spot`
    // unmarked, and three errors carry no word of what to write.
    expect(manualOf(report), <String>[
      'kinds-Span-class:13',
      'kinds-Spot-class:65',
      'kinds-Spot-class:67',
      'kinds-Spot-class:70',
      // Mutation: judge a pattern by its matched type alone, or leave a
      // list's elements unchecked, and the conditional that meets as
      // `Object` and the list typed by the record's shape carry no TODO.
      'kinds-Spot-class:75',
      'kinds-Spot-class:81',
    ]);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
