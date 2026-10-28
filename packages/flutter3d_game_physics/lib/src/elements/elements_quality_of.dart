import 'package:flutter3d_effects/flutter3d_effects.dart' show ElementsQuality;
import 'package:flutter3d_game/flutter3d_game.dart' show GameQualityRow;

/// How much of the waters and fires [row] draws — since 1.0.0-rc.3: all of
/// them when [GameQualityRow.fullElements], and a phone's light version
/// otherwise.
///
/// **The elements' quality is the game's quality.** A game that once asked
/// `ElementsQuality.of(phone: touch)` asks its `GameQuality.row` instead, so
/// the player's preset decides the waters with everything else, and a phone
/// whose player picked high draws them in full. A player who has not chosen
/// gets what the device drew before: medium on a phone is light, high on a
/// desktop is full.
ElementsQuality elementsQualityOf(GameQualityRow row) =>
    ElementsQuality.of(phone: !row.fullElements);
