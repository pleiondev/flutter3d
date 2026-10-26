import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d_core/data_plugins.dart'
    show RuntimeRenderStep, RuntimeShaders;
import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

// A ring that runs out from a point across the finished picture, bending
// what is behind it and splitting it into a fringe of colour at its edge: the
// blast of an explosion, a spell landing, a product card's tap.
//
// **An event, not a setting.** A wave is spawned and dies; nothing about it
// belongs in a level's `renderSettings`. So the addon keeps the waves alive
// and its step draws only on a frame with one in flight: with none, the pass
// is placed and costs nothing.

/// One ring, as [ShockwaveAddon.spawn] is handed it.
///
/// Measured in the picture, not the world: [x] and [y] are where the ring
/// starts as fractions of the picture from its top left, the way a tap or a
/// projected point arrives; [speed], [strength] and the addon's thickness are
/// in picture heights, so a ring keeps its shape on a phone held either way.
final class Shockwave {
  /// A ring from ([x], [y]) that runs out at [speed] picture heights a second
  /// for [durationSeconds] seconds, bending the picture by up to [strength] picture
  /// heights at its crest and fading as it goes.
  const Shockwave({
    required this.x,
    required this.y,
    this.speed = 1.2,
    this.durationSeconds = 0.6,
    this.strength = 0.03,
  }) : assert(durationSeconds > 0.0, 'a ring lasts some time'),
       assert(speed >= 0.0, 'a ring runs outwards');

  /// Where the ring starts across the picture, a fraction of its width:
  /// nought at the left edge, one at the right.
  final double x;

  /// Where the ring starts down the picture, a fraction of its height:
  /// nought at the top, one at the bottom.
  final double y;

  /// How fast the ring runs out, in picture heights a second.
  final double speed;

  /// How long it lasts, in seconds of the renderer's time.
  final double durationSeconds;

  /// How far the crest moves the picture, in picture heights, at the start;
  /// it falls to nought over [durationSeconds] as the square of the time left.
  final double strength;

  /// The ring's radius [age] seconds in, in picture heights.
  double radiusAt(double age) => speed * age;

  /// The crest's push [age] seconds in, in picture heights: [strength] at
  /// the start, nought at [durationSeconds] and after.
  double strengthAt(double age) {
    if (age >= durationSeconds) return 0.0;
    final left = 1.0 - age / durationSeconds;
    return strength * left * left;
  }

  @override
  String toString() =>
      'Shockwave($x, $y, speed: $speed, '
      'durationSeconds: $durationSeconds, strength: $strength)';
}

/// The full-screen stage the shockwave step draws, in the material language:
/// up to [ShockwaveAddon.maxWaves] rings, each a vec4 of where it started,
/// its radius and its crest's push, bending the picture around them, with
/// red read from further out and blue from further in by `fringe`.
///
/// **The same text as `assets_src/post_shockwave.f3dmat`**, which the build
/// compiles for Impeller, where no shader is compiled while a game runs
/// (`RuntimeShaders` finds that bundle by the stage's name); everywhere else
/// `RuntimeShaders` builds it from this. A test holds the two equal.
const String shockwaveStage = '''
f3dmat 2
fullscreen PostShockwave {
  uniform vec4 wave0 = vec4(0.5, 0.5, 0.0, 0.0);
  uniform vec4 wave1 = vec4(0.5, 0.5, 0.0, 0.0);
  uniform vec4 wave2 = vec4(0.5, 0.5, 0.0, 0.0);
  uniform vec4 wave3 = vec4(0.5, 0.5, 0.0, 0.0);
  uniform float thickness = 0.08;
  uniform float fringe = 0.0;
  uniform float aspect = 1.0;
  fragment {
    let scale = vec2(aspect, 1.0);
    let band = max(thickness, 0.0001);
    let d0 = (uv - wave0.xy) * scale;
    let r0 = max(length(d0), 0.0001);
    let x0 = (r0 - wave0.z) / band;
    let p0 = x0 * (1.0 - x0 * x0) * step(abs(x0), 1.0) * wave0.w;
    let d1 = (uv - wave1.xy) * scale;
    let r1 = max(length(d1), 0.0001);
    let x1 = (r1 - wave1.z) / band;
    let p1 = x1 * (1.0 - x1 * x1) * step(abs(x1), 1.0) * wave1.w;
    let d2 = (uv - wave2.xy) * scale;
    let r2 = max(length(d2), 0.0001);
    let x2 = (r2 - wave2.z) / band;
    let p2 = x2 * (1.0 - x2 * x2) * step(abs(x2), 1.0) * wave2.w;
    let d3 = (uv - wave3.xy) * scale;
    let r3 = max(length(d3), 0.0001);
    let x3 = (r3 - wave3.z) / band;
    let p3 = x3 * (1.0 - x3 * x3) * step(abs(x3), 1.0) * wave3.w;
    let push = d0 / r0 * p0 + d1 / r1 * p1 + d2 / r2 * p2 + d3 / r3 * p3;
    let offset = push / scale;
    let middle = sample(scene, uv - offset);
    let outer = sample(scene, uv - offset * (1.0 + fringe));
    let inner = sample(scene, uv - offset * (1.0 - fringe));
    return vec4(outer.r, middle.g, inner.b, middle.a);
  }
}
''';

/// The name the shockwave's step and its pass go by in `FrameResult`.
const String shockwaveStepName = 'flutter3d_post.shockwave';

