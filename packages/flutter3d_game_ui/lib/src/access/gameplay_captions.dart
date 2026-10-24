import 'package:flutter/widgets.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show CaptionLog;

import '../theme/game_ui_theme.dart';

/// The captions a [CaptionLog] holds, as a strip over the game: a line each,
/// oldest at the top, on the theme's panel.
///
/// **Only draws what the log says**, and builds again when the log
/// changes: what goes into it is `SpokenEvents`'s, with its `captions:`,
/// and how long a line stays is the log's, by step. With no line it draws
/// nothing, so it can sit in a game's tree for the whole run.
///
/// The lines are a live region to a screen reader: a player who has one
/// hears them through `SpokenEvents` already, so they are not read twice.
final class GameplayCaptions extends StatelessWidget {
  /// A strip of [log]'s lines, [fontSize] points, aligned by [alignment] in
  /// the space it is given.
  const GameplayCaptions({
    super.key,
    required this.log,
    this.fontSize = 16.0,
    this.alignment = Alignment.bottomCenter,
  });

  /// Where the lines come from.
  final CaptionLog log;

  /// The lines' font size, in logical pixels before the player's text
  /// scale.
  final double fontSize;

  /// Where the strip sits in the space it is given.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: log,
    builder: (BuildContext context, Widget? _) {
      final lines = log.lines;
      if (lines.isEmpty) return const SizedBox.shrink();
      final theme = GameUiTheme.of(context);
      return Align(
        alignment: alignment,
        child: ExcludeSemantics(
          child: Container(
            margin: const EdgeInsets.all(12),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: theme.panel,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final line in lines)
                  Text(
                    line.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.text, fontSize: fontSize),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
