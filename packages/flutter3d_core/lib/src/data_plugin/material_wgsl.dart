/// A material written in the material language, as WGSL, while the game
/// runs in a browser — item 4 of `tasks/1.0-scope-additions.md`.
///
/// ## Why a splice, and not the build's road
///
/// The build makes WGSL from GLSL with two programs, glslang and naga
/// (`flutter3d_shaders`' `glsl_to_wgsl.dart` prepares the GLSL, they compile
/// it), and a game ships neither: there is no `Process` in a browser and no
/// SPIR-V a `GPUDevice` would take. What a game does ship is the engine's own
/// stages, already compiled by that road — `flutter3d_webgpu`'s
/// `webGpuEngineShaders` — and the material language's body is small: lets and a
/// return, over the surface the engine already read, through sixteen
/// builtins that WGSL has under the same names.
///
/// So a material without a `light` block is the engine's `Unlit` stage with
/// its `main` replaced. `unlit.frag` and the GLSL `emitMaterialFragment`
/// writes for such a material include the same header with the same two
/// switches and differ only in `main`, which is `ReadSurface`, the body, and
/// `WriteSurface`. The surface, the fog, the transparency weights, the
/// G-buffer writes and every binding stay what naga compiled; only the body
/// is written here, from the same tree the GLSL emitter and the software
/// backend's evaluator read.
///
/// ## The limits, each refused with its reason
///
/// * **A `light` block.** A lit material is `ShadeLight` and the light loop
///   around it, which is the engine's lit stage rewritten rather than a
///   `main` replaced. It draws on WebGL2 and the software backend at run
///   time and on WebGPU from a bundle the build made.
/// * **The `instance` input.** The varying is declared only by a stage that
///   reads it, at a location the engine's vertex stages number; the host
///   stage has no slot for it.
/// * **A texture slot the host does not bind.** `Unlit` binds
///   `base_color_texture` alone; the normal, occlusion, emissive and
///   metallic-roughness maps are a lit stage's.
///
/// Uniform parameters (`uniform` in the source) become a `MaterialParams`
/// block at the next free binding of the host's group, laid out as std140
/// lays the GLSL block out — which is how WGSL's uniform address space lays
/// out the four types the language has.
library;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show
        Expression,
        ExpressionBinary,
        ExpressionCall,
        ExpressionConstant,
        ExpressionConstruct,
        ExpressionNegate,
        ExpressionSwizzle,
        ExpressionType;
import 'package:flutter3d_shaders/translate.dart'
    show
        PackedStage,
        PreparedAttribute,
        PreparedBlock,
        PreparedMember,
        PreparedSampler,
        PreparedStage;

import 'runtime_shaders.dart' show RuntimeShadersException;

