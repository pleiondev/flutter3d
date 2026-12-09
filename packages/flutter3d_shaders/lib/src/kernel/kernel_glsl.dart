/// A kernel's tree as GLSL: what `impellerc` compiles into a compute stage of
/// the engine's bundle for Impeller — 1.0.0-rc.4.
///
/// The same tree `emitWgsl` reads, and the same rules: every operation
/// parenthesised, so the precedence is the tree's; every f32 sum, difference
/// and product passed through `f3d_exact`, so no compiler fuses it into a
/// multiply-add the other placements do not make (see `kernel_wgsl.dart` for
/// why a bit cast and an inclusive or with a hidden zero is what holds); an
/// RGBA8 image store handed its level's own value, ties to even.
///
/// **Named as flutter_gpu looks them up.** A storage buffer is a block named
/// after its binding, holding one runtime-sized array, `data`; a uniform
/// block keeps its name and its members' names; a texture is a sampler
/// named after its binding. `ComputePass` finds each by that name
/// (`Shader.getStorageBufferSlot`, `getUniformSlot`), so a name GLSL keeps
/// for itself (`input`, `out`, `sample`) cannot be a binding here, and is
/// refused with an [UnsupportedError] naming it. Locals and shared arrays
/// are prefixed (`l_`, `s_`) and may be called anything.
///
/// **What WGSL gives and GLSL does not, written out.** Workgroup memory is
/// zeroed at the start of the entry point, as WGSL zeroes it, before a
/// barrier every invocation reaches; `round` is `roundEven`, WGSL's; a
/// remainder of signed integers or of floats truncates, as WGSL's does,
/// where GLSL leaves a negative operand undefined; a shift amount is masked
/// to the bit width; an atomic load is an add of nought, GLSL having no
/// `atomicLoad` on a buffer.
library;

import 'kernel_ast.dart';

/// [kernel] as one GLSL compute shader, for `impellerc`.
String emitGlsl(KKernel kernel) => _GlslEmitter(kernel).module();

/// Words GLSL keeps for itself that a kernel may give a binding or a
/// member, which flutter_gpu would then have to be asked for by.
const Set<String> _reserved = <String>{
  'active',
  'asm',
  'atomic_uint',
  'attribute',
  'bool',
  'break',
  'buffer',
  'case',
  'cast',
  'centroid',
  'class',
  'coherent',
  'common',
  'const',
  'continue',
  'default',
  'discard',
  'do',
  'double',
  'else',
  'enum',
  'extern',
  'external',
  'false',
  'filter',
  'fixed',
  'flat',
  'float',
  'for',
  'goto',
  'half',
  'highp',
  'if',
  'image2D',
  'in',
  'inline',
  'inout',
  'input',
  'int',
  'interface',
  'invariant',
  'layout',
  'long',
  'lowp',
  'mat2',
  'mat3',
  'mat4',
  'mediump',
  'namespace',
  'noinline',
  'noperspective',
  'out',
  'output',
  'partition',
  'patch',
  'precise',
  'precision',
  'public',
  'readonly',
  'resource',
  'restrict',
  'return',
  'sample',
  'sampler2D',
  'shared',
  'short',
  'sizeof',
  'smooth',
  'static',
  'struct',
  'subroutine',
  'superp',
  'switch',
  'template',
  'this',
  'true',
  'typedef',
  'uint',
  'uniform',
  'union',
  'unsigned',
  'using',
  'varying',
  'vec2',
  'vec3',
  'vec4',
  'void',
  'volatile',
  'while',
  'writeonly',
};

final class _GlslEmitter {
  _GlslEmitter(this._kernel);

  final KKernel _kernel;

  /// The vector sizes, one for a scalar, whose results went through an
  /// `f3d_exact`.
  final Set<int> _exact = <int>{};

  /// Whether the kernel stores to an RGBA8 image, and so needs
  /// `f3d_unorm8`.
  bool _storesImage = false;

  /// The GLSL image format of a kernel's texel [format].
  static String _format(String format) => switch (format) {
    'rgba16float' => 'rgba16f',
    'rgba32float' => 'rgba32f',
    'r32float' => 'r32f',
    final other => other,
  };

