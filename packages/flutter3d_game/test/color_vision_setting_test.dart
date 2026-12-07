/// The player's colour vision: a choice in the settings, and the look a
/// frame is drawn with for it.
///
///     flutter test test/color_vision_setting_test.dart
library;

import 'package:flutter3d_cpu/flutter3d_cpu.dart';
import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

CpuDevice _device() => CpuDevice(
  width: 8,
  height: 8,
  shaders: CpuShaderLibrary(builtinCpuShaders()),
);

void main() {
  test('the setting names a correction, or none', () {
    expect(colorVisionOf(const GameSettings()), isNull);
    final deutan = colorVisionOf(
      const GameSettings().withValue(GameSettingKeys.colorVision, 2),
    )!;
    // Mutation: counting the choices from nought puts Off on protan and
    // every kind one along.
    expect(deutan.deficiency, ColorVisionDeficiency.deutan);
    expect(deutan.corrects, isTrue);
    expect(
      colorVisionOf(
        const GameSettings().withValue(GameSettingKeys.colorVision, 9),
      ),
      isNull,
    );
  });

  test('a saved number reads by its code, never by an order', () {
    // Mutation: read `ColorVisionDeficiency.values[chosen - 1]` again, and a
    // kind added before tritan moves every saved choice after it.
    expect(colorVisionCodes, <int, ColorVisionDeficiency>{
      1: ColorVisionDeficiency.protan,
      2: ColorVisionDeficiency.deutan,
      3: ColorVisionDeficiency.tritan,
    });
    expect(
      colorVisionOf(
        const GameSettings().withValue(GameSettingKeys.colorVision, -1),
      ),
      isNull,
    );
  });

  test('the look carries the table, made once per kind', () {
    final look = ColorVisionLook(_device());
    final config = const GameSettings().withValue(
      GameSettingKeys.colorVision,
      3,
    );
    final first = look.of(config).lut;
    expect(first, isNotNull);
    // Mutation: uploading a table every frame leaks one a frame.
    expect(look.of(config).lut, same(first));
    expect(
      look.of(config.withValue(GameSettingKeys.colorVision, 1)).lut,
      isNot(same(first)),
    );
    expect(
      look.of(config.withValue(GameSettingKeys.colorVision, 0)).lut,
      isNull,
    );
  });

  test('a look with its own table keeps it', () {
    final device = _device();
    final graded = LookSettings(
      lut: const ColorVision.simulate(
        ColorVisionDeficiency.tritan,
      ).upload(device),
    );
    final look = ColorVisionLook(device);
    final config = const GameSettings().withValue(
      GameSettingKeys.colorVision,
      2,
    );
    expect(look.of(config, base: graded).lut, same(graded.lut));
  });

  test('a frame gets both of the player\'s looks in one call', () {
    // Mutation: leave either half out of `applyTo` and a game drawing
    // through it gives a player one of their looks and not the other.
    final look = ColorVisionLook(_device());
    final config = const GameSettings().withValue(
      GameSettingKeys.colorVision,
      1,
    );
    const frame = RenderSettings(
      highContrast: HighContrastSettings(outlineWidth: 3.0),
    );

    final mine = look.applyTo(frame, config, const Accommodations());
    expect(mine.look.lut, isNotNull);
    expect(mine.highContrast.enabled, isFalse);
    expect(
      mine.highContrast.outlineWidth,
      3.0,
      reason: 'the game\'s own width stays',
    );

    final asked = look.applyTo(
      frame,
      const GameSettings(),
      const Accommodations(highContrast: true),
    );
    expect(asked.look.lut, isNull);
    expect(
      asked.highContrast.enabled,
      isTrue,
      reason: 'the system asked, and the player has not said otherwise',
    );
  });
}
