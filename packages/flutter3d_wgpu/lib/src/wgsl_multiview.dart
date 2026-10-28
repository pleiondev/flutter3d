/// A WGSL vertex stage written for one view, made to place each view of a
/// multiview pass through its own matrix — since 1.0.0-rc.3.
///
/// **`RenderPassDescriptor.viewTransforms` on wgpu.** None of the engine's
/// stages reads a view index: each places its vertex through the matrices
/// bound for one view. A multiview pass that carries view transforms draws
/// such a stage through [withWgslViewTransforms]: the stage runs as it was
/// written, renamed, and a new entry point of the old name multiplies the
/// position it returns by the matrix `@builtin(view_index)` picks out of
/// [wgslViewTransformsName], which the pass fills. It is the WGSL twin of
/// WebGL2's `withViewTransforms`, which wraps a GLSL `main` the same way.
///
/// **Plain Dart, no `dart:ffi`**, so the rewrite is checked on any machine
/// against every engine stage (`test/wgsl_multiview_test.dart`).
library;

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Flutter3dFormatException;

/// A vertex stage [withWgslViewTransforms] cannot read: no `@vertex fn
/// main`, or a returned structure without a `@builtin(position)` member. A
/// `FormatException` too, as every `Flutter3dFormatException` is.
final class WgslViewsException extends Flutter3dFormatException {
  /// The refusal, saying what the stage lacks.
  const WgslViewsException(this.message);

  @override
  final String message;

  @override
  String toString() => 'WgslViewsException: $message';
}

/// The uniform [withWgslViewTransforms] declares: one clip-space matrix a
/// view, column-major, sixty-four bytes apart.
const String wgslViewTransformsName = 'f3d_view_transforms';

/// The bind group [wgslViewTransformsName] is read from, at binding zero:
/// the last of the four every wgpu device has, past the engine's own two.
const int wgslViewTransformsGroup = 3;

/// The name the stage's own entry point takes once it is wrapped.
const String _stageMain = 'f3d_stage_main';

/// [wgsl], a vertex stage whose entry point is `main`, drawing [views] views
/// each through its matrix of [wgslViewTransformsName]: see the library
/// comment. Throws a [WgslViewsException] for a stage the rewrite cannot read —
/// no `@vertex fn main`, or a returned structure without a
/// `@builtin(position)` member.
String withWgslViewTransforms(String wgsl, int views) {
  RangeError.checkValueInInterval(views, 1, 32, 'views');
  final entry = RegExp(r'@vertex\s+fn\s+main\s*\(').firstMatch(wgsl);
  if (entry == null) {
    throw WgslViewsException('the stage has no "@vertex fn main(" entry point');
  }
  final open = entry.end - 1;
  final close = _closing(wgsl, open);
  final params = wgsl.substring(open + 1, close);
  final brace = wgsl.indexOf('{', close);
  final header = wgsl.substring(close + 1, brace);
  final arrow = header.indexOf('->');
  if (arrow < 0) {
    throw WgslViewsException('the stage\'s entry point returns nothing');
  }
  final returned = header.substring(arrow + 2).trim();
  final type = _stripAttributes(returned).trim();
  final direct = returned.startsWith('@');
  final field = direct ? null : _positionField(wgsl, type);

  final split = _topLevel(params);
  final names = <String>[for (final p in split) _paramName(p)];
  final viewIndex = <String?>[
    for (final p in split)
      if (RegExp(r'@builtin\s*\(\s*view_index\s*\)').hasMatch(p)) _paramName(p),
  ].firstOrNull;
  final index = viewIndex ?? 'f3d_view_index';
  final wrapperParams = <String>[
    ...split,
    if (viewIndex == null) '@builtin(view_index) $index: u32',
  ].join(', ');
  final call = '$_stageMain(${names.join(', ')})';
  final matrix = '$wgslViewTransformsName[$index]';

  final stage =
      '${wgsl.substring(0, entry.start)}'
      'fn $_stageMain(${[for (final p in split) _stripAttributes(p).trim()].join(', ')}) -> $type '
      '${wgsl.substring(brace)}';
  final body = field == null
      ? '    return $matrix * $call;\n'
      : '    var f3d_out = $call;\n'
            '    f3d_out.$field = $matrix * f3d_out.$field;\n'
            '    return f3d_out;\n';
  return '$stage\n'
      '@group($wgslViewTransformsGroup) @binding(0) var<uniform> '
      '$wgslViewTransformsName: array<mat4x4<f32>, $views>;\n'
      '\n'
      '@vertex\n'
      'fn main($wrapperParams) -> $returned {\n'
      '$body'
      '}\n';
}

/// The index of the bracket closing the one at [open].
int _closing(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (c == '(') depth++;
    if (c == ')' && --depth == 0) return i;
  }
  throw WgslViewsException('the entry point\'s parameters never close');
}

/// [list] split at its top-level commas — not those inside `<>` or `()` —
/// each part trimmed, the empty ones dropped.
List<String> _topLevel(String list) {
  final parts = <String>[];
  var depth = 0;
  var start = 0;
  for (var i = 0; i < list.length; i++) {
    final c = list[i];
    if (c == '<' || c == '(') depth++;
    if (c == '>' || c == ')') depth--;
    if (c == ',' && depth == 0) {
      parts.add(list.substring(start, i));
      start = i + 1;
    }
  }
  parts.add(list.substring(start));
  return <String>[
    for (final p in parts)
      if (p.trim().isNotEmpty) p.trim(),
  ];
}

/// [text] without its `@name` and `@name(...)` attributes.
String _stripAttributes(String text) =>
    text.replaceAll(RegExp(r'@\w+(\s*\([^)]*\))?\s*'), '');

/// The name a parameter declares: what stands before its `:`.
String _paramName(String param) {
  final bare = _stripAttributes(param);
  final colon = bare.indexOf(':');
  if (colon < 0) throw WgslViewsException('"$param" declares no name');
  return bare.substring(0, colon).trim();
}

/// The member of the structure [type] declared in [wgsl] that is the
/// stage's `@builtin(position)`.
String _positionField(String wgsl, String type) {
  final body = RegExp(
    'struct\\s+${RegExp.escape(type)}\\s*\\{([^}]*)\\}',
  ).firstMatch(wgsl);
  if (body == null) {
    throw WgslViewsException(
      'the stage returns "$type", which it does not '
      'declare',
    );
  }
  final member = RegExp(
    r'@builtin\s*\(\s*position\s*\)\s*(?:@\w+(?:\s*\([^)]*\))?\s*)*(\w+)\s*:',
  ).firstMatch(body.group(1)!);
  if (member == null) {
    throw WgslViewsException('"$type" has no @builtin(position) member');
  }
  return member.group(1)!;
}
