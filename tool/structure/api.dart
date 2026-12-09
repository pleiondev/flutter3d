/// What a change to a package's public API means for its version number, read
/// from two `.api` snapshots — and the two other things about the API a rule
/// has to read from text: a CHANGELOG's "Breaking" label and a deprecation's
/// message.
///
/// **Plain Dart over text, on purpose.** The snapshots are written by
/// `tool/api` with the analyzer, which needs a resolved workspace; this file
/// needs nothing, so the structure scan can classify a change and check a
/// label before `pub get` has run, and `tool/api` imports it to print the
/// same verdict it holds a pull request to. One classifier, two callers.
///
/// The format it reads is the one `tool/api/lib/api_snapshot.dart` writes:
///
/// ```text
/// # comment lines
///
/// library package:pkg/pkg.dart
///
/// abstract interface class Device            <- a declaration, one block
///   void draw(int count, {int first = 0})    <- its members, indented
///
/// int clamp(int value)                       <- a one-line declaration
///
/// export package:other/other.dart (whole library)
///   Name                                     <- what that re-export admits
///   Other from third                         <- declared one package further
/// ```
library;

/// How far a change moves the version.
enum Bump {
  /// Nothing a caller can see.
  none,

  /// An addition: a minor release (any release, before 1.0).
  minor,

  /// A break: a major release (a minor one, before 1.0).
  major,
}

/// One classified difference between two snapshots.
final class ApiChange {
  const ApiChange(this.library, this.subject, this.what, this.bump);

  /// The library it is in, as `package:name/file.dart`.
  final String library;

  /// The top-level name it is about — what a CHANGELOG entry has to name.
  final String subject;

  /// One line, for a person.
  final String what;

  /// What it does to the version.
  final Bump bump;

  @override
  String toString() =>
      '${bump == Bump.major ? 'breaking' : 'addition'}  $subject: $what';
}

// ----------------------------------------------------------------- parsing

/// One block of a snapshot: a header line and its indented lines.
final class ApiBlock {
  const ApiBlock(this.header, this.members);
  final String header;
  final List<String> members;
}

/// One library of a snapshot.
final class ApiLibrary {
  ApiLibrary(this.uri);
  final String uri;

  /// Declarations of the package itself, by name.
  final Map<String, ApiBlock> declarations = <String, ApiBlock>{};

  /// Re-exports, by the URI they re-export.
  final Map<String, ApiBlock> exports = <String, ApiBlock>{};
}

/// A snapshot's libraries, by URI.
Map<String, ApiLibrary> parseApi(String text) {
  final libraries = <String, ApiLibrary>{};
  ApiLibrary? current;
  final lines = text
      .split('\n')
      .where((String l) => !l.startsWith('#'))
      .toList(growable: false);
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty || line.startsWith(' ')) continue;
    if (line.startsWith('library ')) {
      final uri = line.substring('library '.length).trim();
      current = libraries[uri] = ApiLibrary(uri);
      continue;
    }
    final members = <String>[
      for (var j = i + 1; j < lines.length && lines[j].startsWith('  '); j++)
        lines[j].substring(2),
    ];
    final block = ApiBlock(line, members);
    final into = current ??= libraries[''] = ApiLibrary('');
    if (line.startsWith('export ')) {
      into.exports[line.split(' ')[1]] = block;
    } else {
      into.declarations[declarationName(line)] = block;
    }
  }
  return libraries;
}

/// The annotations a snapshot line starts with, and the rest of it.
({List<String> annotations, String rest}) splitAnnotations(String line) {
  final annotations = <String>[];
  var rest = line.trimLeft();
  while (rest.startsWith('@')) {
    final name = RegExp(r'^@[\w$.]+').firstMatch(rest)!.group(0)!;
    var end = name.length;
    if (end < rest.length && rest[end] == '(') {
      end = _closing(rest, end) + 1;
    }
    annotations.add(rest.substring(0, end));
    rest = rest.substring(end).trimLeft();
  }
  return (annotations: annotations, rest: rest);
}

final List<RegExp> _typeNames = <RegExp>[
  RegExp(
    r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*class\s+([\w$]+)',
  ),
  RegExp(r'^(?:base\s+)?mixin\s+([\w$]+)'),
  RegExp(r'^enum\s+([\w$]+)'),
  RegExp(r'^extension\s+type\s+(?:const\s+)?([\w$]+)'),
  RegExp(r'^extension\s+([\w$]+)'),
  RegExp(r'^typedef\s+([\w$]+)\s*[<=]'),
];

/// The name a top-level declaration line declares.
String declarationName(String header) {
  final bare = splitAnnotations(header).rest;
  for (final pattern in _typeNames) {
    final match = pattern.firstMatch(bare);
    if (match != null) return match.group(1)!;
  }
  return memberName(bare);
}

/// The name a member line (or a function or variable) declares: `foo` for a
/// method, getter or field, `foo=` for a setter, `Type.named` for a
/// constructor and `operator ==` for an operator.
String memberName(String line) {
  final bare = _withoutAbstract(splitAnnotations(line).rest);
  final operator = RegExp(r'\boperator\s*([^\s(]+)\s*\(').firstMatch(bare);
  if (operator != null) return 'operator ${operator.group(1)}';
  var text = bare;
  final assign = _topLevelAssignment(text);
  if (assign >= 0) text = text.substring(0, assign).trimRight();
  if (text.endsWith(')')) {
    text = text.substring(0, _opening(text, text.length - 1)).trimRight();
    if (text.endsWith('>')) {
      text = text.substring(0, _opening(text, text.length - 1)).trimRight();
    }
    final name = RegExp(r'([\w$.]+)$').firstMatch(text)?.group(1) ?? text;
    return RegExp(r'(^|\s)set\s+[\w$]+$').hasMatch(text) ? '$name=' : name;
  }
  return RegExp(r'([\w$]+)$').firstMatch(text)?.group(1) ?? text;
}

// ---------------------------------------------------------- classifying

/// Every difference between [before] and [after], classified.
///
/// Changes that move nothing a caller can see — a reworded deprecation, a
/// reordering — are not listed. What counts as a break is written out where
/// each one is decided, because that list is the contract `CONTRIBUTING.md`
/// describes: it is meant to be read.
List<ApiChange> classifyApi(String before, String after) {
  final old = parseApi(before);
  final now = parseApi(after);
  final changes = <ApiChange>[];
  for (final uri in <String>{...old.keys, ...now.keys}.toList()..sort()) {
    final a = old[uri];
    final b = now[uri];
    if (a == null) {
      changes.add(ApiChange(uri, uri, 'a new library', Bump.minor));
      continue;
    }
    if (b == null) {
      changes.add(ApiChange(uri, uri, 'the library is gone', Bump.major));
      continue;
    }
    if (isOutsideSemver(uri)) {
      // Decision 2 of 2026-10-12: the engine's packages ask for each other
      // within one minor, so what these libraries change is a minor's.
      final inside = <ApiChange>[];
      _classifyLibrary(a, b, inside);
      changes.addAll(<ApiChange>[
        for (final c in inside)
          c.bump == Bump.major
              ? ApiChange(
                  c.library,
                  c.subject,
                  '${c.what} (a library outside semver: a minor)',
                  Bump.minor,
                )
              : c,
      ]);
      continue;
    }
    _classifyLibrary(a, b, changes);
  }
  return changes;
}

/// Whether the library [uri] is one of the engine's own, outside semver:
/// `package:<p>/internal.dart` or `package:<p>/builtin.dart`. The engine's
/// packages read them and ask for each other within one minor, so a change
/// here is a minor's (CONTRIBUTING, "The API is a snapshot").
bool isOutsideSemver(String uri) =>
    RegExp(r'^package:\w+/(internal|builtin)\.dart$').hasMatch(uri);

/// The largest bump among [changes].
Bump requiredBump(Iterable<ApiChange> changes) => changes.fold(
  Bump.none,
  (Bump most, ApiChange c) => c.bump.index > most.index ? c.bump : most,
);

/// [changes] as a person reads them, grouped by library.
String describeApiChanges(List<ApiChange> changes) {
  if (changes.isEmpty) return 'no change a caller can see';
  final out = StringBuffer();
  String? library;
  for (final change in changes) {
    if (change.library != library) {
      library = change.library;
      out.writeln('library $library');
    }
    out.writeln('  $change');
  }
  out.write(switch (requiredBump(changes)) {
    Bump.major =>
      'A major release (a minor one before 1.0), and a '
          '"**Breaking:**" entry in CHANGELOG.md naming each broken name.',
    Bump.minor => 'A minor release at least (any release before 1.0).',
    Bump.none => 'No version decision.',
  });
  return out.toString();
}

void _classifyLibrary(ApiLibrary a, ApiLibrary b, List<ApiChange> out) {
  void add(String subject, String what, Bump bump) =>
      out.add(ApiChange(b.uri, subject, what, bump));

  final sealed = <String>{
    for (final e in b.declarations.entries)
      if (_modifiers(splitAnnotations(e.value.header).rest).contains('sealed'))
        e.key,
  };

  for (final name in <String>{
    ...a.declarations.keys,
    ...b.declarations.keys,
  }.toList()..sort()) {
    final was = a.declarations[name];
    final now = b.declarations[name];
    if (was == null) {
      // A new subtype of a sealed type is a case every exhaustive `switch`
      // over it is now missing.
      final parents = _supertypes(splitAnnotations(now!.header).rest);
      final broken = parents.where(sealed.contains);
      if (broken.isNotEmpty) {
        add(
          name,
          'new subtype of sealed ${broken.first}: every exhaustive switch over '
          'it is missing a case',
          Bump.major,
        );
      } else {
        add(name, 'new', Bump.minor);
      }
      continue;
    }
    if (now == null) {
      add(name, 'gone', Bump.major);
      continue;
    }
    _classifyDeclaration(name, was, now, add);
  }

  for (final uri in <String>{
    ...a.exports.keys,
    ...b.exports.keys,
  }.toList()..sort()) {
    final was = a.exports[uri];
    final now = b.exports[uri];
    if (was == null) {
      add(uri, 'newly re-exported', Bump.minor);
      continue;
    }
    if (now == null) {
      add(uri, 'no longer re-exported', Bump.major);
      continue;
    }
    _classifyExport(uri, was, now, add);
  }
}

typedef _Add = void Function(String subject, String what, Bump bump);

/// What outside code may do with a type, read off its header.
typedef _Openness = ({
  String kind,
  bool implement,
  bool extend,
  bool mixIn,
  bool construct,
});

const Set<String> _classModifiers = <String>{
  'abstract',
  'base',
  'final',
  'interface',
  'sealed',
  'mixin',
};

Set<String> _modifiers(String bare) {
  final words = bare.split(' ');
  return <String>{for (final w in words.takeWhile(_classModifiers.contains)) w};
}

_Openness _openness(String bare) {
  final m = _modifiers(bare);
  final afterModifiers = bare.split(' ').skip(m.length).firstOrNull ?? '';
  if (afterModifiers == 'class') {
    final closed = m.contains('sealed');
    return (
      kind: 'class',
      implement: !closed && !m.contains('final') && !m.contains('base'),
      extend: !closed && !m.contains('final') && !m.contains('interface'),
      mixIn: m.contains('mixin'),
      construct: !closed && !m.contains('abstract'),
    );
  }
  if (m.contains('mixin')) {
    return (
      kind: 'mixin',
      implement: !m.contains('base'),
      extend: false,
      mixIn: true,
      construct: false,
    );
  }
  final kind = bare.startsWith('extension type')
      ? 'extension type'
      : RegExp(r'^(enum|extension|typedef)\b').firstMatch(bare)?.group(1) ??
            'member';
  return (
    kind: kind,
    implement: false,
    extend: false,
    mixIn: false,
    construct: false,
  );
}

void _classifyDeclaration(String name, ApiBlock a, ApiBlock b, _Add add) {
  final was = splitAnnotations(a.header);
  final now = splitAnnotations(b.header);
  final open = _openness(now.rest);

  if (was.rest != now.rest) {
    final before = _openness(was.rest);
    if (before.kind != open.kind) {
      add(name, 'was a ${before.kind}, is a ${open.kind}', Bump.major);
    } else if (open.kind == 'member' &&
        (_elided(was.rest) || _elided(now.rest)) &&
        was.rest.split(' = ').first == now.rest.split(' = ').first) {
      // A constant too long to list: nothing to compare, nothing claimed.
    } else if (open.kind == 'member') {
      _classifySignature(
        name,
        was.rest,
        now.rest,
        overridable: false,
        add: add,
      );
    } else {
      _classifyHeader(name, before, open, was.rest, now.rest, add);
    }
  }
  _classifyAnnotations(
    name,
    was.annotations,
    now.annotations,
    add,
    subtypable: open.implement || open.extend || open.mixIn,
  );

  String keyOf(String m) => m.startsWith('values:') ? 'values:' : memberName(m);
  final oldMembers = <String, String>{for (final m in a.members) keyOf(m): m};
  final newMembers = <String, String>{for (final m in b.members) keyOf(m): m};
  for (final key in <String>{
    ...oldMembers.keys,
    ...newMembers.keys,
  }.toList()..sort()) {
    final m0 = oldMembers[key];
    final m1 = newMembers[key];
    final label = key == 'values:' ? '$name values' : '$name.$key';
    if (key == 'values:') {
      if (m0 != m1) {
        add(
          name,
          'the values changed (${m0 ?? ''} -> ${m1 ?? ''}): a removed value '
          'breaks its users and an added one every exhaustive switch',
          Bump.major,
        );
      }
      continue;
    }
    if (m0 == null) {
      add(
        name,
        _addedMember(label, m1!, name, open),
        _addedBump(m1, name, open),
      );
      continue;
    }
    if (m1 == null) {
      add(name, '$label is gone', Bump.major);
      continue;
    }
    if (m0 == m1) continue;
    // A snapshot written before `this._x` carried its type: the type printed
    // now is no change.
    if (m0 == withoutPrivateFormalTypes(m1) && m0 != m1) continue;
    final x = splitAnnotations(m0);
    final y = splitAnnotations(m1);
    _classifyAnnotations(
      label,
      x.annotations,
      y.annotations,
      add,
      subtypable: open.implement || open.extend || open.mixIn,
      subject: name,
    );
    if (x.rest == y.rest) continue;
    if (_elided(x.rest) || _elided(y.rest)) {
      // A constant whose value is too long to list on either side: the
      // snapshot cannot say whether the value moved, and does not pretend to.
      final cut = ' = ';
      final a = x.rest.split(cut).first;
      final b = y.rest.split(cut).first;
      if (a == b) continue;
    }
    final staticOrNew =
        y.rest.startsWith('static ') || _isConstructor(key, name);
    final xa = _withoutAbstract(x.rest);
    final ya = _withoutAbstract(y.rest);
    if (xa == ya) {
      // Only `abstract` moved: a body taken away is a member every subclass
      // now has to write.
      final nowAbstract = y.rest.startsWith('abstract ');
      add(
        name,
        nowAbstract ? '$label lost its body' : '$label gained a body',
        nowAbstract && (open.extend || open.mixIn) ? Bump.major : Bump.minor,
      );
      continue;
    }
    _classifySignature(
      label,
      xa,
      ya,
      overridable:
          !staticOrNew && (open.implement || open.extend || open.mixIn),
      add: (String _, String what, Bump bump) => add(name, what, bump),
    );
  }
}

/// [line] with the type before each `this._x` dropped, as snapshots printed
/// a private initializing formal before they named its type:
/// `T(Sink<String> this._sink)` is `T(this._sink)`.
String withoutPrivateFormalTypes(String line) => line.replaceAllMapped(
  RegExp(
    r'([(\[{,]\s*(?:required\s+|covariant\s+)*)'
    r'(?:[\w$.]+(?:<[^()]*?>)?\??\s+)(this\._[\w$]+)',
  ),
  (Match m) => '${m[1]}${m[2]}',
);

/// A constant a snapshot from before 1.0.0-rc.3 listed as a bare `= …`,
/// saying nothing about its value. A newer snapshot writes
/// `= … (N elements, digest)` and is compared like any other value.
bool _elided(String line) => line.endsWith(' = …');

bool _isConstructor(String key, String type) =>
    key == type || key.startsWith('$type.');

String _addedMember(String label, String line, String type, _Openness open) {
  final bump = _addedBump(line, type, open);
  if (bump == Bump.minor) return '$label is new';
  return open.implement
      ? '$label is new on a type outside code may implement: every '
            'implementer has to add it'
      : '$label is new and abstract on a type outside code may extend: every '
            'subclass has to write it';
}

