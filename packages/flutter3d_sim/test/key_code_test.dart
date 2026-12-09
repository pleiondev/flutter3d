import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';

void main() {
  test('a letter or a digit is its lower-case character code', () {
    expect(KeyCode.of('W'), 0x77);
    expect(KeyCode.of('w'), 0x77);
    expect(KeyCode.of('1'), 0x31);
    expect(() => KeyCode.of('ww'), throwsArgumentError);
    expect(() => KeyCode.of('!'), throwsArgumentError);
  });

  test('the keys with no character have the numbers Flutter gives them', () {
    // LogicalKeyboardKey.keyId, written out: the bindings saved under Flutter
    // must read the same in a window.
    expect(KeyCode.space, 0x20);
    expect(KeyCode.escape, 0x0010000001b);
    expect(KeyCode.enter, 0x0010000000d);
    expect(KeyCode.arrowUp, 0x00100000304);
    expect(KeyCode.shiftLeft, 0x00200000102);
    expect(KeyCode.f12, 0x0010000080c);
  });

  test('GLFW numbers cross both ways for every key of the table', () {
    expect(KeyCode.fromGlfw(87), KeyCode.of('W'));
    expect(KeyCode.fromGlfw(50), KeyCode.of('2'));
    expect(KeyCode.fromGlfw(256), KeyCode.escape);
    expect(KeyCode.fromGlfw(265), KeyCode.arrowUp);
    expect(KeyCode.fromGlfw(340), KeyCode.shiftLeft);
    expect(KeyCode.fromGlfw(-1), isNull, reason: 'GLFW_KEY_UNKNOWN');
    for (final code in <int>[
      ...KeyCode.named.values,
      for (var unit = 0x30; unit <= 0x39; unit++) unit,
      for (var unit = 0x61; unit <= 0x7a; unit++) unit,
    ]) {
      final glfw = KeyCode.toGlfw(code);
      expect(glfw, isNotNull, reason: '$code');
      expect(KeyCode.fromGlfw(glfw!), code, reason: '$code');
    }
  });

  test('every key has a name a person reads', () {
    expect(KeyCode.nameOf(KeyCode.of('q')), 'Q');
    expect(KeyCode.nameOf(KeyCode.arrowLeft), 'arrowLeft');
    expect(KeyCode.nameOf(0x0010000ffff), isNull);
    expect(KeyCode.named.values.toSet(), hasLength(KeyCode.named.length));
  });
}
