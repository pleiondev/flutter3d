/// How far the software backend lands from the hardware one, per scene.
///
///     dart test test/cross_backend_test.dart
///
/// A comparison of two committed reference sets — this package's, in
/// `test/goldens`, against Impeller's, in `flutter3d/test/goldens` — so it
/// needs no device, no application and no twelve minutes. Recording either set
/// does; reading them does not.
///
/// **Why two sets rather than one.** Held against Impeller's pictures directly
/// the software backend can never reach zero: it answers
/// `preferredSampleCount` of one and means it, so every silhouette in every
/// scene differs. A shared reference set would therefore need a tolerance, and
/// a tolerance is a threshold that stops watching. So each backend is held to
/// zero against its own references — `tool/golden.sh` and `tool/golden.sh
/// --cpu` — which answers "did this backend change", and the distance between
/// the two sets is measured here, which answers "do they still draw the same
/// picture".
///
/// The budgets below are measurements, not guesses, and they are deliberately
/// close to what was measured. A budget far above the observed value has
/// stopped watching, which this repository has learned twice.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:test/test.dart';

/// Per-scene ceiling on the share of pixels differing by more than [_channel].
///
/// Most of these are the same number — around a fifth of a percent — and that
/// number is multisampling. On `lighting-unlit`, 92% of the differing pixels
/// lie on the sphere's silhouette. A scene's budget is larger when it has more
/// edge: `normal-mapping` is a grid of tiles and every internal boundary is
/// one, which is the whole of its one percent.
///
/// **Every particle scene now sits at the same 0.431% as the scene with no
/// particles in it**, which is the cube's silhouette and nothing else. That is
/// the end of a three-stage story worth keeping in one place:
///
///  1. This backend honoured `setDepthWrite(false)` and `flutter_gpu` did not,
///     so the particle scenes sat at 4.85% and 10.3%.
///  2. This backend mirrored the engine's bug deliberately, which brought them
///     down to roughly this floor — at the cost of both backends drawing the
///     same wrong picture.
///  3. SDK 3.47 fixed the setter, the mirror came out, and both were
///     re-recorded. They agree again, and now they agree on the right picture.
///
/// Two hundred and twenty additive quads contributing *no* pixels beyond the
/// floor is not an accident: the divergence between these backends is
/// multisampling on silhouettes, and an additive quad's edge deposits too
/// little to cross a channel threshold of eight.
const Map<String, double> _budgets = <String, double>{
  // 0.291% measured, on the silhouette, which Impeller multisamples; the
  // body and the rim the source computes agree inside it.
  'material-language': 0.35,
  'material-light-hook': 0.6,
  'material-instance-data': 0.5,
  'widget-scene': 0.05,
  // 0.005% measured: both draw the hard cutoff, Impeller and this set alike.
  'alpha-to-coverage': 0.01,
  // 0.385% measured, on the spheres' and the floor's edges, which Impeller
  // multisamples and this set does not; the highlights, fog and sky agree.
  // 0.575% under the gradient sky and the flat fog, before `P5` made the
  // physical sky and the height fog the defaults. Recorded first from an
  // Impeller build by mistake, which read 0%.
  'orthographic-metal': 0.45,
  'orthographic-shadows': 1.1,
  'orthographic-particles': 0.1,
  // 0.567% measured, on the silhouette and the floor's far edge, which
  // Impeller multisamples; both halves of the wipe agree inside.
  'debug-view-split': 0.65,
  // 0.025% measured, down from 0.633%. Screen-space reflections are a march,
  // and what is left is the two rasterisers disagreeing about where a ray ends
  // — an edge inside the reflection rather than an edge in the scene. The rest
  // went with the occlusion's, below, and for the same reason.
  'screen-space-reflections': 0.03,
  // **0.159% measured, and this line used to read 7.7% and call itself a
  // defect budget.** It was one. Keeping the number here is what let it be
  // watched, and this is what it fell to.
  //
  // ## What the defect was
  //
  // The surface buffer's alpha held `gl_FragCoord.z`, a window depth, in a
  // half-float attachment. That format's steps near the top of `[0, 1]` are
  // about five ten-thousandths, and a projection puts everything past twenty
  // metres inside the last half a hundredth of the range — so a wall at twenty
  // metres and one at twenty and a half stored the *same* number, and the
  // occlusion pass, which decides whether a tap is occluded by subtracting two
  // of them, decided whole bands of the frame by rounding. It drew them:
  // vertical stripes along the lines of equal depth on both GPU backends.
  //
  // **This backend was the one that was right.** `CpuTexture` keeps every
  // channel as a `double` whatever the format says, so its copy of the buffer
  // had precision to spare and drew the effect correctly — and disagreed with
  // two backends that did not. A budget of 7.7% was the correct picture being
  // held to the broken one. `surface_depth_test.dart` holds the arithmetic.
  //
  // ## What it was not, both measured before the cause was found
  //
  // **Not the depth convention.** The browser had that bug and it was most of
  // its 4.861%: both passes that read the surface buffer were handed a
  // view-projection adjusted to the *device's* clip range and compared the
  // result against a `[0, 1]` window depth. This backend's range is `[0, 1]`
  // like Impeller's, so it never had it, and fixing it moved this by nothing.
  //
  // **Not the storage precision — and that measurement pointed straight at the
  // cause without being read that way.** Rounding this backend's writes to half
  // precision made the disagreement *worse*, 7.647% to 10.694%, and turned a
  // systematic lightness into symmetric noise. The reading taken at the time
  // was "so it is not precision". The reading available was that quantising a
  // depth changes the picture at all, which is a depth the format cannot hold.
  'ambient-occlusion-corner': 0.17,

  // One number for all six, because all six measure the same thing now:
  // 0.431%, except `particles-recycled` at 0.417%. Set just above, which is
  // the rule this file is built on — a budget far from what was measured has
  // stopped watching.
  // The sky itself agrees to within the comparison's eight levels — not a
  // pixel of it differs beyond them on either backend, which is what a
  // transcription is for. What differs is the teapot's silhouette against
  // it: 281 pixels of edge, where one backend multisamples and the other does
  // not. Measured 0.163% against the physical sky an uncoloured one has been
  // since `P5`; 0.227% against the gradient before it.
  'sky': 0.18,
  'particle-stack': 0.45,
  'particles-burst': 0.45,
  // A pool that has been round several times, which every other particle
  // fixture is blind to.
  'particles-recycled': 0.45,
  'particles-plain': 0.45,
  // Four sprites at four distances, each on a different level of a mip chain.
  // At the particle floor, which is the finding: the software backend picks its
  // levels from a per-triangle gradient rather than from a quad of neighbouring
  // fragments, and on quads facing the camera the two agree.
  'particles-textured': 0.47,
  // Five spheres, and therefore five curved silhouettes where every other
  // particle scene has straight-edged quads. The gap between these backends is
  // multisampling on edges, so a budget above the particle floor is the shape
  // of the fixture rather than a fault in it — measured at 0.716%.
  'particles-mesh': 0.75,
  'instanced-field': 1.15,
  // 0.318% measured: the room is two lit quads, and the edge of each is the
  // whole of what the two backends disagree about.
  'lightmapped-room': 0.4,
  // 3.780% measured, and the one budget in this file that is two filters
  // disagreeing rather than a floor. Both backends take eight taps along the
  // floor now — `CpuDevice.maxAnisotropy` answered one until `1ff0a477` built
  // the taps and raised it to sixteen — and they still differ, because how
  // the taps are weighted is a vendor's own and this backend averages them
  // flat. Measured across the band where it shows: the middle distance is
  // *sharper* here than on Impeller, 7.30 against 6.63 by mean horizontal
  // gradient, where before it was 4.71 and blurred. The near floor agrees to
  // hundredths on both, and the far reaches melt to one tone, which is why
  // the number is not larger.
  //
  // The gap barely moved when the filter arrived — 3.811% to 3.780% — and
  // that is worth knowing rather than reassuring: the pixels that differ are
  // not the same pixels, they are a comparable count of them.
  'anisotropic-floor': 4.0,
  // 0.614% measured. Three boxes on a floor, each with a shadow, and a
  // silhouette whose edge is the far cube's against the wall: more edge than
  // the one-cube scenes, and edges are what the two backends disagree on.
  // The silhouette's interior agrees exactly, as a flat colour has to.
  // Re-measured when the near cube was raised to overlap the far one on
  // screen, which is what the scene is recorded for: 0.641% before, 0.614%
  // after, so the notch costs these two backends nothing to agree on.
  'stencil-xray': 0.63,
  // 0.491% measured: two balls, five quads and the reflections in the balls,
  // and every differing pixel on a silhouette or on the rim of a reflection
  // where a face meets its neighbour — the same band the cube-shadow scenes
  // sit in. The probe's own chain agrees, which is the finding: a lobe
  // sampled bilinearly on one side and nearest on the other is still the
  // same lobe.
  'probe-car': 0.52,
  // 1.417% measured once model textures started carrying a mip chain. The rise
  // is the one difference this backend cannot close: it picks a level from a
  // per-triangle gradient, where hardware differences a quad of neighbouring
  // fragments — stated in `BoundTexture.sample`'s own docstring. Before the
  // chain existed every sample came from the base level, so the two backends
  // agreed by having nothing to disagree about.
  //
  // 1.569% measured with `A6`'s specular anti-aliasing on by default: the
  // polished gold hemispheres widen their highlight by how fast the normal
  // turns, which this backend measures per triangle and hardware per quad —
  // the same split as the level of detail above, on the rim of each dome.
  'normal-mapping': 1.65,
  // 0.490% measured. Shadow edges are where these two backends differ most,
  // one having multisampling and the other not, so anything that sharpens an
  // edge moves this number: fitting the volume to casters only pushed it to
  // 0.582%, and three cascades at a 1024 tile brought it back down, the near
  // cascade covering less world than one 2048 tile did. Set just above the
  // measurement, as every budget in this file is.
  // 0.398% measured, which is the number worth reading here rather than the
  // budget: it sits inside the band the cube-shadow scenes occupy (0.39 to
  // 0.49), and a cone that borrowed the point path correctly is a cone that
  // disagrees between backends by exactly as much as that path already did.
  // A spot that had gone its own way somewhere would show up as a scene with
  // its own noise floor.
  'spot-shadow': 0.46,
  // 0.495% measured. The teapot's silhouette, and then every band edge on
  // it: the loaded stage is a `step` over the normal's height, so the stripe
  // boundaries are one more set of edges for multisampling to soften on one
  // backend and not the other. The stage itself agrees — the bundle's Dart
  // twin is the GLSL line for line — which is what a transcription is for.
  'loaded-shader': 0.52,
  // 0.587% measured: the teapot on its floor with the exposure metered from
  // the frame. `shadow-teapot` is the same model on the same floor at the
  // setting's exposure and sits at 0.458%, so the two meters — one reading a
  // GPU's luminance target, one a transcription's — asked for exposures a
  // sixteenth of a stop apart at most, which is the byte they encode in, and
  // the extra tenth of a percent is the floor's gradient crossing the channel
  // threshold where the silhouette alone would not. Set just above, as every
  // budget in this file is.
  'auto-exposure': 0.6,
  'cube-shadow-mover': 0.56,
  'cube-shadow-lit': 0.55,
  // 0.458% measured on the teapot tessellated from Newell's patches, all of
  // it silhouette and the shadow's edge.
  'shadow-teapot': 0.51,
  'particle-one': 0.45,
  'particles-none': 0.45,
  'cube-shadow-gap': 0.45,
  'view-model-point-shadow': 0.40,
  'view-model-overlay': 0.40,
  'lighting-unlit': 0.27,
  // 0.217% measured, the same silhouette without a shadow under it.
  'teapot-generated-normals': 0.24,
  'lighting-normals': 0.26,
  'lighting-toon': 0.26,
  'bloom-sphere': 0.25,
  'lighting-blinnphong': 0.24,
  'lighting-lambert': 0.24,
  'lighting-pbr': 0.24,
  'skinned-figure': 0.22,
  // 0.361%, up from 0.21% when the scene drew neither normals nor a frustum.
  // Both are thin lines a pixel wide, which is the one thing two rasterisers
  // never place identically; the caption on the site says the picture has them
  // because it does now.
  'debug-overlay': 0.37,
  // 1.04% measured. `qa-10`'s own scene, and the highest overlay budget of
  // the two for the same reason `debug-overlay` sits above the model
  // scenes: `MeshOverlay`'s own lines, handles and fill are drawn in the
  // scene pass rather than after it, so a rasteriser's own multisampling
  // — and this scene draws twelve thin lines and two quads where
  // `debug-overlay` draws five — has more silhouette to disagree about.
  'mesh-overlay': 1.1,
  // 0.226% measured, which is a silhouette and nothing else — the same band
  // `skinned-figure` sits in, and for the same reason: both scenes are one
  // model whose vertices were moved by a stage before anything shaded them, so
  // what is left to disagree about is the edge multisampling softens on one
  // backend and not the other. A vertex stage that read the delta texture
  // differently on the two would not land here; it would land in whole shapes.
  'morph-cube': 0.25,
  // 1.185% measured, and it is silhouette rather than shape. A robot with a
  // skeleton is far more edge than a cube — limbs, plates, a head split across
  // three primitives — and it stands on a floor it casts onto, so the shadow's
  // outline is edge too. It sits between `instanced-field` at 1.15% and
  // `normal-mapping` at 1.5%, the other frames whose budget is set by how much
  // boundary they contain. A vertex stage that morphed after
  // skinning rather than before would not land here: the limbs would be in
  // different places, and the number would be whole percents.
  'morph-skinned': 1.25,
  'surface-buffer': 0.02,
  'cube-shadow': 0.02,
  'cube-shadow-crowded': 0.02,
  'cube-shadow-many': 0.02,
  'shadow-map': 0.02,
  // The scenes 0.8 added, measured once the three GPU sets were recorded on
  // 2026-09-25; each budget is what the two drew apart with a tenth to spare.
  'anisotropy-disc': 0.47,
  'ao-temporal': 0.04,
  'area-light-gloss': 0.57,
  'cascade-walk': 0.3,
  'clearcoat-car-paint': 0.33,
  // 1.501% measured: the upscale sharpens the rasteriser's edges and
  // Impeller's multisampled ones differently.
  'easu-half': 1.66,
  // 0.028% measured, on the panel's edge; the flare's ghosts agree.
  'lens-flare': 0.04,
  // 0.725% measured, on the silhouette: `shadow-teapot`'s edge magnified
  // by the barrel.
  'lens-distortion': 0.8,
  // 0.781% measured: SMAA here smooths edges that Impeller has already
  // multisampled, so the two smooth different steps by different amounts.
  'smaa-teapot': 0.86,
  'evsm-soft': 0.17,
  // 0.069% measured: the air right round a torch, where the light falls off
  // as one over the distance squared, is shadowed by one unfiltered tap of
  // the cube atlas, and the torch's own silhouette in it falls on different
  // texels in single and double precision.
  'fog-torches': 0.08,
  'glass-stack-oit': 0.01,
  // 0.003% measured. It was 1.584% while Impeller wrote the albedo buffer in
  // the surface buffer's format, and the bounces read a quarter of the colour.
  'gtao-corner': 0.01,
  'impostor-forest': 0.01,
  'irradiance-room': 0.52,
  'many-lights': 0.04,
  // 1.429% measured: the streaks' ends, where the reconstruction filter's
  // jitter lands per backend and the software rasteriser's unantialiased
  // spokes give each streak a harder start.
  'motion-blur-spin': 1.57,
  'rough-dielectrics': 0.46,
  // 0.336% since geometric specular anti-aliasing came on by default: the
  // software backend takes the normal's turn per triangle, the GPU per
  // pixel quad, and the widened highlights' edges land apart.
  'rough-metals': 0.34,
  'scan-chunks': 0.57,
  'sheen-fabric': 0.39,
  // `P5`. 0.451% measured, the boxes' silhouettes and the row where the
  // floor meets the far plane: Impeller multisamples both and the software
  // rasteriser does not. The sky itself agrees, march and all.
  'sky-physical-dusk': 0.5,
  // 0.028% measured, edges of the block; every star is where Impeller put it,
  // because the hash is rounded to single precision here as it is there.
  'sky-physical-night': 0.04,
  'smoke-six-way': 0.01,
  'splat-gltf': 0.02,
  // 0.011% measured, since the hash reads the pixel the same way up and
  // computes the same numbers on every backend; it was 41.7% while each
  // backend's hash picked its own subset of splats.
  'splat-stochastic': 0.02,
  // Nothing measured. It was 4.847% while Impeller's albedo buffer held the
  // bytes of half floats; see gtao-corner.
  'ssil-room': 0.01,
  'sun-contact-hardening': 0.42,
  'taa-converge': 0.01,
  'taa-embers': 0.01,
  'taa-railing': 0.11,
  // 5.199% measured: the sixteen-sided hull is tight enough that single- and
  // double-precision arithmetic put a moving bar's edge on different sides of
  // it, and ninety frames of history carry the difference along every edge.
  'taa-railing-kdop16': 5.72,
  'taa-railing-kdop8': 0.03,
  'taa-railing-scaled': 0.06,
  'texture-transform-per-map': 0.81,
  // 2.318% measured: patch edges only: Impeller multisamples them and the
  // software rasteriser does not.
  'tonemap-aces2': 2.55,
  'transmission-glass': 0.01,
  'velocity-shapes': 0.01,
  'window-interior': 0.39,
  // `P3`. 0.0845% measured, single pixels along the ring's alpha edge, the
  // boxes' edges and the box's shadow: where a sample lands on either side
  // of a picture's texel or a box's face is decided in float32 here and in
  // half floats and the GPU's own arithmetic there. It was 0.067% until the
  // far cascade's bias was capped in metres (1.0.0); the extra pixels are on
  // the box's shadow edge, where the smaller bias puts more samples right at
  // the stored depth.
  'decal-floor': 0.095,
  // `P4`. 0.841% and 0.962% measured, every pixel on a silhouette edge,
  // which Impeller multisamples and this rasteriser does not: the inside of
  // the mirror's reflection and of the monitor's picture agree.
  'planar-mirror': 0.9,
  'render-texture': 1.0,
  // `N9`. 0 of 172800 measured against Impeller on 2026-10-06, worst
  // channel 3: the look reads the surface buffer at nearest and draws its
  // lines and rings without multisampling on both, so the silhouettes that
  // usually separate the two sets are the look's own, drawn alike.
  'high-contrast': 0.01,
  // 1.143% measured against Impeller on 2026-10-20, fifteen spheres'
  // silhouettes, which Impeller multisamples and this rasteriser does not.
  'occlusion-affects': 1.25,
  // 41 R4. 0.510% and 0.513% measured against Impeller on 2026-10-24: the
  // boxes' silhouettes, which Impeller multisamples, and the grain of the
  // eight-tap penumbras, whose rotation lands per pixel on each.
  'light-shadow-rows': 0.56,
  'area-light-shadow': 0.56,
  // 41 N1. 0.986% measured on 2026-10-24, every pixel on the three panels'
  // edges: the greys inside, decoded once each, agree.
  'texture-color-space': 1.08,
  // rc.3, measured against Impeller on 2026-10-25. A3: 0.003%, a few pixels
  // on the box's edge, which neither multisamples once a display-referred
  // surface is in the frame; the swatches agree in both rows.
  'display-referred': 0.01,
  // 5B: 0.427%, the cards' and the floor's edges and the labels' cut, which
  // Impeller covers by multisampling and this rasteriser at the field's
  // middle; 7.190% for the points, every one of them an edge: each point is
  // a quad a few pixels across at a fraction of a pixel, and the insides of
  // the points agree.
  'billboard-labels': 0.47,
  'point-cloud': 7.9,
  // 5I: 0.089% on the box's edge and the hexagons' rims; 0.004% inside the
  // glossy reflection; 0.743% where SMAA's low preset smooths steps
  // Impeller has already multisampled, as `smaa-teapot`'s does.
  'dof-hexagon': 0.1,
  'ssr-glossy': 0.01,
  'ssr-long-half': 0.2,
  'ssr-hit-points': 0.01,
  'smaa-low': 0.82,
  // A1 and A4: nought each. The specks and the tiles are laid on whole
  // pixels, so no edge is partly covered and nothing is left to
  // multisampling; the glow and the fits agree to the channel.
  'bloom-firefly': 0.01,
  'orthographic-contain': 0.01,
  'orthographic-pixel-perfect': 0.01,
  // 5C: 0.32% to 0.43% on the spheres' and the hill's silhouettes; 7.659%
  // for the grass, every pixel on a blade's edge, since a blade is a few
  // pixels wide; the blades' insides and the light through them agree.
  'subsurface-backlit': 0.36,
  'cloth-velvet': 0.45,
  'hair-strands': 0.48,
  'terrain-layers': 0.36,
  'grass-blades': 8.4,
  // 5D: 0.755% along the two ribbons' edges; 10.800% for the grass field,
  // the instanced blades' edges and the far blades a pixel or two wide,
  // which Impeller multisamples into a haze and this rasteriser draws or
  // misses. The near blades' insides agree.
  'ribbon-trail': 0.83,
  'grass-field': 11.9,
  // flutter3d_post's two steps and the section cuts, measured against
  // Impeller on 2026-10-25. Nought for the shockwave and the colour vision:
  // both are full-screen stages over a board whose tiles end on whole
  // pixels. 0.193% for the glow, the lit ball's silhouette over the
  // transparent ground; the bloom's light over nothing agrees. 0.622% for
  // the cuts, the shapes' silhouettes and the edges the plane and the box
  // leave, which Impeller multisamples and this rasteriser does not.
  'post-shockwave': 0.01,
  'color-vision': 0.01,
  'glow-overlay': 0.22,
  'section-clip': 0.68,
  // The looks that are off by default, measured against Impeller on
  // 2026-10-26. Nought for the fog volumes: soft at every edge, and the
  // march agrees to two levels in a channel. 0.649% for the patterned line,
  // the six-pixel bands' sides and the ends of every dash, which Impeller
  // multisamples. 1.256% for the feature edges, which are bands two pixels
  // across and every pixel of them an edge, measured on 2026-10-26 once the
  // line stage pulled them towards the eye on every backend alike (1.449%
  // while a silhouette's band, meeting its face at a grazing depth, was
  // pulled by the device's depth bias here and by nothing on Impeller).
  // 0.217% for the layered balls' silhouettes.
  'fog-volumes': 0.01,
  'polyline-patterned': 0.72,
  'feature-edges': 1.3,
  'layered-full': 0.24,
  // Measured 2026-12-08: 0.000%, 0.141% on the box's and its shadow's edges,
  // 0.366% on the balls' silhouettes, which Impeller multisamples.
  'point-light-radius': 0.01,
  'shadow-catcher': 0.16,
  'light-channels': 0.4,
  // One-pixel lines rasterised by two rules: the software backend's
  // diamond-exit and the hardware's own, a pixel off along each edge.
  'collision-overlay': 0.35,
};

