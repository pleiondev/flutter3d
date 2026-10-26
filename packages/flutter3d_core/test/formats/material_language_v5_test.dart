/// Version 5 of the material language: what a stage knows of the frame it
/// is drawn in, and the builtins `exp`, `atan2`, `reflect`, `refract` and
/// `cross`.
///
///     dart test test/formats/material_language_v5_test.dart
library;

import 'package:flutter3d_core/data_plugins.dart' show fullscreenMaterialWgsl;
import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A surface whose fragment body is [body], in language [version].
String _surface(int version, String body) =>
    '''
f3dmat $version
material Five {
  fragment {
$body
  }
}
''';

/// A fragment of a surface facing up, seen from above and to one side.
MaterialSurfaceValues _fragment({
  List<double> normal = const <double>[0, 1, 0],
  List<double> view = const <double>[-0.6, 0.8, 0],
}) => MaterialSurfaceValues(
  inputs: <String, List<double>>{
    'albedo': const <double>[0.5, 0.5, 0.5],
    'alpha': const <double>[1],
    'normal': normal,
    'view': view,
    'nDotV': const <double>[0.8],
    'metallic': const <double>[0],
    'roughness': const <double>[0.5],
    'occlusion': const <double>[1],
    'emissive': const <double>[0, 0, 0],
    'ambient': const <double>[0, 0, 0],
    'uv': const <double>[0.25, 0.75],
    'world': const <double>[0, 0, 0],
  },
  sample: (slot, u, v) => const <double>[1, 1, 1, 1],
);

List<double> _run(String body, [MaterialSurfaceValues? at]) => evaluateMaterial(
  specializeMaterial(
    parseMaterial(_surface(materialLanguageFrameVersion, body)),
    const MaterialVariant('Five'),
  ),
  at ?? _fragment(),
);

Matcher _near(List<double> expected) => pairwiseCompare(
  expected,
  (Object? a, Object? b) => ((a! as double) - (b! as double)).abs() < 1e-9,
  'within 1e-9 of',
);

