/// One table of keyboard keys for every host: a Flutter view and a window
/// under `dart run` name a key by the same number.
///
/// Decision F9 of `tasks/1.0-audits/55-without-flutter-inventory.md`.
library;

/// Keyboard keys by one number, whatever host reported them.
///
/// **The numbering is Flutter's `LogicalKeyboardKey.keyId`**, so the
/// `key:<id>` a player's saved bindings hold (`InputSource.key`) keeps its
/// meaning: a binding written under Flutter reads the same in a window, and
/// a Flutter adapter passes `event.logicalKey.keyId` through unchanged. A
/// letter is its lower-case character code and a digit its own (`'w'` is
/// 0x77, `'1'` is 0x31); the keys with no character have the plane Flutter
/// gives them. A window, whose events come in GLFW's numbering, crosses
/// with [fromGlfw] and [toGlfw]; that table is here, beside the constants,
/// so the two numberings are written in one place.
///
/// A key on neither side of the table (a media key, a key of another
/// layout) has no code here: [fromGlfw] answers null and the host drops it.
abstract final class KeyCode {
  /// The key for [character], a letter or a digit, upper or lower case.
  static int of(String character) {
    if (character.length != 1 || !_isLetterOrDigit(character.codeUnitAt(0))) {
      throw ArgumentError.value(
        character,
        'character',
        'is not one letter or digit',
      );
    }
    return character.toLowerCase().codeUnitAt(0);
  }

  static bool _isLetterOrDigit(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x61 && unit <= 0x7a);

  /// The space bar.
  static const int space = 0x20;

  /// The apostrophe, `'`.
  static const int quoteSingle = 0x27;

  /// The comma.
  static const int comma = 0x2c;

  /// The minus, `-`.
  static const int minus = 0x2d;

  /// The full stop.
  static const int period = 0x2e;

  /// The slash, `/`.
  static const int slash = 0x2f;

  /// The semicolon.
  static const int semicolon = 0x3b;

  /// The equals sign.
  static const int equal = 0x3d;

  /// The opening square bracket.
  static const int bracketLeft = 0x5b;

  /// The backslash.
  static const int backslash = 0x5c;

  /// The closing square bracket.
  static const int bracketRight = 0x5d;

  /// The backquote, `` ` ``.
  static const int backquote = 0x60;

  /// Escape.
  static const int escape = 0x0010000001b;

  /// Return.
  static const int enter = 0x0010000000d;

  /// Tab.
  static const int tab = 0x00100000009;

  /// Backspace.
  static const int backspace = 0x00100000008;

  /// Insert.
  static const int insert = 0x00100000407;

  /// Delete, forward.
  static const int delete = 0x0010000007f;

  /// The right arrow.
  static const int arrowRight = 0x00100000303;

  /// The left arrow.
  static const int arrowLeft = 0x00100000302;

  /// The down arrow.
  static const int arrowDown = 0x00100000301;

  /// The up arrow.
  static const int arrowUp = 0x00100000304;

  /// Page up.
  static const int pageUp = 0x00100000308;

  /// Page down.
  static const int pageDown = 0x00100000307;

  /// Home.
  static const int home = 0x00100000306;

  /// End.
  static const int end = 0x00100000305;

  /// Caps lock.
  static const int capsLock = 0x00100000104;

  /// F1.
  static const int f1 = 0x00100000801;

  /// F2.
  static const int f2 = 0x00100000802;

  /// F3.
  static const int f3 = 0x00100000803;

  /// F4.
  static const int f4 = 0x00100000804;

  /// F5.
  static const int f5 = 0x00100000805;

  /// F6.
  static const int f6 = 0x00100000806;

  /// F7.
  static const int f7 = 0x00100000807;

  /// F8.
  static const int f8 = 0x00100000808;

  /// F9.
  static const int f9 = 0x00100000809;

  /// F10.
  static const int f10 = 0x0010000080a;

  /// F11.
  static const int f11 = 0x0010000080b;

  /// F12.
  static const int f12 = 0x0010000080c;

  /// The left shift key.
  static const int shiftLeft = 0x00200000102;

  /// The left control key.
  static const int controlLeft = 0x00200000100;

  /// The left alt (option) key.
  static const int altLeft = 0x00200000104;

