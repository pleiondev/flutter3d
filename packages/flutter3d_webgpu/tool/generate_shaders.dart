/// Translates the engine's GLSL into a Dart table of WGSL and reflection.
///
///     dart run tool/generate_shaders.dart
///
/// Generated at build time and committed, for the reason the other two
/// backends' tables are: a translation that fails should fail while somebody is
/// looking, not on a user's first frame. `tool/ci.sh` runs this and diffs the
/// result, because a table nobody diffed once held a sky from before the sky
/// was rewritten, and the browser drew a different sky from Impeller with
/// nothing able to see it.
///
/// **The built-in shaders and a loadable bundle are two pipelines, and only one
/// of them is obvious.** `webgpu_bundle_section.dart` is what a `ShaderBundle`
/// carries; this file is what the engine's own stages are. Building the section
/// alone would give a backend that can read somebody else's bundle and cannot
/// draw a scene — every `LightingModel.shaderName` the renderer asks for would
/// go unanswered — and it would look finished from the outside, because the
/// codec would be tested and green. So both come out of one manifest, in one
/// run, through one preparation.
///
/// The other half now exists too: `tool/pack_wgsl_section.dart` writes that
/// section for a bundle an application packs, and it is this file's sibling
/// rather than its replacement. The two share the preparation, the two
/// compilers, and `wgsl_section.dart`'s std140 cross-check — and they part
/// where their outputs do, one printing Dart source and the other JSON.
/// A varying's location is where they must not part at all: a loaded stage is
/// paired with a stage out of the table below, so the packer numbers against
/// this manifest and refuses a bundle that would renumber it.
///
/// The sources come from `flutter3d_shaders`, resolved by package name through
/// `.dart_tool/package_config.json` — the one mapping pub guarantees for path,
/// git and hosted dependencies alike. A relative path would work here and break
/// the day this package is consumed from the cache.
///
/// **Nothing here may reach `package:flutter`.** `tool/ci.sh` calls this with
/// `dart run`, on the plain Dart VM, the same way it calls the WebGL2
/// generator; `flutter3d_hardware` reaches `package:flutter` for the widget
/// `present` returns, so importing `src/webgpu_bundle_section.dart` here would
/// make this a script CI has no way to run. This file prints that file's types
/// rather than constructing them, which is why it does not need them.
library;

import 'dart:io';

// The translator, the include resolver WebGL2's generator also uses, the two
// compilers and the std140 cross-check — all in `flutter3d_shaders` since P8,
// shared with `tool/pack_wgsl_section.dart` and with `flutter3d_build`'s
// material step. A second include resolver would be a second answer to
// "which headers does this shader really pull in", and two copies of the
// check would be two rules.
import 'package:flutter3d_shaders/compile.dart';

