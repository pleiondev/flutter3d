/// How far this backend lands from the hardware one, per scene.
///
///     flutter test test/cross_backend_test.dart
///
/// A comparison of two committed reference sets — this package's, in
/// `test/goldens`, against Impeller's, in `flutter3d/test/goldens` — so it needs
/// no browser, no device and no build. Recording either set does; reading them
/// does not. The software backend's equivalent lives in
/// `flutter3d_cpu/test/cross_backend_test.dart` and this is deliberately its
/// twin.
///
/// **Why this backend records its own set.** Held against Impeller's pictures
/// directly it can never reach zero — a different rasteriser, a different
/// shader compiler and a different multisample resolve disagree in the last
/// bits of every silhouette. So each backend is held to zero against its own
/// references, which answers "did this backend change", and the distance
/// between the sets is measured here, which answers "do they still draw the
/// same picture". A shared set would need one tolerance doing both jobs, and a
/// tolerance is a threshold that stops watching.
///
/// **`@TestOn('vm')`, and that is not incidental.** Every other test in this
/// package runs in a browser, because the thing under test is a browser
/// backend; this one reads two directories of PNGs and needs `dart:io`, which a
/// browser does not have. `tool/ci.sh` runs the package both ways — headless for
/// the files, `--platform chrome` for the pictures — and without the annotation
/// the browser pass drags this in and every case fails on a missing library
/// rather than on a picture.
///
/// **The budgets below are measurements, and none of them is a defect any
/// more.** That distinction is the point of the file: a number near a fifth of
/// a percent is multisampling on a silhouette and nothing to do; a number in
/// whole percents is this backend drawing something else. Seven scenes have
/// been in the second group and all seven were fixed — the last of them being
/// the two that read the surface buffer, which were doing it in the wrong
/// depth convention for as long as this backend has existed.
///
/// The exception is any scene named in [_provisional], whose picture is not
/// recorded yet and whose budget is therefore a placeholder rather than a
/// measurement. Its case is skipped, and the first test below is what stops
/// the name from staying there once the picture arrives.
@TestOn('vm')
library;

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter3d_cpu/flutter3d_cpu.dart' show compareFrames;
import 'package:flutter_test/flutter_test.dart';

/// Per channel, on 0..255. The same number the other two sets are compared at.
const int _channel = 8;

