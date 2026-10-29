/// Labels in the scene said in the player's language, and again when it
/// changes.
///
///     flutter test test/l10n/game_labels_test.dart
library;

import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:flutter3d_core/flutter3d_core.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_game_ui/theme.dart';
import 'package:flutter_test/flutter_test.dart';

/// A rasteriser that draws every run as one block, answering at once.
final class _Blocks extends TextRasterizer {
  @override
  RasterizedText rasterize(TextRasterRequest request) {
    final width = 4 * request.text.length + 1;
    return RasterizedText(
      width: width,
      height: 8,
      coverage: Uint8List(width * 8)..fillRange(0, width * 8, 255),
      baseline: 6.0,
    );
  }
}

/// [_Blocks], a turn later.
final class _Later extends TextRasterizer {
  @override
  Future<RasterizedText> rasterize(TextRasterRequest request) =>
      Future<RasterizedText>(() => _Blocks().rasterize(request));
}

final GameStrings _strings = GameStrings(<String, Map<String, String>>{
  'en': <String, String>{'sign.welcome': 'Welcome'},
  'ru': <String, String>{'sign.welcome': 'Добро пожаловать'},
});

TextAtlas _atlas(TextRasterizer rasterizer) => TextAtlas(
  device: CpuDevice(
    width: 4,
    height: 4,
    shaders: CpuShaderLibrary(builtinCpuShaders()),
  ),
  rasterizer: rasterizer,
);

void main() {
  test('a label says its key in the locale applied, and again on a change', () {
    // Mutation: skip the loop in `apply`, and the sign keeps its key.
    final atlas = _atlas(_Blocks());
    final sign = TextNode(atlas: atlas, text: 'sign.welcome');
    final plain = TextNode(atlas: atlas, text: 'Exit');
    final labels = GameLabels(_strings)
      ..add(sign, 'sign.welcome')
      ..add(plain, 'Exit');
    expect(sign.text, 'sign.welcome', reason: 'nothing applied yet');

    labels.apply(const Locale('en'));
    expect(sign.text, 'Welcome');
    expect(plain.text, 'Exit', reason: 'text no row has stays as written');

    labels.apply(const Locale('ru', 'RU'));
    expect(sign.text, 'Добро пожаловать');

    // One added later is said at once; one let go keeps its words.
    final late = TextNode(atlas: atlas, text: '');
    labels
      ..add(late, 'sign.welcome')
      ..remove(sign);
    expect(late.text, 'Добро пожаловать');
    labels.apply(const Locale('en'));
    expect(sign.text, 'Добро пожаловать');
    expect(late.text, 'Welcome');

    // A level's words laid over the game's are said at once.
    labels.strings = _strings.merged(
      GameStrings(<String, Map<String, String>>{
        'en': <String, String>{'sign.welcome': 'Hello'},
      }),
    );
    expect(late.text, 'Hello');
  });

  test('an atlas that answers later is said once its runs are drawn', () async {
    final atlas = _atlas(_Later());
    final sign = await TextNode.load(atlas: atlas, text: 'sign.welcome');
    final labels = GameLabels(_strings)..add(sign, 'sign.welcome');
    await labels.applyLater(const Locale('ru'));
    expect(sign.text, 'Добро пожаловать');
    expect(labels.locale, const Locale('ru'));
  });

  test(
    'a label added after applyLater is said through the late atlas too',
    () async {
      // The atlas answers later, so a label's text cannot be set at once: the
      // atlas refuses a run it has not drawn. Mutation: set the text at once
      // in `add` again, and the second sign throws a StateError there, as
      // the dungeon's door signs did once the language was applied.
      final atlas = _atlas(_Later());
      final labels = GameLabels(_strings);
      await labels.applyLater(const Locale('ru'));
      final door = await TextNode.load(atlas: atlas, text: '');
      labels.add(door, 'sign.welcome');
      await pumpEventQueue();
      expect(door.text, 'Добро пожаловать');

      // And a level's words laid over the game's are re-read the same way.
      labels.strings = _strings.merged(
        GameStrings(<String, Map<String, String>>{
          'ru': <String, String>{'sign.welcome': 'Привет'},
        }),
      );
      await pumpEventQueue();
      expect(door.text, 'Привет');
    },
  );
}
