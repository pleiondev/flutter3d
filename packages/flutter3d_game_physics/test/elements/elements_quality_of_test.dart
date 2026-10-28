/// The waters and fires drawn at the game's quality preset.
///
///     flutter test test/elements/elements_quality_of_test.dart
library;

import 'package:flutter3d_effects/flutter3d_effects.dart'
    show FireDetail, LiquidDetail;
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game_physics/elements.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('high draws the elements in full, medium and low light', () {
    // Mutation: read the device instead of the row and a phone whose player
    // picked high still draws its waters light.
    final table = GameQualityTable.standard;
    final high = elementsQualityOf(table[QualityLevel.high]);
    expect(identical(high.liquid, LiquidDetail.full), isTrue);
    expect(identical(high.fire, FireDetail.full), isTrue);
    for (final level in <QualityLevel>[QualityLevel.medium, QualityLevel.low]) {
      final light = elementsQualityOf(table[level]);
      expect(identical(light.liquid, LiquidDetail.light), isTrue);
      expect(identical(light.fire, FireDetail.light), isTrue);
    }
  });
}
