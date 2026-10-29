/// The reef as a lighting showcase: murk in the water over the sand and in
/// the wreck's hold, light through the soft coral, and caustic light that
/// drifts and settles over the picture while the eye is under.
///
/// **Looks, read from the dive and never written to it.** Nothing here is
/// reached by a step: the murk is fog the renderer marches, the soft coral
/// a material the same colonies are drawn with, the caustics a full-screen
/// step that reads its own last frame. A dive recorded with the showcase on
/// replays byte for byte with it off.
///
/// **As the player's quality allows.** Each costs a full-screen pass or a fog
/// march, so the dive draws what the preset admits
/// ([ReefShowcase.forQuality]): every look at High, none below it, which is
/// what a phone gets unless its player picked High.
library;

import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_core/data_plugins.dart' show RuntimeRenderStep;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show Portable, SinCos;
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameEffect, GameQuality, GameQualityTable, QualityLevel;

import 'terrain.dart';

/// Which of the showcase's looks the dive is drawn with.
final class ReefShowcase {
  /// The looks: [murk] in the water, [softCoral] lit through, [caustics]
  /// drifting over the picture under the surface.
  const ReefShowcase({
    this.murk = true,
    this.softCoral = true,
    this.caustics = true,
  });

  /// None of them: the dive as a phone draws it.
  static const ReefShowcase off = ReefShowcase(
    murk: false,
    softCoral: false,
    caustics: false,
  );

  /// Every look on a desktop or in a browser, none on a phone.
  static ReefShowcase defaultFor({required bool phone}) =>
      phone ? off : const ReefShowcase();

  /// The looks [quality] allows: the murk as [GameEffect.fogVolumes], the
  /// soft coral as [softCoralEffect], the caustics as [causticsEffect], all
  /// three from High.
  static ReefShowcase forQuality(GameQuality quality) => ReefShowcase(
    murk: quality.allows(GameEffect.fogVolumes),
    softCoral: quality.allows(softCoralEffect),
    caustics: quality.allows(causticsEffect),
  );

  /// Light through the soft coral, a row of the quality preset: 45 ms of
  /// `GameQualityTable`'s reference frame with every surface drawn so.
  static const GameEffect softCoralEffect = GameEffect(
    'reef.softCoral',
    from: QualityLevel.high,
    cost: 45.0,
  );

  /// The caustics over the picture, a full-screen pass that reads its last
  /// frame: a row of the quality preset, 150 ms of the reference frame.
  static const GameEffect causticsEffect = GameEffect(
    'reef.caustics',
    from: QualityLevel.high,
    cost: 150.0,
  );

  /// The reef's quality table: a row for each of its looks, so on auto a
  /// warm device gives up the murk, then the caustics, then the soft coral,
  /// before the view lowers its row.
  static final GameQualityTable qualityTable = GameQualityTable(
    rows: GameQualityTable.standard.rows,
    effects: const <GameEffect>[
      GameEffect.fogVolumes,
      causticsEffect,
      softCoralEffect,
    ],
  );

  /// Fog volumes over the sand and in the hold.
  final bool murk;

  /// The fans, whips and sponges drawn with light through them.
  final bool softCoral;

  /// The caustic light over the picture while the eye is under.
  final bool caustics;

  /// Whether any look is on.
  bool get any => murk || softCoral || caustics;
}

/// What the fans, whips and sponges are drawn with: thin living tissue the
/// sun comes through, warmed towards red on its way, over the colours each
/// colony was grown in.
RenderMaterial softCoralMaterial() => RenderMaterial(
  name: 'soft coral',
  lighting: LightingModel.subsurface,
  roughness: 0.7,
  parameters: MaterialParameters.over(<String, Float32List>{
    'thickness': Float32List.fromList(<double>[0.18]),
    'subsurfaceColor': Float32List.fromList(<double>[1.0, 0.4, 0.3]),
  }),
);

