/// A sign over every checkpoint, in the player's language.
///
/// The posts were a blue bar across the path that turns green, and a new
/// player asked what the purple post was for. Each one now has a word over
/// it, a `TextNode` turned to the camera about the vertical, and the word is
/// a key of the game's `GameStrings` (`assets/strings.json`) said through
/// `GameLabels`, so a Russian player reads "Контрольная точка" and the sign
/// changes with the app's locale.
///
/// Placed from the level's own checkpoint entities, over the middle of each
/// one's volume. Drawn only: the checkpoint is the trigger it always was.
library;

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart'
    show GameLabels, GameStrings;
import 'package:flutter3d_sim/flutter3d_sim.dart' show Level;

/// Where each of a level's checkpoint signs stands.
List<Vector3> checkpointSignSpots(Level level) => <Vector3>[
  for (final entity in level.entities)
    if (entity.type == 'checkpoint')
      Vector3(
        entity.position.x,
        entity.position.y + 0.5 * _height(entity.properties['size']) + 0.8,
        entity.position.z,
      ),
];

double _height(Object? size) => switch (size) {
  [_, final num y, _] => y.toDouble(),
  _ => 2.0,
};

/// The signs of one level, and the labels that say them.
final class CheckpointSigns {
  CheckpointSigns._(this.nodes, this.labels);

  /// The key every sign says: English as it is, the others through the
  /// table.
  static const String key = 'Checkpoint';

  /// The signs of [level], drawn from [atlas] and said through [strings]
  /// in [locale].
  ///
  /// Through `TextNode.load` and `GameLabels.applyLater`, which an atlas on
  /// the platform's text engine needs and a software one answers at once.
  static Future<CheckpointSigns> build({
    required Level level,
    required TextAtlas atlas,
    required GameStrings strings,
    required Locale locale,
  }) async {
    final words = strings.resolve(key, locale);
    final nodes = <TextNode>[
      for (final spot in checkpointSignSpots(level))
        (await TextNode.load(
          atlas: atlas,
          text: words,
          color: const LinearColor(1.0, 0.96, 0.82),
          size: 0.45,
          verticalAnchor: 0.0,
          mode: BillboardMode.axial,
          name: 'checkpoint sign',
        ))..setPositionFrom(spot),
    ];
    final labels = GameLabels(strings);
    for (final node in nodes) {
      labels.add(node, key);
    }
    await labels.applyLater(locale);
    return CheckpointSigns._(nodes, labels);
  }

  /// The signs, to add to the scene's root.
  final List<TextNode> nodes;

  /// What says them, again when the locale changes.
  final GameLabels labels;

  /// Lets go of every sign's atlas entry.
  void dispose() {
    for (final node in nodes) {
      node
        ..removeFromParent()
        ..dispose();
    }
  }
}
