/// `flutter3d_lints/lib/src/migration/table.g.dart`, written from the
/// migration tables: the entries the analyzer plugin and `dart run
/// flutter3d_lints:migrate` check a resolved project against — `rewrite`,
/// `implementsToWith`, `subclassModifier`, `regroup`, `enumToClass`,
/// `recordToClass`, `nullToThrow`, `argument`, `subscription`, `internal`
/// and `manual` —
/// the `rename`s of a class, for the creation `dart fix` cannot reach
/// (`const Old()`), and the `parameters` entries whose positional arguments
/// became named.
///
/// The plugin cannot read this package's YAML (it does not depend on it, and
/// the analysis server runs it apart from any project), so the table is
/// compiled into it as constants. [lintsRules] is the same table as data,
/// which the batch migrator also takes as JSON (`--rules`), so a test can
/// run a table of its own through it.
library;

import 'table.dart';

/// Which uses a manual entry is about, when the entry does not say:
/// a new case of a sealed type or a new enum value breaks `switch`es; a
/// change only an implementer feels breaks the `implements` clauses; the
/// rest breaks every use.
({String match, String? switchOver}) inferMatch(MigrationEntry e) {
  final explicit = e.fields['match'] as String?;
  final over = RegExp(
    r'^`(\w+)` has (?:a new case|new values|a new value)',
  ).firstMatch(e.text)?.group(1);
  if (explicit != null) return (match: explicit, switchOver: over);
  if (over != null) return (match: 'switches', switchOver: over);
  if (RegExp(
    r'Only (code that implements|a backend of your own|an encoder of your own)',
  ).hasMatch(e.text)) {
    return (match: 'subtypes', switchOver: null);
  }
  return (match: 'uses', switchOver: null);
}

/// The first sentence of [text]: what a diagnostic says.
String firstSentence(String text) {
  final flat = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  var inCode = false;
  for (var i = 0; i < flat.length - 1; i++) {
    if (flat[i] == '`') inCode = !inCode;
    if (!inCode && flat[i] == '.' && flat[i + 1] == ' ') {
      return flat.substring(0, i + 1);
    }
  }
  return flat;
}

/// The kinds the plugin carries, each as its `MigrationKind`.
const Set<String> lintsKinds = <String>{
  'rewrite',
  'implementsToWith',
  'subclassModifier',
  'regroup',
  'enumToClass',
  'recordToClass',
  'nullToThrow',
  'argument',
  'internal',
  'manual',
  'rename',
  'parameters',
  'hookContext',
  'moved',
  'subscription',
};

/// A `parameters` entry's positional arguments that became named, by their
/// old index: what the scan names where a call still passes them by place.
Map<String, String> toNamedOf(MigrationEntry e) => <String, String>{
  for (final c in e.changes)
    if ((c['toNamed'], c['index']) case (final String name, final int index))
      '$index': name,
};

/// A `parameters` entry's named parameters that were renamed, old name to
/// new: what the scan renames where `dart fix` did not reach the call.
Map<String, String> renamedParametersOf(MigrationEntry e) => <String, String>{
  for (final c in e.changes)
    if ((c['rename'], c['to']) case (final String from, final String to))
      from: to
    // A removed one maps to nothing: a named argument for it is dropped.
    else if (c['remove'] case final String gone)
      gone: '',
};

/// A `parameters` entry's required named parameters added with the value
/// old calls get, each as `+name` to the value's text: what the scan
/// writes where a call lacks it, since `dart fix` does not add one to a
/// call of a named constructor (`NativeLiquidHeat.water()`).
Map<String, String> addedArgumentsOf(MigrationEntry e) => <String, String>{
  for (final c in e.changes)
    if ((c['add'], c['value']) case (
      final String name,
      final Object value,
    ) when c['named'] == true && c['required'] == true)
      '+$name': '$value',
};

/// Whether [e] is one the plugin's table carries: a `rename` only when it
/// renames a class, which is all the scan does with one, and a `parameters`
/// entry only for its positional arguments that became named, which
/// `dart fix` does not reach (it offers no data-driven fix for an extra
/// positional argument), its renamed ones and its required ones added.
bool _carried(MigrationEntry e) =>
    lintsKinds.contains(e.kind) &&
    (e.kind != 'rename' ||
        (!e.symbol.contains(':') &&
            RegExp(r'^[A-Z]').hasMatch(e.topName) &&
            (e.member == null
                ? RegExp(r'^[A-Z]\w*$').hasMatch(e.to ?? '')
                : renamedMember(e) != null))) &&
    (e.kind != 'parameters' ||
        toNamedOf(e).isNotEmpty ||
        renamedParametersOf(e).isNotEmpty ||
        addedArgumentsOf(e).isNotEmpty) &&
    (e.kind != 'moved' || (e.member == null && !e.symbol.contains(':')));