  /// The left meta key: command, the Windows key, super.
  static const int metaLeft = 0x00200000106;

  /// The right shift key.
  static const int shiftRight = 0x00200000103;

  /// The right control key.
  static const int controlRight = 0x00200000101;

  /// The right alt (option) key.
  static const int altRight = 0x00200000105;

  /// The right meta key.
  static const int metaRight = 0x00200000107;

  /// The key GLFW numbers [glfwKey] (`GLFW_KEY_*`, US layout), or null when
  /// the table holds no such key: absent rather than an error, a key the
  /// host drops.
  static int? fromGlfw(int glfwKey) {
    if (glfwKey >= 0x30 && glfwKey <= 0x39) return glfwKey;
    if (glfwKey >= 0x41 && glfwKey <= 0x5a) return glfwKey + 0x20;
    return _fromGlfw[glfwKey];
  }

  /// The number GLFW gives [code], or null for a key GLFW has no number
  /// for in this table.
  static int? toGlfw(int code) {
    if (code >= 0x30 && code <= 0x39) return code;
    if (code >= 0x61 && code <= 0x7a) return code - 0x20;
    return _toGlfw[code];
  }

  /// Every key this table names that has no character of its own, by its
  /// name here, for a settings screen that writes a binding out for a
  /// person. A letter's or a digit's name is the character.
  static const Map<String, int> named = <String, int>{
    'space': space,
    'quoteSingle': quoteSingle,
    'comma': comma,
    'minus': minus,
    'period': period,
    'slash': slash,
    'semicolon': semicolon,
    'equal': equal,
    'bracketLeft': bracketLeft,
    'backslash': backslash,
    'bracketRight': bracketRight,
    'backquote': backquote,
    'escape': escape,
    'enter': enter,
    'tab': tab,
    'backspace': backspace,
    'insert': insert,
    'delete': delete,
    'arrowRight': arrowRight,
    'arrowLeft': arrowLeft,
    'arrowDown': arrowDown,
    'arrowUp': arrowUp,
    'pageUp': pageUp,
    'pageDown': pageDown,
    'home': home,
    'end': end,
    'capsLock': capsLock,
    'f1': f1,
    'f2': f2,
    'f3': f3,
    'f4': f4,
    'f5': f5,
    'f6': f6,
    'f7': f7,
    'f8': f8,
    'f9': f9,
    'f10': f10,
    'f11': f11,
    'f12': f12,
    'shiftLeft': shiftLeft,
    'controlLeft': controlLeft,
    'altLeft': altLeft,
    'metaLeft': metaLeft,
    'shiftRight': shiftRight,
    'controlRight': controlRight,
    'altRight': altRight,
    'metaRight': metaRight,
  };

  /// The name a person reads for [code]: the upper-case letter or the
  /// digit, a name of [named], or null for a code this table does not hold.
  static String? nameOf(int code) {
    if ((code >= 0x30 && code <= 0x39) || (code >= 0x61 && code <= 0x7a)) {
      return String.fromCharCode(code).toUpperCase();
    }
    for (final entry in named.entries) {
      if (entry.value == code) return entry.key;
    }
    return null;
  }

  static const Map<int, int> _fromGlfw = <int, int>{
    32: space,
    39: quoteSingle,
    44: comma,
    45: minus,
    46: period,
    47: slash,
    59: semicolon,
    61: equal,
    91: bracketLeft,
    92: backslash,
    93: bracketRight,
    96: backquote,
    256: escape,
    257: enter,
    258: tab,
    259: backspace,
    260: insert,
    261: delete,
    262: arrowRight,
    263: arrowLeft,
    264: arrowDown,
    265: arrowUp,
    266: pageUp,
    267: pageDown,
    268: home,
    269: end,
    280: capsLock,
    290: f1,
    291: f2,
    292: f3,
    293: f4,
    294: f5,
    295: f6,
    296: f7,
    297: f8,
    298: f9,
    299: f10,
    300: f11,
    301: f12,
    340: shiftLeft,
    341: controlLeft,
    342: altLeft,
    343: metaLeft,
    344: shiftRight,
    345: controlRight,
    346: altRight,
    347: metaRight,
  };

  static final Map<int, int> _toGlfw = <int, int>{
    for (final entry in _fromGlfw.entries) entry.value: entry.key,
  };
}