/// [program], already specialised, spliced into [host]'s `main` — see the
/// library comment. [from] names the source in every refusal.
///
/// Throws a [RuntimeShadersException] for a material past the limits above, and
/// for a host that is not shaped as the engine's `Unlit` stage is.
PackedStage spliceMaterialWgsl(
  MaterialProgram program,
  PackedStage host, {
  required String from,
}) {
  Never refuse(String why) => throw RuntimeShadersException('$from: $why');

  if (program.isLit) {
    refuse(
      program.isStandard
          ? 'a material lit by the standard model is compiled for WebGPU by '
                'the build (assets_src/), not while the game runs: at run '
                'time WebGPU takes a material that returns the light its '
                'surface emits'
          : 'a material with a light block is compiled for WebGPU by the '
                'build (assets_src/), not while the game runs: at run time '
                'WebGPU takes a material that returns the light its surface '
                'emits',
    );
  }
  if (program.inputsUsed.contains('instance')) {
    refuse(
      'a material reading "instance" is compiled for WebGPU by the build '
      '(assets_src/): the stage it runs in at run time has no instance '
      'varying',
    );
  }
  // Version 2, refused for the reason the light block is: each is a stage
  // of another shape than the one spliced into.
  if (program.kind != MaterialStageKind.surface) {
    refuse(
      'a ${program.kind} stage is not spliced into a material\'s host; '
      '${program.kind == MaterialStageKind.fullscreen ? 'build it with fullscreenMaterialWgsl' : 'no GPU backend runs a compute kernel written in the language'}',
    );
  }
  if (program.vertex != null) {
    refuse(
      'a material with a vertex block is compiled for WebGPU by the build '
      '(assets_src/): at run time WebGPU has no vertex stage to splice one '
      'into, and the engine\'s mesh stages stay what they are',
    );
  }
  if (program.readsSceneDepth) {
    refuse(
      'a material reading the scene behind it is compiled for WebGPU by the '
      'build (assets_src/): the stage it runs in at run time binds no scene '
      'depth',
    );
  }
  _refuseOwnSlots(program, refuse);

  final wgsl = host.wgsl;
  String found(RegExp pattern, String what) =>
      pattern.firstMatch(wgsl)?.group(1) ??
      refuse(
        'the WebGPU host stage has no $what; hand RuntimeShaders the '
        'engine\'s own (webGpuMaterialHost)',
      );

  final readSurface = found(
    RegExp(r'fn (ReadSurface\w*)\(\) -> Surface'),
    'ReadSurface',
  );
  final writeSurface = found(
    RegExp(
      r'fn (WriteSurface\w*)\(\w+: ptr<function, vec3<f32>>, '
      r'\w+: ptr<function, f32>\)',
    ),
    'two-argument WriteSurface',
  );
  final privates = <String>{
    for (final match in RegExp(
      r'^var<private> (\w+):',
      multiLine: true,
    ).allMatches(wgsl))
      match.group(1)!,
  };
  String varying(String glsl) {
    // Version 2's `viewDepth`, read into a local of the spliced `main`.
    if (glsl == 'f3d_view_depth') return glsl;
    // Version 5's `fragCoord`: WebGPU counts rows from the top, so it is the
    // fragment's position as the host has it.
    if (glsl == materialFragCoordInput.glsl) {
      final coord = found(
        RegExp(r'var<private> (gl_FragCoord_\d*): vec4<f32>;'),
        'fragment position',
      );
      return '$coord.xy';
    }
    final type = switch (glsl) {
      'v_texcoord' => 'vec2<f32>',
      'v_world_position' => 'vec3<f32>',
      _ => refuse('the input "$glsl" has no place in the WebGPU host stage'),
    };
    return found(
      RegExp('var<private> (${glsl}_\\d+): ${RegExp.escape(type)};'),
      'varying $glsl',
    );
  }

  // `main_1` is the GLSL `main` naga wrote; the entry point calls it.
  final start = wgsl.indexOf('fn main_1() {');
  if (start < 0) refuse('the WebGPU host stage has no main_1');
  var depth = 0;
  var end = -1;
  for (var i = wgsl.indexOf('{', start); i < wgsl.length; i++) {
    if (wgsl[i] == '{') depth++;
    if (wgsl[i] == '}' && --depth == 0) {
      end = i + 1;
      break;
    }
  }
  if (end < 0) refuse('the WebGPU host stage\'s main_1 is never closed');

  // What the GLSL's global initialisers became: naga writes them as the
  // first assignments of `main_1`, before the surface is read. Only those
  // to the module's own private variables, so nothing local is carried over.
  final prologue = <String>[
    for (final line
        in wgsl
            .substring(start, end)
            .split('\n')
            .skip(1)
            .takeWhile((l) => !l.contains(readSurface)))
      if (RegExp(r'^\s*(\w+) = [^;]*;$').firstMatch(line) case final m?
          when privates.contains(m.group(1)))
        line,
  ];

  // The texture slots, held to what the host binds.
  final bound = <String>{for (final s in host.prepared.samplers) s.name};
  for (final slot in program.textures) {
    if (!bound.contains(slot.bindingName) ||
        !wgsl.contains('var ${slot.bindingName}_tex:')) {
      refuse(
        'the texture "${slot.name}" reads ${slot.bindingName}, and the stage '
        'a material runs in on WebGPU at run time binds '
        '${bound.join(', ')}; a material sampling the others is compiled by '
        'the build (assets_src/)',
      );
    }
  }

  // The uniforms, as the block the engine binds `RenderMaterial.parameters` to.
  final uniforms = <MaterialParameter>[
    for (final parameter in program.parameters)
      if (parameter.uniform) parameter,
  ];
  final binding =
      <int>[
        for (final block in host.prepared.blocks) block.binding,
        for (final sampler in host.prepared.samplers) ...<int>[
          sampler.textureBinding,
          sampler.samplerBinding,
        ],
      ].fold(-1, (int a, int b) => a > b ? a : b) +
      1;
  final group = host.prepared.blocks.isEmpty
      ? 1
      : host.prepared.blocks.first.group;
  final params = uniforms.isEmpty
      ? null
      : _paramsBlock(uniforms, group, binding);

  final writer = _WgslWriter(
    surface: 'f3d_s',
    varying: varying,
    params: 'f3d_material_params',
  );
  final body = StringBuffer();
  for (final statement in program.body) {
    body.write(
      statement.accept(
        _WgslStatements(
          writer,
          returns: (value) =>
              '    let f3d_result: vec4<f32> = $value;\n'
              '    var f3d_rgb: vec3<f32> = f3d_result.xyz;\n'
              '    var f3d_alpha: f32 = f3d_result.w;\n'
              '    $writeSurface((&f3d_rgb), (&f3d_alpha));\n'
              '    return;\n',
          // Refused above: only a vertex block writes outputs.
          output: () =>
              refuse('a vertex block has no place in a fragment stage'),
          unknown: refuse,
        ),
      ),
    );
  }

  // Version 2: what `main` sets before the body — the blend that leaves
  // the colour as returned, and this fragment's depth along the view axis.
  final prelude = StringBuffer();
  if (program.state.blend == MaterialBlend.premultiplied) {
    final premultiply = found(
      RegExp(r'^var<private> (g_premultiply\w*): bool', multiLine: true),
      'g_premultiply',
    );
    prelude.writeln('    $premultiply = false;');
  }
  if (program.inputsUsed.contains('viewDepth')) {
    final viewDepth = found(
      RegExp(r'fn (ViewDepth\w*)\(\) -> f32'),
      'ViewDepth',
    );
    prelude.writeln('    let f3d_view_depth: f32 = $viewDepth();');
  }

  final declarations = StringBuffer();
  if (params != null) {
    declarations
      ..writeln('struct F3dMaterialParams {')
      ..writeAll(<String>[
        for (final p in uniforms) '    m_${p.name}: ${_memberType(p)},\n',
      ])
      ..writeln('}')
      ..writeln()
      ..writeln('@group($group) @binding($binding) ')
      ..writeln('var<uniform> f3d_material_params: F3dMaterialParams;')
      ..writeln();
  }
  final main = StringBuffer()
    ..writeln('// The material "${program.name}", spliced in at run time.')
    ..writeln('fn main_1() {')
    ..writeAll(<String>[for (final line in prologue) '$line\n'])
    ..writeln('    var f3d_s: Surface = $readSurface();')
    ..write(prelude)
    ..write(body)
    ..write('}');

  return PackedStage(
    wgsl: '${wgsl.substring(0, start)}$declarations$main${wgsl.substring(end)}',
    prepared: PreparedStage(
      glsl: emitMaterialFragment(program),
      attributes: host.prepared.attributes,
      blocks: <PreparedBlock>[...host.prepared.blocks, ?params],
      samplers: host.prepared.samplers,
    ),
  );
}