/// A member `rename`'s new name, where it stays on its class (`to: name`
/// or `to: Type.name` of its own type); null for one that moved to another
/// type, which a rename of the name alone does not carry.
String? renamedMember(MigrationEntry e) {
  final to = e.to;
  if (e.member == null || to == null || e.member!.contains('.')) return null;
  final parts = to.split('.');
  return switch (parts) {
    [final name] when RegExp(r'^[a-z_$][\w$]*$').hasMatch(name) => name,
    [final type, final name] when type == e.topName => name,
    _ => null,
  };
}

/// The anchor of [package]'s one line of `internal` names in the guide.
String internalAnchor(String package) => 'internal-$package';

String _flat(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// The member of a `parameters` entry's type the scan matches a call to:
/// null for the unnamed constructor, which the table writes `Type.Type`,
/// and the name alone of a named one, `Type.Type.name`.
String? _calledMember(MigrationEntry e) => switch (e.member) {
  final member? when member == e.topName => null,
  final member? when member.startsWith('${e.topName}.') => member.substring(
    e.topName.length + 1,
  ),
  final member => member,
};

/// What a call of a `parameters` entry is written as: `Type` for the
/// unnamed constructor, `Type.member` for the rest.
String _callable(MigrationEntry e) => switch (_calledMember(e)) {
  null => e.topName,
  final member => '${e.topName}.$member',
};

/// What a diagnostic for [e] says, from [table].
String _message(MigrationEntry e, MigrationTable table) {
  final callable = e.member ?? e.topName;
  return switch (e.kind) {
    'implementsToWith' =>
      '`${e.topName}` is a base mixin class in ${table.toName}: a class mixes it '
          'in with `with` and is `base`, `final` or `sealed` itself.',
    'subclassModifier' when e.to == 'base' && e.text.isEmpty =>
      '`${e.topName}` is a `base` class in ${table.toName}: a class below it is '
          '`base`, `final` or `sealed` itself, and extends it rather than '
          'implementing it.',
    'subclassModifier' when e.text.isEmpty =>
      '`${e.topName}` is a `final` class in ${table.toName}: code outside its '
          'package can no longer extend or implement it; hold one instead.',
    'rewrite' when e.text.isEmpty =>
      '`${e.symbol}` is deprecated in ${table.toName}; the fix asks the same '
          'receiver `${_flat(e.template!).replaceAll('{target}.', '').replaceAll('{target}', 'it').replaceAll('{0}', '…').replaceAll('{arguments}', '…').replaceAll('{typeArguments}', 'T')}` '
          'instead.',
    'internal' =>
      '`${e.symbol}` was ${e.package}\'s own and is not exported since '
          '${table.toName}.',
    'regroup' when e.text.isEmpty =>
      '`${e.arguments.join('`, `')}` of `$callable` moved into '
          '`${e.into}: ${e.options}(…)` in ${table.toName}.',
    'enumToClass' when e.text.isEmpty =>
      '`${e.topName}` is not an enum or a sealed type in ${table.toName}: a '
          '`switch` over it needs a case for the values added later.',
    'recordToClass' when e.text.isEmpty =>
      '`${e.topName}` is a class in ${table.toName}, not a record: '
          '${e.fieldMap.entries.map((MapEntry<String, String> f) => '`.${f.key}` is `.${f.value}`').join(', ')}.',
    'nullToThrow' when e.text.isEmpty =>
      '`$callable` throws `${e.exception}` in ${table.toName} where it returned '
          'null.',
    'argument' when e.text.isEmpty =>
      '${e.arguments.map((String a) => '`$a:`').join(', ')} of `${e.symbol}` '
          '${e.to == null ? 'takes a value of another type' : 'is `${e.to}:`'} '
          'in ${table.toName}.',
    'moved' =>
      '`${e.topName}` is ${e.name == null ? '' : '`${e.name}`, '}imported '
          'from `${e.to}` in ${table.toName}.',
    'rename' when e.member != null =>
      '`${e.symbol}` is `${e.topName}.${renamedMember(e)}` in ${table.toName}.',
    'rename' => '`${e.topName}` is `${e.to}` in ${table.toName}.',
    'parameters' when toNamedOf(e).isEmpty && renamedParametersOf(e).isEmpty =>
      '${addedArgumentsOf(e).keys.map((String a) => '`${a.substring(1)}:`').join(', ')} '
          'of `${_callable(e)}` ${addedArgumentsOf(e).length == 1 ? 'is' : 'are'} '
          'required in ${table.toName}.',
    'parameters' when toNamedOf(e).isEmpty =>
      '${renamedParametersOf(e).entries.map((MapEntry<String, String> r) => r.value.isEmpty ? '`${r.key}:` is gone' : '`${r.key}:` is `${r.value}:`').join(', ')} '
          'of `${_callable(e)}` in ${table.toName}.',
    'parameters' =>
      '${toNamedOf(e).values.map((String a) => '`$a:`').join(', ')} of '
          '`${_callable(e)}` ${toNamedOf(e).length == 1 ? 'is a named argument' : 'are named arguments'} '
          'in ${table.toName}, not a positional one.',
    'subscription' when e.text.isEmpty =>
      '`${e.symbol}` is the method `${e.to}` in ${table.toName}, which takes '
          'the handler and answers a `Registration`.',
    'hookContext' when e.text.isEmpty =>
      '`${e.symbol}` takes one `${e.fields['context']}` in ${table.toName}: an '
          'override reads its old parameters from it, and a call builds one.',
    _ => firstSentence(e.text),
  };
}

/// Every rule of the plugin's table, from [tables], as plain data: the
/// fields of a `MigrationRule`, without the ones at their default.
List<Map<String, Object?>> lintsRules(List<MigrationTable> tables) {
  // A class's name at the release migrated to, by its old one.
  final renamed = <String, String>{
    for (final table in tables)
      for (final e in table.entries)
        if (e.kind == 'rename' &&
            e.member == null &&
            !e.symbol.contains(':') &&
            RegExp(r'^[A-Z]\w*$').hasMatch(e.to ?? ''))
          e.topName: e.to!
        // A class moved to another library under a new name.
        else if (e.kind == 'moved' &&
            e.member == null &&
            !e.symbol.contains(':') &&
            e.name != null)
          e.topName: e.name!,
  };
  return <Map<String, Object?>>[
    for (final table in tables)
      for (final e in table.entries)
        if (_carried(e)) _rule(e, table, renamed),
  ];
}

/// The rules `flutter3d_lints:migrate` is handed for a project on
/// [release]: those of the tables of [chain] after it alone, or null where
/// that is the whole chain, which the migrator's own table holds already.
///
/// **Its own table is every table's.** A project on 1.0.0-rc.1 handed it
/// had the 0.8 rules run over code written against rc.1: an `await` put
/// before a call that was asynchronous already, a class renamed to the one
/// 0.8 code meant by its old name.
List<Map<String, Object?>>? lintsRulesAfter(
  String release,
  List<MigrationTable> chain,
) {
  final tables = MigrationTable.after(release, chain);
  return tables.length == chain.length ? null : lintsRules(tables);
}

Map<String, Object?> _rule(
  MigrationEntry e,
  MigrationTable table,
  Map<String, String> renamed,
) {
  final (:match, :switchOver) = e.kind == 'manual'
      ? inferMatch(e)
      : (match: 'uses', switchOver: e.kind == 'enumToClass' ? e.topName : null);
  final members = <String>[
    if (e.kind == 'regroup' || e.kind == 'argument')
      ...e.arguments
    else if (e.kind == 'parameters')
      ...toNamedOf(e).values
    else
      for (final m in (e.fields['members'] as List<Object?>?) ?? const []) '$m',
  ];
  final isLibrary = e.symbol.contains(':');
  return <String, Object?>{
    'id': e.id,
    'kind': e.kind,
    'package': e.package,
    // A record's class, and the class an argument is passed to, go by
    // their 1.0 names where those changed: the scan reads 1.0 code.
    'type': switch (e.kind) {
      'recordToClass' => e.to ?? e.topName,
      'argument' => (e.fields['on'] as String?) ?? e.topName,
      _ => e.topName,
    },
    'member': ?(e.kind == 'parameters' ? _calledMember(e) : e.member),
    if (e.template != null) 'template': _flat(e.template!),
    if (e.imports.isNotEmpty) 'imports': e.imports,
    if (e.kind == 'moved') 'imports': <String>[e.to!],
    if (e.kind == 'moved') 'to': ?e.name,
    'switchOver': ?switchOver,
    if (match != 'uses') 'match': match,
    if (members.isNotEmpty) 'members': members,
    'into': ?e.into,
    'options': ?(e.kind == 'hookContext'
        ? e.fields['context'] as String?
        : e.options),
    if (e.kind == 'recordToClass' || e.kind == 'hookContext')
      'fields': e.fieldMap,
    if (e.kind == 'parameters')
      'fields': <String, String>{
        ...toNamedOf(e),
        ...renamedParametersOf(e),
        ...addedArgumentsOf(e),
      },
    if (e.kind == 'argument' && e.reads.isNotEmpty) 'fields': e.reads,
    // An extension's member: matched on the type it extends, since once
    // its old name resolves to nothing only the receiver says whose it was.
    if (e.kind == 'rewrite' ||
        e.kind == 'manual' ||
        (e.kind == 'rename' && e.member != null))
      'receiver': ?(e.fields['on'] as String?),
    if (e.kind == 'rewrite' && e.fields['static'] == true) 'throughClass': true,
    if (e.kind == 'manual' && e.fields['async'] == true) 'awaits': true,
    if (e.kind != 'rename' || e.member != null)
      'renamedTo': ?renamed[e.topName],
    'exception': ?e.exception,
    if (e.kind == 'argument' ||
        e.kind == 'subscription' ||
        (e.kind == 'rename' && e.member == null))
      'to': ?e.to,
    if (e.kind == 'subclassModifier') 'to': _modifier(e),
    if (e.kind == 'rename' && e.member != null) 'to': ?renamedMember(e),
    if (e.types.isNotEmpty) 'types': e.types,
    if (e.kind == 'internal' && e.instead != null) 'instead': _flat(e.instead!),
    if (e.kind == 'internal' && isLibrary) 'library': true,
    'message': _message(e, table),
    'link': e.kind == 'internal'
        ? '${table.guide}#${internalAnchor(e.package)}'
        : table.linkFor(e),
  };
}

/// A `subclassModifier` entry's modifier: `base` or `final`, the two a
/// class outside code subclassed can take that close it to that code.
String _modifier(MigrationEntry e) => switch (e.to) {
  final String m when m == 'base' || m == 'final' => m,
  final other => throw StateError(
    '${e.id}: a subclassModifier is to `base` or `final`, not `$other`',
  ),
};

String _string(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

String _strings(List<String> list) =>
    '<String>[${list.map(_string).join(', ')}]';

/// The Dart source of the plugin's table, from [tables].
String generateLintsTable(
  List<MigrationTable> tables, {
  required String stamp,
}) {
  final out = StringBuffer()
    ..writeln(
      '// GENERATED by `dart run tool/generate_migrations.dart` in '
      'flutter3d_build, from',
    )
    ..writeln('// flutter3d_build/lib/migrations/*.yaml. Do not edit.')
    ..writeln('// table-stamp: $stamp')
    ..writeln()
    ..writeln("import 'migration_rule.dart';")
    ..writeln()
    ..writeln(
      '/// Every migration the plugin and the batch migrator check a '
      'resolved',
    )
    ..writeln('/// project against.')
    ..writeln('const List<MigrationRule> migrationRules = <MigrationRule>[');
  for (final rule in lintsRules(tables)) {
    out.writeln('  MigrationRule(');
    for (final MapEntry(:key, :value) in rule.entries) {
      final text = switch ((key, value)) {
        ('kind', final String kind) => 'MigrationKind.$kind',
        ('match', final String match) => 'MigrationMatch.$match',
        (_, final bool flag) => '$flag',
        (_, final String s) => _string(s),
        (_, final List<String> list) => _strings(list),
        (_, final Map<String, String> map) =>
          '<String, String>{${map.entries.map((MapEntry<String, String> f) => '${_string(f.key)}: ${_string(f.value)}').join(', ')}}',
        _ => throw StateError('$key: $value'),
      };
      out.writeln('    $key: $text,');
    }
    out.writeln('  ),');
  }
  out.writeln('];');
  return out.toString();
}