/// **The one place a new member is a break.** A type outside code may
/// `implement` gains a member every implementer now lacks, whatever its body
/// here says — `implements` inherits no bodies. A type that may only be
/// extended gains one only if it has no body. Statics and constructors are
/// never inherited, so they are always additions.
Bump _addedBump(String line, String type, _Openness open) {
  final bare = splitAnnotations(line).rest;
  if (bare.startsWith('static ') || _isConstructor(memberName(line), type)) {
    return Bump.minor;
  }
  if (open.implement) return Bump.major;
  if ((open.extend || open.mixIn) && bare.startsWith('abstract ')) {
    return Bump.major;
  }
  return Bump.minor;
}

void _classifyHeader(
  String name,
  _Openness before,
  _Openness after,
  String was,
  String now,
  _Add add,
) {
  final lost = <String>[
    if (before.implement && !after.implement) 'implemented',
    if (before.extend && !after.extend) 'extended',
    if (before.mixIn && !after.mixIn) 'mixed in',
    if (before.construct && !after.construct) 'constructed',
  ];
  if (lost.isNotEmpty) {
    add(name, 'can no longer be ${lost.join(' or ')} ($now)', Bump.major);
  }
  final tailWas = _tail(was);
  final tailIs = _tail(now);
  if (tailWas == tailIs) {
    if (lost.isEmpty) add(name, 'opened up ($now)', Bump.minor);
    return;
  }
  final c0 = _clauses(tailWas);
  final c1 = _clauses(tailIs);
  final grew =
      c0.head == c1.head &&
      c0.superclass == c1.superclass &&
      c0.on == c1.on &&
      c1.mixins.containsAll(c0.mixins) &&
      c1.interfaces.containsAll(c0.interfaces);
  if (!grew) {
    add(name, 'the declaration changed: $was -> $now', Bump.major);
  } else if (after.implement) {
    add(
      name,
      'gained a supertype on a type outside code may implement: every '
      'implementer has to add its members ($now)',
      Bump.major,
    );
  } else {
    add(name, 'gained a supertype ($now)', Bump.minor);
  }
}

/// Annotations that restrict a caller when they arrive.
const Set<String> _restrictingCallers = <String>{
  '@visibleForTesting',
  '@protected',
  '@internal',
  '@experimental',
};

/// Annotations that restrict only a subclass or an implementer when they
/// arrive — so on a type nobody outside may extend or implement, nobody.
const Set<String> _restrictingSubtypes = <String>{
  '@visibleForOverriding',
  '@nonVirtual',
  '@mustCallSuper',
  '@mustBeOverridden',
  '@sealed',
  '@immutable',
};

void _classifyAnnotations(
  String label,
  List<String> was,
  List<String> now,
  _Add add, {
  required bool subtypable,
  String? subject,
}) {
  String nameOf(String a) => RegExp(r'^@[\w$.]+').firstMatch(a)!.group(0)!;
  final before = was.map(nameOf).toSet();
  final after = now.map(nameOf).toSet();
  final who = subject ?? label;
  bool restricts(String a) =>
      _restrictingCallers.contains(a) ||
      subtypable && _restrictingSubtypes.contains(a);
  for (final a in after.difference(before)) {
    if (a == '@Deprecated' || a == '@deprecated') {
      add(who, '$label is deprecated', Bump.minor);
    } else if (restricts(a)) {
      add(who, '$label is now $a', Bump.major);
    }
  }
  for (final a in before.difference(after)) {
    if (restricts(a) || a.toLowerCase() == '@deprecated') {
      add(who, '$label is no longer $a', Bump.minor);
    }
  }
}

/// A signature that changed: an addition only when the new one is the old
/// one with optional parameters added, and nobody outside overrides it —
/// an override written against the old list no longer matches the new one.
void _classifySignature(
  String label,
  String was,
  String now, {
  required bool overridable,
  required _Add add,
}) {
  if (!overridable && onlyGrewOptionalParameters(was, now)) {
    add(label, '$label gained an optional parameter ($now)', Bump.minor);
    return;
  }
  add(label, '$label changed: $was -> $now', Bump.major);
}

/// Whether [now] is [was] with optional parameters added and nothing else.
bool onlyGrewOptionalParameters(String was, String now) {
  if (!was.endsWith(')') || !now.endsWith(')')) return false;
  final o0 = _opening(was, was.length - 1);
  final o1 = _opening(now, now.length - 1);
  if (was.substring(0, o0) != now.substring(0, o1)) return false;
  final p0 = _parameters(was.substring(o0 + 1, was.length - 1));
  final p1 = _parameters(now.substring(o1 + 1, now.length - 1));
  if (p0.positional.join(',') != p1.positional.join(',')) return false;
  if (p0.optional.length > p1.optional.length) return false;
  for (var i = 0; i < p0.optional.length; i++) {
    if (p0.optional[i] != p1.optional[i]) return false;
  }
  if (!p1.named.containsAll(p0.named)) return false;
  if (p0.optional.isNotEmpty && p1.named.isNotEmpty) return false;
  return p1.named
      .difference(p0.named)
      .every((String n) => !n.startsWith('required '));
}

({List<String> positional, List<String> optional, Set<String> named})
_parameters(String inner) {
  final items = _splitTop(inner);
  final positional = <String>[];
  final optional = <String>[];
  final named = <String>{};
  for (final item in items) {
    if (item.startsWith('[')) {
      optional.addAll(_splitTop(item.substring(1, item.length - 1)));
    } else if (item.startsWith('{')) {
      named.addAll(_splitTop(item.substring(1, item.length - 1)));
    } else {
      positional.add(item);
    }
  }
  return (positional: positional, optional: optional, named: named);
}

void _classifyExport(String uri, ApiBlock a, ApiBlock b, _Add add) {
  // A re-export one package further is keyed by its URI: the show lists it
  // passes through change with every name a facade adds, and what they let
  // through together is what a caller sees.
  String key(String line) => line.startsWith('export ')
      ? line.split(' ').take(2).join(' ')
      : line.split(' ').first;
  final old = <String, String>{for (final m in a.members) key(m): m};
  final now = <String, String>{for (final m in b.members) key(m): m};
  for (final k in old.keys.where(
    (String k) =>
        k.startsWith('export ') && now.containsKey(k) && old[k] != now[k],
  )) {
    final was = _admitted(old[k]!);
    final is_ = _admitted(now[k]!);
    final narrower = was == null
        ? is_ != null
        : is_ != null && was.difference(is_).isNotEmpty;
    final wider = is_ == null
        ? was != null
        : was != null && is_.difference(was).isNotEmpty;
    if (narrower || wider) {
      add(
        uri,
        '${narrower ? 'narrower' : 'wider'} re-export: ${now[k]}',
        narrower ? Bump.major : Bump.minor,
      );
    }
  }
  for (final k in old.keys.where((String k) => !now.containsKey(k))) {
    add(
      k.startsWith('export ') ? uri : k,
      'no longer re-exported through $uri',
      Bump.major,
    );
  }
  for (final k in now.keys.where((String k) => !old.containsKey(k))) {
    add(
      k.startsWith('export ') ? uri : k,
      'newly re-exported through $uri',
      Bump.minor,
    );
  }
  if (a.members.isEmpty && b.members.isEmpty && a.header != b.header) {
    // Outside the repository, so only the combinators can be compared.
    final s0 = _combinatorNames(a.header, 'show');
    final s1 = _combinatorNames(b.header, 'show');
    final h0 = _combinatorNames(a.header, 'hide') ?? const <String>{};
    final h1 = _combinatorNames(b.header, 'hide') ?? const <String>{};
    final narrower =
        (s0 == null && s1 != null) ||
        (s0 != null && s1 != null && s0.difference(s1).isNotEmpty) ||
        h1.difference(h0).isNotEmpty;
    add(
      uri,
      '${narrower ? 'narrower' : 'wider'} re-export: ${b.header}',
      narrower ? Bump.major : Bump.minor,
    );
  }
}

/// What a re-export [line] lets through: the names every one of its `show`
/// lists has, or null for one with none, which lets everything through.
Set<String>? _admitted(String line) {
  final lists = line
      .split(' show ')
      .skip(1)
      .map(
        (String list) => list
            .split(RegExp(r' hide | \('))
            .first
            .split(',')
            .map((String s) => s.trim())
            .where((String s) => s.isNotEmpty)
            .toSet(),
      );
  if (lists.isEmpty) return null;
  return lists.reduce((Set<String> a, Set<String> b) => a.intersection(b));
}

Set<String>? _combinatorNames(String header, String word) {
  final match = RegExp(
    '\\b$word ([\\w\$, ]+?)(?= show | hide | \\(|\$)',
  ).firstMatch(header);
  return match?.group(1)!.split(',').map((String s) => s.trim()).toSet();
}

// ----------------------------------------------------------------- header

String _tail(String bare) =>
    bare.split(' ').skip(_modifiers(bare).length).join(' ');

({
  String head,
  String superclass,
  Set<String> mixins,
  Set<String> interfaces,
  String on,
})
_clauses(String tail) {
  const words = <String>[' extends ', ' with ', ' implements ', ' on '];
  final cuts = <(int, String)>[
    for (final w in words)
      if (_topLevelIndexOf(tail, w) case final i when i >= 0) (i, w),
  ]..sort(((int, String) x, (int, String) y) => x.$1.compareTo(y.$1));
  String part(String word) {
    for (var i = 0; i < cuts.length; i++) {
      if (cuts[i].$2 != word) continue;
      final end = i + 1 < cuts.length ? cuts[i + 1].$1 : tail.length;
      return tail.substring(cuts[i].$1 + word.length, end).trim();
    }
    return '';
  }

  Set<String> list(String word) =>
      _splitTop(part(word)).where((String s) => s.isNotEmpty).toSet();
  return (
    head: cuts.isEmpty ? tail : tail.substring(0, cuts.first.$1),
    superclass: part(' extends '),
    mixins: list(' with '),
    interfaces: list(' implements '),
    on: part(' on '),
  );
}

/// The type names a declaration line extends, implements or mixes in.
Set<String> _supertypes(String bare) {
  final c = _clauses(_tail(bare));
  return <String>{
    for (final t in <String>[c.superclass, ...c.mixins, ...c.interfaces, c.on])
      if (t.isNotEmpty) RegExp(r'^[\w$.]+').firstMatch(t)?.group(0) ?? t,
  };
}

/// A member line without the `abstract ` the snapshot marks a bodiless
/// member with. Only member lines are passed here, never a type's header.
String _withoutAbstract(String bare) =>
    bare.startsWith('abstract ') ? bare.substring('abstract '.length) : bare;

// ------------------------------------------------------------------- text

const String _opens = '([{<';
const String _closes = ')]}>';

