import 'dart:typed_data';

import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeRenderStep, RuntimeShaders;
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

// Colour vision as a step of its own: the finished picture as someone
// missing a cone sees it, or moved so that they tell apart what it would run
// together — `ColorVision`'s matrix, applied in linear light at the very end
// of the frame.
//
// **Beside the colour table, not instead of it.** `ColorVision.toStrip`
// bakes the same matrix into `LookSettings.lut`, which is one table a frame:
// a game with a grade of its own has to bake the two together, and a
// developer who wants to see both sides of the picture has nothing to look
// at. This step composes with any grade, after it, and its compare line
// shows the untouched picture beside the transformed one.

/// The full-screen stage the colour-vision step draws, in the material
/// language: the picture decoded from sRGB, each channel the dot of a row of
/// the matrix with it, clamped and encoded again; left of `compare`, across
/// the picture, the picture as it came.
///
/// **The same text as `assets_src/post_color_vision.f3dmat`**, which the
/// build compiles for Impeller; `RuntimeShaders` builds it from this on the
/// software rasteriser, WebGL2 and WebGPU. A test holds the two equal.
const String colorVisionStage = '''
f3dmat 2
fullscreen PostColorVision {
  uniform vec3 red = vec3(1.0, 0.0, 0.0);
  uniform vec3 green = vec3(0.0, 1.0, 0.0);
  uniform vec3 blue = vec3(0.0, 0.0, 1.0);
  uniform float compare = 0.0;
  fragment {
    let shown = sample(scene, uv);
    let encoded = clamp(shown.rgb, vec3(0.0), vec3(1.0));
    let low = encoded / 12.92;
    let high = pow((encoded + vec3(0.055)) / 1.055, vec3(2.4));
    let linear = mix(low, high, step(vec3(0.04045), encoded));
    let seen = clamp(vec3(dot(red, linear), dot(green, linear), dot(blue, linear)), vec3(0.0), vec3(1.0));
    let darks = seen * 12.92;
    let lights = 1.055 * pow(seen, vec3(1.0 / 2.4)) - vec3(0.055);
    let moved = mix(darks, lights, step(vec3(0.0031308), seen));
    let kept = step(uv.x, compare);
    return vec4(mix(moved, shown.rgb, kept), shown.a);
  }
}
''';

/// The name the colour-vision step and its pass go by in `FrameResult`.
const String colorVisionStepName = 'flutter3d_post.color_vision';

/// Colour vision over the finished picture: [vision]'s matrix — how
/// someone missing a cone sees it (`ColorVision.simulate`), or the picture
/// corrected for them (`ColorVision.correct`) — applied after everything
/// else the frame draws, the high-contrast look and the shockwave included.
///
/// **Off until [vision] is set**: with none, the step draws nothing and the
/// frame is the frame without it.
///
/// **The debug view is [compare]**: the share of the picture, from its left
/// edge, left as it came, so a developer sees what a deutan sees beside
/// what they see, on the same frame. A player's correction leaves it at
/// nought.
///
/// **Drawn through `RuntimeShaders`**, as `ShockwaveAddon` is: built from
/// [colorVisionStage] on the software rasteriser, WebGL2 and WebGPU, found
/// in the build's bundle on Impeller, and nothing registered by an engine
/// with no `RuntimeShaders`.
///
/// ```dart
/// final vision = ColorVisionAddon();
/// Flutter3dView(plugins: <Flutter3dPlugin>[vision], ...);
/// vision
///   ..vision = const ColorVision.simulate(ColorVisionDeficiency.deutan)
///   ..compare = 0.5;
/// ```
final class ColorVisionAddon extends RenderStepAddon {
  /// The plugin `flutter3d_post.color_vision`, drawing [vision] with the
  /// left [compare] of the picture untouched.
  ColorVisionAddon({this.vision, double compare = 0.0})
    : _compare = _checked(compare),
      super(
        id: 'flutter3d_post.color_vision',
        provides: const <RenderStep>[],
        description:
            'The picture as someone missing a cone sees it, or corrected '
            'for them.',
      );

  /// What the step does to the picture, or null for nothing: read every
  /// frame, so a settings screen sets it and the next frame shows it.
  ColorVision? vision;

  double _compare;

  /// The share of the picture, from its left edge, drawn as it came: nought
  /// to one. Throws an [ArgumentError] outside that.
  double get compare => _compare;
  set compare(double share) => _compare = _checked(share);

  static double _checked(double share) => share >= 0.0 && share <= 1.0
      ? share
      : throw ArgumentError.value(share, 'compare', 'is a share, 0 to 1');

  @override
  void install(PluginHost host) {
    super.install(host);
    final steps = host.maybeRegistry<RendererSteps>();
    final shaders = host.maybeRegistry<RuntimeShaders>();
    if (steps == null || shaders == null) return;
    shaders.addRenderStep(
      RuntimeRenderStep(
        name: colorVisionStepName,
        anchor: RenderAnchor.beforePresent,
        present: true,
        shaders: const <String, String>{
          RuntimeRenderStep.materialStage: colorVisionStage,
        },
        program: _ColorVisionProgram(this),
      ),
      steps,
    );
  }
}

/// What drives the colour-vision step: the matrix's rows and the compare
/// line, and a draw only while there is a vision to draw.
final class _ColorVisionProgram extends RenderProgram {
  _ColorVisionProgram(this._addon);

  final ColorVisionAddon _addon;

  @override
  List<String> get parameters => const <String>[
    'red',
    'green',
    'blue',
    'compare',
  ];

  @override
  void run(RenderProgramFrame frame) {
    final vision = _addon.vision;
    if (vision == null) return;
    final m = vision.matrix;
    for (var row = 0; row < 3; row++) {
      frame.setParameter(
        RenderParameterWrite(
          row,
          Float32List.fromList(m.sublist(row * 3, row * 3 + 3)),
        ),
      );
    }
    frame
      ..setParameter(RenderParameterWrite.component(3, 0, _addon.compare))
      ..draw();
  }
}