void main(List<String> args) {
  final ShaderSet shaders;
  try {
    shaders = loadShaders();
  } on StateError catch (error) {
    _fail(error.message);
  }

  // Resolved once and kept, because both the varying scan and the preparation
  // read the whole tree of headers and neither should read it twice.
  final Map<String, String> resolved;
  try {
    resolved = <String, String>{
      for (final entry in shaders.stages.values)
        entry.file: resolveIncludes(
          shaders.sources[entry.file]!,
          shaders.sources,
          from: entry.file,
        ),
    };
  } on GlslTranslateException catch (error) {
    _fail(error.message);
  }

  // One pass to learn every varying name, then the numbering, then the
  // preparation. Two passes because a varying's location is decided across the
  // manifest and not inside one file — see `assignVaryingLocations`.
  final Map<String, int> varyingLocations;
  try {
    varyingLocations = assignVaryingLocations(<Set<String>>[
      for (final entry in shaders.stages.values)
        scanVaryings(
          resolved[entry.file]!,
          from: entry.file,
          fragment: entry.fragment,
        ),
    ]);
  } on WgslPrepareException catch (error) {
    _fail(error.message);
  }

  final vertex = <String, PackedStage>{};
  final fragment = <String, PackedStage>{};
  shaders.stages.forEach((name, entry) {
    final PreparedStage prepared;
    final CompiledStage compiled;
    try {
      prepared = prepareStage(
        resolved[entry.file]!,
        from: entry.file,
        fragment: entry.fragment,
        varyingLocations: varyingLocations,
      );
      compiled = compileStage(
        prepared.glsl,
        name: name,
        fragment: entry.fragment,
      );
    } on WgslPrepareException catch (error) {
      _fail('$name: ${error.message}');
    } on WgslCompileException catch (error) {
      _fail('$name: ${error.message}');
    }

    try {
      checkStd140Offsets(name, prepared, compiled.offsets);
    } on WgslSectionException catch (error) {
      _fail(error.message);
    }

    (entry.fragment ? fragment : vertex)[name] = PackedStage(
      wgsl: compiled.wgsl,
      prepared: prepared,
    );
  });

  final out = StringBuffer()
    ..writeln(
      '// GENERATED by flutter3d_webgpu/tool/generate_shaders.dart. Do not '
      'edit.',
    )
    ..writeln('//')
    ..writeln('// Source: package:flutter3d_shaders, through glslangValidator')
    ..writeln('// and naga. `tool/ci.sh` regenerates this file and fails if')
    ..writeln('// what comes out is not what is committed.')
    ..writeln('library;')
    ..writeln()
    ..writeln("import 'package:flutter3d_hardware/flutter3d_hardware.dart';")
    ..writeln()
    ..writeln("import 'src/webgpu_section_stages.dart';")
    ..writeln()
    ..writeln('/// Every shader the engine asks for, in WGSL, beside the')
    ..writeln('/// reflection a `GPUShaderModule` cannot be asked for.')
    ..writeln('///')
    ..writeln(
      '/// Public, and promised with the rest: `WebGpuDevice.open` takes the',
    )
    ..writeln('/// stages it compiles, and uses these when it is given none;')
    ..writeln(
      '/// the wgpu drawing device is opened over them too, by a program',
    )
    ..writeln('/// with no Flutter in it as by an application.')
    ..writeln(
      'final WebGpuSectionStages webGpuEngineShaders = WebGpuSectionStages(',
    )
    ..writeln('  vertex: <String, WebGpuStage>{');
  vertex.forEach((name, stage) => _writeStage(out, name, stage));
  out
    ..writeln('  },')
    ..writeln('  fragment: <String, WebGpuStage>{');
  fragment.forEach((name, stage) => _writeStage(out, name, stage));
  out
    ..writeln('  },')
    ..writeln(');');

  // In `flutter3d_shaders`, which is plain Dart, rather than in this
  // package, which declares the Flutter SDK: the table is the browser's and
  // the native wgpu device's alike, and a program that draws through wgpu in
  // a window of its own (`flutter3d_window`) has no Flutter to resolve.
  // `lib/engine_shaders.dart` here exports it under the name it always had.
  final target = File('../flutter3d_shaders/lib/engine_wgsl.dart');
  target.writeAsStringSync(out.toString());

  // Formatted here rather than left to `dart format` later, because `ci.sh`
  // formats the tree and *then* regenerates and diffs this file. An unformatted
  // generator would make those two steps disagree on a day nothing changed.
  final formatted = Process.runSync('dart', <String>['format', target.path]);
  if (formatted.exitCode != 0) {
    _fail('dart format refused ${target.path}: ${formatted.stderr}');
  }

  stdout.writeln(
    'wrote ${target.path}: ${vertex.length} vertex, ${fragment.length} '
    'fragment, ${vertex.length + fragment.length} of ${shaders.stages.length} '
    'stages through glslang and naga',
  );
}

void _writeStage(StringBuffer out, String name, PackedStage stage) {
  out
    ..writeln("    '$name': WebGpuStage(")
    ..writeln("      wgsl: r'''")
    ..write(stage.wgsl)
    ..writeln("''',")
    ..writeln('      attributes: <WebGpuAttribute>[');
  for (final attribute in stage.prepared.attributes) {
    out.writeln(
      "        WebGpuAttribute(name: '${attribute.name}', "
      'location: ${attribute.location}, '
      'format: VertexFormat.${attribute.format}),',
    );
  }
  out
    ..writeln('      ],')
    ..writeln('      blocks: <WebGpuBlock>[');
  for (final block in stage.prepared.blocks) {
    out
      ..writeln('        WebGpuBlock(')
      ..writeln("          name: '${block.name}',")
      ..writeln('          group: ${block.group},')
      ..writeln('          binding: ${block.binding},')
      ..writeln('          sizeInBytes: ${block.sizeInBytes},')
      ..writeln('          members: <WebGpuBlockMember>[');
    for (final member in block.members) {
      out.writeln(
        "            WebGpuBlockMember(name: '${member.name}', "
        'offsetInBytes: ${member.offsetInBytes}, '
        'sizeInBytes: ${member.sizeInBytes}),',
      );
    }
    out
      ..writeln('          ],')
      ..writeln('        ),');
  }
  out
    ..writeln('      ],')
    ..writeln('      samplers: <WebGpuSampler>[');
  for (final sampler in stage.prepared.samplers) {
    out
      ..writeln('        WebGpuSampler(')
      ..writeln("          name: '${sampler.name}',")
      ..writeln('          group: ${sampler.group},')
      ..writeln('          textureBinding: ${sampler.textureBinding},')
      ..writeln('          samplerBinding: ${sampler.samplerBinding},')
      ..writeln(
        '          dimension: WebGpuTextureDimension.${sampler.dimension},',
      )
      ..writeln('        ),');
  }
  out
    ..writeln('      ],')
    ..writeln('    ),');
}

Never _fail(String message) {
  stderr.writeln('generate_shaders: $message');
  exit(2);
}