/// The shockwave: rings spawned with [spawn] run out across the finished
/// picture, after tone mapping and before the colour-vision step, bending it
/// and fringing it with colour at their crest.
///
/// **Drawn through `RuntimeShaders`**, the registry a `Flutter3dView` hands
/// its plugins: the stage is built from [shockwaveStage] on the software
/// rasteriser, WebGL2 and WebGPU, and found in the bundle the build compiled
/// from this package's `assets_src/` on Impeller. An engine put together
/// with no `RuntimeShaders` has nothing to build the stage with, and the
/// addon registers nothing there; one that cannot build it has the reason in
/// `RuntimeShaders.statuses` under [shockwaveStepName].
///
/// **Keep the instance**: it is what a game spawns rings on.
///
/// ```dart
/// final shockwaves = ShockwaveAddon();
/// Flutter3dView(plugins: <Flutter3dPlugin>[shockwaves], ...);
/// // where the blast lands, as a fraction of the picture:
/// shockwaves.spawn(const Shockwave(x: 0.5, y: 0.6));
/// ```
final class ShockwaveAddon extends RenderStepAddon {
  /// The plugin `flutter3d_post.shockwave`, whose rings are [thickness]
  /// picture heights across and split red from blue by [fringe] of their
  /// push.
  ShockwaveAddon({this.thickness = 0.08, this.fringe = 0.35})
    : super(
        id: 'flutter3d_post.shockwave',
        provides: const <RenderStep>[],
        description: 'A ring that bends the picture as it runs out.',
      );

  /// How many rings are drawn at once; spawning another lets the oldest go,
  /// and the frame that let it go reports it in `FrameResult.overflows` as
  /// [overflowResource].
  static const int maxWaves = 4;

  /// The name the rings report under when more than [maxWaves] run at once
  /// — since 1.0.0-rc.3.
  static const String overflowResource = 'flutter3d_post.shockwave.rings';

  /// Rings the last [_at] let go early to keep [maxWaves].
  int _cut = 0;

  /// How wide a ring's band is, a fraction of the picture's height.
  final double thickness;

  /// How far apart red and blue are read at the crest, as a share of its
  /// push: nought for no fringe.
  final double fringe;

  final List<Shockwave> _waiting = <Shockwave>[];
  final List<({Shockwave wave, double start})> _running =
      <({Shockwave wave, double start})>[];

  /// The rings spawned and not yet faded, the waiting ones included.
  int get alive => _waiting.length + _running.length;

  /// Starts [wave] on the next frame drawn: its age is counted from that
  /// frame's time, so a ring spawned between frames is never drawn half
  /// grown.
  void spawn(Shockwave wave) => _waiting.add(wave);

  /// Lets every ring go at once.
  void clear() {
    _waiting.clear();
    _running.clear();
  }

  @override
  void install(PluginHost host) {
    super.install(host);
    final steps = host.maybeRegistry<RendererSteps>();
    final shaders = host.maybeRegistry<RuntimeShaders>();
    if (steps == null || shaders == null) return;
    shaders.addRenderStep(
      RuntimeRenderStep(
        name: shockwaveStepName,
        anchor: RenderAnchor.beforePresent,
        present: true,
        shaders: const <String, String>{
          RuntimeRenderStep.materialStage: shockwaveStage,
        },
        program: _ShockwaveProgram(this),
        // The rings bend the picture the viewer sees, so the colour-vision
        // step, which shows or corrects that picture, comes after them.
        before: const <String>['flutter3d_post.color_vision'],
      ),
      steps,
    );
  }

  @override
  void uninstall(PluginHost host) => clear();

  /// The rings at [time], the frame's: the waiting started, the faded let
  /// go, at most [maxWaves], newest last.
  List<({Shockwave wave, double age})> _at(double time) {
    for (final wave in _waiting) {
      _running.add((wave: wave, start: time));
    }
    _waiting.clear();
    _running.removeWhere(
      (running) => time - running.start >= running.wave.durationSeconds,
    );
    _cut = math.max(_running.length - maxWaves, 0);
    if (_cut > 0) _running.removeRange(0, _cut);
    return <({Shockwave wave, double age})>[
      for (final running in _running)
        (wave: running.wave, age: time - running.start),
    ];
  }
}

/// What drives the shockwave's step: each frame, the rings in flight as the
/// stage's uniforms, and a draw only when there is one.
final class _ShockwaveProgram extends RenderProgram {
  _ShockwaveProgram(this._addon);

  final ShockwaveAddon _addon;

  /// `x(1 − x²)` peaks at 1/√3, at 2/(3√3): this scales the crest to one.
  static const double _crest = 2.598076211353316;

  @override
  List<String> get parameters => const <String>[
    'wave0',
    'wave1',
    'wave2',
    'wave3',
    'thickness',
    'fringe',
    'aspect',
  ];

  @override
  void run(RenderProgramFrame frame) {
    final waves = _addon._at(frame.time);
    if (_addon._cut > 0) {
      frame.reportOverflow(
        RenderProgramOverflow(
          resource: ShockwaveAddon.overflowResource,
          capacity: ShockwaveAddon.maxWaves,
          dropped: _addon._cut,
        ),
      );
    }
    if (waves.isEmpty) return;
    for (var i = 0; i < ShockwaveAddon.maxWaves; i++) {
      final ring = i < waves.length ? waves[i] : null;
      frame.setParameter(
        RenderParameterWrite(
          i,
          Float32List.fromList(switch (ring) {
            null => const <double>[0.5, 0.5, 0.0, 0.0],
            (:final wave, :final age) => <double>[
              wave.x,
              wave.y,
              wave.radiusAt(age),
              wave.strengthAt(age) * _crest,
            ],
          }),
        ),
      );
    }
    frame
      ..setParameter(RenderParameterWrite.component(4, 0, _addon.thickness))
      ..setParameter(RenderParameterWrite.component(5, 0, _addon.fringe))
      ..setParameter(
        RenderParameterWrite.component(
          6,
          0,
          frame.height <= 0 ? 1.0 : frame.width / frame.height,
        ),
      )
      ..draw();
  }
}