void main() {
  group('the five builtins', () {
    test('arrive with version 5, and leave their names free before it', () {
      // Mutation: write any of them into `materialBuiltinVersions` at 1, and
      // a version 4 file that binds `let cross` stops compiling.
      for (final name in <String>[
        'exp',
        'atan2',
        'reflect',
        'refract',
        'cross',
      ]) {
        expect(materialBuiltinVersions[name], materialLanguageFrameVersion);
        final binds =
            '    let $name = 2.0;\n    return vec4(albedo * $name, alpha);';
        expect(
          parseMaterial(_surface(materialLanguageFrameVersion - 1, binds)).name,
          'Five',
          reason: '$name is a name in version 4',
        );
        expect(
          () => parseMaterial(_surface(materialLanguageFrameVersion, binds)),
          throwsA(
            isA<MaterialSyntaxException>().having(
              (e) => e.message,
              'message',
              contains('is a builtin function'),
            ),
          ),
          reason: '$name is a builtin in version 5',
        );
      }
      expect(
        () => parseMaterial(
          _surface(4, '    return vec4(vec3(exp(nDotV)), alpha);'),
        ),
        throwsA(isA<MaterialSyntaxException>()),
      );
    });

    test('compute on the software backend what GLSL computes', () {
      // Mutation: swap atan2's arguments, drop the 2 from reflect, or let
      // refract answer past the critical angle, and a component moves.
      expect(
        _run(
          '    return vec4(atan2(normal.y, view.x), exp(nDotV), '
          'atan2(view.x, normal.y), exp(0.0 - nDotV));',
        ),
        _near(<double>[
          2.1112158270654806, // atan2(1, -0.6)
          2.225540928492468, // e^0.8
          -0.5404195002705842, // atan2(-0.6, 1)
          0.44932896411722156, // e^-0.8
        ]),
      );
      // The view turned round is the ray coming in; reflected in a floor it
      // goes up again, its height turned over.
      expect(
        _run('    return vec4(reflect(0.0 - view, normal), 1.0);'),
        _near(<double>[0.6, 0.8, 0, 1]),
      );
      // Into glass from air at a half: d = -0.8, k = 1 - 0.25 * 0.36.
      expect(
        _run('    return vec4(refract(0.0 - view, normal, 0.5), 1.0);'),
        _near(<double>[0.3, -0.4 - (0.5 * -0.8 + 0.9539392014169457), 0, 1]),
      );
      // Out of glass at two, past the critical angle: nothing goes on.
      expect(
        _run('    return vec4(refract(0.0 - view, normal, 2.0), 1.0);'),
        _near(<double>[0, 0, 0, 1]),
      );
      expect(
        _run('    return vec4(cross(normal, view), 1.0);'),
        _near(<double>[0, 0, 0.6, 1]),
      );
    });

    test('are refused at a shape GLSL does not compile', () {
      // Mutation: let the parser spread refract's ratio as it spreads
      // mix's, and `refract(view, normal, vec3(…))` reaches glslang.
      for (final call in <String>[
        'reflect(nDotV, nDotV)',
        'vec3(refract(view, normal, view).x)',
        'vec3(refract(nDotV, nDotV, 0.5))',
        'cross(view.xy, normal.xy).xxx',
        'reflect(view, nDotV)',
      ]) {
        expect(
          () => parseMaterial(
            _surface(
              materialLanguageFrameVersion,
              '    return vec4($call, 1.0);',
            ),
          ),
          throwsA(isA<MaterialSyntaxException>()),
          reason: call,
        );
      }
    });

    test('are written in GLSL as GLSL spells them', () {
      final glsl = emitMaterialFragment(
        specializeMaterial(
          parseMaterial(
            _surface(
              materialLanguageFrameVersion,
              '    let a = atan2(normal.y, view.x);\n'
              '    let r = refract(0.0 - view, normal, 0.5);\n'
              '    return vec4(reflect(r, normal) + cross(view, normal) * '
              'exp(a), 1.0);',
            ),
          ),
          const MaterialVariant('Five'),
        ),
      );
      // Mutation: write `atan2` as the language names it, and glslang
      // refuses a function it has never heard of; spread the ratio, and it
      // refuses `refract(vec3, vec3, vec3)`.
      expect(glsl, contains('float a = atan(s.n.y, s.v.x);'));
      expect(glsl, contains('vec3 r = refract((0.0 - s.v), s.n, 0.5);'));
      expect(glsl, contains('reflect(r, s.n)'));
      expect(glsl, contains('cross(s.v, s.n)'));
      expect(glsl, contains('exp(a)'));
      expect(glsl, isNot(contains('atan2')));
    });

    test('are written in WGSL as WGSL spells them', () {
      final wgsl = fullscreenMaterialWgsl(
        specializeMaterial(
          parseMaterial('''
f3dmat 5
fullscreen Five {
  fragment {
    let c = sample(scene, uv);
    let v = normalize(vec3(uv, 1.0));
    let n = vec3(0.0, 0.0, 1.0);
    let a = atan2(uv.y, uv.x);
    let r = refract(0.0 - v, n, 0.5);
    return vec4(c.rgb + reflect(r, n) + cross(v, n) * exp(a), c.a);
  }
}
'''),
          const MaterialVariant('Five'),
        ),
        uvLocation: 0,
        from: 'five.f3dmat',
      ).wgsl;
      // Mutation: spell `atan2` GLSL's way here, and naga refuses `atan`
      // of two arguments.
      expect(wgsl, contains('atan2('));
      expect(wgsl, isNot(contains('atan(')));
      expect(wgsl, contains('refract('));
      expect(wgsl, isNot(contains('vec3<f32>(0.5)')));
      expect(wgsl, contains('reflect('));
      expect(wgsl, contains('cross('));
      expect(wgsl, contains('exp('));
    });

    test('are lowered to the kernel language, but atan2', () {
      const source = '''
f3dmat 5
compute Bent {
  kernel {
    let i = normalize(vec3(uv.x - 0.5, -1.0, uv.y - 0.5));
    let n = vec3(0.0, 1.0, 0.0);
    let up = reflect(i, n);
    let on = refract(i, n, 0.66);
    let side = cross(i, n);
    return vec4(up.y, 0.5 + 0.5 * on.x, 0.5 + 0.5 * side.z, exp(0.0 - uv.x));
  }
}
''';
      // Mutation: lower `reflect` without its 2, or `exp` as a power of 2,
      // and the bytes part from the software evaluator's.
      final program = parseMaterial(source);
      final lowered = lowerMaterialCompute(program);
      expect(lowered.source, startsWith('kernel 1\n'));
      const size = 6;
      final pixels = lowered.bake(size, size);
      for (var y = 0; y < size; y++) {
        for (var x = 0; x < size; x++) {
          final uv = <double>[(x + 0.5) / size, (y + 0.5) / size];
          final expected = evaluateMaterial(
            program,
            MaterialSurfaceValues(
              inputs: <String, List<double>>{
                'cell': <double>[x.toDouble(), y.toDouble()],
                'size': const <double>[size * 1.0, size * 1.0],
                'uv': uv,
              },
              sample: (slot, u, v) => const <double>[0, 0, 0, 0],
            ),
          );
          for (var c = 0; c < 4; c++) {
            final byte = pixels.rgba[(y * size + x) * 4 + c];
            final want = (expected[c].clamp(0.0, 1.0) * 255).round();
            expect(
              (byte - want).abs(),
              lessThanOrEqualTo(1),
              reason: '$x,$y,$c',
            );
          }
        }
      }
      // Mutation: lower atan2 as anything, and a stage computes on the GPU
      // what the software backend would not.
      expect(
        () => lowerMaterialCompute(
          parseMaterial(
            source.replaceFirst('exp(0.0 - uv.x)', 'atan2(uv.y, uv.x)'),
          ),
        ),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('atan2'),
          ),
        ),
      );
    });
  });

  group('the frame', () {
    test('is read in every block, the camera in the vertex block alone', () {
      final program = parseMaterial('''
f3dmat 5
material Frame {
  vertex {
    let swing = sin(time) * 0.1 + deltaTime * 0.0 + frame * 0.0;
    out world = world + cameraRight * swing + cameraUp * (viewport.x * 0.0) + cameraPosition * 0.0;
  }
  light { return albedo * (1.0 + 0.0 * time) * nDotL; }
  fragment { return vec4(lit * fract(fragCoord.x * 0.5 + time), alpha); }
}
''');
      // Mutation: give the frame's inputs to the fragment body alone, and a
      // light block that flickers with `time` is not bound.
      expect(
        program.inputsUsed,
        containsAll(<String>[
          'time',
          'deltaTime',
          'frame',
          'fragCoord',
          'cameraRight',
          'cameraUp',
          'cameraPosition',
          'viewport',
        ]),
      );
      final glsl = emitMaterialFragment(
        specializeMaterial(program, const MaterialVariant('Frame')),
      );
      // One member at nought the renderer fills, not a uniform of the
      // author's: its typed accessor leaves it out.
      expect(glsl, contains('  vec4 f3d_frame;'));
      expect(glsl, contains('material_params.f3d_frame.x'));
      expect(glsl, contains('FragCoordFromTop(material_params.f3d_frame.w)'));
      final vertex = emitMaterialVertex(
        specializeMaterial(program, const MaterialVariant('Frame')),
      );
      expect(vertex, contains('  vec3 f3d_camera_right;'));
      expect(vertex, contains('material_params.f3d_camera_right'));
      expect(vertex, contains('material_params.f3d_viewport.x'));
    });

    test('is read from version 5, and is a name before it', () {
      for (final name in <String>['time', 'deltaTime', 'frame', 'fragCoord']) {
        final binds =
            '    let $name = 0.5;\n    return vec4(albedo * $name, alpha);';
        // Mutation: take the frame's names in every version, and the
        // version 2 Kelp with its `uniform float time` stops compiling.
        expect(parseMaterial(_surface(4, binds)).name, 'Five', reason: name);
        expect(
          () => parseMaterial(_surface(5, binds)),
          throwsA(isA<MaterialSyntaxException>()),
          reason: name,
        );
      }
      expect(
        parseMaterial('''
f3dmat 4
material Kelp {
  uniform float time = 0.0;
  fragment { return vec4(albedo * time, alpha); }
}
''').parameters.single.name,
        'time',
      );
      expect(
        () => parseMaterial(
          _surface(4, '    return vec4(albedo * time, alpha);'),
        ),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('"f3dmat 5"'),
          ),
        ),
      );
    });

    test('is refused where it has no meaning, saying where it is read', () {
      String vertex(String reads) =>
          'f3dmat 5\nmaterial M { vertex { out world = world + $reads; } '
          'fragment { return vec4(albedo, alpha); } }';
      // Mutation: hand the vertex block `fragCoord`, and a stage reads a
      // position the vertex stage does not have.
      expect(
        () => parseMaterial(vertex('vec3(fragCoord, 0.0)')),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('read in the fragment body'),
          ),
        ),
      );
      expect(
        () => parseMaterial(
          _surface(5, '    return vec4(cameraPosition, alpha);'),
        ),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('read in the vertex block'),
          ),
        ),
      );
      expect(
        () => parseMaterial('''
f3dmat 5
compute Waves {
  kernel { return vec4(sin(time)); }
}
'''),
        throwsA(isA<MaterialSyntaxException>()),
      );
    });

    test('is what the software backend reads from the bound members', () {
      // Mutation: read `time` from the inputs a backend fills, and the
      // software backend draws every frame at nought.
      final values = _fragment();
      final at = MaterialSurfaceValues(
        inputs: <String, List<double>>{
          ...values.inputs,
          'fragCoord': const <double>[3.5, 2.5],
        },
        uniforms: const <String, List<double>>{
          'f3d_frame': <double>[1.25, 0.125, 90, 0],
        },
        sample: values.sample,
      );
      expect(
        _run('    return vec4(time, deltaTime, frame, fragCoord.y);', at),
        _near(<double>[1.25, 0.125, 90, 2.5]),
      );
    });

    test('a full-screen stage on WebGPU reads its position from the entry', () {
      final wgsl = fullscreenMaterialWgsl(
        specializeMaterial(
          parseMaterial('''
f3dmat 5
fullscreen Scan {
  fragment {
    let c = sample(scene, uv);
    let line = step(0.5, fract(fragCoord.y * 0.5 + time));
    return vec4(c.rgb * line, c.a);
  }
}
'''),
          const MaterialVariant('Scan'),
        ),
        uvLocation: 0,
        from: 'scan.f3dmat',
      ).wgsl;
      // Mutation: write the GLSL's `FragCoordFromTop` into the WGSL, and
      // naga has no such function.
      expect(wgsl, contains('@builtin(position) f3d_frag_coord: vec4<f32>'));
      expect(wgsl, contains('f3d_frag_coord.xy.y'));
      expect(wgsl, contains('f3d_material_params.m_f3d_frame.x'));
    });
  });

  group('globals', () {
    const grass = '''
f3dmat 5
material Grass {
  uniform vec3 tint = vec3(0.3, 0.6, 0.2);
  globals {
    float wind = 0.25;
    vec3 season = vec3(1.0, 0.9, 0.8);
  }
  vertex { out world = world + vec3(wind * position.y, 0.0, 0.0); }
  fragment { return vec4(albedo * tint * season, alpha); }
}
''';

    test('each is a member the renderer fills, at its default', () {
      final program = parseMaterial(grass);
      // Mutation: declare a global as a uniform of the author's, and its
      // typed accessor offers a value the frame then overwrites.
      expect(program.globals.keys, <String>['wind', 'season']);
      expect(program.globals['wind']!.name, '${materialGlobalPrefix}wind');
      expect(program.globals['wind']!.defaultValue, <double>[0.25]);
      expect(program.globals['season']!.block, materialParametersBlock);
      final variant = specializeMaterial(program, const MaterialVariant('G'));
      expect(
        emitMaterialFragment(variant),
        contains('  vec3 f3d_global_season;'),
      );
      expect(
        emitMaterialVertex(variant),
        contains('(material_params.f3d_global_wind * f3d_position.y)'),
      );
      // The software backend reads the bound member, its default unbound.
      final values = _fragment();
      List<double> run(Map<String, List<double>> uniforms) => evaluateMaterial(
        variant,
        MaterialSurfaceValues(
          inputs: values.inputs,
          uniforms: uniforms,
          sample: values.sample,
        ),
      );
      expect(
        run(const <String, List<double>>{}),
        _near(<double>[0.5 * 0.3 * 1.0, 0.5 * 0.6 * 0.9, 0.5 * 0.2 * 0.8, 1]),
      );
      expect(
        run(const <String, List<double>>{
          'f3d_global_season': <double>[0.5, 0.5, 0.5],
        })[0],
        closeTo(0.5 * 0.3 * 0.5, 1e-12),
      );
    });

    test('are version 5, one block, and take no name twice', () {
      expect(
        () => parseMaterial(grass.replaceFirst('f3dmat 5', 'f3dmat 4')),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('"f3dmat 5"'),
          ),
        ),
      );
      for (final bad in <String>[
        grass.replaceFirst('vec3 season', 'vec3 tint'),
        grass.replaceFirst(
          'float wind = 0.25;',
          'float wind = 0.25; float wind = 1.0;',
        ),
        grass.replaceFirst('globals {', 'globals { float time = 0.0;'),
        grass.replaceFirst(
          'vertex {',
          'globals { float rain = 0.0; } vertex {',
        ),
      ]) {
        // Mutation: let a global take a uniform's or a built-in's name, and
        // a body reads one where its author meant the other.
        expect(
          () => parseMaterial(bad),
          throwsA(isA<MaterialSyntaxException>()),
        );
      }
      expect(
        () => parseMaterial('''
f3dmat 5
compute Waves {
  globals { float wind = 0.0; }
  kernel { return vec4(wind); }
}
'''),
        throwsA(isA<MaterialSyntaxException>()),
      );
    });
  });

  group('colormap', () {
    const heat = '''
f3dmat 5
material Heat {
  uniform float lo = 0.0;
  uniform float hi = 2.0;
  texture lut;
  fragment { return vec4(colormap(lut, world.y, lo, hi).rgb, alpha); }
}
''';

    test('reads the table across its width, clamped to its ends', () {
      final program = specializeMaterial(
        parseMaterial(heat),
        const MaterialVariant('Heat'),
      );
      List<double> at(double height) {
        final values = _fragment();
        return evaluateMaterial(
          program,
          MaterialSurfaceValues(
            inputs: <String, List<double>>{
              ...values.inputs,
              'world': <double>[0, height, 0],
            },
            // The texel is where it was read: u in red, v in green.
            sample: (slot, u, v) => <double>[u, v, 0, 1],
          ),
        );
      }

      // Mutation: map the value without the range, or read the table at
      // its top row, and a scale reads the wrong colour.
      expect(at(0.5), _near(<double>[0.25, 0.5, 0, 1]));
      expect(at(-1), _near(<double>[0, 0.5, 0, 1]));
      expect(at(5), _near(<double>[1, 0.5, 0, 1]));
      expect(
        emitMaterialFragment(program),
        contains(
          'texture(material_lut, vec2(clamp(((v_world_position.y - '
          'material_params.lo) / (material_params.hi - material_params.lo)), '
          '0.0, 1.0), 0.5))',
        ),
      );
    });

    test('is version 5, and a fragment\'s', () {
      expect(
        () => parseMaterial(heat.replaceFirst('f3dmat 5', 'f3dmat 4')),
        throwsA(isA<MaterialSyntaxException>()),
      );
      expect(
        () => parseMaterial(
          heat.replaceFirst(
            'fragment {',
            'vertex { out world = world * colormap(lut, 0.5, 0.0, 1.0).x; } fragment {',
          ),
        ),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('binds no texture'),
          ),
        ),
      );
      expect(
        () => parseMaterial(heat.replaceFirst('world.y, lo', 'world, lo')),
        throwsA(isA<MaterialSyntaxException>()),
      );
    });
  });

  group('sampleDepth', () {
    const edges = '''
f3dmat 5
fullscreen Edges {
  fragment {
    let c = sample(scene, uv);
    let rise = sampleDepth(uv + vec2(0.01, 0.0)) - sceneDepth;
    return vec4(c.rgb * clamp(1.0 - abs(rise), 0.0, 1.0), c.a);
  }
}
''';

    test('reads the surface buffer away from the pixel, the sky where '
        'nothing was drawn', () {
      final program = specializeMaterial(
        parseMaterial(edges),
        const MaterialVariant('Edges'),
      );
      // Mutation: leave the stage reading the surface buffer unsaid, and
      // the frame never binds it.
      expect(describeMaterial(program).readsSurfaceBuffer, isTrue);
      final glsl = emitMaterialFragment(program);
      expect(
        'uniform sampler2D surface_texture;'.allMatches(glsl),
        hasLength(1),
      );
      expect(
        glsl,
        contains(
          'texture(surface_texture, f3d_from_top((f3d_uv + vec2(0.01, 0.0)))).w',
        ),
      );
      List<double> depthAt(double stored) => evaluateMaterial(
        specializeMaterial(
          parseMaterial('''
f3dmat 5
fullscreen Depth {
  fragment {
    let c = sample(scene, uv);
    return vec4(sampleDepth(uv), c.a, 0.0, 0.0);
  }
}
'''),
          const MaterialVariant('Depth'),
        ),
        MaterialSurfaceValues(
          inputs: const <String, List<double>>{
            'uv': <double>[0.5, 0.5],
            'sceneDepth': <double>[1],
            'fragCoord': <double>[0.5, 0.5],
          },
          sample: (slot, u, v) => slot.bindingName == 'surface_texture'
              ? <double>[0, 0, 0, stored]
              : const <double>[0, 0, 0, 1],
        ),
      );
      expect(depthAt(4)[0], 4);
      expect(depthAt(0)[0], 1000000);
      final wgsl = fullscreenMaterialWgsl(
        program,
        uvLocation: 0,
        from: 'edges.f3dmat',
      ).wgsl;
      expect(
        wgsl,
        contains('textureSample(surface_texture_tex, surface_texture_smp'),
      );
    });

    test("is a full-screen stage's, from version 5", () {
      expect(
        () => parseMaterial(edges.replaceFirst('f3dmat 5', 'f3dmat 4')),
        throwsA(isA<MaterialSyntaxException>()),
      );
      expect(
        () => parseMaterial(
          _surface(5, '    return vec4(vec3(sampleDepth(uv)), alpha);'),
        ),
        throwsA(
          isA<MaterialSyntaxException>().having(
            (e) => e.message,
            'message',
            contains('full-screen stage'),
          ),
        ),
      );
    });
  });

  group('uniform arrays', () {
    const bands = '''
f3dmat 5
material Bands {
  uniform float spacing = 0.5;
  uniform vec3 palette[3] = { vec3(0.1, 0.2, 0.3), vec3(0.4, 0.5, 0.6), vec3(0.7, 0.8, 0.9) };
  uniform float shade[3] = 1.0;
  fragment { return vec4(palette[world.y] * shade[world.y], alpha); }
}
''';

    List<double> at(
      MaterialProgram program,
      double height, {
      Map<String, List<double>> uniforms = const <String, List<double>>{},
    }) => evaluateMaterial(
      program,
      MaterialSurfaceValues(
        inputs: <String, List<double>>{
          ..._fragment().inputs,
          'world': <double>[0, height, 0],
        },
        uniforms: uniforms,
        sample: (slot, u, v) => const <double>[1, 1, 1, 1],
      ),
    );

    test('are laid out as std140 lays them, a lane of four an element', () {
      final program = parseMaterial(bands);
      final palette = program.parameter('palette')!;
      // Mutation: lay an element out at its own width, or forget the
      // count, and the block a GPU reads is not the one the draw fills.
      expect(palette.count, 3);
      expect(palette.width, 12);
      expect(palette.defaultValue, <double>[
        0.1, 0.2, 0.3, 0, 0.4, 0.5, 0.6, 0, 0.7, 0.8, 0.9, 0, //
      ]);
      expect(program.parameter('shade')!.defaultValue, <double>[
        1, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, //
      ]);
      expect(program.schema['palette']!.components, 12);
      final block = MaterialSlotTable.of(program).block('MaterialParams')!;
      expect(
        <(String, int, int?)>[
          for (final member in block.members)
            (member.name, member.offset, member.count),
        ],
        <(String, int, int?)>[
          ('spacing', 0, null),
          ('palette', 16, 3),
          ('shade', 64, 3),
        ],
      );
      expect(block.size, 112);
      final glsl = emitMaterialFragment(
        specializeMaterial(program, const MaterialVariant('Bands')),
      );
      expect(glsl, contains('  vec4 palette[3];\n  vec4 shade[3];'));
      expect(
        glsl,
        contains(
          'material_params.palette[int(clamp(v_world_position.y, 0.0, '
          '2.0))].xyz * material_params.shade[int(clamp(v_world_position.y, '
          '0.0, 2.0))].x',
        ),
      );
    });

    test('read the element at the whole part of the index, clamped', () {
      final program = specializeMaterial(
        parseMaterial(bands),
        const MaterialVariant('Bands'),
      );
      // Mutation: round the index, read past either end, or read the bound
      // array at its element's width, and a band reads the wrong colour.
      expect(at(program, 1.9), _near(<double>[0.4, 0.5, 0.6, 1]));
      expect(at(program, -3), _near(<double>[0.1, 0.2, 0.3, 1]));
      expect(at(program, 7), _near(<double>[0.7, 0.8, 0.9, 1]));
      // The draw's values, as the block is filled from them.
      expect(
        at(
          program,
          2,
          uniforms: const <String, List<double>>{
            'shade': <double>[1, 0, 0, 0, 1, 0, 0, 0, 0.5, 0, 0, 0],
          },
        ),
        _near(<double>[0.35, 0.4, 0.45, 1]),
      );
    });

    test('are written in WGSL and the kernel language as in GLSL', () {
      final stage = specializeMaterial(
        parseMaterial('''
f3dmat 5
fullscreen Tint {
  uniform vec4 tints[2] = vec4(1.0);
  fragment { return sample(scene, uv) * tints[uv.x * 2.0]; }
}
'''),
        const MaterialVariant('Tint'),
      );
      final packed = fullscreenMaterialWgsl(
        stage,
        uvLocation: 0,
        from: 'tint.f3dmat',
      );
      // Mutation: declare the array at its element's type, or size the
      // block without it, and naga refuses the struct or the draw binds
      // too little.
      expect(packed.wgsl, contains('m_tints: array<vec4<f32>, 2>,'));
      expect(
        packed.wgsl,
        contains('.m_tints[u32(clamp((v_uv.x * 2.0), 0.0, 1.0))]'),
      );
      expect(packed.prepared.blocks.single.sizeInBytes, 32);

      final kernel = lowerMaterialCompute(
        parseMaterial('''
f3dmat 5
compute Ramp {
  uniform vec2 steps[3] = { vec2(0.1, 0.2), vec2(0.3, 0.4), vec2(0.5, 0.6) };
  kernel { let st = steps[uv.x * 3.0]; return vec4(st, 0.0, 1.0); }
}
'''),
      );
      expect(kernel.parameterBytes().lengthInBytes, 48);
      expect(kernel.bake(3, 1).rgba, <int>[
        26, 51, 0, 255, 76, 102, 0, 255, 128, 153, 0, 255, //
      ]);
    });

    test("are version 5, a uniform's, and read an element at a time", () {
      Matcher refused(String saying) => throwsA(
        isA<MaterialSyntaxException>().having(
          (e) => e.message,
          'message',
          contains(saying),
        ),
      );
      expect(
        () => parseMaterial(bands.replaceFirst('f3dmat 5', 'f3dmat 4')),
        refused('version 5'),
      );
      expect(
        () => parseMaterial(
          bands.replaceFirst('uniform float shade', 'param float shade'),
        ),
        refused('an array is a uniform'),
      );
      expect(
        () => parseMaterial(bands.replaceFirst('shade[3]', 'shade[257]')),
        refused('at most 256'),
      );
      expect(
        () => parseMaterial(bands.replaceFirst('shade[3]', 'shade[0]')),
        throwsA(isA<MaterialSyntaxException>()),
      );
      expect(
        () =>
            parseMaterial(bands.replaceFirst(', vec3(0.7, 0.8, 0.9) }', ' }')),
        refused('its default gives 2'),
      );
      expect(
        () => parseMaterial(
          bands.replaceFirst('palette[world.y] * ', 'palette * '),
        ),
        refused('is an array of 3'),
      );
      expect(
        () => parseMaterial(bands.replaceFirst('shade[world.y]', 'shade[uv]')),
        refused('read at a float'),
      );
      expect(
        () => parseMaterial(bands.replaceFirst('* shade[', '* spacing[')),
        refused('this is not one'),
      );
    });
  });
}
