/// How far the wgpu drawing device lands from Impeller, per scene.
///
///     flutter test test/wgpu_cross_backend_test.dart
///
/// A comparison of two committed reference sets — the wgpu set, in
/// `flutter3d_wgpu/test/goldens`, against Impeller's, in
/// `flutter3d/test/goldens` — so it needs no device and no build. Recording
/// either set does (`flutter3d/tool/golden.sh --wgpu --update`); reading them
/// does not. The three backend packages that have a set of their own ask the
/// same question of it in their own `cross_backend_test.dart`; this one lives
/// here because `flutter3d_wgpu` is a plain Dart package below the engine,
/// and the PNG reader and the comparison are the engine's and the software
/// backend's, which this package already depends on.
///
/// **Close to Impeller, and for the reason WebGPU's set is.** The set is
/// recorded on the same Apple GPU through Metal, with the same top-left
/// origin, depth in `[0, 1]` and four samples. What differs is the road to
/// the shader: Impeller runs impellerc's Metal, wgpu runs the WGSL
/// `flutter3d_webgpu` generates, compiled by naga to MSL. Where a budget
/// below is above the floor, its line says what the measurement was.
///
/// The budgets are measurements, kept close to what was measured: a budget
/// far above the observed value has stopped watching.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter3d_core/formats.dart' show decodePng;
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show compareFrames;
import 'package:flutter_test/flutter_test.dart';

/// Per channel, on 0..255: the number every other set is compared at.
const int _channel = 8;

/// Per-scene ceiling, in percent, on the pixels differing by more than
/// [_channel]. A hundredth of a percent — seventeen pixels of this frame —
/// is how an exact agreement is written, as in the siblings.
const Map<String, double> _budgets = <String, double>{
  // Measured against Impeller on 2026-10-28, the set recorded in one pass
  // of `flutter3d/tool/golden.sh --wgpu --update` on an M3 Pro: 0 of
  // 172800 for every scene below without a line of its own.
  // 0.565% measured, on the discs' rims and nowhere else: coverage here,
  // the hard cutoff on Impeller — the number WebGPU's set measures too.
  'alpha-to-coverage': 0.65,
  'ambient-occlusion-corner': 0.01,
  'anisotropic-floor': 0.01,
  'anisotropy-disc': 0.01,
  'ao-temporal': 0.01,
  'area-light-gloss': 0.01,
  'area-light-shadow': 0.01,
  'auto-exposure': 0.01,
  // 0.508% measured, at the labels' cut, the number WebGPU's set measures.
  'billboard-labels': 0.56,
  'bloom-firefly': 0.01,
  'bloom-sphere': 0.01,
  'cascade-walk': 0.01,
  'clearcoat-car-paint': 0.01,
  'cloth-velvet': 0.01,
  'color-vision': 0.01,
  'cube-shadow': 0.01,
  'cube-shadow-crowded': 0.01,
  'cube-shadow-gap': 0.01,
  'cube-shadow-lit': 0.01,
  'cube-shadow-many': 0.01,
  'cube-shadow-mover': 0.01,
  'debug-overlay': 0.01,
  'debug-view-split': 0.01,
  'decal-floor': 0.01,
  'display-referred': 0.01,
  'dof-hexagon': 0.01,
  'easu-half': 0.01,
  'evsm-soft': 0.01,
  'feature-edges': 0.01,
  'fog-torches': 0.01,
  'fog-volumes': 0.01,
  'glass-stack-oit': 0.01,
  'glow-overlay': 0.01,
  'gtao-corner': 0.01,
  'hair-strands': 0.01,
  'high-contrast': 0.01,
  'impostor-forest': 0.01,
  'instanced-field': 0.01,
  'irradiance-room': 0.01,
  'layered-full': 0.01,
  'lens-distortion': 0.01,
  'lens-flare': 0.01,
  'light-shadow-rows': 0.01,
  'lighting-blinnphong': 0.01,
  'lighting-lambert': 0.01,
  'lighting-normals': 0.01,
  'lighting-pbr': 0.01,
  'lighting-toon': 0.01,
  'lighting-unlit': 0.01,
  'lightmapped-room': 0.01,
  'loaded-shader': 0.01,
  'many-lights': 0.01,
  'material-instance-data': 0.01,
  'material-language': 0.01,
  'material-light-hook': 0.01,
  'mesh-overlay': 0.01,
  'morph-cube': 0.01,
  'morph-skinned': 0.01,
  'motion-blur-spin': 0.01,
  'normal-mapping': 0.01,
  'occlusion-affects': 0.01,
  'orthographic-contain': 0.01,
  'orthographic-metal': 0.01,
  'orthographic-particles': 0.01,
  'orthographic-pixel-perfect': 0.01,
  'orthographic-shadows': 0.01,
  'particle-one': 0.01,
  'particle-stack': 0.01,
  'particles-burst': 0.01,
  'particles-mesh': 0.01,
  'particles-none': 0.01,
  'particles-plain': 0.01,
  'particles-recycled': 0.01,
  'particles-textured': 0.01,
  'planar-mirror': 0.01,
  'point-cloud': 0.01,
  'polyline-patterned': 0.01,
  'post-shockwave': 0.01,
  'probe-car': 0.01,
  'render-texture': 0.01,
  'ribbon-trail': 0.01,
  'rough-dielectrics': 0.01,
  'rough-metals': 0.01,
  'scan-chunks': 0.01,
  'screen-space-reflections': 0.01,
  'section-clip': 0.01,
  'shadow-map': 0.01,
  'shadow-teapot': 0.01,
  'sheen-fabric': 0.01,
  'skinned-figure': 0.01,
  'sky': 0.01,
  'sky-physical-dusk': 0.01,
  'sky-physical-night': 0.01,
  'smaa-low': 0.01,
  'smaa-teapot': 0.01,
  'smoke-six-way': 0.01,
  'splat-gltf': 0.01,
  'splat-stochastic': 0.01,
  'spot-shadow': 0.01,
  'ssil-room': 0.01,
  'ssr-glossy': 0.01,
  'stencil-xray': 0.01,
  'subsurface-backlit': 0.01,
  'sun-contact-hardening': 0.01,
  'surface-buffer': 0.01,
  'taa-converge': 0.01,
  'taa-embers': 0.01,
  'taa-railing': 0.01,
  // 0.112% measured, on the bars' edges alone: the history clipped to the
  // sixteen-sided hull lands a few edge pixels apart. WebGPU's set, the
  // same WGSL, is at the floor, so the cause is on this device's side and
  // not found yet.
  'taa-railing-kdop16': 0.13,
  'taa-railing-kdop8': 0.01,
  'taa-railing-scaled': 0.01,
  'teapot-generated-normals': 0.01,
  'terrain-layers': 0.01,
  'texture-color-space': 0.01,
  'texture-transform-per-map': 0.01,
  'tonemap-aces2': 0.01,
  'transmission-glass': 0.01,
  'velocity-shapes': 0.01,
  'view-model-overlay': 0.01,
  'view-model-point-shadow': 0.01,
  'widget-scene': 0.01,
  'window-interior': 0.01,
};