/// A full-screen stage written in the language — version 2 — as WGSL, for a
/// plugin's render step on WebGPU while the game runs.
///
/// **Written whole rather than spliced**: a full-screen stage is the picture
/// in, its colour out, through the shared `FullscreenVertex`, with nothing of
/// the engine's surface header in it, so there is no host stage to keep.
/// What it has to agree with the engine on is the one varying, `v_uv`, at
/// [uvLocation] — the location the engine's own full-screen stages read it
/// at, `webGpuFullscreenUvLocation()` from `flutter3d_webgpu` — and the
/// fragment stage's bind group, numbered as the build numbers it: blocks by
/// name, then samplers by name, a texture and a sampler each.
///
/// [program] must be specialised. Throws a [RuntimeShadersException] for a
/// source that is not a full-screen stage.
PackedStage fullscreenMaterialWgsl(
  MaterialProgram program, {
  required int uvLocation,
  required String from,
}) {
  if (program.kind != MaterialStageKind.fullscreen) {
    throw RuntimeShadersException(
      '$from: "${program.name}" is a ${program.kind} stage, not a full-screen '
      'one',
    );
  }
  // A full-screen stage's textures are its own by nature and bound by name;
  // a block of its own is what WebGPU cannot number at run time.
  if (program.parameters.any(
    (p) => p.uniform && p.block != materialParametersBlock,
  )) {
    throw RuntimeShadersException(
      '$from: a full-screen stage with a uniform block of its own is compiled '
      'for WebGPU by the build (assets_src/); at run time its uniforms are '
      'one MaterialParams block',
    );
  }
  const group = 1;
  final uniforms = <MaterialParameter>[
    for (final parameter in program.parameters)
      if (parameter.uniform) parameter,
  ];
  final readsDepth = program.inputsUsed.contains('sceneDepth');
  final params = uniforms.isEmpty ? null : _paramsBlock(uniforms, group, 0);
  var binding = params == null ? 0 : 1;
  final samplers = <PreparedSampler>[
    for (final name in <String>[
      for (final slot in program.textures) slot.bindingName,
      if (readsDepth) 'surface_texture',
    ]..sort())
      PreparedSampler(
        name: name,
        group: group,
        textureBinding: binding++,
        samplerBinding: binding++,
        dimension: 'twoDimensional',
      ),
  ];

  final out = StringBuffer()
    ..writeln(
      '// The full-screen stage "${program.name}", written at run time.',
    );
  if (params != null) {
    out
      ..writeln('struct F3dMaterialParams {')
      ..writeAll(<String>[
        for (final p in uniforms) '    m_${p.name}: ${_memberType(p)},\n',
      ])
      ..writeln('}')
      ..writeln()
      ..writeln('@group($group) @binding(0) ')
      ..writeln('var<uniform> f3d_material_params: F3dMaterialParams;');
  }
  for (final sampler in samplers) {
    out
      ..writeln('@group($group) @binding(${sampler.textureBinding}) ')
      ..writeln('var ${sampler.name}_tex: texture_2d<f32>;')
      ..writeln('@group($group) @binding(${sampler.samplerBinding}) ')
      ..writeln('var ${sampler.name}_smp: sampler;');
  }
  // Version 5's `fragCoord`: WebGPU counts rows from the top, so it is the
  // fragment's position as the entry point is handed it.
  final readsCoord = program.inputsUsed.contains(materialFragCoordInput.name);
  final writer = _WgslWriter(
    surface: 'f3d_s',
    varying: (glsl) =>
        glsl == materialFragCoordInput.glsl ? 'f3d_frag_coord.xy' : glsl,
    params: 'f3d_material_params',
  );
  out
    ..writeln()
    ..writeln('@fragment ')
    ..writeln(
      'fn main(@location($uvLocation) v_uv: vec2<f32>'
      '${readsCoord ? ', @builtin(position) f3d_frag_coord: vec4<f32>' : ''}'
      ') -> @location(0) vec4<f32> {',
    );
  if (readsDepth) {
    out
      ..writeln(
        '    let f3d_stored: f32 = textureSampleLevel(surface_texture_tex, '
        'surface_texture_smp, v_uv, 0.0).w;',
      )
      ..writeln(
        '    let f3d_scene_depth: f32 = select(1000000.0, f3d_stored, '
        'f3d_stored > 0.0);',
      );
  }
  for (final statement in program.body) {
    out.write(
      statement.accept(
        _WgslStatements(
          writer,
          returns: (value) => '    return $value;\n',
          output: () => throw RuntimeShadersException(
            '$from: a full-screen stage has no outputs',
          ),
          unknown: (String what) =>
              throw RuntimeShadersException('$from: $what'),
        ),
      ),
    );
  }
  out.writeln('}');
  return PackedStage(
    wgsl: out.toString(),
    prepared: PreparedStage(
      glsl: emitMaterialFragment(program),
      attributes: const <PreparedAttribute>[],
      blocks: <PreparedBlock>[?params],
      samplers: samplers,
    ),
  );
}