/// The murk: silt hanging over the sand plain, thickest along the bottom,
/// and the darker water that stands in the wreck's hold.
List<FogVolumeNode> murkVolumes() {
  final plain = reefSize - wallFoot;
  return <FogVolumeNode>[
    FogVolumeNode(
        density: 0.06,
        color: LinearColor(0.35, 0.6, 0.55),
        edge: 0.35,
      )
      ..name = 'silt'
      ..setPosition(wallFoot + plain * 0.5, -plainDepth + 1.5, reefSize * 0.5)
      ..setScale(plain, 3.5, reefSize),
    FogVolumeNode(density: 0.3, color: LinearColor(0.18, 0.32, 0.3), edge: 0.2)
      ..name = 'hold'
      ..setPosition(wreckX, -plainDepth + 1.2, wreckZ)
      ..setRotation(_yaw(-wreckHeading))
      ..setScale(wreckHalfLength * 1.6, 2.2, wreckHalfBeam * 1.5),
  ];
}

/// A turn of [angle] about up, with `Portable`'s sine and cosine.
Quaternion _yaw(double angle) {
  final SinCos(:sin, :cos) = Portable.sinCos(angle * 0.5);
  return Quaternion(0.0, sin, 0.0, cos);
}

/// The fog the murk is marched in: none of the water's own, so the volumes
/// are the only fog there is, out as far as a diver sees.
const VolumetricFogSettings murkFog = VolumetricFogSettings(
  enabled: true,
  density: 0.0,
  steps: 32,
  distance: 30.0,
);

/// The name the caustics' step and its pass go by in `FrameResult`.
const String causticsStepName = 'reef.caustics';

/// The caustics' full-screen stage: bands of light where two sets of
/// ripples cross, brightening what is lit already, and a share of the last
/// frame kept so the light drifts and settles as it does through moving
/// water rather than flickering frame to frame.
const String causticsStage = '''
f3dmat 5
fullscreen ReefCaustics {
  uniform float strength = 0.0;
  uniform float settle = 0.0;
  texture past = history_texture;
  fragment {
    let picture = sample(scene, uv);
    let p = uv * vec2(9.0, 6.0);
    let w1 = sin(p.x * 1.7 + time * 1.3 + sin(p.y * 1.1 + time * 0.7));
    let w2 = sin(p.y * 2.3 - time * 1.1 + sin(p.x * 0.9 - time * 0.5));
    let band = pow(max(1.0 - abs(w1 + w2) * 0.5, 0.0), 6.0);
    let bright = picture.rgb * (1.0 + strength * band);
    let kept = sample(past, uv).rgb;
    return vec4(mix(bright, kept, settle), picture.a);
  }
}
''';

/// The caustics as a step the view's run-time shaders build, reading its
/// own last frame; [under] says each frame whether the eye is under the
/// surface. Above it the step draws the picture unchanged and keeps none
/// of the past, so the first frame under again starts from the picture.
RuntimeRenderStep causticsStep({required bool Function() under}) =>
    RuntimeRenderStep(
      name: causticsStepName,
      anchor: RenderAnchor.beforePresent,
      present: true,
      history: true,
      shaders: const <String, String>{
        RuntimeRenderStep.materialStage: causticsStage,
      },
      program: CausticsProgram(under),
    );

/// What drives the caustics' step: its strength and how much of the last
/// frame it keeps, from whether the eye is under.
final class CausticsProgram extends RenderProgram {
  /// Driven by [under].
  CausticsProgram(this.under);

  /// Whether the eye is under the surface this frame.
  final bool Function() under;

  /// How much brighter a band is than the light it falls in, under water.
  static const double strength = 0.35;

  /// The share of the last frame kept, under water.
  static const double settle = 0.3;

  @override
  List<String> get parameters => const <String>['strength', 'settle'];

  @override
  void run(RenderProgramFrame frame) {
    final down = under();
    frame
      ..setParameter(
        RenderParameterWrite.component(0, 0, down ? strength : 0.0),
      )
      ..setParameter(RenderParameterWrite.component(1, 0, down ? settle : 0.0))
      ..draw();
  }
}