/// Scenes the wgpu set holds no picture of, and why the picture was
/// refused. Each name here is also in the structure rules' gap list for the
/// `wgpu` set, with the same reason; an entry leaves both when the scene
/// records.
const Map<String, String> _refused = <String, String>{
  'grass-blades': _grassReason,
  'grass-field': _grassReason,
};

/// The grass pair's refusal, the one reason the set lacks pictures.
const String _grassReason =
    'wgpu refuses the pipeline: the grass stages declare ten uniform blocks '
    'with a dynamic offset between them, over the eight wgpu allows on Metal '
    '(max_dynamic_uniform_buffers_per_pipeline_layout); WebGPU binds the '
    'rest statically (webgpuStaticBindings), and this device does not yet';

void main() {
  final mine = Directory('../flutter3d_wgpu/test/goldens');
  final theirs = Directory('../flutter3d/test/goldens');

  Set<String> scenes(Directory of) => of
      .listSync()
      .whereType<File>()
      .map((File f) => f.uri.pathSegments.last)
      .where((String n) => n.endsWith('.png') && !n.endsWith('.actual.png'))
      .map((String n) => n.substring(0, n.length - 4))
      .toSet();

  test('every recorded scene has a budget and every budget a scene', () {
    // Both directions: a scene recorded and never compared is a picture
    // nobody looks at, and a budget for a scene with no reference is a
    // line that can never fail.
    final recorded = scenes(mine);
    expect(recorded.difference(_budgets.keys.toSet()), isEmpty);
    expect(_budgets.keys.toSet().difference(recorded), isEmpty);
  });

  test('every Impeller scene is recorded or refused with a reason', () {
    // A set that quietly loses a scene would pass the test above a scene
    // lighter; a refusal says why the picture is not there.
    final missing = scenes(theirs).difference(scenes(mine));
    expect(missing, _refused.keys.toSet());
    for (final name in _refused.keys) {
      expect(_budgets.containsKey(name), isFalse, reason: name);
    }
  });

  for (final MapEntry(key: name, value: budget) in _budgets.entries) {
    test('wgpu and impeller draw $name the same picture', () {
      final a = decodePng(File('${mine.path}/$name.png').readAsBytesSync());
      final b = decodePng(File('${theirs.path}/$name.png').readAsBytesSync());
      final difference = compareFrames(a.rgba, b.rgba, channel: _channel);
      // Printed whether it passes or not: a comparison whose number nobody
      // sees is a threshold nobody can judge.
      // ignore: avoid_print
      print('$name: $difference by more than $_channel, budget $budget%');
      expect(
        difference.percent,
        lessThanOrEqualTo(budget),
        reason: 'wgpu moved away from the hardware backend',
      );
    });
  }
}
