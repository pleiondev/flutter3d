import 'package:flutter/widgets.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show GameQuality, GraphicsDevice, QualityLevel, QualityPreset;

import '../l10n/game_localizations.dart';
import 'hud_pieces.dart';

/// What a frame is drawn with, for a game's debug overlay: the backend a
/// person knows it by and, with a [GameQuality], the level drawn at and the
/// preset that chose it — since 1.0.0-rc.3.
///
/// **The first question about a picture that looks wrong** is which of the
/// five backends drew it, and on auto, at what level: a bug report with a
/// screenshot of the overlay answers both. A [HudLine], so it sits in a
/// game's [HudPanel] beside its other numbers; [describe] gives the same
/// words for an overlay that is one line of text.
final class BackendReadout extends StatelessWidget {
  /// The readout of [device], with [quality]'s level and preset when given.
  /// A null [device] (not open yet) reads as a dash.
  const BackendReadout({super.key, required this.device, this.quality});

  /// The device the frames are drawn on, or null before it opens.
  final GraphicsDevice? device;

  /// The game's quality, or null for a game without presets.
  final GameQuality? quality;

  /// The readout's words in [context]'s language: `WebGPU · High (Auto)`.
  static String describe(
    BuildContext context,
    GraphicsDevice? device, {
    GameQuality? quality,
  }) => wordsFor(Flutter3dGameLocalizations.of(context), device, quality);

  /// The readout's words in [words]' language, for a caller with no
  /// context.
  static String wordsFor(
    Flutter3dGameLocalizations words,
    GraphicsDevice? device,
    GameQuality? quality,
  ) {
    final choices = words.qualityChoices;
    final level = quality?.level;
    final preset = quality?.preset;
    return words.drawnWith(
      device?.backendName ?? '—',
      level: level == null ? null : choices[QualityLevel.values.indexOf(level)],
      preset: preset == null
          ? null
          : choices[QualityPreset.values.indexOf(preset)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final words = Flutter3dGameLocalizations.of(context);
    return HudLine(
      label: words.backendLabel,
      value: wordsFor(words, device, quality),
    );
  }
}