/// How far apart two channels may be before the pixel counts as differing.
///
/// Eight, which is what `tool/golden.sh` uses, so the two comparisons mean the
/// same thing by "differ".
const int _channel = 8;

Future<Uint8List> _rgba(File file) async {
  final decoded = await decodeImagePure(await file.readAsBytes());
  return decoded.pixels;
}

void main() {
  final mine = Directory('test/goldens');
  final theirs = Directory('../flutter3d/test/goldens');

  test('every recorded scene has a budget and every budget a scene', () {
    // Both directions. A scene recorded and never compared is a picture nobody
    // looks at; a budget for a scene that no longer exists is a line that can
    // never fail and will outlive everyone who understood it.
    final recorded = mine
        .listSync()
        .whereType<File>()
        .map((f) => f.uri.pathSegments.last)
        .where((n) => n.endsWith('.png') && !n.endsWith('.actual.png'))
        .map((n) => n.substring(0, n.length - 4))
        .toSet();
    expect(
      recorded.difference(_budgets.keys.toSet()),
      isEmpty,
      reason: 'recorded by tool/golden.sh --cpu and not compared here',
    );
    expect(
      _budgets.keys.toSet().difference(recorded),
      isEmpty,
      reason: 'a budget for a scene this backend has no reference for',
    );
  });

  test('the picture a failed comparison leaves is never committed', () {
    // Every set a golden pass writes `<scene>.actual.png` beside: this one,
    // Impeller's, and the two browser sets. An unignored one is one `git add`
    // from a commit and, through the site, from being published.
    //
    // Mutation: delete this package's `.gitignore`.
    for (final set in <String>[
      'test/goldens',
      '../flutter3d/test/goldens',
      '../flutter3d_webgl/test/goldens',
      '../flutter3d_webgpu/test/goldens',
    ]) {
      final probe = '$set/scene.actual.png';
      final ignored = Process.runSync('git', <String>[
        'check-ignore',
        '--no-index',
        '-q',
        probe,
      ]);
      expect(ignored.exitCode, 0, reason: '$probe is not ignored');
    }
  });

  for (final entry in _budgets.entries) {
    test('cpu and impeller draw ${entry.key} the same picture', () async {
      final a = File('${mine.path}/${entry.key}.png');
      final b = File('${theirs.path}/${entry.key}.png');
      expect(a.existsSync(), isTrue, reason: '${a.path} is missing');
      expect(b.existsSync(), isTrue, reason: '${b.path} is missing');

      final pa = await _rgba(a);
      final pb = await _rgba(b);
      expect(pa.length, pb.length, reason: 'the two are different sizes');

      final difference = compareFrames(pa, pb, channel: _channel);

      // Printed whether it passes or not. A comparison whose number nobody
      // sees is a threshold nobody can judge.
      // ignore: avoid_print
      print(
        '${entry.key}: $difference by more than $_channel, budget '
        '${entry.value}%',
      );

      expect(
        difference.percent,
        lessThanOrEqualTo(entry.value),
        reason: 'the software backend moved away from the hardware one',
      );
    });
  }
}