/// Refuses, through [refuse], a block or a texture of the material's own
/// (D21): WebGPU numbers bindings by group, and a slot the host stage was
/// not built with has no number to be bound at while the game runs.
void _refuseOwnSlots(MaterialProgram program, Never Function(String) refuse) {
  final table = MaterialSlotTable.of(program);
  final own = <String>[
    for (final block in table.blocks)
      if (block.name != materialParametersBlock) 'the block ${block.name}',
    for (final texture in table.textures) 'the texture ${texture.name}',
  ];
  if (own.isEmpty) return;
  refuse(
    'a material with ${own.join(' and ')} of its own is compiled for WebGPU '
    'by the build (assets_src/), which numbers its bindings; at run time the '
    'stage it is spliced into has no binding for it',
  );
}

/// `MaterialParams` as std140 lays out the GLSL block the emitter writes.
PreparedBlock _paramsBlock(
  List<MaterialParameter> uniforms,
  int group,
  int binding,
) {
  final members = <PreparedMember>[];
  var offset = 0;
  for (final parameter in uniforms) {
    final components = parameter.type.components;
    // Version 5: an array is a lane of sixteen bytes an element.
    final align = switch (components) {
      _ when parameter.count != null => 16,
      1 => 4,
      2 => 8,
      _ => 16,
    };
    final size = switch (components) {
      _ when parameter.count != null => parameter.width * 4,
      1 => 4,
      2 => 8,
      3 => 12,
      _ => 16,
    };
    offset = (offset + align - 1) ~/ align * align;
    members.add(
      PreparedMember(
        name: parameter.name,
        offsetInBytes: offset,
        sizeInBytes: size,
      ),
    );
    offset += size;
  }
  return PreparedBlock(
    name: 'MaterialParams',
    group: group,
    binding: binding,
    sizeInBytes: (offset + 15) ~/ 16 * 16,
    members: members,
  );
}