  String _name(String name, String what) {
    if (_reserved.contains(name) || name.startsWith('gl_')) {
      throw UnsupportedError(
        'the ${_kernel.name} kernel calls $what "$name", which GLSL keeps for '
        'itself; flutter_gpu finds a binding by its name, so rename it to run '
        'on Impeller',
      );
    }
    return name;
  }

  String module() {
    final kernel = _kernel;
    final body = StringBuffer();
    _block(body, kernel.body, 1);
    final group = kernel.workgroup;
    final out = StringBuffer()
      ..writeln('// ${kernel.name}, translated from the kernel language.')
      ..writeln(
        'layout(local_size_x = ${group.x}, local_size_y = ${group.y}, '
        'local_size_z = ${group.z}) in;',
      );
    for (final b in kernel.bindings) {
      final name = _name(b.name, 'a binding');
      switch (b.kind) {
        case KBindingKind.buffer:
          out.writeln(
            'layout(std430, binding = ${b.index}) '
            '${b.writable || b.atomic ? '' : 'readonly '}buffer $name { '
            '${_type(b.element)} data[]; } b_$name;',
          );
        case KBindingKind.uniform:
          out.writeln('uniform $name {');
          for (final m in b.members) {
            out.writeln('  ${_type(m.type)} ${_name(m.name, 'a member')};');
          }
          out.writeln('} b_$name;');
        case KBindingKind.texture:
          out.writeln('uniform sampler2D $name;');
        case KBindingKind.image:
          out.writeln(
            'layout(${_format(b.format)}, binding = ${b.index}) uniform '
            'writeonly image2D $name;',
          );
        default:
          throw UnsupportedError('GLSL has no binding for ${b.kind}');
      }
    }
    for (final s in kernel.shared) {
      out.writeln('shared ${_type(s.element)} s_${s.name}[${s.count}];');
    }
    if (_exact.isNotEmpty) {
      out
        ..writeln()
        ..writeln('// Zero, and not provably so: see f3d_exact.')
        ..writeln('uint f3d_zero;');
      for (final n in _exact.toList()..sort()) {
        final name = n == 1 ? 'f3d_exact' : 'f3d_exact$n';
        final f = n == 1 ? 'float' : 'vec$n';
        final zero = n == 1 ? 'f3d_zero' : 'uvec$n(f3d_zero)';
        out.writeln(
          '$f $name($f x) { return uintBitsToFloat(floatBitsToUint(x) | '
          '$zero); }',
        );
      }
    }
    if (_storesImage) {
      out
        ..writeln()
        ..writeln(
          '// The level a store means, ties to even, as every device reads '
          'it.',
        )
        ..writeln(
          'vec4 f3d_unorm8(vec4 v) { return roundEven(clamp(v, vec4(0.0), '
          'vec4(1.0)) * 255.0) / 255.0; }',
        );
    }
    out
      ..writeln()
      ..writeln('void main() {');
    if (_exact.isNotEmpty) {
      out.writeln('  f3d_zero = gl_GlobalInvocationID.z >> 31u;');
    }
    if (kernel.shared.isNotEmpty) {
      // WGSL zeroes workgroup memory and GLSL does not: every invocation
      // clears its share, and none reads before all have.
      final invocations = group.x * group.y * group.z;
      for (final s in kernel.shared) {
        out
          ..writeln(
            '  for (uint f3d_i = gl_LocalInvocationIndex; f3d_i < '
            '${s.count}u; f3d_i += ${invocations}u) {',
          )
          ..writeln('    s_${s.name}[f3d_i] = ${_zero(s.element)};')
          ..writeln('  }');
      }
      out
        ..writeln('  memoryBarrierShared();')
        ..writeln('  barrier();');
    }
    out
      ..write(body)
      ..writeln('}');
    return out.toString();
  }

  static String _zero(KType type) => switch (type.concrete) {
    KType.u32 => '0u',
    KType.f32 => '0.0',
    _ => '0',
  };