/// Per-scene ceiling on the share of pixels differing by more than [_channel].
///
/// Measured on 2026-08-25 against the set Impeller recorded on the same SDK,
/// and rounded up by a hair rather than to a round number: a budget far above
/// what was observed has stopped watching.
///
/// ## The six that were not multisampling
///
/// All six are fixed. They are kept here because each was a way for this
/// backend to draw the wrong picture while every check available said it was
/// drawing the right one, and that is the reusable part.
///
/// `lighting-unlit` was 11.1% — an empty frame, the sphere not drawn at all —
/// because the translated shader declared a `PointShadow` block the engine
/// correctly never bound, and WebGL2 discards every draw with an active block
/// that has no buffer under it.
///
/// `particles-mesh` was 19.1%, and the mesh particles were never the problem:
/// the checkerboard cube behind them came back a flat average of itself. The
/// mesh-particle draw is the engine's only instanced one, `vertexAttribDivisor`
/// is state of an attribute location rather than of a draw, and nothing put it
/// back — so the next frame's mesh read one texture coordinate for the whole
/// quad.
///
/// `bloom-sphere` was 7.4% and `debug-overlay` 2.5%, and they were one bug. The
/// full-screen triangle pairs clip positions with texture coordinates directly,
/// so on a backend whose row zero is at the bottom every full-screen pass turned
/// its input over. A single pass that reads the frame and writes the frame
/// survives that; the bloom chain is a threshold, a ladder down and a ladder
/// back — an odd number of passes however it is configured — so the glow was
/// composited mirrored about the middle of the frame. Every scene in the golden
/// set has its subject in the middle, which is exactly where a mirrored glow
/// lands on top of the real one.
///
/// `view-model-point-shadow` was 2.6%, `cube-shadow-mover` 1.9% and
/// `cube-shadow-lit` 1.3%, and they were one bug with the same shape. The cube
/// atlas is stored bottom-up here, so a light in slot zero is drawn into the row
/// the shader would call three and the picture inside that tile is upside down
/// as well; the lookup now turns the whole atlas over, which fixes the row and
/// the tile together. **Read that one beside the three scenes that were exactly
/// zero throughout** — `cube-shadow`, `cube-shadow-many` and
/// `cube-shadow-crowded`, which composite the atlas rather than light with it.
/// A composite is a full-screen pass, a full-screen pass turned its input over,
/// and so the view built to check the atlas cancelled the very error it was
/// pointed at and agreed with Impeller to the pixel for six sessions.
///
const Map<String, double> _budgets = <String, double>{
  // 0.199% measured, on the silhouette; the stage the bundle's WebGL2
  // section carries agrees with Impeller's inside it.
  'material-language': 0.25,
  'material-light-hook': 0.4,
  'material-instance-data': 0.3,
  'widget-scene': 0.01,
  // 0.595% measured, on the discs' rims and nowhere else: coverage here,
  // the hard cutoff on Impeller — `RenderMaterial.alphaToCoverage`, two of four.
  'alpha-to-coverage': 0.7,
  // 0.117% measured, on the spheres' and the floor's edges, which WebGL2
  // does not multisample as Impeller does; the highlights, the fog and the
  // sky agree. 0.394% while the sky was the gradient and the fog flat; the
  // physical sky and the height fog, both defaults since `P5`, put a paler
  // background behind the same edges.
  'orthographic-metal': 0.15,
  'orthographic-shadows': 0.3,
  'orthographic-particles': 0.01,
  // 0.359% measured, on the silhouette: `shadow-teapot`'s edge between
  // WebGL2 and Impeller, and the normals' half shows it in brighter colours
  // than the lit half's.
  'debug-view-split': 0.45,
  // **Zero measured, and it was 0.558%.** Both this and the occlusion below
  // reconstruct a world point from the depth stored in the surface buffer, and
  // both were handed a matrix adjusted to this backend's `[-1, 1]` clip range
  // while the buffer held `gl_FragCoord.z`, which is `[0, 1]` on every API. On
  // a backend whose range is already `[0, 1]` the two agree by accident, which
  // is why nothing else in the suite ever noticed. Held at a hundredth rather
  // than at zero: a budget of zero on a march between two rasterisers is a
  // budget that will fail on a driver update rather than on a mistake.
  //
  // **0.035% since 0.7.4**, sixty scattered pixels along the edges of the
  // reflections. The march starts each pixel at a Bayer offset keyed on
  // `gl_FragCoord`, and WebGL counts those rows from the bottom: the same
  // pattern, turned upside down, so a pixel at an edge takes a different
  // stride here than on Impeller and lands on the other side of it. The
  // dither shows the same turn as one step on half of every flat area,
  // under the eight this compares at.
  'screen-space-reflections': 0.04,
  // **0.253% measured, and it was 4.861%.** Two bugs, in the order they were
  // found. The depth-range one described above was most of the first drop: a
  // shader comparing a window depth against a clip depth from the other
  // convention, and reconstructing every sampled point with a matrix that did
  // not expect the number it was given. That took it to 0.522%.
  //
  // The rest was the surface buffer's alpha holding a window depth at all —
  // a number a half float cannot hold usefully past twenty metres, which both
  // GPU backends were rounding into bands. It is metres along the view axis
  // now; `flutter3d_cpu/test/cross_backend_test.dart` tells that story, since
  // the software backend was the one that had been right all along.
  //
  // What is left is a floor rather than a defect — a twelve-tap march over a
  // half-resolution buffer, where a tap landing a texel either side of an edge
  // changes an eighth of the answer. 0.263% since the dither came on by
  // default in 0.7.4.
  'ambient-occlusion-corner': 0.27,
  // 0.098% measured. It was 0.6 while this backend sampled a normal map's
  // base level where Impeller sampled its chain; the minification filter now
  // follows the sampler's `mipFilter`, and what is left is the silhouette.
  // 0.210% since geometric specular anti-aliasing came on by default in
  // rc.3: the widened highlight on the sphere's rim lands a pixel apart.
  'normal-mapping': 0.22,
  'cube-shadow-mover': 0.4,
  'cube-shadow-lit': 0.4,
  // 0.274% measured on the teapot tessellated from Newell's patches: its
  // silhouette and its shadow's edge, which WebGL2 does not multisample.
  'shadow-teapot': 0.31,
  'spot-shadow': 0.3,
  'cube-shadow-gap': 0.3,
  // 0.080% measured, the teapot's silhouette, against the physical sky an
  // uncoloured one has been since `P5`.
  'sky': 0.1,
  // 0.134% measured, the same silhouette without a shadow under it.
  'teapot-generated-normals': 0.15,
  'view-model-overlay': 0.2,
  'lighting-normals': 0.2,
  'lighting-unlit': 0.2,
  'lighting-toon': 0.2,
  'lighting-pbr': 0.2,
  'lighting-blinnphong': 0.2,
  'lighting-lambert': 0.2,
  'view-model-point-shadow': 0.2,
  // 0.1001% since the dither came on by default in 0.7.4.
  'bloom-sphere': 0.11,
  'skinned-figure': 0.1,
  // **Exactly zero, and it was 0.1.** Four sprites at four distances, each
  // landing on a different level of a chain — the one scene in the set whose
  // subject is the mip chain, and the one that measured a disagreement for as
  // long as `minFilterToGl` ignored `mipFilter` and took every tap from the
  // base level. It now folds `MipFilter.linear` in, both backends walk the
  // same chain, and the two rasterisers agree to the byte. Held at the
  // suite's floor rather than at zero, which is where every scene that agrees
  // exactly sits.
  'particles-textured': 0.01,
  'particles-mesh': 0.2,
  'instanced-field': 0.42,
  'lightmapped-room': 0.15,
  // 0.051% measured. A checkerboard floor seen along its length with
  // eight-way anisotropy on both backends. It was expected to land well
  // above this: the taps were to be read from the base level here and across
  // the chain on Impeller, because `minFilterToGl` ignored `mipFilter`. That
  // is fixed, both backends walk the chain, and what is left is the
  // silhouette of the cube standing on the floor.
  'anisotropic-floor': 0.06,
  // 0.348% measured. The stage is a `step` over the normal's height, so what
  // differs is the teapot's silhouette plus every band edge on it — the
  // software backend measured 0.495% against Impeller for the same reason.
  'loaded-shader': 0.36,
  // 0.361% measured. The teapot on its floor at an exposure metered from the
  // frame: two meters reading two rasterisers' luminance targets ask for
  // exposures a fraction of a stop apart, and the floor's gradient is where
  // that crosses the channel threshold.
  'auto-exposure': 0.37,
  // 0.065% measured. Three boxes, a wall and a silhouette through it. The
  // silhouette's interior agrees exactly, as a flat colour has to; the
  // number is its edge and the shadows' edges.
  'stencil-xray': 0.07,
  // 0.288% measured. Two balls reflecting four coloured walls through a cube
  // captured on the device and convolved into its own chain — six renders
  // into faces and levels on each backend, agreeing to under a third of a
  // percent, which is the silhouettes of the balls and the walls' edges in
  // what they reflect. It was 0.247% before the prefilter sampled its whole
  // lobe: the rough ball reflects a blur now, whose edges round differently.
  'probe-car': 0.30,
  'cube-shadow': 0.01,
  'cube-shadow-many': 0.01,
  'cube-shadow-crowded': 0.01,
  'particle-one': 0.01,
  'particle-stack': 0.01,
  'particles-burst': 0.01,
  'particles-none': 0.01,
  'particles-plain': 0.01,
  'particles-recycled': 0.01,
  'debug-overlay': 0.01,
  'shadow-map': 0.01,
  // 0.139% measured: a silhouette's worth, which is what two hardware
  // rasterisers leave when a vertex stage has agreed about where every vertex
  // went. The deltas travel as a float texture sampled in the vertex stage, so
  // a browser that had refused the format or filled it as bytes would not be
  // a tenth of a percent away — it would be the base shape.
  'morph-cube': 0.15,
  // 0.679% measured: the same silhouette, between two hardware rasterisers
  // that both multisample, which is why it is half what the software backend
  // sits at. The scene is the one place the two vertex features meet — the
  // deltas are added in the rest pose and the joints come after — and getting
  // that order wrong moves limbs rather than edges.
  'morph-skinned': 0.7,
  'surface-buffer': 0.01,
  // 0.443% measured: the checkerboard cube's silhouette plus the overlay
  // batch's own edges — the thin lines, the camera-facing point quad and the
  // filled selection — on top of it.
  'mesh-overlay': 0.46,
  // The scenes 0.8 added, measured against Impeller on 2026-09-25 with a tenth
  // to spare.
  'anisotropy-disc': 0.25,
  'ao-temporal': 0.05,
  'area-light-gloss': 0.32,
  'cascade-walk': 0.04,
  'clearcoat-car-paint': 0.2,
  'easu-half': 0.9,
  'lens-flare': 0.01,
  // 0.389% measured, on the silhouette: `shadow-teapot`'s 0.27% between
  // WebGL2 and Impeller, magnified by the barrel.
  'lens-distortion': 0.45,
  // 0.579% measured, every pixel of it on an edge: WebGL2 already draws
  // `shadow-teapot`'s silhouette 0.27% apart from Impeller's, and SMAA reads
  // a slightly different staircase there and moves its neighbours with it.
  'smaa-teapot': 0.64,
  'evsm-soft': 0.07,
  // 0.047% measured: the air right round a torch, where the light falls off
  // as one over the distance squared, is shadowed by one unfiltered tap of
  // the cube atlas, and the torch's own silhouette in it falls on different
  // texels here and on Impeller.
  'fog-torches': 0.05,
  'glass-stack-oit': 0.01,
  // 0.000% measured. It was 1.559% while Impeller wrote the albedo buffer in the
  // surface buffer's format and its bounces read a quarter of the colour.
  'gtao-corner': 0.01,
  'impostor-forest': 0.01,
  'irradiance-room': 0.2,
  'many-lights': 0.04,
  // Zero measured once the velocity pass found its own pixel in the surface
  // buffer; see `velocity-shapes` below.
  'motion-blur-spin': 0.01,
  'rough-dielectrics': 0.28,
  // 0.193% since geometric specular anti-aliasing came on by default.
  'rough-metals': 0.2,
  'scan-chunks': 0.14,
  'sheen-fabric': 0.23,
  // 0.000% measured. It was 2.039%, and not sampling: the puff's hash used
  // 64-bit integers, so a browser baked a different sheet.
  // `P5`. 11 of 172800 measured against Impeller on 2026-10-01, the floor's
  // far edge; the night sky 0.
  'sky-physical-dusk': 0.01,
  'sky-physical-night': 0.01,
  'smoke-six-way': 0.01,
  'splat-gltf': 0.01,
  // 0.001% measured, since the hash reads the pixel from the top on every
  // backend and computes its offset without a `sin`. It was 41.569%: rows
  // counted from the bottom here kept a different subset of splats per pixel.
  'splat-stochastic': 0.01,
  // 0.009% measured. It was 4.645% while Impeller's albedo buffer held the
  // bytes of half floats; see gtao-corner.
  'ssil-room': 0.02,
  'sun-contact-hardening': 0.45,
  'taa-converge': 0.01,
  // Zero measured. It was 0.527% against a reference with no embers in it:
  // the particle stage writes only the colour, the temporal pass also carries
  // the velocity, and WebGL2 refused every particle draw for it.
  'taa-embers': 0.01,
  // **Zero measured for three of the four, and they were 0.345%, 0.287% and
  // 0.369%** — the kdop16 variant 1.326%, now 1.115%. The sliding bars'
  // velocity was being dropped against the wrong row of the surface buffer,
  // the fault `velocity-shapes` below shows plainly, and the resolve then
  // reprojected their history as if they stood still.
  'taa-railing': 0.01,
  'taa-railing-kdop16': 1.23,
  'taa-railing-kdop8': 0.01,
  'taa-railing-scaled': 0.01,
  'texture-transform-per-map': 0.01,
  'tonemap-aces2': 0.03,
  'transmission-glass': 0.01,
  // 3.799% measured, and all of it in green. The velocity buffer holds a
  // difference in the texture's own coordinates, and this backend's rows run
  // up the picture, so a mesh moving down the screen has a positive green on
  // Impeller and a negative one here, which the raw view shows as none. Red
  // agrees to the pixel. Before the fix the mesh fragments were tested against
  // the mirrored row of the surface buffer, and only a few parts of the
  // skinned figure, whose mirror happened to be something further away,
  // reached the buffer at all.
  'velocity-shapes': 4.18,
  // 0.003% measured. It was 0.07 while the sun recorded back faces: the
  // dotted light along the room's inside corners fell on slightly different
  // pixels here and on Impeller. Two-sided recording took the dots away, and
  // the difference went with them.
  'window-interior': 0.01,
  // `P3`. 0 of 172800 measured against Impeller on 2026-10-01.
  'decal-floor': 0.01,
  // `P4`. 0.172% and 0.193% measured against Impeller on 2026-10-01, single
  // pixels along silhouette edges, where the two multisample differently;
  // the reflection and the monitor's picture, which this backend writes
  // with its rows turned over, agree inside.
  'planar-mirror': 0.2,
  'render-texture': 0.22,
  // `N9`. 0 of 172800 measured against Impeller on 2026-10-06, worst channel
  // 1. It was 54.645% on its first recording, and none of it was the look:
  // the stage's paving hash shifted a product past thirty-two bits, which
  // dart2js truncates first, so this set drew a different floor — see
  // `GoldenStages.pavingGrey`.
  'high-contrast': 0.01,
  // 0.730% measured against Impeller on 2026-10-20, fifteen spheres'
  // silhouettes, which Impeller multisamples and WebGL2 here does not.
  'occlusion-affects':
      0.8, // 41 R4. 0.079% each measured against Impeller on 2026-10-24: the boxes'
  // silhouettes, which Impeller multisamples and WebGL2 here does not; the
  // shadows and their penumbras agree inside them.
  'light-shadow-rows': 0.09,
  'area-light-shadow': 0.09,
  // 41 N1. 0.009% measured on 2026-10-24, the panels' corners alone: the
  // greys, decoded once each, agree.
  'texture-color-space': 0.01,
  // rc.3, measured against Impeller on 2026-10-25. Nought for the
  // display-referred swatches, the glossy reflection, the firefly filter and
  // both orthographic fits; the cards' edges and the labels' cut (0.553%),
  // the points' edges (0.756%), SMAA's steps (0.561%), the lit models'
  // silhouettes (0.200% to 0.253%) and the ribbons' edges (0.333%), which
  // Impeller multisamples and this backend does not.
  'display-referred': 0.01,
  'billboard-labels': 0.61,
  'point-cloud': 0.84,
  // **Zero measured, and it was 2.893%**: the grain inside the hexagons. The
  // gather's spiral was laid out in v_uv, which climbs up the picture here and
  // down it on Impeller, while its Bayer turn counted rows from the top on
  // both — so every disc held the same six sides speckled the other way up.
  'dof-hexagon': 0.01,
  'ssr-glossy': 0.01,
  'ssr-long-half': 0.1,
  // 7.075% on ssr-hit-points: its green is the row the hit was read from, and row
  // zero is the bottom in WebGL and the top everywhere else, so the gradient
  // runs the other way; the pixels that are lit are the same ones.
  'ssr-hit-points': 7.2,
  'smaa-low': 0.62,
  'bloom-firefly': 0.01,
  'orthographic-contain': 0.01,
  'orthographic-pixel-perfect': 0.01,
  'subsurface-backlit': 0.22,
  'cloth-velvet': 0.27,
  'hair-strands': 0.28,
  'terrain-layers': 0.26,
  'grass-blades': 1.84,
  'grass-field': 4.1,
  'ribbon-trail': 0.37,
  // flutter3d_post and the section cuts, measured against Impeller on
  // 2026-10-25. Nought for the colour vision; the glow's lit ball (0.105%)
  // and the cuts' silhouettes and edges (0.137%), which Impeller
  // multisamples. Nought for the shockwave too, recorded on 2026-10-26 once
  // a full-screen stage read uv from the top here (11.3% apart before).
  'post-shockwave': 0.01,
  'color-vision': 0.01,
  'glow-overlay': 0.12,
  'section-clip': 0.16,
  // The looks that are off by default, measured against Impeller on
  // 2026-10-26. Nought for the fog volumes; the patterned line's band sides
  // and dash ends (0.229%); the feature edges, two-pixel bands that are all
  // edge (0.497%, re-recorded on both sides on 2026-10-26 once the line
  // stage pulled them towards the eye on every backend alike; 1.032% while
  // a silhouette's band, meeting its face at a grazing depth, was pulled by
  // the device's depth bias here and by nothing on Impeller); the layered
  // balls' silhouettes (0.135%).
  'fog-volumes': 0.01,
  'polyline-patterned': 0.26,
  'feature-edges': 0.52,
  'layered-full': 0.15,
  // Measured 2026-12-08: 0.000%, 0.029% and 0.150%, on the silhouettes.
  'point-light-radius': 0.01,
  'shadow-catcher': 0.04,
  'light-channels': 0.17,
  // The overlay's lines, a pixel apart where the browser's line rule
  // and Metal's disagree.
  'collision-overlay': 0.12,
  // Section caps and eye-dome lighting per pixel, provisional; recorded at
  // the merge — see [_provisional]. Ceilings beside their neighbours': the
  // cut's silhouettes as `section-clip`'s, the points' edges as
  // `point-cloud`'s, until the browser set has the pictures.
  'section-caps': 0.2,
  'eye-dome': 1.0,
};

