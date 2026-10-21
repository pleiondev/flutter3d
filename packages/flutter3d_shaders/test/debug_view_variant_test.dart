/// The debug views live in twins of the lit stages, and nowhere else.
///
/// An untaken branch on a uniform still cost a phone a tenth of its frame:
/// the driver kept the registers `WriteDebugView` would need. So the views
/// compile only under `F3D_DEBUG_VIEWS`, which the twins (`<name>Debug`)
/// define and nothing else does. Held on the manifest impellerc and both web
/// generators compile, with every include resolved and the conditionals
/// applied as the compiler applies them: a plain stage keeps neither the call
/// nor the function, each twin keeps both, and every stage that would show a
/// view has a twin to show it through.
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_shaders/translate.dart' show resolveIncludes;
import 'package:test/test.dart';

/// Every header and stage under `shaders/`, by the path an include names.
Map<String, String> _sources() => <String, String>{
  for (final file in Directory(
    'shaders',
  ).listSync(recursive: true).whereType<File>())
    if (file.path.endsWith('.glsl') ||
        file.path.endsWith('.frag') ||
        file.path.endsWith('.vert'))
      file.path.substring('shaders/'.length): file.readAsStringSync(),
};

/// [glsl] as the compiler sees it: comments gone, and `#define`, `#undef`,
/// `#ifdef`, `#ifndef`, `#else` and `#endif` applied, starting from
/// [defines]. The shaders use no `#if` with an expression, which this would
/// have to evaluate.
String _preprocess(String glsl, {Set<String> defines = const <String>{}}) {
  final defined = <String>{...defines};
  final open = <({bool live, bool outer})>[];
  var live = true;
  final kept = StringBuffer();
  final directive = RegExp(r'^\s*#\s*(\w+)\s*(\w*)');
  for (final raw in glsl.split('\n')) {
    final at = raw.indexOf('//');
    final line = at < 0 ? raw : raw.substring(0, at);
    final match = directive.firstMatch(line);
    if (match == null) {
      if (live) kept.writeln(line);
      continue;
    }
    final word = match.group(2)!;
    switch (match.group(1)) {
      case 'ifdef' || 'ifndef':
        final holds = defined.contains(word) == (match.group(1) == 'ifdef');
        open.add((live: holds, outer: live));
        live = live && holds;
      case 'if' || 'elif':
        fail('`#${match.group(1)}` needs an evaluator this test has not got');
      case 'else':
        final top = open.removeLast();
        open.add((live: !top.live, outer: top.outer));
        live = top.outer && !top.live;
      case 'endif':
        live = open.removeLast().outer;
      case 'define' when live:
        defined.add(word);
      case 'undef' when live:
        defined.remove(word);
      default:
        if (live) kept.writeln(line);
    }
  }
  return kept.toString();
}

/// The text of a stage file with its comments and blank lines gone.
String _bare(String glsl) => glsl
    .split('\n')
    .map((line) => line.contains('//') ? line.split('//').first : line)
    .map((line) => line.trimRight())
    .where((line) => line.isNotEmpty)
    .join('\n');

void main() {
  final manifest =
      jsonDecode(File('shaders/flutter3d.shaderbundle.json').readAsStringSync())
          as Map<String, Object?>;
  final sources = _sources();
  final fragments = <String, String>{
    for (final MapEntry(:key, :value) in manifest.entries)
      if ((value! as Map<String, Object?>)['type'] == 'fragment')
        key: ((value as Map<String, Object?>)['file']! as String).substring(
          'shaders/'.length,
        ),
  };
  String resolved(String stage) => resolveIncludes(
    sources[fragments[stage]]!,
    sources,
    from: fragments[stage]!,
  );
  final call = RegExp(r'\bWriteDebugView\s*\(');
  // The call a stage's `main` makes, rather than the function's own line.
  final calledFromMain = RegExp(r'if\s*\(\s*WriteDebugView\s*\(');

  test('the twins are there to check', () {
    expect(
      fragments.keys.where((name) => name.endsWith('Debug')),
      containsAll(<String>[
        for (final model in <String>[
          'Unlit',
          'Lambert',
          'BlinnPhong',
          'Pbr',
          'PbrLayered',
          'Toon',
        ]) ...<String>['${model}Debug', '${model}OpaqueDebug'],
        'ImpostorDebug',
      ]),
    );
  });

  test('a plain stage compiles neither WriteDebugView nor a call to it', () {
    final carrying = <String>[
      for (final stage in fragments.keys)
        if (!stage.endsWith('Debug') &&
            call.hasMatch(_preprocess(resolved(stage))))
          stage,
    ];
    expect(carrying, isEmpty);
  });

  test('every twin compiles the views', () {
    final missing = <String>[
      for (final stage in fragments.keys)
        if (stage.endsWith('Debug') &&
            call.allMatches(_preprocess(resolved(stage))).length < 2)
          stage,
    ];
    expect(missing, isEmpty, reason: 'the function and its call, at least');
  });

  test(
    'a twin is its stage with F3D_DEBUG_VIEWS defined, and nothing else',
    () {
      for (final twin in fragments.keys.where(
        (name) => name.endsWith('Debug'),
      )) {
        final plain = twin.substring(0, twin.length - 'Debug'.length);
        expect(fragments, contains(plain), reason: '$twin twins nothing');
        final own = _bare(sources[fragments[twin]]!);
        expect(own, contains('#define F3D_DEBUG_VIEWS'), reason: twin);
        expect(
          own.replaceFirst('#define F3D_DEBUG_VIEWS\n', ''),
          _bare(sources[fragments[plain]]!),
          reason: '$twin should be $plain with the views and nothing more',
        );
      }
    },
  );

  test('every stage that would show a view has a twin to show it through', () {
    // The opaque variants too: a twin of the plain stage drawn in their
    // place would bring back the `discard` they leave out, and with it a few
    // pixels of a different picture.
    final untwinned = <String>[
      for (final stage in fragments.keys)
        if (!stage.endsWith('Debug') &&
            calledFromMain.hasMatch(
              _preprocess(
                resolved(stage),
                defines: const <String>{'F3D_DEBUG_VIEWS'},
              ),
            ) &&
            !fragments.containsKey('${stage}Debug'))
          stage,
    ];
    expect(untwinned, isEmpty);
  });
}