  static String _type(KType type) => switch (type.concrete) {
    KType.f32 => 'float',
    KType.i32 => 'int',
    KType.u32 => 'uint',
    KType.boolean => 'bool',
    KType.vec2 => 'vec2',
    KType.vec3 => 'vec3',
    KType.vec4 => 'vec4',
    KType.uvec3 => 'uvec3',
    final other => throw UnsupportedError('GLSL has no type for $other'),
  };

  void _block(StringBuffer out, List<KStmt> statements, int depth) {
    final indent = '  ' * depth;
    for (final s in statements) {
      switch (s) {
        case KDeclare(:final local, :final value):
          out.writeln(
            '$indent${_type(local.type)} l_${local.name} = ${_expr(value)};',
          );
        case KAssign(:final local, :final value):
          out.writeln('${indent}l_${local.name} = ${_expr(value)};');
        case KBufferWrite(:final binding, :final index, :final value):
          out.writeln(
            '${indent}b_${binding.name}.data[${_expr(index)}] = '
            '${_expr(value)};',
          );
        case KAtomicStore(
          :final op,
          :final binding,
          :final index,
          :final value,
        ):
          // GLSL has no atomic store on a buffer; an exchange whose answer
          // is let go is one.
          final call = op == 'add' ? 'atomicAdd' : 'atomicExchange';
          out.writeln(
            '$indent$call(b_${binding.name}.data[${_expr(index)}], '
            '${_expr(value)});',
          );
        case KImageStore(:final binding, :final x, :final y, :final value):
          final unorm8 = binding.format == 'rgba8';
          if (unorm8) _storesImage = true;
          out.writeln(
            '${indent}imageStore(${binding.name}, ${_coordinates(x, y)}, '
            '${unorm8 ? 'f3d_unorm8(${_expr(value)})' : _expr(value)});',
          );
        case KSharedWrite(:final array, :final index, :final value):
          out.writeln(
            '${indent}s_${array.name}[${_expr(index)}] = ${_expr(value)};',
          );
        case KBarrier():
          // Storage as well as workgroup memory, as the WGSL barrier holds
          // both.
          out
            ..writeln('${indent}memoryBarrierBuffer();')
            ..writeln('${indent}memoryBarrierShared();')
            ..writeln('${indent}barrier();');
        case KIf(:final condition, :final then, :final otherwise):
          out.writeln('${indent}if (${_expr(condition)}) {');
          _block(out, then, depth + 1);
          if (otherwise.isEmpty) {
            out.writeln('$indent}');
          } else {
            out.writeln('$indent} else {');
            _block(out, otherwise, depth + 1);
            out.writeln('$indent}');
          }
        case KFor(:final counter, :final from, :final to, :final body):
          final c = 'l_${counter.name}';
          final one = counter.type == KType.u32 ? '1u' : '1';
          out.writeln(
            '${indent}for (${_type(counter.type)} $c = ${_expr(from)}; '
            '$c < ${_expr(to)}; $c = $c + $one) {',
          );
          _block(out, body, depth + 1);
          out.writeln('$indent}');
        case KBreak():
          out.writeln('${indent}break;');
        case KContinue():
          out.writeln('${indent}continue;');
        case KReturn():
          out.writeln('${indent}return;');
      }
    }
  }

  String _coordinates(KExpr x, KExpr y) => 'ivec2(${_asInt(x)}, ${_asInt(y)})';

  String _asInt(KExpr e) =>
      e.type.concrete == KType.i32 ? _expr(e) : 'int(${_expr(e)})';

