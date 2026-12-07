import 'package:flutter3d/flutter3d.dart';

import 'accommodations.dart';
import 'game_config.dart';
import 'high_contrast_setting.dart';

// The choices' names are words a player reads, so they are
// `Flutter3dGameLocalizations.colorVisionChoices`, in the player's language.

/// The correction [settings] asks for, or null for none.
///
/// **A correction, never a simulation.** A player picks what they see; the
/// picture of how somebody else sees is for the developer, who asks for it
/// with `ColorVision.simulate` directly.
ColorVision? colorVisionOf(GameSettings settings) =>
    switch (colorVisionCodes[settings.valueOf(GameSettingKeys.colorVision)]) {
      final ColorVisionDeficiency kind => ColorVision.correct(kind),
      null => null,
    };

/// The number `settings.json` keeps for each kind of colour vision under
/// [GameSettingKeys.colorVision], nought for none — since 1.0.0-rc.3, a
/// table rather than `ColorVisionDeficiency.values` in its order, so a kind
/// added or moved there never changes what a saved file means. A number
/// not in it, from a later version or a damaged file, is no correction.
const Map<int, ColorVisionDeficiency> colorVisionCodes =
    <int, ColorVisionDeficiency>{
      1: ColorVisionDeficiency.protan,
      2: ColorVisionDeficiency.deutan,
      3: ColorVisionDeficiency.tritan,
    };

/// The look a frame is drawn with for the player's colour vision.
///
/// Holds a colour table per kind once one has been asked for, and hands the
/// one the setting names to [LookSettings.lut] — at most three tables for
/// the life of the device, since `GraphicsDevice` has no way to let one go
/// and a table made on every change of mind would be a leak.
final class ColorVisionLook {
  /// A look that uploads its colour tables to [device].
  ColorVisionLook(this.device);

  /// The device the colour tables are uploaded to, once per kind of colour
  /// vision and never released.
  final GraphicsDevice device;

  final Map<ColorVisionDeficiency, TextureHandle?> _tables =
      <ColorVisionDeficiency, TextureHandle?>{};

  /// [base] with the correction [settings] asks for. A [base] with a table of
  /// its own keeps it: a grade and a correction compose into one table with
  /// `ColorVision.toStrip(grade:)`, which a game with a grade does itself.
  LookSettings of(
    GameSettings settings, {
    LookSettings base = const LookSettings(),
  }) {
    final vision = colorVisionOf(settings);
    if (vision == null || base.lut != null) return base;
    final table = _tables.putIfAbsent(
      vision.deficiency,
      () => vision.upload(device),
    );
    return table == null ? base : base.copyWith(lut: table);
  }

  /// [frame] as this player sees it — since 1.0.0-rc.3: its look with the
  /// correction [settings] asks for ([of]), and the high-contrast look
  /// switched on or off by [settings] with [system]'s answer as the
  /// fallback ([highContrastOf]), the rest of [frame]'s own high-contrast
  /// settings kept.
  ///
  /// **Both of the player's looks in one call**, so a game that draws its
  /// frame in one place gives a player both and cannot give them one.
  RenderSettings applyTo(
    RenderSettings frame,
    GameSettings settings,
    Accommodations system,
  ) => frame.copyWith(
    look: of(settings, base: frame.look),
    highContrast: highContrastOf(settings, system, base: frame.highContrast),
  );
}
