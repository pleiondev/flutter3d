/// The Low, Medium and High a person picks in the header, applied by the host
/// to whatever a page asks for.
///
/// **Every page honours it without a line of its own**, because the host
/// passes each frame's settings through [QualityPreset.apply] before they
/// reach the renderer. The levers are the engine's own `QualitySetting`: a
/// render scale and an effect tier that thins the samples and the steps and,
/// from the second tier, halves the shadow maps. They only ever lower what a
/// page set, and High is the page's settings untouched.
library;

import 'package:flutter3d/flutter3d.dart';

/// How much of what a page asks for the host lets through.
enum QualityPreset {
  /// Six tenths of the resolution and the cheapest effect tier: a quarter of
  /// the samples and steps, shadow maps a quarter the size.
  low('Low', QualitySetting(renderScale: 0.6, tier: 3)),

  /// Most of the resolution and a quarter fewer samples and steps.
  medium('Medium', QualitySetting(renderScale: 0.85, tier: 1)),

  /// What the page asked for, unchanged.
  high('High', QualitySetting.full);

  const QualityPreset(this.label, this.setting);

  /// The word the header prints.
  final String label;

  /// The engine's levers for this preset.
  final QualitySetting setting;

  /// [settings] with this preset's levers pulled; [high] hands it back as it
  /// came.
  RenderSettings apply(RenderSettings settings) => setting.apply(settings);
}