  String _expr(KExpr e) => switch (e) {
    KIntLiteral(:final value, :final type) => _int(value, type),
    KFloatLiteral(:final value) => _float(value),
    KBoolLiteral(:final value) => '$value',
    KLocalRef(:final local) => 'l_${local.name}',
    KInvocationId() => 'gl_GlobalInvocationID',
    KLocalId() => 'gl_LocalInvocationID',
    KGroupId() => 'gl_WorkGroupID',
    KUniformRead(:final binding, :final member) =>
      'b_${binding.name}.${member.name}',
    KSharedRead(:final array, :final index) =>
      's_${array.name}[${_expr(index)}]',
    KBufferRead(:final binding, :final index) =>
      'b_${binding.name}.data[${_expr(index)}]',
    KBufferLength(:final binding) => 'uint(b_${binding.name}.data.length())',
    KAtomic(:final op, :final binding, :final index, :final value) =>
      switch (op) {
        'load' =>
          'atomicAdd(b_${binding.name}.data[${_expr(index)}], '
              '${_zero(binding.element)})',
        'exchange' =>
          'atomicExchange(b_${binding.name}.data[${_expr(index)}], '
              '${_expr(value!)})',
        _ =>
          'atomicAdd(b_${binding.name}.data[${_expr(index)}], '
              '${_expr(value!)})',
      },
    KTextureSize(:final binding, :final height) =>
      'uint(textureSize(${binding.name}, 0).${height ? 'y' : 'x'})',
    KTextureLoad(:final binding, :final x, :final y) =>
      'texelFetch(${binding.name}, ${_coordinates(x, y)}, 0)',
    KSwizzle(:final target, :final components) =>
      '(${_expr(target)}).${components.map((c) => 'xyzw'[c]).join()}',
    KUnary(:final op, :final operand) => '($op${_expr(operand)})',
    KBinary(:final op, :final left, :final right, :final type) => _binary(
      op,
      left,
      right,
      type,
    ),
    KCall(:final function, :final arguments) => _call(function, arguments),
  };

  String _binary(String op, KExpr left, KExpr right, KType type) {
    final l = _expr(left);
    final r = _expr(right);
    final operands = left.type.concrete;
    return switch (op) {
      // The amount masked to the bit width, as every placement masks it.
      '<<' || '>>' =>
        '($l $op ($r & ${right.type.concrete == KType.u32 ? '31u' : '31'}))',
      '+' || '-' || '*' when type == KType.f32 || type.scalar == KType.f32 =>
        _exactly('$l $op $r', type.components),
      // WGSL's remainder truncates; GLSL has none for floats and leaves a
      // negative integer operand undefined.
      '%' when operands == KType.f32 || operands.scalar == KType.f32 =>
        '($l - ($r * trunc($l / $r)))',
      '%' when operands == KType.i32 => '($l - ($r * ($l / $r)))',
      // WGSL's `&` and `|` take booleans; GLSL's do not.
      '&' when operands == KType.boolean => '($l && $r)',
      '|' when operands == KType.boolean => '($l || $r)',
      _ => '($l $op $r)',
    };
  }

  String _exactly(String sum, int components) {
    _exact.add(components);
    return '${components == 1 ? 'f3d_exact' : 'f3d_exact$components'}($sum)';
  }

  String _call(String function, List<KExpr> arguments) {
    final args = arguments.map(_expr).toList();
    return switch (function) {
      'select' when arguments[0].type == KType.boolean =>
        '((${args[0]}) ? (${args[1]}) : (${args[2]}))',
      'select' => 'mix(${args[2]}, ${args[1]}, ${args[0]})',
      'f32' => 'float(${args.single})',
      'i32' => 'int(${args.single})',
      'u32' => 'uint(${args.single})',
      // WGSL's round is to even, and so is every other placement's.
      'round' => 'roundEven(${args.single})',
      _ => '$function(${args.join(', ')})',
    };
  }

  static String _int(int value, KType type) {
    if (type == KType.u32) return '${value}u';
    // The one int whose magnitude has no int literal.
    if (value == -0x80000000) return '(-2147483647 - 1)';
    return value < 0 ? '(-${-value})' : '$value';
  }

  /// An f32 as a GLSL literal that reads back as exactly that f32: the
  /// shortest decimal of the double, which already holds an f32 exactly.
  static String _float(double value) {
    final text = value == value.truncateToDouble() && value.abs() < 1e15
        ? value.toStringAsFixed(1)
        : '$value';
    return value < 0 ? '($text)' : text;
  }
}