/// [parameter]'s type as a member of the struct: its own, or for an array
/// (version 5) one of `vec4<f32>`, as the GLSL emitter declares it.
String _memberType(MaterialParameter parameter) => switch (parameter.count) {
  final count? => 'array<vec4<f32>, $count>',
  null => _type(parameter.type),
};

String _type(ExpressionType type) => switch (type.components) {
  1 => 'f32',
  2 => 'vec2<f32>',
  3 => 'vec3<f32>',
  4 => 'vec4<f32>',
  _ => throw StateError('a ${type.name} is not a value WGSL can hold'),
};

/// One statement of a fragment body as lines of WGSL: a `let` as a local,
/// a `return` as [returns] spells it, an `out` and a kind this build does
/// not know refused through [output] and [unknown].
final class _WgslStatements extends MaterialStatementVisitor<String> {
  const _WgslStatements(
    this.writer, {
    required this.returns,
    required this.output,
    required this.unknown,
  });

  final _WgslWriter writer;
  final String Function(String value) returns;
  final Never Function() output;
  final Never Function(String what) unknown;

  @override
  String visitLet(MaterialLet statement) {
    final value = statement.value;
    return '    let m_${statement.name}: ${_type(value.type)} = '
        '${writer.expression(value)};\n';
  }

  @override
  String visitReturn(MaterialReturn statement) =>
      returns(writer.expression(statement.value));

  @override
  String visitOutput(MaterialOutput statement) => output();

  @override
  String visitUnknown(MaterialStatement statement) => unknown(
    '${statement.runtimeType} is not a statement this build of the material '
    'language knows',
  );
}

/// One expression of the material language as WGSL.
final class _WgslWriter extends MaterialExpressionVisitor<String> {
  _WgslWriter({
    required this.surface,
    required this.varying,
    required this.params,
  });

  /// The local the surface is read into.
  final String surface;

  /// The private variable the host keeps a varying in, by its GLSL name.
  final String Function(String glsl) varying;

