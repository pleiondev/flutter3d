/// A game's own words in the player's language: string tables keyed in a
/// level and read through Flutter's locale, for the level's text, a
/// cutscene's subtitles and the captions of its sounds.
///
///     flutter test test/l10n/game_strings_test.dart
library;

import 'package:flutter/material.dart';
import 'package:flutter3d_game/flutter3d_game.dart' show CaptionTable, SoundDef;
import 'package:flutter3d_game_ui/flutter3d_game_ui.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show Level;
import 'package:flutter_test/flutter_test.dart';

/// A level whose document carries its own table, under `strings`.
Level _level() => Level.fromJson(const <String, Object?>{
  'version': 5,
  'name': 'gate',
  'strings': <String, Object?>{
    'en': <String, Object?>{
      'sign.welcome': 'Welcome to the gate',
      'caption.footsteps': '[Footsteps]',
    },
    'ru': <String, Object?>{
      'sign.welcome': 'Добро пожаловать к воротам',
      'caption.footsteps': '[Шаги]',
    },
  },
});

Widget _in(Locale locale, GameStrings strings, Widget child) => Localizations(
  locale: locale,
  delegates: const <LocalizationsDelegate<Object>>[
    DefaultWidgetsLocalizations.delegate,
    DefaultMaterialLocalizations.delegate,
  ],
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: GameStringsScope(strings: strings, child: child),
  ),
);

void main() {
  group('a string table', () {
    final strings = GameStrings(const <String, Map<String, String>>{
      'en': <String, String>{'door.locked': 'The door is locked'},
      'pt': <String, String>{'door.locked': 'A porta está trancada'},
      'pt_BR': <String, String>{'door.locked': 'A porta tá trancada'},
    });

    test('reads a key in the language asked, its region first', () {
      expect(
        strings.resolve('door.locked', const Locale('pt', 'BR')),
        'A porta tá trancada',
      );
      expect(
        strings.resolve('door.locked', const Locale('pt', 'PT')),
        'A porta está trancada',
      );
    });

    test('falls back to its own language for one it lacks', () {
      // Mutation: answering the key itself shows `door.locked` to a German
      // player.
      expect(
        strings.resolve('door.locked', const Locale('de')),
        'The door is locked',
      );
    });

    test('a text that is no key is shown as written', () {
      expect(strings.resolve('Hello', const Locale('pt')), 'Hello');
    });

    test('says which keys a language is missing', () {
      final partial = GameStrings(const <String, Map<String, String>>{
        'en': <String, String>{'a': 'A', 'b': 'B'},
        'ru': <String, String>{'a': 'А'},
      });
      expect(partial.missingIn('ru'), <String>['b']);
    });

    test('refuses a table that is not languages of strings', () {
      expect(
        () => GameStrings.fromJson(const <String, Object?>{'en': 'hello'}),
        throwsFormatException,
      );
    });
  });

  group('keyed in a level', () {
    test('a level keeps its table and gives it back', () {
      final strings = GameStrings.inLevel(_level())!;
      expect(strings.languages, <String>{'en', 'ru'});
      // Kept through a write: the level's reader does not know the key and
      // writes it back where it was.
      final again = Level.fromJson(_level().toJson());
      expect(GameStrings.inLevel(again)!.languages, <String>{'en', 'ru'});
      expect(GameStrings.inLevel(Level()), isNull);
    });

    testWidgets('a level in a second locale shows its strings', (tester) async {
      // Mutation: reading the table without the locale shows English.
      final strings = GameStrings.inLevel(_level())!;
      await tester.pumpWidget(
        _in(const Locale('ru'), strings, const GameText('sign.welcome')),
      );
      expect(find.text('Добро пожаловать к воротам'), findsOneWidget);
      await tester.pumpWidget(
        _in(const Locale('en'), strings, const GameText('sign.welcome')),
      );
      expect(find.text('Welcome to the gate'), findsOneWidget);
    });

    testWidgets('a cutscene\'s subtitle is read through the table', (
      tester,
    ) async {
      final strings = GameStrings.inLevel(_level())!;
      await tester.pumpWidget(
        _in(
          const Locale('ru'),
          strings,
          CutsceneOverlay(
            fade: 0.0,
            subtitle: 'sign.welcome',
            skipHint: 'Skip',
            onSkip: () {},
          ),
        ),
      );
      expect(find.text('Добро пожаловать к воротам'), findsOneWidget);
    });

    test('a caption table reads its rows through it', () {
      final strings = GameStrings.inLevel(_level())!;
      final captions = CaptionTable(const <String, String>{
        'footstep': 'caption.footsteps',
      }, translate: strings.translatorFor(const Locale('ru')));
      expect(captions.bySound['footstep'], 'caption.footsteps');
      expect(
        captions.captionOf(const SoundDef(name: 'footstep', asset: 'step.ogg')),
        '[Шаги]',
      );
    });
  });
}
