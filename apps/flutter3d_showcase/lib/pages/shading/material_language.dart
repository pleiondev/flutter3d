// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// The material expression language: a small GLSL-flavoured source parsed
/// into a tree that either emits a `.frag` or is evaluated directly.
///
/// Quoted by `material_language.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/flutter3d_core.dart'
    show
        MaterialSurfaceValues,
        MaterialVariant,
        emitMaterialFragment,
        evaluateMaterial,
        materialLanguageVersion,
        parseMaterial,
        specializeMaterial;
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `material-language` page: a ball drawn by a material written in the
/// material language. Its check is what the body reads, that evaluating it
/// agrees with the sum worked by hand, and that the fragment has an entry
/// point.
final class MaterialLanguageDemo extends ShowcaseDemo {
  late final MaterialProgram _specialised;
  late final String _glsl;
  late final List<double> _shaded;
  late final List<double> _faded;

  static const double _albedo0 = 0.2;
  static const double _albedo1 = 0.2;
  static const double _albedo2 = 0.25;
  static const double _alpha = 1.0;
  static const double _nDotV = 0.2;
  static const double _rimPower = 4.0;

  @override
  Scene build(DemoContext context) {
    // #region source
    const String source = '''
material RimLight {
  param float rimPower = 2.0;
  param vec3 rimColor = vec3(0.2, 0.6, 1.0);

  fragment {
    let facing = clamp(nDotV, 0.0, 1.0);
    let rim = pow(1.0 - facing, rimPower);
    return vec4(albedo + rimColor * rim, alpha);
  }
}
''';
    final MaterialProgram program = parseMaterial(source);
    // #endregion source

    // #region specialise
    _specialised = specializeMaterial(
      program,
      const MaterialVariant(
        'RimLight_sharp',
        values: {
          'rimPower': <double>[_rimPower],
        },
      ),
    );
    _glsl = emitMaterialFragment(_specialised);
    // #endregion specialise

    // #region evaluate
    _shaded = evaluateMaterial(
      _specialised,
      MaterialSurfaceValues(
        inputs: <String, List<double>>{
          'albedo': <double>[_albedo0, _albedo1, _albedo2],
          'alpha': <double>[_alpha],
          'nDotV': <double>[_nDotV],
        },
        sample: (MaterialTextureSlot slot, double u, double v) =>
            throw StateError('this material declares no texture'),
      ),
    );
    // #endregion evaluate

    // #region version5
    const String fading = '''
f3dmat 5
material RimFade {
  param float falloff = 3.0;

  fragment {
    let facing = clamp(nDotV, 0.0, 1.0);
    let glow = exp(-falloff * facing);
    return vec4(albedo + vec3(glow), alpha);
  }
}
''';
    _faded = evaluateMaterial(
      specializeMaterial(
        parseMaterial(fading),
        const MaterialVariant('RimFade_default'),
      ),
      MaterialSurfaceValues(
        inputs: <String, List<double>>{
          'albedo': <double>[_albedo0, _albedo1, _albedo2],
          'alpha': <double>[_alpha],
          'nDotV': <double>[_nDotV],
        },
        sample: (MaterialTextureSlot slot, double u, double v) =>
            throw StateError('this material declares no texture'),
      ),
    );
    // #endregion version5

    return Scene()
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            SphereShape(segments: 40, rings: 20).build(),
          ),
          RenderMaterial(
            baseColor: LinearColor.fromSrgb(0.8, 0.65, 0.35, 1.0),
            roughness: 0.5,
          ),
          name: 'ball',
        ),
      )
      ..add(
        LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
          ..setLocalForward(Vector3(-0.4, -0.7, -0.6)),
      );
  }

  // #region report
  String _report() =>
      'inputs this body reads: ${_specialised.inputsUsed.toList()..sort()}\n\n'
      'evaluated at nDotV=$_nDotV: $_shaded\n\n'
      'f3dmat $materialLanguageVersion, exp() at nDotV=$_nDotV: $_faded\n\n'
      '$_glsl';
  // #endregion report

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) =>
      Container(
        color: const Color(0xFF14161A),
        padding: const EdgeInsets.all(24),
        alignment: Alignment.topLeft,
        child: SingleChildScrollView(
          child: DefaultTextStyle(
            style: const TextStyle(
              color: Color(0xFFE8E8EC),
              fontSize: 13,
              fontFamily: 'monospace',
            ),
            child: Text(_report()),
          ),
        ),
      );

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    if (!_specialised.inputsUsed.containsAll(<String>[
      'albedo',
      'alpha',
      'nDotV',
    ])) {
      throw StateError('the body should read albedo, alpha and nDotV');
    }
    final double facing = _nDotV.clamp(0.0, 1.0);
    final double rim = math.pow(1.0 - facing, _rimPower).toDouble();
    final List<double> expected = <double>[
      _albedo0 + 0.2 * rim,
      _albedo1 + 0.6 * rim,
      _albedo2 + 1.0 * rim,
      _alpha,
    ];
    for (var i = 0; i < expected.length; i++) {
      if ((_shaded[i] - expected[i]).abs() > 1e-9) {
        throw StateError('evaluateMaterial disagrees with the hand-worked sum');
      }
    }
    final double glow = math.exp(-3.0 * facing);
    if ((_faded[0] - (_albedo0 + glow)).abs() > 1e-9) {
      throw StateError('the version 5 exp() disagrees with dart:math');
    }
    if (!_glsl.contains('void main()')) {
      throw StateError('the emitted fragment has no entry point');
    }
    if (frame.drawCalls < 1) {
      throw StateError('the ball was not drawn');
    }
    // #endregion check
  }
}