/// Scenes budgeted before this set had a picture of them.
///
/// **Why a scene can arrive without its picture.** `tool/golden_web.sh` holds
/// one fixed port for the whole of its run, so two branches recording the
/// browser set at once record each other's frames. A branch that adds a scene
/// therefore lands the Impeller and software references, which need no port,
/// and leaves this one to the merge — where the whole set is recorded once.
/// The budget it arrives with is the ceiling every other scene here sits
/// under rather than a measurement.
///
/// **A named gap rather than a missing key.** Left as a missing key the
/// comparison would simply not exist, which is a scene nobody looks at; named
/// here it is a comparison that is *deliberately* not run, and the runner
/// prints [_skipReason] beside it.
///
/// **This set empties itself.** The first test below asserts that these are
/// exactly the scenes with no reference on disk, so recording the picture
/// fails the suite until the name is taken out and the budget replaced with
/// what was measured. A scene parked here and forgotten is the one thing this
/// file cannot afford: a name in this set is a comparison that never runs.
/// Empty is the ordinary state of it.
///
/// **A scene can also be here because the picture is wrong**, not because
/// nobody ran it: a picture of a frame this backend draws differently from
/// the other three would be agreement with nothing. [_why] then carries the
/// sentence the runner prints. `post-shockwave` was the first, its ring
/// mirrored top to bottom until a full-screen stage in the material language
/// read `uv` from the top of the picture on this backend too.
const Set<String> _provisional = <String>{'section-caps', 'eye-dome'};