/// The index of the bracket closing the one at [open], skipping strings.
int _closing(String s, int open) {
  var depth = 0;
  String? quote;
  for (var i = open; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (_opens.contains(c) && !(c == '<' && _isNotBracketAt(s, i))) {
      depth++;
    } else if (_closes.contains(c) && !(c == '>' && _isArrowAt(s, i))) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return s.length - 1;
}

/// The index of the bracket opening the one at [close], walking back.
int _opening(String s, int close) {
  var depth = 0;
  for (var i = close; i >= 0; i--) {
    final c = s[i];
    if (_closes.contains(c) && !(c == '>' && _isArrowAt(s, i))) {
      depth++;
    } else if (_opens.contains(c) && !(c == '<' && _isNotBracketAt(s, i))) {
      depth--;
      if (depth == 0) return i;
    }
  }
  return 0;
}

/// Whether the `<` at [i] opens no type arguments: part of an operator's
/// name, or of a left shift in a default value (`int layer = 1 << 0`),
/// which no type is ever spelt with.
bool _isNotBracketAt(String s, int i) =>
    _isOperatorAt(s, i) ||
    (i + 1 < s.length && s[i + 1] == '<') ||
    (i > 0 && s[i - 1] == '<');

/// Whether the `>` at [i] is not a bracket: the end of `=>`, or part of an
/// operator's name (`operator >`, `operator >=`, `operator >>`).
bool _isArrowAt(String s, int i) =>
    (i > 0 && s[i - 1] == '=') || _isOperatorAt(s, i);

/// Whether the `<` or `>` at [i] is part of an operator's name.
bool _isOperatorAt(String s, int i) {
  var j = i;
  while (j > 0 && '<>= '.contains(s[j - 1])) {
    j--;
  }
  return s.substring(0, j).endsWith('operator');
}

/// [s] split at commas outside brackets and strings.
List<String> _splitTop(String s) {
  final out = <String>[];
  var depth = 0;
  var start = 0;
  String? quote;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (_opens.contains(c) && !(c == '<' && _isNotBracketAt(s, i))) {
      depth++;
    } else if (_closes.contains(c) && !(c == '>' && _isArrowAt(s, i))) {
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

int _topLevelIndexOf(String s, String needle) {
  var depth = 0;
  String? quote;
  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (_opens.contains(c)) {
      depth++;
    } else if (_closes.contains(c) && !(c == '>' && _isArrowAt(s, i))) {
      depth--;
    } else if (depth == 0 && s.startsWith(needle, i)) {
      return i;
    }
  }
  return -1;
}

/// The ` = ` that starts a variable's initialiser, outside any brackets.
int _topLevelAssignment(String s) {
  final i = _topLevelIndexOf(s, ' = ');
  return i;
}

// -------------------------------------------------------------- versions

/// A version's three numbers; pre-release and build parts are ignored.
typedef Version = ({int major, int minor, int patch});

/// [text] as a [Version], or null when it is not one.
Version? parseVersion(String text) {
  final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)').firstMatch(text.trim());
  if (m == null) return null;
  return (
    major: int.parse(m.group(1)!),
    minor: int.parse(m.group(2)!),
    patch: int.parse(m.group(3)!),
  );
}

int compareVersions(Version a, Version b) => a.major != b.major
    ? a.major.compareTo(b.major)
    : a.minor != b.minor
    ? a.minor.compareTo(b.minor)
    : a.patch.compareTo(b.patch);

/// Whether going from [released] to [current] is enough of a release for
/// [needed]. Before 1.0 the minor is the breaking digit, as pub reads it.
bool bumpIsEnough(Bump needed, Version released, Version current) {
  final breaking = released.major == 0
      ? current.major > 0 || current.minor > released.minor
      : current.major > released.major;
  final adding = released.major == 0
      ? compareVersions(current, released) > 0
      : current.major > released.major ||
            current.minor > released.minor && current.major == released.major;
  return switch (needed) {
    Bump.none => true,
    Bump.minor => adding,
    Bump.major => breaking,
  };
}

/// The pre-release identifiers of a version [text]: `['rc', '1']` for
/// `1.0.0-rc.1`, empty for a release. A build part after `+` is not one.
List<String> preReleaseOf(String text) {
  final core = text.trim().split('+').first;
  final dash = core.indexOf('-');
  return dash < 0 ? const <String>[] : core.substring(dash + 1).split('.');
}

/// Two version texts in semver's order, which [Version] alone cannot give:
/// a pre-release sorts below its release, so `1.0.0-rc.1` < `1.0.0`, and
/// `rc.2` < `rc.10`, numerically. Null when either is not a version.
int? compareVersionTexts(String a, String b) {
  final x = parseVersion(a);
  final y = parseVersion(b);
  if (x == null || y == null) return null;
  final numbers = compareVersions(x, y);
  if (numbers != 0) return numbers;
  final xPre = preReleaseOf(a);
  final yPre = preReleaseOf(b);
  if (xPre.isEmpty || yPre.isEmpty) {
    return (xPre.isEmpty ? 1 : 0) - (yPre.isEmpty ? 1 : 0);
  }
  for (var i = 0; i < xPre.length && i < yPre.length; i++) {
    final c = switch ((int.tryParse(xPre[i]), int.tryParse(yPre[i]))) {
      (final int l, final int r) => l.compareTo(r),
      (int(), null) => -1,
      (null, int()) => 1,
      _ => xPre[i].compareTo(yPre[i]),
    };
    if (c != 0) return c;
  }
  return xPre.length.compareTo(yPre.length);
}

/// [bumpIsEnough] for version texts, with semver's one exception: a
/// pre-release promises nothing, so any later version is enough after one.
/// `1.0.0` may change what `1.0.0-rc.1` had, which a break still has to
/// label in the CHANGELOG; what it may not do is stay `1.0.0-rc.1`.
///
/// **And one of our own: after a pre-release, `+N` may add.** A release
/// candidate's API is still open, and a fix republished as `1.0.0-rc.1+1`
/// can need a new member to carry it. Build metadata is no release by
/// semver's order, so it is let through for an addition only, and only
/// over the same version with a larger build number: a removal or a changed
/// signature under `+N` still needs a version past the pre-release.
bool bumpIsEnoughFrom(Bump needed, String released, String current) {
  if (needed == Bump.none) return true;
  final then = parseVersion(released);
  final now = parseVersion(current);
  if (then == null || now == null) return true;
  if (preReleaseOf(released).isNotEmpty) {
    if (needed == Bump.minor &&
        compareVersionTexts(current, released) == 0 &&
        _buildOf(current) > _buildOf(released)) {
      return true;
    }
    return compareVersionTexts(current, released)! > 0;
  }
  return bumpIsEnough(needed, then, now);
}

/// Why the changes since the release [released] that need [needed] are not
/// versioned enough, or null. [current] is the pubspec's version and [next]
/// the number of the next publication (`nextPublication` in
/// `repository.dart`).
///
/// **Nothing to compare while [next] is null.** The number the changes go
/// out under is not chosen yet, and the tree still carries the published
/// one, so a comparison would only say that. Once it is chosen, [next] has
/// to be past [released] as [bumpIsEnoughFrom] says, and so does [current],
/// the number the packages are actually at.
String? publicationVersionProblem(
  Bump needed,
  String released,
  String current,
  String? next,
) {
  if (next == null || needed == Bump.none) return null;
  final what = preReleaseOf(released).isEmpty
      ? 'a ${needed == Bump.major ? 'major' : 'minor'} release'
      : 'a release';
  if (!bumpIsEnoughFrom(needed, released, next)) {
    return 'the next publication, $next, is not $what past $released';
  }
  if (!bumpIsEnoughFrom(needed, released, current)) {
    return '$current is not $what past $released';
  }
  return null;
}

/// A break a `+N` republication may carry over the pre-release it breaks:
/// the [members] of [package] it names, and why.
///
/// **Named, never general.** [bumpIsEnoughFrom] lets `+N` add and nothing
/// more, and that stays the rule; an entry here lets through exactly the
/// changes whose name it lists — `Type.member` as the classifier writes it,
/// or a top-level name no longer re-exported — in exactly one package, and
/// only under a larger build number of the same version. Each carries the
/// line a reviewer reads to agree to it.
final class BuildAllowance {
  const BuildAllowance({
    required this.package,
    required this.members,
    required this.reason,
  });

  /// The published package whose snapshot the breaks are in.
  final String package;

  /// What may break: `Type.member`, `Type` for a type gone or no longer
  /// re-exported, or a library URI for a re-export line that changed.
  final List<String> members;

  /// Why, in a sentence.
  final String reason;
}

/// Every break let through under `+N`, by package.
const List<BuildAllowance> buildAllowances = <BuildAllowance>[
  BuildAllowance(
    package: 'flutter3d_sim',
    members: <String>['InputTapePlayback.InputTapePlayback'],
    reason:
        'A recorded run\'s playback checks the run itself (1.0.0-rc.1+1): '
        'the unnamed constructor takes the `Demo` and the simulation it is '
        'played on and refuses another, and the raw tape is '
        '`InputTapePlayback.tape`, which `dart fix` rewrites the old call to.',
  ),
  BuildAllowance(
    package: 'flutter3d_game',
    members: <String>[
      'DemoRecording.DemoRecording',
      'DemoRecording.simulation',
    ],
    reason:
        'A recording names the loop\'s whole simulation when it is given '
        'none (1.0.0-rc.1+1): the parameter is optional without a default, '
        'and `simulation` a getter of the same type; every call compiles.',
  ),
  BuildAllowance(
    package: 'flutter3d_game_strategy',
    members: <String>['OrderTapePlayback.OrderTapePlayback'],
    reason:
        'A recorded match\'s playback checks the match itself '
        '(1.0.0-rc.1+1), as an input tape\'s does; the raw tape is '
        '`OrderTapePlayback.tape`, which `dart fix` rewrites the old call to.',
  ),
  BuildAllowance(
    package: 'flutter3d_hardware',
    members: <String>[
      'ComputeExecutors.place',
      'ComputePlacementException.ComputePlacementException',
      'ComputePlacementException.demand',
    ],
    reason:
        'Where compute runs is the hardware layer\'s alone (1.0.0-rc.1+1): '
        'nothing above it demands a placement, so the demand goes from the '
        'rule and its refusal.',
  ),
  BuildAllowance(
    package: 'flutter3d_hardware',
    members: <String>[
      'BackendOpener',
      'ComputeOpener',
      'ColorTarget.clearValue',
      'PassEncoder.setViewport',
      'PassState.copyWith',
      'PassState.viewport',
      'FakePass.setViewport',
      'RecordedViewport.RecordedViewport',
      'RecordedViewport.rect',
      'TraceColorTarget.clearValue',
      'TraceSetViewport.TraceSetViewport',
      'TraceSetViewport.rect',
    ],
    reason:
        'The shapes a backend could not take later are settled before the '
        'freeze (1.0.0-rc.1+2): an opener takes one DeviceRequest, a clear '
        'colour is an immutable ClearColor holding every integer, and the '
        'viewport is a PassViewport in doubles with a depth range.',
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>[
      'BufferField.BufferField',
      'BufferField.executor',
      'ComputeContext.executor',
      'ComputeContext.placement',
      'ComputeStep.demand',
      'ComputeStep.executor',
      'ComputeStep.prepare',
      'FieldUpload.executor',
      'FieldUpload.place',
      'RendererSteps.addComputeStep',
      'RendererSteps.addFieldUpload',
      'RendererSteps.placeSkinningHook',
      'RendererSteps.skinningPlacement',
      'RendererSteps.skinningRefusal',
      'SkinningHook.demand',
    ],
    reason:
        'Where compute runs is the hardware layer\'s alone (1.0.0-rc.1+1): '
        'the engine asks it for a site and is told a device, so no step, '
        'hook or field demands, is handed or reports a placement.',
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>[
      'EnvironmentDepthNode.release',
      'FieldUpload.release',
      'PassSkip.values',
      'SplatGpuSort.release',
    ],
    reason:
        'A node that holds GPU memory ends its life with `dispose`, which its '
        'registration calls when it goes, and the frame names two more '
        'reasons a pass did not run — still loading and quarantined after '
        'it threw (1.0.0-rc.1+1).',
  ),
  BuildAllowance(
    package: 'flutter3d_shaders',
    members: <String>['kernelLanguageVersion'],
    reason:
        'The language\'s version is 2 with its atomic buffers '
        '(1.0.0-rc.1+1): every version 1 source reads as it did, and the '
        'constant says which this build reads, as it promised to.',
  ),
  BuildAllowance(
    package: 'flutter3d_model_core',
    members: <String>['projectVersion'],
    reason:
        'The project format reads version 3, `.f3d`\'s flagged directory '
        '(1.0.0-rc.1+1): a project with no flagged section is still written '
        'at version 2, and the constant says which this build reads, as it '
        'promised to.',
  ),
  BuildAllowance(
    package: 'flutter3d_net',
    members: <String>['WireHello.currentProtocolMinor'],
    reason:
        'The protocol is 3.1 with the relay\'s and the party\'s messages '
        'under the reserved key (1.0.0-rc.1+1): every build of major 3 still '
        'meets it, and the constant says which minor this build speaks, as '
        'it promised to.',
  ),
  BuildAllowance(
    package: 'flutter3d',
    members: <String>[
      'ComputeExecutor',
      'ComputeExecutors',
      'ComputePlacement',
    ],
    reason:
        'The placement types are the hardware layer\'s and the backends\' '
        '(1.0.0-rc.1+1); the facade no longer re-exports them.',
  ),
  BuildAllowance(
    package: 'flutter3d_game',
    members: <String>[
      'ComputeExecutor',
      'ComputeExecutors',
      'ComputePlacement',
      'package:flutter3d/flutter3d.dart',
    ],
    reason:
        'The placement types are the hardware layer\'s and the backends\' '
        '(1.0.0-rc.1+1); the facade no longer re-exports them, which changes '
        'the one line it re-exports the engine with.',
  ),
  BuildAllowance(
    package: 'flutter3d_conformance_render',
    members: <String>['pluginRenderCheckNames'],
    reason:
        'The render checks are named like tools (1.0.0-rc.1+1): '
        '`render.litModel` where it was `render.lit model`, because a check '
        'name is data in a report and a badge and has no space in it.',
  ),
  BuildAllowance(
    package: 'flutter3d_conformance',
    members: <String>['pluginCheckNames'],
    reason:
        'The plugin checks carry their area (1.0.0-rc.1+1): '
        '`plugin.manifest` where it was `manifest`, because every check name '
        'is a tool-shaped name with its area, as the render checks are.',
  ),
  BuildAllowance(
    package: 'flutter3d_build',
    members: <String>[
      'pluginConformanceChecks',
      'pluginAuthorMcpVersion',
      'flutter3dBuildVersionConstraint',
    ],
    reason:
        '`plugin.report` counts the 7 checks the plugin suite counts '
        '(1.0.0-rc.1+1), where it counted 5 and could give a badge the suite '
        'withholds; the version constants follow the pubspec.',
  ),
  BuildAllowance(
    package: 'flutter3d_build',
    members: <String>[
      'ConformanceRun.earnsBadge',
      'ConformanceRun.missing',
      'ConformanceTest.ConformanceTest',
      'ConformanceTest.check',
      'cliCommands',
    ],
    reason:
        'The badge has one judge (1.0.0-rc.1+1): `plugin.report` reads the '
        '`<package>.conformance.json` the suite writes and keeps no check '
        'list or verdict of its own; and the command gains `visibility` and '
        '`decode-worker`, which `cliCommands` lists.',
  ),
  BuildAllowance(
    package: 'flutter3d_mcp',
    members: <String>[
      'editorMcpVersion',
      'modelMcpVersion',
      'projectMcpVersion',
    ],
    reason:
        'The servers stop listing the old names of renamed tools '
        '(1.0.0-rc.1+1), and the version each announces follows the pubspec.',
  ),
  BuildAllowance(
    package: 'flame_flutter3d',
    members: <String>[
      'ActorComponent',
      'BridgeProjector.rayThrough',
      'Bridged3d',
      'Bridged3d.plane',
      'Bridged3d.tint',
      'CellGridComponent.cellAt',
      'CharacterBodyComponent',
      'ColliderRegistry.raycast',
      'Drawn3d',
      'Drawn3d.tint',
      'Flutter3dFlameWidget.existing',
      'GridMover.cell',
      'HasFlutter3d.moreViews3d',
      'InstancedActorComponent',
      'InstancedObject3dComponent',
      'Model3dComponent.view',
      'Node3dComponent',
      'Object3dComponent',
      'FlameRigidBody',
      'StepFollower',
      'Tap3dCallbacks',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; what an outside author mixes in is a base mixin class, so a member added later arrives with a body; `RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d',
    members: <String>['RenderView', 'RenderViewSettings'],
    reason:
        "`RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_app',
    members: <String>[
      'Flutter3dEngine.view',
      'LoadedLevel.LoadedLevel',
      'LoadedLevel.screens',
      'Scene3D.Scene3D',
      'Scene3D.onSceneCreated',
      'SceneSurface.SceneSurface',
      'SceneSurface.moreViews',
      'SceneSurface.view',
      'ViewSettings.ViewSettings',
      'ViewSettings.copyWith',
      'ViewSettings.render',
      'ViewSettings.views',
      'XrDriver.views',
    ],
    reason:
        "`RenderView` is `CameraView`, a name `rendering.dart` does not export; `Scene3D` names its creation callback `onCreated`, as `Flutter3dView` does (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_audio_core',
    members: <String>['EqualPowerPanner.gains'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_build',
    members: <String>[
      'AssetLayout.AssetLayout',
      'AssetLayout.manifest',
      'AssetManifest',
      'createProject',
      'markerOf',
      'selectPlugins',
      'splitLargeMeshes',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; `AssetManifest` is `AssetBuildManifest`, a name `services.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>[
      'AbsolutePixels.resolve',
      'AnimationGraph.passed',
      'Atmosphere.applyTo',
      'AtmosphereCycle.AtmosphereCycle',
      'AtmosphereCycle.keys',
      'ColorVision.applyEncoded',
      'ColorVision.applyLinear',
      'ColorVision.confusions',
      'ColorVision.difference',
      'CubeLut.domainMax',
      'CubeLut.domainMin',
      'CubeLut.lookup',
      'DrawListContext.view',
      'EnvironmentDepthNode.id',
      'FrameContext.jitter',
      'FrameContext.view',
      'FrameFraction.resolve',
      'FrameHistory.endFrame',
      'FrameHistory.moved',
      'FrameHistory.of',
      'FrameHistory.viewProjection',
      'FrameResourceIds.albedoBuffer',
      'FrameResourceIds.ao',
      'FrameResourceIds.bloom',
      'FrameResourceIds.contactShadow',
      'FrameResourceIds.cubeShadow',
      'FrameResourceIds.cubeShadowStatic',
      'FrameResourceIds.depthPyramid',
      'FrameResourceIds.frame',
      'FrameResourceIds.hdrColor',
      'FrameResourceIds.irradianceAtlas',
      'FrameResourceIds.localExposure',
      'FrameResourceIds.luminance',
      'FrameResourceIds.objectIds',
      'FrameResourceIds.outlineMask',
      'FrameResourceIds.planarReflections',
      'FrameResourceIds.renderTextures',
      'FrameResourceIds.sceneColor',
      'FrameResourceIds.shadowMap',
      'FrameResourceIds.shadowMoments',
      'FrameResourceIds.skinnedVertices',
      'FrameResourceIds.surfaceBuffer',
      'FrameResourceIds.temporalHistory',
      'FrameResourceIds.velocity',
      'FrameView.FrameView.ofRenderView',
      'IrradianceField.readDepth',
      'LightingModels.named',
      'MaterialExtensions.coatMapSources',
      'MaterialExtensions.sheenMapSources',
      'MeshOverlay.boundsFor',
      'OrbitController.suggestedDepthRange',
      'PassContributor.boundsFor',
      'ReactiveFrame.view',
      'RenderStep.ambientOcclusion',
      'RenderStep.autoExposure',
      'RenderStep.bloom',
      'RenderStep.caustics',
      'RenderStep.colorGrade',
      'RenderStep.contactShadows',
      'RenderStep.decals',
      'RenderStep.depthOfField',
      'RenderStep.edgeSmoothing',
      'RenderStep.fog',
      'RenderStep.hiZOcclusion',
      'RenderStep.highContrast',
      'RenderStep.irradianceUpdate',
      'RenderStep.lensDistortion',
      'RenderStep.lensFlare',
      'RenderStep.lightShafts',
      'RenderStep.localExposure',
      'RenderStep.motionBlur',
      'RenderStep.planarReflections',
      'RenderStep.reflectionProbes',
      'RenderStep.reflections',
      'RenderStep.renderTextures',
      'RenderStep.sceneColorCopy',
      'RenderStep.shadows',
      'RenderStep.sharpening',
      'RenderStep.spatialUpscale',
      'RenderStep.tonemap',
      'RenderStep.transparent',
      'RenderStep.velocity',
      'RenderStep.viewportShading',
      'RenderStep.vignetteAndGrain',
      'RenderStep.volumetricFog',
      'RenderView',
      'RenderViewSettings',
      'Renderer.depthNearFor',
      'Renderer.describePipeline',
      'Renderer.planFrame',
      'Renderer.render',
      'Renderer.warmUp',
      'Renderer.warmUpInSlices',
      'ResourceSize.resolve',
      'Scene.addTextureView',
      'Scene.removeTextureView',
      'Scene.textureViews',
      'SolidColorTexture.SolidColorTexture',
      'SolidColorTexture.SolidColorTexture.texel',
      'SolidColorTexture.texel',
      'SplatContributor.boundsFor',
      'TemporalClip.axes',
      'decodeUniversalBlock',
      'describeEmptyFrame',
      'encodeAstc4x4Block',
      'encodeEtc2Rgb8Block',
      'encodeUniversalBlock',
      'hdrSizeOf',
      'jitterOffset',
      'pipelineVersion',
      'projectPoint',
      'symmetricEigen3',
      'toGltfFilters',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; the engine's own anchors, resources and steps are named `f3d.<name>`, written by `f3d.pipeline` version 2; `RenderView` is `CameraView`, a name `rendering.dart` does not export; a plugin's lighting model is named `<namespace>.<Name>`, its stage the dot made `__` (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_cpu',
    members: <String>['CpuComputeShader.workgroupSize', 'cpuTestDevice'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_editor_core',
    members: <String>[
      'GizmoMark.bounds',
      'LightPlan.pngs',
      'inspectorSections',
      'projectAt',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_editor_widgets',
    members: <String>['ColorField.hsvToRgb', 'ColorField.rgbToHsv'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_effects',
    members: <String>[
      'Elements.waterAt',
      'FireView.wanted',
      'LiquidView.wanted',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_elements',
    members: <String>['ElementsSimulation.waterAt'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_foundation',
    members: <String>['Portable.sinCos', 'WorldPosition.relativeTo'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_game',
    members: <String>[
      'ActionInput.shapeDelta',
      'ActorVisuals.markersPassed',
      'AxisSettings.shapeDelta',
      'AxisSettings.shapePair',
      'ColorRoles.confusions',
      'RenderView',
      'RenderViewSettings',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; `RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_game_physics',
    members: <String>['RagdollPart.tailLength'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_game_ui',
    members: <String>[
      'LicenseEntry',
      'LicenseRecord.entries',
      'LicenseRecord.entryFor',
      'TouchButton.pedal',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; `LicenseEntry` is `LicenseSection`, a name `foundation.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_hardware',
    members: <String>[
      'FakeBackend.createdCubeRenderTargets',
      'FakeBackend.overwrites',
      'FakeBackend.overwrittenTextures',
      'FakeBackend.readbacks',
      'cappedImageSize',
      'encodedImageSize',
      'indexWindow',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_level_scene',
    members: <String>[
      'LevelScene.screenOf',
      'LevelSceneParts.LevelSceneParts',
      'LevelSceneParts.screens',
    ],
    reason:
        "`RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_mcp',
    members: <String>[
      'GameAsk',
      'PieceReport.covering',
      'PieceReport.depth',
      'PieceReport.screenBox',
      'ProjectRoot.tryResolve',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_mesh',
    members: <String>[
      'ConvexHull.faces',
      'EditMesh.compact',
      'StaticMeshShape.triangles',
      'closestPointOn',
      'importMeshData',
      'isotropicRemesh',
      'mergeAt',
      'mergeByDistance',
      'separateComponents',
      'subMesh',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_model_core',
    members: <String>[
      'AddNode.AddNode',
      'AddNode.position',
      'ImpostorAtlas.pick',
      'ModelHistory.authorship',
      'TextureGraph.TextureGraph',
      'TextureGraph.positions',
      'blockLayoutFor',
      'curveSamples',
      'dirtyRectOf',
      'dirtyTilesBetween',
      'polygonEdgesOf',
      'renderPost',
      'resolveIkConstraint',
      'resolveLookAtConstraint',
      'tangentHandles',
      'valueRange',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_net',
    members: <String>['RollbackSession.agreedEnd'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_particles',
    members: <String>[
      'EffectRender.sheet',
      'LightEmitter',
      'MeshParticleContributor.boundsFor',
      'ParticleContributor.boundsFor',
      'ParticleEffects.looks',
      'ParticleEffects.triggerCounts',
      'importSixWay',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; what an outside author mixes in is a base mixin class, so a member added later arrives with a body; `RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_physics',
    members: <String>[
      'CollisionListener',
      'MeshVessel.span',
      'RevolvedVessel.span',
      'RevolvedVessel.wallDistance',
      'VesselShape.span',
      'VesselVolumes.lip',
      'circularWeir',
      'orificeFlow',
      'overCircularLip',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; what an outside author mixes in is a base mixin class, so a member added later arrives with a body (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_plugin_api',
    members: <String>[
      'OriginShifted.offset',
      'RenderAnchor.afterAmbientOcclusion',
      'RenderAnchor.afterAutoExposure',
      'RenderAnchor.afterBloom',
      'RenderAnchor.afterCaptures',
      'RenderAnchor.afterContactShadows',
      'RenderAnchor.afterDecals',
      'RenderAnchor.afterDepthOfField',
      'RenderAnchor.afterEdgeSmoothing',
      'RenderAnchor.afterHiZ',
      'RenderAnchor.afterHighContrast',
      'RenderAnchor.afterLensFlare',
      'RenderAnchor.afterLightShafts',
      'RenderAnchor.afterLocalExposure',
      'RenderAnchor.afterMotionBlur',
      'RenderAnchor.afterOpaque',
      'RenderAnchor.afterReflections',
      'RenderAnchor.afterScene',
      'RenderAnchor.afterShadows',
      'RenderAnchor.afterSpatialUpscale',
      'RenderAnchor.afterTemporalResolve',
      'RenderAnchor.afterTonemap',
      'RenderAnchor.afterTransparent',
      'RenderAnchor.afterVelocity',
      'RenderAnchor.afterViewportShading',
      'RenderAnchor.afterVolumetricFog',
      'RenderAnchor.beforeAmbientOcclusion',
      'RenderAnchor.beforeAutoExposure',
      'RenderAnchor.beforeBloom',
      'RenderAnchor.beforeCaptures',
      'RenderAnchor.beforeContactShadows',
      'RenderAnchor.beforeDecals',
      'RenderAnchor.beforeDepthOfField',
      'RenderAnchor.beforeEdgeSmoothing',
      'RenderAnchor.beforeHiZ',
      'RenderAnchor.beforeHighContrast',
      'RenderAnchor.beforeLensFlare',
      'RenderAnchor.beforeLightShafts',
      'RenderAnchor.beforeLocalExposure',
      'RenderAnchor.beforeMotionBlur',
      'RenderAnchor.beforeOpaque',
      'RenderAnchor.beforePresent',
      'RenderAnchor.beforeReflections',
      'RenderAnchor.beforeShadows',
      'RenderAnchor.beforeSpatialUpscale',
      'RenderAnchor.beforeTemporalResolve',
      'RenderAnchor.beforeTonemap',
      'RenderAnchor.beforeTransparent',
      'RenderAnchor.beforeVelocity',
      'RenderAnchor.beforeViewportShading',
      'RenderAnchor.beforeVolumetricFog',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; the engine's own anchors, resources and steps are named `f3d.<name>`, written by `f3d.pipeline` version 2 (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_post',
    members: <String>['outlinesStep', 'skyStep'],
    reason:
        "The engine's own anchors, resources and steps are named `f3d.<name>`, written by `f3d.pipeline` version 2 (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_sim',
    members: <String>[
      'Avoidance.velocity',
      'BrushGeometry.faceAxes',
      'HeatmapTrail.positions',
      'InputFrame.InputFrame',
      'InputFrame.dualAxes',
      'KeyHolder',
      'LevelRules.LevelRules',
      'LevelRules.perRoom',
      'LightmapLayout.neutralUv',
      'LightmapLayout.texelOf',
      'LightmapLayout.uvAt',
      'LightmapLayout.uvOfPoint',
      'ResimulationRetraced.trail',
      'bracketFromTraces',
      'firstDifferingPath',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field; what an outside author mixes in is a base mixin class, so a member added later arrives with a body (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_sim_mcp',
    members: <String>[
      'DiagnosticFrame.firstNonFinite',
      'PlaytestRun.positions',
    ],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_sim_mcp',
    members: <String>['renderMcpVersion', 'simMcpVersion'],
    reason:
        'The version each server announces follows the pubspec '
        '(1.0.0-rc.1+1).',
  ),
  BuildAllowance(
    package: 'flutter3d_stereo',
    members: <String>['StereoRig.views'],
    reason:
        "`RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_testing',
    members: <String>['QualityScene'],
    reason:
        "`RenderView` is `CameraView`, a name `rendering.dart` does not export (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_voxel',
    members: <String>['VoxelHit.before'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_editor_play',
    members: <String>['callGameExtension', 'eventsSince', 'fakeFlutterRun'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_education_lti',
    members: <String>['generateRsaKeyPair'],
    reason:
        "Results that were records are final classes with `==`, so a result can gain a field (1.0.0-rc.1+1).",
  ),
  BuildAllowance(
    package: 'flutter3d_audio_core',
    members: <String>['AudioListener.right'],
    reason:
        "A vector the object holds and keeps current is a public `final` field, live, where a getter answered it (1.0.0-rc.1+1); a reader reads it as before.",
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>['OcclusionBuffer.viewProjection', 'PosedMesh.bounds'],
    reason:
        "A vector the object holds and keeps current is a public `final` field, live, where a getter answered it (1.0.0-rc.1+1); a reader reads it as before.",
  ),
  BuildAllowance(
    package: 'flutter3d_game_platformer',
    members: <String>['Runner.shove'],
    reason:
        "A vector the object holds and keeps current is a public `final` field, live, where a getter answered it (1.0.0-rc.1+1); a reader reads it as before.",
  ),
  BuildAllowance(
    package: 'flutter3d_physics',
    members: <String>[
      'CollisionBox.boundsHalfExtents',
      'CollisionWedge.boundsHalfExtents',
    ],
    reason:
        "A vector the object holds and keeps current is a public `final` field, live, where a getter answered it (1.0.0-rc.1+1); a reader reads it as before.",
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>['SplatGpuSort.SplatGpuSort'],
    reason:
        'The splat sort is placed by the hardware layer (1.0.0-rc.1+2): '
        '`SplatGpuSort.place` asks it for the drawing device\'s site, where '
        'the constructor took the device as it was.',
  ),
  BuildAllowance(
    package: 'flutter3d_cpu',
    members: <String>[
      'CpuDevice.CpuDevice',
      'CpuDevice.standInForGpu',
      'cpuComputeDevice',
    ],
    reason:
        'A test\'s knob stays in testing.dart (1.0.0-rc.1+2): the CPU device '
        'stands in for a GPU through `cpuComputeDeviceStandingInForGpu`, '
        'and the constructor and `cpuComputeDevice` lose `standInForGpu`.',
  ),
  BuildAllowance(
    package: 'flutter3d_game',
    members: <String>['package:flutter3d/flutter3d.dart'],
    reason:
        'The facade re-exports `MaterialComputePlacement` (1.0.0-rc.1+2), '
        'which changes the one line it re-exports the engine with.',
  ),
  BuildAllowance(
    package: 'flutter3d_core',
    members: <String>['renderDataSections'],
    reason:
        'A data plugin declares its light types, vertex layouts and '
        'level-of-detail tables (1.0.0-rc.1+2): the list of the renderer\'s '
        'sections grows by three, and a document without them reads as '
        'before.',
  ),
  BuildAllowance(
    package: 'flutter3d_plugin_runtime',
    members: <String>[
      'DataSections.runtimeKeys',
      'WasmSystemSpec.keys',
      'wasmPluginAbiMax',
      'wasmRenderAbi',
    ],
    reason:
        'Wasm render modules arrive in ABI 3, in the release candidate '
        '(1.0.0-rc.1+1): `wasmRender` is a key the runtime reads, a module '
        'from a URL names its `sha256`, and the newest ABI is 3. A step '
        'module of ABI 1 or 2 runs as before.',
  ),
  BuildAllowance(
    package: 'flutter3d_build',
    members: <String>['PluginKind.values', 'plugin.create.kind'],
    reason:
        'Five more plugin kinds (1.0.0-rc.1+1): `material`, `compute`, '
        '`codec`, `editor` and `data` join the list `--list` prints and '
        '`plugin.create` takes, and every kind before keeps its name. The '
        'server\'s schema is 1.1.0 for it, a minor past the 1.0.0 rc.1 '
        'published (`pluginAuthorMcpSchemaVersion`).',
  ),
  BuildAllowance(
    package: 'flutter3d_editor_core',
    members: <String>[
      'DocumentCommand',
      'DocumentCommand.arguments',
      'DocumentCommand.name',
      'DocumentCommand.toJson',
    ],
    reason:
        'A document command is the plugin API\'s `EditorCommandValue` '
        '(1.0.0-rc.1+1): `name`, `arguments` and `toJson` are inherited '
        'from it with the same signatures, so every call and every '
        'subclass compiles.',
  ),
];

/// Whether [change] to [package] is one [buildAllowances] lets through
/// from [released] to [current]: a larger build number of the same
/// pre-release, and a name the package's entry lists.
bool allowedUnderBuild(
  String package,
  ApiChange change,
  String released,
  String current,
) {
  if (preReleaseOf(released).isEmpty ||
      compareVersionTexts(current, released) != 0 ||
      _buildOf(current) <= _buildOf(released)) {
    return false;
  }
  for (final allowance in buildAllowances) {
    if (allowance.package != package) continue;
    for (final member in allowance.members) {
      if (change.what.startsWith('$member ') ||
          (change.subject == member && !member.contains('.')) ||
          (change.subject == member && member.startsWith('package:'))) {
        return true;
      }
    }
  }
  return false;
}

/// The build number after `+` in a version [text], nought for none.
int _buildOf(String text) {
  final plus = text.trim().indexOf('+');
  return plus < 0 ? 0 : int.tryParse(text.trim().substring(plus + 1)) ?? 0;
}

/// Whether `^asked` admits [declared], by pub's caret rule: below 1.0.0 the
/// minor is the breaking number, so `^0.4.0` reaches 0.4.x and stops at 0.5;
/// from 1.0.0 the major is, so `^1.2.0` reaches 1.x from 1.2 up. The floor
/// is semver's: `^1.0.0` does not admit `1.0.0-rc.1`, which sorts below it,
/// and `^1.0.0-rc.1` admits the `1.0.0` after it. Text that is not a version
/// admits only itself.
bool caretAdmits(String asked, String declared) {
  final a = parseVersion(asked);
  final d = parseVersion(declared);
  if (a == null || d == null) return asked == declared;
  final sameLine = a.major == 0
      ? d.major == 0 && d.minor == a.minor
      : d.major == a.major;
  return sameLine && compareVersionTexts(declared, asked)! >= 0;
}

// ------------------------------------------------------------- changelog

/// The label a CHANGELOG entry carries when the release breaks something.
///
/// An entry — a bullet or a paragraph — whose bold thesis begins with it:
/// `- **Breaking: `Device.draw` takes a count.** Callers pass …`, or
/// `**Breaking:** …`. One label, spelled one way, so a reader scanning a
/// changelog and a rule reading it look for the same thing.
const String breakingLabel = '**Breaking:';

/// The first `## ` section of [changelog]: its heading and its text.
({String heading, String text}) topSection(String changelog) {
  final lines = changelog.split('\n');
  final start = lines.indexWhere((String l) => l.startsWith('## '));
  if (start < 0) return (heading: '', text: '');
  final end = lines.indexWhere((String l) => l.startsWith('## '), start + 1);
  return (
    heading: lines[start].substring(3).trim(),
    text: lines.sublist(start + 1, end < 0 ? lines.length : end).join('\n'),
  );
}

/// The entries of a changelog section that carry [breakingLabel], each as
/// one string.
List<String> breakingEntries(String section) {
  final entries = <String>[];
  final current = <String>[];
  void flush() {
    if (current.isEmpty) return;
    final text = current.join(' ');
    final thesis = text.startsWith('- ') ? text.substring(2) : text;
    if (thesis.trimLeft().startsWith(breakingLabel)) entries.add(text);
    current.clear();
  }

  for (final line in section.split('\n')) {
    if (line.trim().isEmpty || line.startsWith('- ')) flush();
    if (line.trim().isNotEmpty) current.add(line.trim());
  }
  flush();
  return entries;
}

/// The subjects among [breaks] that no breaking entry of [section] names.
///
/// A name counts as named when it is written as code: `` `Device` ``,
/// `` `Device.draw` ``, `` `Device(` `` or `` `Device<T>` ``. A removed
/// library counts when its file name appears.
List<String> unnamedBreaks(Iterable<ApiChange> breaks, String section) {
  final text = breakingEntries(section).join('\n');
  return <String>{
    for (final c in breaks)
      if (c.bump == Bump.major)
        if (!_names(text, c.subject)) c.subject,
  }.toList()..sort();
}

bool _names(String text, String subject) {
  if (subject.contains(':')) {
    return text.contains(subject.split('/').last);
  }
  return RegExp('`${RegExp.escape(subject)}[`.(<]').hasMatch(text);
}

// ----------------------------------------------------------- deprecation

/// The sentence a deprecation message ends with.
///
/// `@Deprecated('Use X instead. Deprecated in 1.0.0, removed in 2.0.0.')`.
/// The replacement is a sentence beginning `Use ` (or `No replacement`,
/// followed by why); the versions are the last sentence, in this order and
/// these words, so a script can find every deprecation due in a release.
final RegExp deprecationVersions = RegExp(
  r'Deprecated in (\d+\.\d+\.\d+), removed in (\d+\.\d+\.\d+)\.$',
);

/// What is wrong with a deprecation [message] in a package now at
/// [current], or null when nothing is.
///
/// **A deprecation starts strictly after a major's first release.** X.0.0
/// (and its pre-releases) is where the major's API is set; a name it ships
/// already deprecated is one that should have gone before it, as a break
/// the major is there to carry. So `Deprecated in 1.0.0` is refused, and the
/// first version a 1.x name can be deprecated in is 1.1.0.
String? deprecationProblem(String message, Version current) {
  final m = deprecationVersions.firstMatch(message.trim());
  if (m == null) {
    return 'does not end "Deprecated in X.Y.Z, removed in N.0.0."';
  }
  if (!RegExp(r'(^|\. )(Use |No replacement)').hasMatch(message)) {
    return 'names no replacement: say "Use …." or "No replacement: why."';
  }
  final since = parseVersion(m.group(1)!)!;
  final removed = parseVersion(m.group(2)!)!;
  if (since.major > 0 && since.minor == 0 && since.patch == 0) {
    return 'is deprecated in ${m.group(1)}, the release that first sets the '
        '${since.major}.x API: a name not wanted in it is removed before it '
        'ships, and a deprecation starts at ${since.major}.1.0 at the earliest';
  }
  if (removed.minor != 0 || removed.patch != 0) {
    return 'is removed in ${m.group(2)}, which is not a major release';
  }
  if (removed.major <= since.major) {
    return 'is removed in ${m.group(2)}, before the next major after '
        '${m.group(1)}';
  }
  if (compareVersions(current, removed) >= 0) {
    return 'was due for removal in ${m.group(2)} and the package is at '
        '${current.major}.${current.minor}.${current.patch}';
  }
  return null;
}

/// Every `@Deprecated(…)` in [source], as (line, message or null when the
/// argument is not a string literal), plus every bare `@deprecated`, which
/// carries no message at all.
List<({int line, String? message})> deprecationsIn(String source) {
  final found = <({int line, String? message})>[];
  final lines = source.split('\n');
  final offsets = <int>[];
  var at = 0;
  for (final l in lines) {
    offsets.add(at);
    at += l.length + 1;
  }
  int lineOf(int offset) {
    var i = 0;
    while (i + 1 < offsets.length && offsets[i + 1] <= offset) {
      i++;
    }
    return i + 1;
  }

  final code = lines
      .map((String l) => l.trimLeft().startsWith('//') ? ' ' * l.length : l)
      .join('\n');
  for (final match in RegExp(r'@Deprecated\(').allMatches(code)) {
    final open = match.end - 1;
    final close = _closing(code, open);
    found.add((
      line: lineOf(match.start),
      message: _stringLiterals(code.substring(open + 1, close)),
    ));
  }
  for (final match in RegExp(r'@deprecated\b').allMatches(code)) {
    found.add((line: lineOf(match.start), message: null));
  }
  return found;
}

/// The value of adjacent string literals, or null when [text] is anything
/// else.
String? _stringLiterals(String text) {
  final literal = RegExp(
    r"""\s*(r?)('(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*")\s*,?""",
  );
  final out = StringBuffer();
  var at = 0;
  while (at < text.length) {
    final m = literal.matchAsPrefix(text, at);
    if (m == null) {
      return text.substring(at).trim().isEmpty ? out.toString() : null;
    }
    final body = m.group(2)!.substring(1, m.group(2)!.length - 1);
    out.write(
      m.group(1)!.isNotEmpty
          ? body
          : body.replaceAllMapped(RegExp(r'\\(.)'), (Match e) => e.group(1)!),
    );
    at = m.end;
  }
  return out.toString();
}

// ------------------------------------------------- the shape of a type

/// Every type a snapshot declares as an `interface class`, abstract or not,
/// or as a `mixin class` without `base`, once each however many of its
/// libraries declare it.
///
/// Decision 5 of `tasks/1.0-api-review.md`: a type somebody outside
/// implements is an `abstract base class` with default bodies, because a
/// member added to an interface in a minor release breaks every one of its
/// implementations, and a member added to a base class with a body breaks
/// none.
///
/// **A mixin class without `base` is an interface too.** Code outside may
/// write `implements` against it as it may against an `interface class`,
/// and a member it gains then breaks that code whatever body it has. The
/// rule read only `interface class`, and `StepClock`, `LightEmitter`,
/// `KeyHolder` and `CollisionListener` sat outside it. A plain `mixin` is
/// not read: it declares what it adds to the class it is mixed into, and
/// the hook rules read it.
Set<String> interfaceClassesIn(String snapshot) => <String>{
  for (final library in parseApi(snapshot).values)
    for (final entry in library.declarations.entries)
      if (_isInterfaceClass(splitAnnotations(entry.value.header).rest))
        entry.key,
};

bool _isInterfaceClass(String bare) {
  final m = _modifiers(bare);
  if (bare.split(' ').skip(m.length).firstOrNull != 'class') return false;
  return m.contains('interface') ||
      (m.contains('mixin') && !m.contains('base'));
}

/// Every `abstract base` class [snapshot] declares that stands at an edge
/// of the engine: one extending `PlatformInterface`, which is a platform
/// call, or one with an instance member answering a `Future` or a `Stream`,
/// which is I/O or async work. Once each, however many of its libraries
/// declare it.
///
/// **The shape, not the name.** What makes a seam an edge is that what
/// stands behind it waits on something outside the process, and a member
/// that answers later is how a signature says so. A static member says
/// nothing about the implementations, and a getter of a function that
/// answers a `Future` is a callback handed around, not a wait.
Set<String> edgeSeamsIn(String snapshot) => <String>{
  for (final library in parseApi(snapshot).values)
    for (final entry in library.declarations.entries)
      if (_isEdgeSeam(entry.value)) entry.key,
};

bool _isEdgeSeam(ApiBlock block) {
  final bare = splitAnnotations(block.header).rest;
  final m = _modifiers(bare);
  if (!m.contains('abstract') || !m.contains('base')) return false;
  if (bare.split(' ').skip(m.length).firstOrNull != 'class') return false;
  if (RegExp(r'\bextends\s+PlatformInterface\b').hasMatch(bare)) return true;
  return block.members.any(_answersLater);
}

bool _answersLater(String member) {
  final rest = member.startsWith('abstract ')
      ? member.substring('abstract '.length)
      : member;
  if (!rest.startsWith('Future<') && !rest.startsWith('Stream<')) {
    return false;
  }
  // The type's own closing bracket, so a nested `Future<List<int>>` is read
  // whole; a function type after it is a callback, not an answer.
  var depth = 0;
  for (var i = rest.indexOf('<'); i < rest.length; i++) {
    if (rest[i] == '<') depth++;
    if (rest[i] == '>' && --depth == 0) {
      return !rest.substring(i + 1).trimLeft().startsWith('Function');
    }
  }
  return false;
}

/// Whether [snapshot] declares [fake] as a class a test can make — not
/// abstract — that stands in for [seam] the one way a `base` type allows:
/// `extends` it or mixes it in with `with`. An `implements` does not count,
/// and is what a `base` seam refuses outside its library anyway.
bool standsInFor(String snapshot, String fake, String seam) {
  for (final library in parseApi(snapshot).values) {
    final block = library.declarations[fake];
    if (block == null) continue;
    final bare = splitAnnotations(block.header).rest;
    final m = _modifiers(bare);
    if (m.contains('abstract') || m.contains('sealed')) continue;
    final clause = RegExp(
      r'\bclass\s+[\w$]+(?:<[^>]*>)?\s+(.*)$',
    ).firstMatch(bare)?.group(1);
    if (clause == null) continue;
    final inherited = clause.split(' implements ').first;
    if (!RegExp(r'^(?:extends|with)\b').hasMatch(inherited)) continue;
    if (RegExp('\\b${RegExp.escape(seam)}\\b').hasMatch(inherited)) {
      return true;
    }
  }
  return false;
}

/// The members [type] leaves for a class outside to write, by name: each
/// bodiless member of [type] and of every type above it that one of
/// [snapshots] declares, the nearest declaration deciding, so a member a
/// supertype leaves abstract and [type] gives a body is not one. Statics and
/// constructors are never inherited, and are not read. Empty when no
/// snapshot declares [type].
///
/// **Across snapshots, because a seam's parents are in other packages**:
/// `GenrePlugin` is `flutter3d_sim`'s and leaves `install` to the
/// `Flutter3dPlugin` of `flutter3d_plugin_api`.
Map<String, String> bodilessMembersOf(Iterable<String> snapshots, String type) {
  final declared = <String, ApiBlock>{
    for (final snapshot in snapshots.toList().reversed)
      for (final library in parseApi(snapshot).values) ...library.declarations,
  };
  final decided = <String, String?>{};
  final seen = <String>{};
  final queue = <String>[type];
  while (queue.isNotEmpty) {
    final name = queue.removeAt(0);
    final block = declared[name];
    if (!seen.add(name) || block == null) continue;
    for (final member in block.members) {
      final bare = splitAnnotations(member).rest;
      final key = memberName(member);
      if (bare.startsWith('static ') || _isConstructor(key, name)) continue;
      decided.putIfAbsent(
        key,
        () => bare.startsWith('abstract ') ? bare : null,
      );
    }
    queue.addAll(_supertypes(splitAnnotations(block.header).rest));
  }
  return <String, String>{
    for (final MapEntry(:key, :value) in decided.entries) key: ?value,
  };
}

/// The bodiless members [type] leaves to write in [current] that it did
/// not leave in [released], as their lines: a member new without a body,
/// or one whose body was taken away, here or in a type above it. Empty
/// when [released] does not declare [type], which then promised nothing.
///
/// **The one change to a base implemented outside that no version number
/// mends** (decision 6 of `tasks/1.0-stability.md`): every class written
/// against the release stops compiling, so the member comes with a default
/// body, or not at all.
List<String> bodilessMembersAdded(
  Iterable<String> released,
  Iterable<String> current,
  String type,
) {
  final promised = released.any(
    (String snapshot) => parseApi(snapshot).values.any(
      (ApiLibrary library) => library.declarations.containsKey(type),
    ),
  );
  if (!promised) return const <String>[];
  final before = bodilessMembersOf(released, type);
  return <String>[
    for (final MapEntry(:key, :value) in bodilessMembersOf(
      current,
      type,
    ).entries)
      if (!before.containsKey(key)) value,
  ]..sort();
}

/// Every type a snapshot declares as an `enum` or a `sealed` class, with
/// which of the two it is, once each however many of its libraries declare
/// it.
///
/// These are the closed sets: a value added to an enum, or a subtype added
/// to a sealed class, breaks every exhaustive `switch` written against it,
/// so neither can grow in a minor release.
Map<String, String> closedSetsIn(String snapshot) => <String, String>{
  for (final library in parseApi(snapshot).values)
    for (final entry in library.declarations.entries)
      entry.key: ?_closedSetKind(splitAnnotations(entry.value.header).rest),
};

String? _closedSetKind(String bare) {
  if (bare.startsWith('enum ')) return 'enum';
  final m = _modifiers(bare);
  if (m.contains('sealed') &&
      bare.split(' ').skip(m.length).firstOrNull == 'class') {
    return 'sealed';
  }
  return null;
}

/// Every type a snapshot declares, with the names it extends, implements and
/// mixes in, without their type arguments.
Map<String, Set<String>> supertypesIn(String snapshot) {
  final out = <String, Set<String>>{};
  for (final library in parseApi(snapshot).values) {
    for (final entry in library.declarations.entries) {
      final bare = splitAnnotations(entry.value.header).rest;
      if (!RegExp(r'^(?:\w+\s+)*class\s').hasMatch(bare)) continue;
      (out[entry.key] ??= <String>{}).addAll(_supertypes(bare));
    }
  }
  return out;
}

/// The exception types `dart:core`, `dart:async` and `dart:io` declare: a
/// type that reaches one of these is an exception.
const Set<String> kSdkExceptions = <String>{
  'Exception',
  'FormatException',
  'IOException',
  'TimeoutException',
  'FileSystemException',
  'HttpException',
  'SocketException',
  'IsolateSpawnException',
  'DeferredLoadException',
};

/// Each exception in [hierarchy] (from [supertypesIn], over every snapshot)
/// that breaks decision 4 of `tasks/1.0-api-review.md`, with why: one that
/// does not reach [root], one named `…Error`, which is kept for `Error`, or
/// (decision H) one under [root] not named `…Exception` — a `…Refused`, a
/// `…Failure`, a `…Trap` — unless [namedOtherwise] lists it.
///
/// [root] itself is the one type allowed to implement `Exception` directly.
List<(String, String)> exceptionsOutsideTheRoot(
  Map<String, Set<String>> hierarchy, {
  String root = 'Flutter3dException',
  Set<String> namedOtherwise = const <String>{},
}) {
  final isException = <String, bool>{};
  final reachesRoot = <String, bool>{};
  bool walk(String type, Map<String, bool> memo, bool Function(String) hit) {
    if (memo[type] case final known?) return known;
    memo[type] = false; // a cycle in a broken snapshot answers no
    final answer =
        hit(type) ||
        (hierarchy[type] ?? const <String>{}).any(
          (String s) => walk(s, memo, hit),
        );
    return memo[type] = answer;
  }

  return <(String, String)>[
    for (final type in hierarchy.keys.toList()..sort())
      if (walk(
        type,
        isException,
        kSdkExceptions.contains,
      )) ...<(String, String)>[
        if (!walk(type, reachesRoot, (String t) => t == root))
          (
            type,
            'is an exception that does not extend $root: catch-all code that '
                'reports what the engine refused never sees it. Extend one of '
                'the families in flutter3d_plugin_api (Flutter3dFormatException, '
                'CapabilityException, PluginException, ResourceException)',
          ),
        if (type.endsWith('Error'))
          (
            type,
            'is an exception named like an Error. `…Error` is kept for '
                'programmer mistakes that extend Error; name it `…Exception`',
          )
        else if (!type.endsWith('Exception') &&
            !namedOtherwise.contains(type) &&
            walk(type, reachesRoot, (String t) => t == root))
          (
            type,
            'is an exception not named `…Exception` (decision H): a type that '
                'is thrown says so in its name, so `on …Exception` reads as '
                'what it catches. Rename it, with a rename migration',
          ),
      ],
  ];
}

// ----------------------------------------------------------------- proofs

/// The proof that every detector in this file fires on what breaks its rule
/// and stays quiet on what only looks like it, as (detector, what went
/// wrong). Empty when all of them work. `proveDetectorsWork` runs it first.
///
/// The fixtures are invented names on purpose: the snapshots are real files
/// the rules read, and a proof written against one would be a claim about it.
List<(String, String)> proveApiDetectorsWork() {
  final broken = <(String, String)>[];
  const lib = 'library package:p/p.dart\n';
  Bump verdict(String before, String after) =>
      requiredBump(classifyApi('$lib\n$before', '$lib\n$after'));
  void expect(String what, Bump got, Bump want, String fixture) {
    if (got != want) broken.add((what, 'said ${got.name} for $fixture'));
  }

  // Breaks.
  expect(
    'api classifier',
    verdict('final class Ab\n', ''),
    Bump.major,
    'a declaration removed',
  );
  expect(
    'api classifier',
    verdict(
      'abstract interface class Ab\n  void f()\n',
      'abstract interface class Ab\n  void f()\n  void g()\n',
    ),
    Bump.major,
    'a member added to an interface outside code implements',
  );
  expect(
    'api classifier',
    verdict(
      'abstract base class Ab\n  void f()\n',
      'abstract base class Ab\n  abstract void g()\n  void f()\n',
    ),
    Bump.major,
    'a bodiless member added to a base class outside code extends',
  );
  expect(
    'api classifier',
    verdict('class Ab\n', 'final class Ab\n'),
    Bump.major,
    'a class made final',
  );
  expect(
    'api classifier',
    requiredBump(
      classifyApi(
        'library package:p/internal.dart\n\nfinal class Ab\n  void f()\n',
        'library package:p/internal.dart\n\nfinal class Ab\n',
      ),
    ),
    Bump.minor,
    'a member gone from a library outside semver, which a minor may change',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  Ab(Sink<String> this._s)\n',
      'final class Ab\n  Ab(Sink<int> this._s)\n',
    ),
    Bump.major,
    'the type of a private field a constructor sets changed',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  Ab(this._s, {required this.n})\n',
      'final class Ab\n  Ab(Map<String, int> this._s, {required this.n})\n',
    ),
    Bump.none,
    'a snapshot from before private formals carried their type, against one '
        'after',
  );
  expect(
    'api classifier',
    verdict('enum Ab\n  values: x, y\n', 'enum Ab\n  values: x, y, z\n'),
    Bump.major,
    'an enum value added: a switch over it is no longer exhaustive',
  );
  expect(
    'api classifier',
    verdict(
      'sealed class Ab\n\nfinal class Cd extends Ab\n',
      'sealed class Ab\n\nfinal class Cd extends Ab\n\n'
          'final class Ef extends Ab\n',
    ),
    Bump.major,
    'a new subtype of a sealed class',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  void f(int x)\n',
      'final class Ab\n  void f(int y)\n',
    ),
    Bump.major,
    'a parameter renamed',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  void f()\n',
      'final class Ab\n  @visibleForTesting void f()\n',
    ),
    Bump.major,
    'a member made @visibleForTesting',
  );
  expect(
    'api classifier',
    verdict(
      'export package:q/q.dart (whole library)\n  Ab\n  Cd\n',
      'export package:q/q.dart (whole library)\n  Ab\n',
    ),
    Bump.major,
    'a re-exported name dropped',
  );
  // A facade that re-exports a facade carries its re-exports one package
  // further, filtered by its own show list: a name added to that list
  // rewrites the line and lets nothing more through. Mutation: key the line
  // whole again, and it reads as one re-export gone and another new.
  expect(
    'api classifier',
    verdict(
      'export package:q/q.dart show Ab, Vec\n'
          '  Ab\n'
          '  export package:v/v.dart show Vec show Ab, Vec\n',
      'export package:q/q.dart show Ab, Cd, Vec\n'
          '  Ab\n'
          '  Cd\n'
          '  export package:v/v.dart show Vec show Ab, Cd, Vec\n',
    ),
    Bump.minor,
    'a name added to a facade over a facade',
  );
  expect(
    'api classifier',
    verdict(
      'export package:q/q.dart show Ab, Vec\n'
          '  Ab\n'
          '  export package:v/v.dart show Vec, Mat show Ab, Vec, Mat\n',
      'export package:q/q.dart show Ab, Vec\n'
          '  Ab\n'
          '  export package:v/v.dart show Vec, Mat show Ab, Vec\n',
    ),
    Bump.major,
    'a name a re-export one package further let through, dropped',
  );
  expect(
    'api classifier',
    verdict(
      'base class Ab\n  void f({int x = 1})\n',
      'base class Ab\n  void f({int x = 1, int y = 2})\n',
    ),
    Bump.major,
    'an optional parameter added to a method outside code may override',
  );

  // Additions, and what moves nothing.
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  void f()\n',
      'final class Ab\n  void f()\n  void g()\n',
    ),
    Bump.minor,
    'a member added to a final class',
  );
  expect(
    'api classifier',
    verdict(
      'abstract interface class Ab\n  void f()\n',
      'abstract interface class Ab\n  static const int k = 1\n  void f()\n',
    ),
    Bump.minor,
    'a static added to an interface: statics are not inherited',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  void f(int a, {int x = 1})\n',
      'final class Ab\n  void f(int a, {int x = 1, int y = 2})\n',
    ),
    Bump.minor,
    'an optional parameter added to a method nobody outside overrides',
  );
  expect(
    'api classifier',
    verdict(
      'final class Ab\n  void f(int a, {int x = 1})\n',
      'final class Ab\n  void f(int a, {int x = 1, required int y})\n',
    ),
    Bump.major,
    'a required parameter added, which every caller has to pass',
  );
  expect(
    'api classifier',
    verdict(
      "final class Ab\n  @Deprecated('Old.') void f()\n",
      "final class Ab\n  @Deprecated('Reworded.') void f()\n",
    ),
    Bump.none,
    'a deprecation message reworded',
  );
  expect(
    'api classifier',
    verdict('final class Ab\n', '@immutable final class Ab\n'),
    Bump.none,
    '@immutable on a class nobody outside may extend',
  );
  expect(
    'api classifier',
    verdict(
      'const Map<String, int> table = …\n',
      'const Map<String, int> table = …\n',
    ),
    Bump.none,
    'a constant too long to list, on both sides',
  );
  expect(
    'api classifier',
    verdict(
      'const Map<String, int> table = … (3 elements, 1a47e90b)\n',
      'const Map<String, int> table = … (4 elements, 9b04d2c7)\n',
    ),
    Bump.major,
    'a long constant whose digest moved',
  );
  expect(
    'api classifier',
    verdict(
      'const Map<String, int> table = …\n',
      'const Map<String, int> table = … (4 elements, 9b04d2c7)\n',
    ),
    Bump.none,
    'a bare elision from an older snapshot against a digest',
  );
  expect(
    'api classifier',
    verdict('final class Ab\n', 'class Ab\n'),
    Bump.minor,
    'a final class opened up',
  );
  // Why `LoopRegistry.addSystem` takes a `SystemSettings`: a field the settings
  // gain is an addition, the same growth as a parameter of the registry's
  // abstract method is a break, since the engine's registry is one outside
  // code may extend. Mutation: read a constructor's new optional parameter
  // as a change to an overridable member, and the first goes major.
  expect(
    'api classifier',
    verdict(
      'final class Sets\n'
          '  const Sets({List<String> after = const <String>[]})\n'
          '  final List<String> after\n',
      'final class Sets\n'
          '  const Sets({List<String> after = const <String>[], '
          'bool runIf = true})\n'
          '  final List<String> after\n'
          '  final bool runIf\n',
    ),
    Bump.minor,
    'a field added to a final settings class with a const constructor',
  );
  // A left shift in a default value is no type argument: read as one, it
  // swallowed every parameter after it into one, and a constructor that
  // only grew looked rewritten. Mutation: count `<<` as a bracket again.
  expect(
    'api classifier',
    verdict(
      'final class Body\n'
          '  Body({int layer = 1 << 0, Object? data})\n',
      'final class Body\n'
          '  Body({int layer = 1 << 0, Object? data, bool still = false})\n',
    ),
    Bump.minor,
    'a constructor with a shifted default that gained a parameter',
  );
  expect(
    'api classifier',
    verdict(
      'abstract base class Reg\n'
          '  abstract void add(String name, {Sets settings = const Sets()})\n',
      'abstract base class Reg\n'
          '  abstract void add(String name, {Sets settings = const Sets(), '
          'bool runIf = true})\n',
    ),
    Bump.major,
    'an optional parameter added to an abstract method of a base class '
        'outside code may extend',
  );

  // Names, which every pairing of an old line with a new one rests on.
  const names = <String, String>{
    'set width(double value)': 'width=',
    'double get width': 'width',
    'bool operator ==(Object other)': 'operator ==',
    'const Ab.named({int x = (1 + 2)})': 'Ab.named',
    'static const Ab k = Ab(1, f: g(2))': 'k',
    '(int, int) pair<T>(T value)': 'pair',
    '@Deprecated(\'Use (x).\') void f()': 'f',
    'abstract void Function(int) get callback': 'callback',
  };
  for (final entry in names.entries) {
    final got = memberName(entry.key);
    if (got != entry.value) {
      broken.add(('api member names', 'read "${entry.key}" as "$got"'));
    }
  }

  // Versions.
  const v100 = (major: 1, minor: 0, patch: 0);
  if (bumpIsEnough(Bump.major, v100, (major: 1, minor: 1, patch: 0))) {
    broken.add(('api versions', 'called 1.1.0 enough for a break from 1.0.0'));
  }
  if (!bumpIsEnough(Bump.major, v100, (major: 2, minor: 0, patch: 0))) {
    broken.add(('api versions', 'refused 2.0.0 for a break from 1.0.0'));
  }
  if (bumpIsEnough(Bump.minor, v100, (major: 1, minor: 0, patch: 1))) {
    broken.add(('api versions', 'called a patch enough for an addition'));
  }
  if (!bumpIsEnough(
    Bump.major,
    (major: 0, minor: 9, patch: 0),
    (major: 0, minor: 10, patch: 0),
  )) {
    broken.add(('api versions', 'refused 0.10.0 for a break from 0.9.0'));
  }

  // Pre-releases, in semver's order: read as their three numbers they were
  // the release they precede, so a `^1.0.0` looked like it admitted
  // `1.0.0-rc.1` and `v1.0.0-rc.1` tied with `v1.0.0` as the newest tag.
  for (final (lower, higher) in const <(String, String)>[
    ('1.0.0-rc.1', '1.0.0'),
    ('0.9.0', '1.0.0-rc.1'),
    ('1.0.0-rc.1', '1.0.0-rc.2'),
    ('1.0.0-rc.9', '1.0.0-rc.10'),
    ('1.0.0-rc', '1.0.0-rc.1'),
    ('1.0.0-1', '1.0.0-rc'),
  ]) {
    if ((compareVersionTexts(lower, higher) ?? 0) >= 0 ||
        (compareVersionTexts(higher, lower) ?? 0) <= 0) {
      broken.add(('pre-release order', 'did not put $lower below $higher'));
    }
  }
  if (compareVersionTexts('1.0.0+1', '1.0.0') != 0) {
    broken.add(('pre-release order', 'read a build number as a pre-release'));
  }
  for (final (asked, declared, admits) in const <(String, String, bool)>[
    ('1.0.0-rc.1', '1.0.0-rc.1', true),
    ('1.0.0-rc.1', '1.0.0', true),
    ('1.0.0-rc.1', '1.4.2', true),
    ('1.0.0', '1.0.0-rc.1', false),
    ('1.0.0-rc.1', '2.0.0', false),
    ('0.4.0', '0.4.1', true),
    ('0.4.0', '0.5.0', false),
    ('1.2.0', '1.1.9', false),
  ]) {
    if (caretAdmits(asked, declared) != admits) {
      broken.add((
        'caret',
        '${admits ? 'refused' : 'admitted'} $declared under ^$asked',
      ));
    }
  }
  if (!bumpIsEnoughFrom(Bump.major, '1.0.0-rc.1', '1.0.0')) {
    broken.add(('api versions', 'refused 1.0.0 for a break from 1.0.0-rc.1'));
  }
  if (bumpIsEnoughFrom(Bump.minor, '1.0.0-rc.1', '1.0.0-rc.1')) {
    broken.add(('api versions', 'called an unmoved pre-release enough'));
  }
  if (bumpIsEnoughFrom(Bump.major, '1.0.0', '1.1.0')) {
    broken.add(('api versions', 'called 1.1.0 enough for a break from 1.0.0'));
  }
  // The next publication: nothing compared while its number is not chosen,
  // the full comparison once it is, a number below the tag included.
  for (final (next, current, quiet) in <(String?, String, bool)>[
    (null, '1.0.0-rc.1', true),
    ('1.0.0-rc.2', '1.0.0-rc.2', true),
    ('0.9.0', '1.0.0-rc.1', false),
    ('1.0.0-rc.1', '1.0.0-rc.1', false),
    ('1.0.0-rc.2', '1.0.0-rc.1', false),
  ]) {
    final problem = publicationVersionProblem(
      Bump.major,
      '1.0.0-rc.1',
      current,
      next,
    );
    if ((problem == null) != quiet) {
      broken.add((
        'next publication',
        '${quiet ? 'asked for' : 'let through'} a break from 1.0.0-rc.1 at '
            '$current with the next publication ${next ?? 'not chosen'}',
      ));
    }
  }
  // The named allowances: only the member listed, only in its package, only
  // under a larger build number of the same pre-release.
  const listed = ApiChange(
    'package:flutter3d_core/flutter3d_core.dart',
    'ComputeStep',
    'ComputeStep.demand is gone',
    Bump.major,
  );
  const unlisted = ApiChange(
    'package:flutter3d_core/flutter3d_core.dart',
    'ComputeStep',
    'ComputeStep.record is gone',
    Bump.major,
  );
  for (final (package, change, from, to, allowed)
      in <(String, ApiChange, String, String, bool)>[
        ('flutter3d_core', listed, '1.0.0-rc.1', '1.0.0-rc.1+1', true),
        ('flutter3d_core', unlisted, '1.0.0-rc.1', '1.0.0-rc.1+1', false),
        ('flutter3d_hardware', listed, '1.0.0-rc.1', '1.0.0-rc.1+1', false),
        ('flutter3d_core', listed, '1.0.0-rc.1', '1.0.0-rc.1', false),
        ('flutter3d_core', listed, '1.0.0', '1.0.0+1', false),
      ]) {
    if (allowedUnderBuild(package, change, from, to) != allowed) {
      broken.add((
        'build allowances',
        '${allowed ? 'refused' : 'let through'} "${change.what}" in $package '
            'from $from to $to',
      ));
    }
  }

  // The CHANGELOG label.
  const section =
      '\n- **Breaking: `Ab.f` takes a count.** Callers pass one.\n\n'
      '- **Not breaking: `Cd` is new.**\n\n'
      '**Breaking:** `Ef` is gone; use\n  `Gh`.\n';
  final breaks = <ApiChange>[
    const ApiChange('package:p/p.dart', 'Ab', 'changed', Bump.major),
    const ApiChange('package:p/p.dart', 'Ef', 'gone', Bump.major),
    const ApiChange('package:p/p.dart', 'Cd', 'gone', Bump.major),
  ];
  final unnamed = unnamedBreaks(breaks, section);
  if (unnamed.length != 1 || unnamed.single != 'Cd') {
    broken.add((
      'changelog label',
      'found $unnamed unnamed, where only `Cd` is outside a Breaking entry',
    ));
  }
  if (breakingEntries('\n- **Fixed:** a break in the loader.\n').isNotEmpty) {
    broken.add(('changelog label', 'read the word "break" as the label'));
  }

  // Deprecations.
  const v090 = (major: 0, minor: 9, patch: 0);
  const good = 'Use g(). Deprecated in 1.1.0, removed in 2.0.0.';
  if (deprecationProblem(good, v090) != null) {
    broken.add(('deprecation message', 'refused "$good"'));
  }
  for (final bad in <String>[
    'Use g() instead.',
    'Deprecated in 1.0.0, removed in 2.0.0.',
    'Use g(). Deprecated in 1.0.0, removed in 1.5.0.',
    'Use g(). Deprecated in 1.0.0, removed in 1.0.0.',
    // Inside the release that sets the 1.x API (item 79).
    'Use g(). Deprecated in 1.0.0, removed in 2.0.0.',
  ]) {
    if (deprecationProblem(bad, v090) == null) {
      broken.add(('deprecation message', 'accepted "$bad"'));
    }
  }
  if (deprecationProblem(good, (major: 2, minor: 0, patch: 0)) == null) {
    broken.add(('deprecation message', 'accepted one overdue for removal'));
  }
  final found = deprecationsIn(
    "/// Not this: @Deprecated('x')\n"
    'class Ab {\n'
    '  @Deprecated(\n'
    "    'Use g(). '\n"
    "    'Deprecated in 1.1.0, removed in 2.0.0.',\n"
    '  )\n'
    '  void f() {}\n'
    '  @deprecated\n'
    '  void h() {}\n'
    '}\n',
  );
  if (found.length != 2 ||
      found.first.line != 3 ||
      found.first.message != good ||
      found.last.message != null) {
    broken.add((
      'deprecation scan',
      'read $found from one dated deprecation, one bare @deprecated and a '
          'doc comment',
    ));
  }

  // Hooks that take a list. The traps are the four headers a hook can have
  // besides `abstract base class`, a callback a factory takes, a typedef, a
  // deprecated method, and the shapes that are fine: one parameter, a
  // getter, a callback of one, a final class, a record typedef. Mutation:
  // drop `isHookHeader`'s mixin arms and the mixin classes and the mixins
  // go quiet; drop the function-type scan and the factory and the typedef
  // do.
  final hooks = wideHooksIn(
    '${lib}abstract base class Ab\n'
    '  abstract void f(int a, int b)\n'
    '  abstract void g(int a)\n'
    '  int get h\n'
    '  const factory Ab.of({required int Function(Object? d, int v) read, void Function(int a) one})\n'
    '  @Deprecated(\'x\') void old(int a, {int b})\n'
    'abstract base mixin class Cd\n'
    '  void e(int a, int b, int c)\n'
    'base mixin Ef\n'
    '  void k(int a, [int b])\n'
    '  void spawn(void Function(Object w, int e) build)\n'
    'abstract mixin class Op\n'
    '  void q(int a, int b)\n'
    'mixin Rs on Ab\n'
    '  bool t(int a, int b)\n'
    'final class Gh\n'
    '  void m(int a, int b)\n'
    '  void each(void Function(int a, int b) visit)\n'
    '  const Gh({this.on, required void Function(Map<String, Object?> a) run})\n'
    '  final void Function(int a, int b)? on\n'
    '  final void Function(OpContext c)? fine\n'
    'typedef Ij = void Function(int a, int b)\n'
    'typedef Kl = void Function(int a)\n'
    'typedef Mn = ({int a, int b})\n'
    'abstract base class Pq\n'
    '  abstract void c(PqContext context)\n'
    '  abstract void s(List<String> names)\n'
    '  abstract Future<int> r()\n'
    '  void close()\n',
  );
  final wide = <String>{
    for (final w in hooks.wide)
      w.member.isEmpty ? w.type : '${w.type}.${w.member}',
  };
  const fires = <String>{
    'Ab.f',
    'Ab.of',
    'Ab.old',
    'Cd.e',
    'Ef.k',
    'Ef.spawn',
    'Op.q',
    'Rs.t',
    'Ij',
    'Gh.on',
  };
  for (final name in fires.difference(wide)) {
    broken.add(('hook shape', 'did not fire on $name: read $wide'));
  }
  for (final name in wide.difference(fires)) {
    broken.add((
      'hook shape',
      'fired on $name, which takes one parameter, is no method, is no hook '
          'or is a final class\'s method',
    ));
  }
  if (!hooks.seen.containsAll(<String>{'Ab', 'Ab.g', 'Cd', 'Ef', 'Kl'}) ||
      hooks.seen.contains('Gh')) {
    broken.add((
      'hook shape',
      'saw ${hooks.seen}, where every hook, its methods and every typedef '
          'are seen and a final class is not',
    ));
  }
  // One value, not a context. Mutation: read every one-parameter hook as
  // fine again, and `Ab.g`, `Kl`, `Gh.run` and `Pq.s` go quiet; read a
  // context's name as a value, and `Pq.c` and `Gh.fine` fire.
  final values = <String>{
    for (final v in hooks.value)
      v.member.isEmpty ? v.type : '${v.type}.${v.member}',
  };
  const valued = <String>{'Ab.g', 'Kl', 'Gh.run', 'Pq.s', 'Ab.of'};
  if (!values.containsAll(valued) || values.length != valued.length) {
    broken.add((
      'hook values',
      'read $values, where $valued are handed one value and a context or a '
          'method of a final class is not',
    ));
  }

  // An engine type that is not a context. Mutation: read any type of the
  // engine's as a context again, and `St.kernel` and `St.bounds` go quiet;
  // read a declared context or a context by its name as a value, and
  // `St.listed` or `St.frame` fire.
  final narrowed = wideHooksIn(
    '${lib}abstract base class St\n'
    '  abstract int kernel(ShadowSettings settings)\n'
    '  abstract int bounds(CameraView view)\n'
    '  abstract int frame(StFrame frame)\n'
    '  abstract int listed(Mind mind)\n',
    contexts: <String>{'Mind'},
  );
  final engineValues = <String>{
    for (final v in narrowed.value) '${v.type}.${v.member}',
  };
  if (engineValues.length != 2 ||
      !engineValues.containsAll(<String>{'St.kernel', 'St.bounds'}) ||
      !narrowed.handed.containsAll(<String>{'ShadowSettings', 'Mind'})) {
    broken.add((
      'hook contexts',
      'read $engineValues, where a settings value and a view are no '
          'contexts and a frame and a declared type are',
    ));
  }

  // Handed nothing. Mutation: read every method with no parameter, and
  // `Pq.close`, which has a body nobody need write, fires; read none, and
  // `Pq.r` goes quiet.
  final bare = <String>{for (final b in hooks.bare) '${b.type}.${b.member}'};
  if (bare.length != 1 || !bare.contains('Pq.r')) {
    broken.add((
      'hooks handed nothing',
      'read $bare, where only a bodiless method with no parameter is one',
    ));
  }

  // Bases implemented outside. Mutation: read only [type]'s own block and
  // the member its parent gains is missed; let the first declaration lose
  // to a later one and a body the type gives is read as abstract; read
  // constructors and a factory reads as a member to write.
  const root = '${lib}abstract base class Root\n  abstract void a()\n';
  const seam =
      'abstract base class Seam extends Root\n'
      '  Seam()\n  static void s()\n  void b()\n';
  List<String> added(String before, String after) =>
      bodilessMembersAdded(<String>[before], <String>[after], 'Seam');
  for (final (fixture, before, after) in <(String, String, String)>[
    ('a bodiless member', '$root$seam', '$root$seam  abstract void c()\n'),
    (
      'a body taken away',
      '$root$seam',
      '$root${seam.replaceFirst('  void b()', '  abstract void b()')}',
    ),
    (
      'a bodiless member on the parent',
      '$root$seam',
      '$root  abstract void d()\n$seam',
    ),
  ]) {
    if (added(before, after).length != 1) {
      broken.add((
        'bases implemented outside',
        'missed $fixture: ${added(before, after)}',
      ));
    }
  }
  for (final (fixture, before, after) in <(String, String, String)>[
    ('a member with a body', '$root$seam', '$root$seam  void c()\n'),
    (
      'a static and a constructor',
      '$root$seam',
      '$root$seam  static void t()\n  factory Seam.other()\n',
    ),
    (
      'a parent member the seam gives a body',
      '$root$seam',
      '$root  abstract void b()\n$seam',
    ),
    (
      'a seam the release did not have',
      root,
      '$root$seam  abstract void c()\n',
    ),
  ]) {
    if (added(before, after).isNotEmpty) {
      broken.add((
        'bases implemented outside',
        'fired on $fixture: ${added(before, after)}',
      ));
    }
  }

  // Interfaces. Mutation: drop the `interface` test and every base class is
  // reported; match the word anywhere and a member named `interfaceName` is;
  // read `interface` alone and the mixin classes without `base` (the shape
  // `StepClock` and `LightEmitter` escaped through) are missed; drop the
  // `base` test and a base mixin class is reported.
  final interfaces = interfaceClassesIn(
    '${lib}abstract interface class Ab\n  void f()\n'
    'interface class Cd\n'
    'abstract base class Ef\n  String get interfaceName\n'
    'sealed class Gh\n'
    'abstract mixin class Ij\n  double get alpha\n'
    'mixin class Kl\n'
    'abstract base mixin class Mn\n'
    'base mixin class Op\n'
    'mixin Qr on Object\n'
    'library package:p/q.dart\nabstract interface class Ab\n',
  );
  if (!interfaces.containsAll(<String>{'Ab', 'Cd', 'Ij', 'Kl'})) {
    broken.add((
      'interface classes',
      'missed one of an abstract and a plain interface class, or an abstract '
          'and a plain mixin class without base: $interfaces',
    ));
  }
  if (interfaces.length != 4) {
    broken.add((
      'interface classes',
      'found $interfaces, where a base class, a sealed class, a base mixin '
          'class, a plain mixin and a member named interfaceName are not '
          'interfaces and a name declared in two libraries is one type',
    ));
  }

  // Edge seams. Mutation: drop the `base` test and an abstract interface
  // with a future is one; drop the static skip and a base class whose only
  // future is a static factory is; read any `Future` prefix and a getter of a
  // callback answering one is; drop the `PlatformInterface` test and a
  // platform with no future is missed; drop the nesting and
  // `Future<List<int>>` is read as a callback.
  final edges = edgeSeamsIn(
    '${lib}abstract base class Ab\n  abstract Future<void> f()\n'
    'abstract base class Cd\n  Stream<int> get s\n'
    'abstract base class Ef extends PlatformInterface\n  abstract bool get b\n'
    'abstract base class Gh\n  static Future<Gh> open()\n  void g()\n'
    'abstract interface class Ij\n  abstract Future<void> f()\n'
    'abstract base class Kl\n  Future<void> Function() get onDone\n'
    'final class Mn\n  Future<void> close()\n'
    'abstract base mixin class Op\n  abstract Future<List<int>> read()\n'
    'library package:p/q.dart\nabstract base class Ab\n  Future<void> f()\n',
  );
  if (!edges.containsAll(<String>{'Ab', 'Cd', 'Ef', 'Op'}) ||
      edges.length != 4) {
    broken.add((
      'edge seams',
      'found $edges, where a base class or base mixin class with a future, a '
          'stream or a platform behind it is an edge, and an interface, a '
          'final class, a static factory and a callback getter are not',
    ));
  }

  // Fakes. Mutation: accept `implements` and `Qr` stands in; accept an
  // abstract class and `St` does; match the name anywhere and `Uv`, which
  // extends `AbFoo`, does; read only `extends` and `Wx`, which mixes the
  // seam in, is missed.
  const fakes =
      '${lib}final class Pq extends Ab\n'
      'final class Qr implements Ab\n'
      'abstract base class St extends Ab\n'
      'final class Uv extends AbFoo\n'
      'final class Wx with Ab\n'
      'final class Yz<T> extends Ab with Other\n';
  final standing = <String>{
    for (final name in <String>['Pq', 'Qr', 'St', 'Uv', 'Wx', 'Yz', 'Missing'])
      if (standsInFor(fakes, name, 'Ab')) name,
  };
  if (standing.length != 3 ||
      !standing.containsAll(<String>{'Pq', 'Wx', 'Yz'})) {
    broken.add((
      'edge fakes',
      'found $standing standing in for Ab, where only a concrete class that '
          'extends it or mixes it in does',
    ));
  }

  // Closed sets. Mutation: drop the `class` test and a `sealed mixin` is
  // reported; match `sealed` anywhere and a member named `sealedAt` is; read
  // `enum` without the space and `enumerate` is.
  final closedSets = closedSetsIn(
    '${lib}enum Ab\n  values: a, b\n'
    'sealed class Cd\n'
    'abstract base class Ef\n  bool get sealedAt\n'
    'final class Gh\n  static const List<Gh> values\n'
    'sealed mixin Ij\n'
    'enumerate Kl\n'
    'library package:p/q.dart\nenum Ab\n  values: a, b\n',
  );
  if (closedSets.length != 2 ||
      closedSets['Ab'] != 'enum' ||
      closedSets['Cd'] != 'sealed') {
    broken.add((
      'closed sets',
      'found $closedSets, where only an enum and a sealed class are closed '
          'sets, a class with constants and a base class are not, and a '
          'name declared in two libraries is one type',
    ));
  }

  // Exceptions. The traps are the chain (a leaf two steps below the root),
  // an SDK exception that is not `Exception` itself, and an `Error` that is
  // not an exception at all.
  final outside = exceptionsOutsideTheRoot(
    supertypesIn(
      '${lib}abstract base class Flutter3dException implements Exception\n'
      'abstract base class Flutter3dFormatException extends Flutter3dException\n'
      'final class GoodException extends Flutter3dFormatException\n'
      'final class LooseException implements Exception\n'
      'final class ParseException extends FormatException\n'
      'final class OddError extends Flutter3dFormatException\n'
      'final class FineError extends Error\n'
      'final class Plain<T extends Object>\n'
      'final class LevelRefused extends Flutter3dFormatException\n'
      'final class KnownTrap extends Flutter3dFormatException\n',
    ),
    namedOtherwise: const <String>{'KnownTrap'},
  );
  final flagged = <String>{for (final (name, _) in outside) name};
  for (final name in <String>[
    'LooseException',
    'ParseException',
    'OddError',
    'LevelRefused',
  ]) {
    if (!flagged.contains(name)) {
      broken.add(('exception root', 'did not fire on $name'));
    }
  }
  for (final name in <String>[
    'Flutter3dException',
    'Flutter3dFormatException',
    'GoodException',
    'FineError',
    'Plain',
    'KnownTrap',
  ]) {
    if (flagged.contains(name)) {
      broken.add((
        'exception root',
        'fired on $name, which is the root, under it, or not an exception',
      ));
    }
  }

  // The plugin API's number. The traps are a registry in another package
  // (read), another type there (not read), and the number itself. Mutation:
  // read every change of every package, and the new `Ab` of `q` counts;
  // read no registry outside `whole`, and `Cd`'s new member does not.
  final grown = pluginApiChanges(
    released: <String, String>{
      'p':
          '${lib}final class PluginApiVersion\n'
          '  static const PluginApiVersion current = PluginApiVersion(1, 0)\n',
      'q': '${lib}abstract base class Cd extends PluginRegistry\n  void a()\n',
    },
    current: <String, String>{
      'p':
          '${lib}final class PluginApiVersion\n'
          '  static const PluginApiVersion current = PluginApiVersion(1, 0)\n'
          'final class Ef\n',
      'q':
          '${lib}abstract base class Cd extends PluginRegistry\n  void a()\n'
          '  void b()\nfinal class Ab\n',
    },
    whole: const <String>{'p'},
  );
  // A context a hook is handed grows: it counts; another type there does
  // not. Mutation: drop `hooks` from the filter, and `GhContext` is missed.
  grown.addAll(
    pluginApiChanges(
      released: <String, String>{
        'r':
            '${lib}abstract interface class GhContext\n  int get a\n'
            'final class Ij\n  int get a\n',
      },
      current: <String, String>{
        'r':
            '${lib}abstract interface class GhContext\n  int get a\n'
            '  int get b\nfinal class Ij\n  int get a\n  int get b\n',
      },
      whole: const <String>{},
      hooks: const <String>{'GhContext'},
    ),
  );
  final grownNames = <String>{for (final c in grown) c.subject};
  if (!grownNames.containsAll(<String>{'Ef', 'Cd', 'GhContext'}) ||
      grownNames.contains('Ab') ||
      grownNames.contains('Ij')) {
    broken.add((
      'plugin API growth',
      'read $grownNames, where a new type of a whole package, a registry '
          'and a hook context elsewhere grew and another type elsewhere '
          'does not count',
    ));
  }
  final hookTable = pluginHookTableTypes(
    '## Hooks\n\n| Hook | Handed | Section |\n|---|---|---|\n'
    '| `RenderNode.setup`, `execute` | `FrameGraphBuilder`, `RenderFrame` '
    '| [render](#r) |\n'
    '| `GenrePlugin.stepSimulation` | `GenreStepContext<S>` | [x](#x) |\n'
    '| `EventCodec.decode` | `EventDecodeContext` (`data`) | [b](#b) |\n'
    '\nAfter the table, `NotAHook`.\n',
  );
  const tableWants = <String>{
    'RenderNode',
    'FrameGraphBuilder',
    'RenderFrame',
    'GenrePlugin',
    'GenreStepContext',
    'EventCodec',
    'EventDecodeContext',
  };
  if (hookTable.length != tableWants.length ||
      !hookTable.containsAll(tableWants)) {
    broken.add((
      'plugin API hook table',
      'read $hookTable from the hook table, where it names $tableWants',
    ));
  }
  if (pluginApiVersionIn(
        '${lib}final class PluginApiVersion\n'
        '  static const PluginApiVersion current = PluginApiVersion(1, 2)\n',
      ) !=
      '1.2') {
    broken.add(('plugin API growth', 'did not read `current` as 1.2'));
  }
  return broken;
}

/// The name and the parameter count of [member], a member line of a
/// snapshot, when it is an instance method a subclass could override —
/// null for a getter, a setter, an operator, a constructor, a factory, a
/// static member or a field.
({String name, int parameters})? hookMethodIn(String member) {
  var line = member.trim();
  if (line.startsWith('static ') ||
      line.startsWith('factory ') ||
      line.startsWith('const ') ||
      line.startsWith('final ') ||
      line.startsWith('late ') ||
      line.startsWith('external ') ||
      line.startsWith('@')) {
    return null;
  }
  if (line.startsWith('abstract ')) line = line.substring('abstract '.length);
  final open = line.indexOf('(');
  if (open < 0) return null;
  var head = line.substring(0, open).trim();
  // A generic method's type parameters, `register<T extends Object>`, are
  // not part of its name.
  if (head.endsWith('>')) {
    var depth = 0;
    for (var i = head.length - 1; i >= 0; i--) {
      if (head[i] == '>') depth++;
      if (head[i] == '<') depth--;
      if (depth == 0) {
        head = head.substring(0, i).trim();
        break;
      }
    }
  }
  if (head.contains(' get ') ||
      head.contains(' set ') ||
      head.startsWith('set ') ||
      head.contains('operator')) {
    return null;
  }
  final words = head.split(RegExp(r'\s+'));
  // A constructor has no return type: its head is its class's name alone.
  if (words.length < 2) return null;
  final name = words.last;
  // The parameter list, to its matching close.
  var depth = 0;
  var close = -1;
  for (var i = open; i < line.length; i++) {
    final c = line[i];
    if (c == '(' || c == '[' || c == '{' || c == '<') depth++;
    if (c == ')' || c == ']' || c == '}' || c == '>') depth--;
    if (depth == 0) {
      close = i;
      break;
    }
  }
  if (close < 0) return null;
  return (
    name: name,
    parameters: _parameterCount(line.substring(open + 1, close)),
  );
}

/// The number of parameters in [inside], the text between a parameter
/// list's parentheses.
int _parameterCount(String inside) {
  // Parameters at the top level, the `{` and `[` that open the optional
  // ones read as a group rather than as a nesting: a brace that starts a
  // slot is the group's, one inside a default value is the value's.
  var count = 0;
  var depth = 0;
  var group = false;
  final token = StringBuffer();
  for (var i = 0; i < inside.length; i++) {
    final c = inside[i];
    if (depth == 0 &&
        !group &&
        (c == '{' || c == '[') &&
        token.toString().trim().isEmpty) {
      group = true;
      continue;
    }
    if (depth == 0 && group && (c == '}' || c == ']')) {
      group = false;
      continue;
    }
    if ('(<{['.contains(c)) depth++;
    if (')>}]'.contains(c)) depth--;
    if (c == ',' && depth == 0) {
      if (token.toString().trim().isNotEmpty) count++;
      token.clear();
      continue;
    }
    token.write(c);
  }
  if (token.toString().trim().isNotEmpty) count++;
  return count;
}

/// The parameter count of every function type written in [text], a
/// snapshot line, in the order they appear: `T? Function(Object? data, int
/// version)` is 2, and a function type nested in another's parameters is
/// counted too.
List<int> functionTypeArities(String text) => <int>[
  for (final f in functionTypesIn(text)) f.parameters,
];

/// Every function type written in [text], a snapshot line, in the order
/// they appear: its parameter count, the type of its parameter when it has
/// exactly one (null otherwise), and the name it is declared under, the
/// field, getter or parameter that holds it (`''` where nothing names it, a
/// return type or a type argument).
List<({int parameters, String? only, String name})> functionTypesIn(
  String text,
) {
  final found = <({int parameters, String? only, String name})>[];
  for (final match in RegExp(r'(?<![\w$])Function\s*\(').allMatches(text)) {
    final open = match.end - 1;
    final close = _closingOf(text, open);
    if (close < 0) continue;
    final inside = text.substring(open + 1, close);
    final parameters = _parameterCount(inside);
    found.add((
      parameters: parameters,
      only: parameters == 1 ? parameterTypeOf(inside) : null,
      name: _nameAfter(text, close + 1),
    ));
  }
  return found;
}

/// The index of the bracket that closes the one at [open] in [text], or -1.
int _closingOf(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if ('(<{['.contains(c)) depth++;
    if (')>}]'.contains(c)) depth--;
    if (depth == 0) return i;
  }
  return -1;
}

/// The name declared after a function type that ends before [from]: the
/// next identifier, past a `?`, a `get` and any function type the first one
/// is the return type of. `''` where a `,`, a `)` or a `>` comes first.
String _nameAfter(String text, int from) {
  var i = from;
  while (i < text.length) {
    final c = text[i];
    if (c == '?' || c == ' ') {
      i++;
      continue;
    }
    final word = RegExp(r'^[A-Za-z_$][\w$]*').stringMatch(text.substring(i));
    if (word == null) return '';
    if (word == 'Function') {
      final open = text.indexOf('(', i);
      final close = open < 0 ? -1 : _closingOf(text, open);
      if (close < 0) return '';
      i = close + 1;
      continue;
    }
    if (word == 'get') {
      i += word.length;
      continue;
    }
    // A constructor's `this._name` is a private named parameter: a caller
    // passes it as `name`.
    if (word == 'this' && text.startsWith('.', i + word.length)) {
      final field = RegExp(
        r'^[A-Za-z_$][\w$]*',
      ).stringMatch(text.substring(i + word.length + 1));
      if (field == null) return '';
      return field.startsWith('_') ? field.substring(1) : field;
    }
    return word;
  }
  return '';
}

/// The type of the one parameter written in [inside], the text between a
/// parameter list's parentheses: `Map<String, Object?>` for `Map<String,
/// Object?> arguments`, `int` for a bare `int`, `Foo` for `{required Foo
/// foo}`. A default value and the `?` of a nullable type are dropped.
String parameterTypeOf(String inside) {
  var text = inside.trim();
  if (text.startsWith('{') || text.startsWith('[')) {
    text = text.substring(1, text.length - 1).trim();
  }
  final assign = text.indexOf('=');
  if (assign >= 0) text = text.substring(0, assign).trim();
  text = text.replaceFirst(RegExp(r'^(required|covariant)\s+'), '');
  if (text.startsWith('this.') || text.startsWith('super.')) return text;
  // The name is the last word at the top level; a type written alone, as a
  // function type's parameters may be, is all type.
  var depth = 0;
  var lastSpace = -1;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if ('(<{['.contains(c)) depth++;
    if (')>}]'.contains(c)) depth--;
    if (c == ' ' && depth == 0) lastSpace = i;
  }
  final type = lastSpace < 0 ? text : text.substring(0, lastSpace).trim();
  return type.endsWith('?') ? type.substring(0, type.length - 1) : type;
}

/// Whether [type], a parameter's type as [parameterTypeOf] reads it, is a
/// value that cannot gain members: a number, a string, a flag, a
/// collection, bytes, a vector, `Object`, a type parameter, a record or a
/// function. A hook handed one of these can never be handed more without a
/// second parameter, where a type of the engine's own (`LoopContext`,
/// `Activation`, `Mind`) grows by members.
bool isValueParameterType(String type) {
  final bare = type.trim();
  if (bare.startsWith('(') || bare.contains('Function')) return true;
  final name = RegExp(r'^[\w$]+').stringMatch(bare) ?? bare;
  return _valueTypeNames.contains(name) || RegExp(r'^[A-Z]$').hasMatch(name);
}

/// Whether [type], a parameter's type as [parameterTypeOf] reads it, is a
/// context the engine makes for the call: a type of its own whose name says
/// so (`…Context`, `…Frame`, `…Request`, `…Probe`, `…Builder`, `…Call`) or
/// one [contexts] lists. Anything else a hook is handed one of is not the
/// hook's to grow, however much it can gain: a member added to
/// `ShadowSettings` so a technique can learn more is an application
/// setting, and one added to `GraphicsDevice` is the hardware interface.
bool isContextParameterType(String type, Set<String> contexts) {
  final bare = type.trim();
  if (isValueParameterType(bare)) return false;
  final name = RegExp(r'^[\w$]+').stringMatch(bare) ?? bare;
  return contexts.contains(name) ||
      RegExp(r'(Context|Frame|Request|Probe|Builder|Call)$').hasMatch(name);
}

const Set<String> _valueTypeNames = <String>{
  'int',
  'double',
  'num',
  'bool',
  'String',
  'Object',
  'dynamic',
  'List',
  'Map',
  'Set',
  'Iterable',
  'Uint8List',
  'Uint16List',
  'Uint32List',
  'Int32List',
  'Float32List',
  'Float64List',
  'ByteData',
  'Duration',
  'DateTime',
  'Uri',
  'Vector2',
  'Vector3',
  'Vector4',
  'Matrix3',
  'Matrix4',
  'Quaternion',
  'Aabb3',
};

/// Whether [header], a snapshot's declaration line, declares a type an
/// outside author extends or mixes in: an `abstract base class`, an
/// `abstract base mixin class`, an `abstract mixin class`, a `base mixin`
/// or a `mixin`.
bool isHookHeader(String header) =>
    header.startsWith('abstract base class ') ||
    header.startsWith('abstract base mixin class ') ||
    header.startsWith('abstract mixin class ') ||
    header.startsWith('base mixin ') ||
    header.startsWith('mixin ');

/// The bodiless members the hook type [name] inherits from the closed
/// classes it opens, read from [declared]: those of each parent up its
/// `extends` chain that is not a hook itself, until one is, and that the
/// hook does not declare again.
///
/// **An outside author implements them as surely as the hook's own.**
/// `PluginCommand` is an `abstract base class` opening `DocumentCommand`,
/// an `abstract final` hierarchy the rules leave alone; the snapshot lists
/// `apply(Editing)` on the parent only, so a rule reading the hook's own
/// members never saw the method every editor plugin writes.
List<String> openedAbstractMembers(
  String name,
  Map<String, ApiBlock> declared,
) {
  final hook = declared[name];
  if (hook == null) return const <String>[];
  final own = <String>{for (final member in hook.members) memberNameIn(member)};
  final inherited = <String>[];
  var parent = RegExp(r'\bextends\s+(\w+)').firstMatch(hook.header)?[1];
  final visited = <String>{};
  while (parent != null && visited.add(parent)) {
    final block = declared[parent];
    if (block == null || isHookHeader(block.header)) break;
    for (final member in block.members) {
      final rest = splitAnnotations(member).rest;
      if (!rest.startsWith('abstract ')) continue;
      if (own.add(memberNameIn(member))) inherited.add(member);
    }
    parent = RegExp(r'\bextends\s+(\w+)').firstMatch(block.header)?[1];
  }
  return inherited;
}

/// The name a member line declares: `spawn` for `void spawn(...)`, `of` for
/// `const factory SnapshotPart.of(...)`, the class's own name for its
/// unnamed constructor.
String memberNameIn(String member) {
  var head = splitAnnotations(member).rest;
  final open = head.indexOf('(');
  if (open >= 0) head = head.substring(0, open);
  head = head.trim();
  if (head.endsWith('>')) {
    var depth = 0;
    for (var i = head.length - 1; i >= 0; i--) {
      if (head[i] == '>') depth++;
      if (head[i] == '<') depth--;
      if (depth == 0) {
        head = head.substring(0, i).trim();
        break;
      }
    }
  }
  final last = head.split(RegExp(r'\s+')).last;
  return last.contains('.') ? last.substring(last.lastIndexOf('.') + 1) : last;
}

/// Whether [member], a member line of a class an outside author does not
/// extend, can hold a callback an outside author writes: a constructor or
/// a factory, whose parameters a caller fills, or a field or getter of a
/// function type. A method's own callback parameters are the engine's to
/// call back with; they are not read.
bool holdsCallback(String member) {
  var line = splitAnnotations(member).rest;
  for (final word in <String>[
    'static ',
    'external ',
    'covariant ',
    'late ',
    'final ',
    'const ',
  ]) {
    if (line.startsWith(word)) line = line.substring(word.length);
  }
  if (line.startsWith('factory ')) return true;
  final open = line.indexOf('(');
  if (open < 0) return false;
  var head = line.substring(0, open).trim();
  if (head.endsWith('>')) {
    var depth = 0;
    for (var i = head.length - 1; i >= 0; i--) {
      if (head[i] == '>') depth++;
      if (head[i] == '<') depth--;
      if (depth == 0) {
        head = head.substring(0, i).trim();
        break;
      }
    }
  }
  final words = head.split(RegExp(r'\s+'));
  return words.length == 1 || words.last == 'Function';
}

/// Every place [snapshot] hands an outside author a list of parameters,
/// and every place it hands one a single value:
///
/// - [wide]: a method of a hook type ([isHookHeader]) that takes more than
///   one parameter, and a function type with more than one in any member of
///   a hook type (the `decode` of `ComponentCodec.of`, the callback of a
///   `spawn`), in a public typedef, or in a field, getter or constructor of
///   any other class (`OfferedTool.run`, a listener's `overTime`).
/// - [value]: the same places taking exactly one parameter, where that
///   parameter is a value that cannot gain members
///   ([isValueParameterType]): `PluginSource.read(String)`, a callback of a
///   bare `Map`.
/// - [bare]: a bodiless method of a hook type that takes no parameter at
///   all, which every implementation writes and none can be handed more
///   through: `AssetSource.read()` before it took an `AssetRead`. A method
///   with a body is left out, since an implementation need not write it.
///
/// A hook type's member is keyed by its type and member name; a callback
/// another class holds by its type and the field, getter or parameter
/// holding it; a typedef by its name. [seen] is every key either list
/// could name, so an allowance that names nothing can be told apart, and
/// [handed] the name of every type any of them is handed as its one
/// parameter.
///
/// With [contexts], a single parameter is read as a value unless it is a
/// context ([isContextParameterType]); without, unless it is a type of the
/// engine's own at all.
({
  Set<String> seen,
  Set<String> handed,
  List<({String type, String member, int parameters, bool callback})> wide,
  List<({String type, String member, String parameter, bool callback})> value,
  List<({String type, String member})> bare,
})
wideHooksIn(String snapshot, {Set<String>? contexts}) {
  final handed = <String>{};
  bool handedValue(String type) {
    handed.add(RegExp(r'[\w$]+').stringMatch(type.trim()) ?? type);
    return contexts == null
        ? isValueParameterType(type)
        : !isContextParameterType(type, contexts);
  }

  final seen = <String>{};
  final wide =
      <({String type, String member, int parameters, bool callback})>[];
  final value =
      <({String type, String member, String parameter, bool callback})>[];
  final bare = <({String type, String member})>[];
  // [keyedBy] names every callback of [member] where it is given (`''` for
  // the type alone), and each callback's own field, getter or parameter
  // names it where it is not.
  void callbacks(String type, String member, {String? keyedBy}) {
    for (final f in functionTypesIn(member)) {
      final name = keyedBy ?? f.name;
      final key = name.isEmpty ? type : '$type.$name';
      if (f.parameters > 1) {
        seen.add(key);
        wide.add((
          type: type,
          member: name,
          parameters: f.parameters,
          callback: true,
        ));
      } else if (f.only case final only? when handedValue(only)) {
        seen.add(key);
        value.add((type: type, member: name, parameter: only, callback: true));
      }
    }
  }

  final libraries = parseApi(snapshot).values;
  final declared = <String, ApiBlock>{
    for (final library in libraries) ...library.declarations,
  };
  for (final library in libraries) {
    for (final MapEntry(key: name, value: block)
        in library.declarations.entries) {
      final header = block.header;
      if (header.startsWith('typedef ')) {
        seen.add(name);
        // A typedef's own function type, and the callbacks it takes, are
        // all keyed by its name.
        callbacks(name, header, keyedBy: '');
        continue;
      }
      if (isHookHeader(header)) {
        seen.add(name);
        for (final member in <String>[
          ...block.members,
          ...openedAbstractMembers(name, declared),
        ]) {
          final rest = splitAnnotations(member).rest;
          final method = hookMethodIn(rest);
          if (method != null && method.name != 'Function') {
            seen.add('$name.${method.name}');
            if (method.parameters > 1) {
              wide.add((
                type: name,
                member: method.name,
                parameters: method.parameters,
                callback: false,
              ));
            } else if (method.parameters == 0) {
              if (rest.startsWith('abstract ')) {
                bare.add((type: name, member: method.name));
              }
            } else if (method.parameters == 1) {
              final open = rest.indexOf('(');
              final close = _closingOf(rest, open);
              final only = parameterTypeOf(rest.substring(open + 1, close));
              // A function it takes is read below, as a callback.
              if (handedValue(only) && !only.contains('Function')) {
                value.add((
                  type: name,
                  member: method.name,
                  parameter: only,
                  callback: false,
                ));
              }
            }
          }
          // A hook type's callbacks are keyed by the member taking them,
          // as `ComponentCodec.of`; a field's by the field.
          final taking = memberNameIn(member);
          callbacks(
            name,
            member,
            keyedBy: taking == 'Function' ? null : taking,
          );
        }
        continue;
      }
      if (!RegExp(r'(^|\s)class\s').hasMatch(header)) continue;
      for (final member in block.members) {
        if (holdsCallback(member)) callbacks(name, member);
      }
    }
  }
  return (seen: seen, handed: handed, wide: wide, value: value, bare: bare);
}

// ------------------------------------------------------ the plugin API's number

/// `PluginApiVersion.current` as [snapshot], `flutter3d_plugin_api`'s,
/// declares it: `1.0`, or null where it declares none.
String? pluginApiVersionIn(String snapshot) => switch (RegExp(
  r'static const PluginApiVersion current = PluginApiVersion\((\d+), (\d+)\)',
).firstMatch(snapshot)) {
  final Match m => '${m[1]}.${m[2]}',
  null => null,
};

/// What grew, or broke, in the surface a plugin is written against between
/// [released] and [current], snapshots by package: every change in the
/// packages [whole] names, and elsewhere every change to a type a plugin is
/// handed from its host, a registry (`extends …Registry`), named in
/// [current]'s snapshot, and every change to a type [hooks] names: a hook
/// a plugin implements or the context object one is handed
/// (`hookContextTypes`, and the hook table of the plugin API's API.md,
/// [pluginHookTableTypes]). A plugin calls a context's members as surely
/// as a registry's, so a member added to one moves the number too.
List<ApiChange> pluginApiChanges({
  required Map<String, String> released,
  required Map<String, String> current,
  required Set<String> whole,
  Set<String> hooks = const <String>{},
}) {
  final changes = <ApiChange>[];
  for (final MapEntry(key: package, value: now) in current.entries) {
    final was = released[package];
    if (was == null) continue;
    final all = classifyApi(was, now).where((c) => c.bump != Bump.none);
    if (whole.contains(package)) {
      changes.addAll(all);
      continue;
    }
    final registries = <String>{
      for (final library in parseApi(now).values)
        for (final MapEntry(key: name, value: block)
            in library.declarations.entries)
          if (RegExp(r'\bextends\s+\w*Registry\b').hasMatch(block.header)) name,
    };
    changes.addAll(
      all.where(
        (c) => registries.contains(c.subject) || hooks.contains(c.subject),
      ),
    );
  }
  return changes;
}

/// The types the hook table of [apiMd] (`flutter3d_plugin_api`'s API.md,
/// "Hooks and the objects they are handed") names: each hook's type, the
/// part of `RenderNode.setup` before the dot, and each object it is handed,
/// `GenreStepContext<S>` as `GenreStepContext`.
Set<String> pluginHookTableTypes(String apiMd) {
  final lines = apiMd.split('\n');
  final start = lines.indexWhere(
    (String l) => l.startsWith('| Hook | Handed |'),
  );
  if (start < 0) return const <String>{};
  final names = <String>{};
  for (final line in lines.skip(start + 2)) {
    if (!line.startsWith('|')) break;
    final cells = line.split('|');
    if (cells.length < 4) continue;
    for (final cell in <String>[cells[1], cells[2]]) {
      for (final m in RegExp(r'`([A-Z]\w*)[^`]*`').allMatches(cell)) {
        names.add(m[1]!);
      }
    }
  }
  return names;
}
