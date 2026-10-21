// Compiles material sources as the build compiles them, up to the native
// compilers, and names each that fails.
//
//     dart run tool/check_material_sources.dart sources.json
//
// The file is a JSON list of `{"path": ..., "line": ..., "source": ...}`,
// `line` being where the source's first line sits in `path`. Each failure is
// printed as `path:line<TAB>message`, at the failing line of the file, and
// the exit code is 1 when there was one.
//
// The structure rule `every f3dmat example in the documentation compiles`
// hands it every ```` ```f3dmat ```` block of the site and the docs: an
// example on a page is read by nobody's build, so the two that called `exp`
// and the one that named a uniform `roughness` taught a source that would
// not compile for as long as nobody tried it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_core/formats.dart';

void main(List<String> args) {
  final sources = jsonDecode(File(args.single).readAsStringSync());
  final refused = <String>[
    for (final entry in sources as List<Object?>)
      if (entry case {
        'path': final String path,
        'line': final int line,
        'source': final String text,
      })
        if (materialRefusal(text) case MaterialRefusal(
          :final at,
          :final message,
        ))
          '$path:${line + at - 1}\t$message',
  ];
  refused.forEach(stdout.writeln);
  exitCode = refused.isEmpty ? 0 : 1;
}

/// Why [source] does not compile, at its line counted from one, or null
/// when it does: parsed, and lowered to the kernel language for a `compute`
/// stage, to every GLSL stage it becomes for the others.
MaterialRefusal? materialRefusal(String source) {
  try {
    final program = parseMaterial(source);
    if (program.kind == MaterialStageKind.compute) {
      lowerMaterialCompute(program);
    } else {
      final specialised = specializeMaterial(
        program,
        MaterialVariant(program.name),
      );
      emitMaterialFragment(specialised);
      emitMaterialVertexStages(specialised);
    }
    return null;
  } on MaterialSyntaxException catch (error) {
    return MaterialRefusal(at: error.line, message: error.message);
  } on Object catch (error) {
    return MaterialRefusal(at: 1, message: '$error');
  }
}

/// Why a material source does not compile.
final class MaterialRefusal {
  /// A refusal at line [at] of the source, saying [message].
  const MaterialRefusal({required this.at, required this.message});

  /// The line the refusal points at, counted from one.
  final int at;

  /// What the parser or emitter said.
  final String message;
}