/// Why a scene in [_provisional] is held back, where it is not the merge's
/// recording that [_skipReason] describes.
const Map<String, String> _why = <String, String>{};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final mine = Directory('test/goldens');
  final theirs = Directory('../flutter3d/test/goldens');

  test('every recorded scene has a budget and every budget a scene', () {
    // Both directions, for the reason the software backend's twin gives: a
    // scene recorded and never compared is a picture nobody looks at, and a
    // budget for a scene that no longer exists is a line that can never fail.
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
      reason: 'recorded by tool/golden_web.sh --update and not compared here',
    );
    expect(
      _budgets.keys.toSet().difference(recorded).difference(_provisional),
      isEmpty,
      reason:
          'a budget for a scene this backend has no reference for, and not '
          'named in _provisional',
    );
    expect(
      _provisional.difference(_budgets.keys.toSet()),
      isEmpty,
      reason: 'provisional is a state of a budget, so it needs one',
    );
    expect(
      _provisional.intersection(recorded),
      isEmpty,
      reason:
          'recorded now: set the measured budget in the table and drop the '
          'scene from _provisional',
    );
  });

  for (final entry in _budgets.entries) {
    test(
      'webgl and impeller draw ${entry.key} the same picture',
      () async {
        // Mutation: record the set with the scene still listed as provisional,
        // and the test above fails rather than this one quietly passing.
        final a = File('${mine.path}/${entry.key}.png');
        final b = File('${theirs.path}/${entry.key}.png');
        expect(a.existsSync(), isTrue, reason: '${a.path} is missing');
        expect(b.existsSync(), isTrue, reason: '${b.path} is missing');

        final pa = await _rgba(a);
        final pb = await _rgba(b);
        expect(pa.length, pb.length, reason: 'the two are different sizes');

        final difference = compareFrames(pa, pb, channel: _channel);

        // Printed whether it passes or not: a comparison whose number nobody sees
        // is a threshold nobody can judge.
        // ignore: avoid_print
        print(
          '${entry.key}: $difference by more than $_channel, budget '
          '${entry.value}%',
        );

        expect(
          difference.percent,
          lessThanOrEqualTo(entry.value),
          reason: 'this backend moved away from the hardware one',
        );
      },
      skip: _provisional.contains(entry.key)
          ? _why[entry.key] ?? _skipReason
          : null,
    );
  }
}

/// Said in full at every skipped case, because a skip whose reason is a word is
/// a skip nobody removes.
const String _skipReason =
    'the browser reference is recorded at merge, by tool/golden_web.sh, which '
    'holds a fixed port — record it, drop the name from _provisional and '
    'replace the provisional budget with the number this case prints';

Future<Uint8List> _rgba(File file) async {
  final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  if (data == null) throw StateError('${file.path} could not be read as RGBA');
  return data.buffer.asUint8List();
}