  /// The uniform the parameters are bound to.
  final String params;

  String expression(Expression expression) => expression.accept(this);

  @override
  String visitConstant(ExpressionConstant expression) {
    final ExpressionConstant(:value, :type) = expression;
    if (type.components == 1) return _number(value.single);
    return '${_type(type)}(${value.map(_number).join(', ')})';
  }

  @override
  String visitInputRef(MaterialInputRef expression) {
    final glsl = expression.input.glsl;
    // The surface's own fields keep their names in the WGSL struct.
    if (glsl.startsWith('s.')) return '$surface.${glsl.substring(2)}';
    return varying(glsl);
  }

  @override
  String visitLocalRef(MaterialLocalRef expression) => 'm_${expression.name}';

  @override
  String visitParamRef(MaterialParamRef expression) {
    final parameter = expression.parameter;
    if (parameter.uniform) return '$params.m_${parameter.name}';
    throw StateError(
      'The parameter "${parameter.name}" has no value. Call '
      'specialiseMaterial before splicing.',
    );
  }

  @override
  String visitConstruct(ExpressionConstruct expression) =>
      '${_type(expression.type)}'
      '(${expression.arguments.map(this.expression).join(', ')})';

  @override
  String visitSwizzle(ExpressionSwizzle expression) {
    const letters = 'xyzw';
    return '${this.expression(expression.target)}.'
        '${expression.components.map((i) => letters[i]).join()}';
  }

  @override
  String visitNegate(ExpressionNegate expression) =>
      '(-(${this.expression(expression.operand)}))';

  @override
  String visitBinary(ExpressionBinary expression) =>
      '(${this.expression(expression.left)} ${expression.op} '
      '${this.expression(expression.right)})';

  @override
  String visitCall(ExpressionCall expression) {
    final ExpressionCall(:builtin, :arguments) = expression;
    // Spread a float beside a vector for the component-wise builtins, as
    // the GLSL emitter does: WGSL's `clamp`, `min`, `max`, `pow`,
    // `smoothstep` and `step` take no mixed overloads at all.
    final width = arguments.fold(
      1,
      (int w, a) => a.type.components > w ? a.type.components : w,
    );
    // `refract`'s ratio is a float in WGSL too, and stays one.
    final spreads =
        builtin.componentWise && !identical(builtin, materialRefract);
    String spread(Expression argument) {
      final text = this.expression(argument);
      return spreads && width > 1 && argument.type.components == 1
          ? '${_type(ExpressionType.numeric[width]!)}($text)'
          : text;
    }

    // Every builtin is named in WGSL as the language names it: version 5's
    // `atan2` is WGSL's own, where GLSL spells it `atan`.
    return '${builtin.name}(${arguments.map(spread).join(', ')})';
  }

  @override
  String visitSample(MaterialSample expression) {
    final name = expression.slot.bindingName;
    return 'textureSample(${name}_tex, ${name}_smp, '
        '${this.expression(expression.uv)})';
  }

  // Version 5: the element at the index's whole part, clamped to the array,
  // narrowed to the element's lanes as the GLSL emitter narrows it.
  @override
  String visitArrayRead(MaterialArrayRead expression) {
    final array = expression.array;
    final last = _number(array.count! - 1.0);
    final element =
        '$params.m_${array.name}'
        '[u32(clamp(${this.expression(expression.index)}, 0.0, $last))]';
    return switch (array.type.components) {
      4 => element,
      final lanes => '$element.${'xyzw'.substring(0, lanes)}',
    };
  }

  @override
  String visitUnknown(Expression expression) => throw ArgumentError.value(
    expression,
    'expression',
    'not an expression this build of the material language knows',
  );
}

/// A WGSL float literal: always with a point or an exponent, and a negative
/// one in brackets so it never follows another minus.
String _number(double value) {
  if (!value.isFinite) {
    throw ArgumentError('$value cannot be written as a WGSL literal.');
  }
  final text = value.abs().toString();
  final literal = text.contains('.') || text.contains('e') ? text : '$text.0';
  return value < 0 ? '(-$literal)' : literal;
}
