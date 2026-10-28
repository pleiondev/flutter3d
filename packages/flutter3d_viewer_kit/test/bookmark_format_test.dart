/// The bookmark shelf, the file a viewer saves views in: a key a later
/// version wrote survives a re-save, and a shelf that is not one is
/// refused with a `DocumentFormatException`, never a `TypeError` or an
/// `UnsupportedError`.
///
///     dart test test/bookmark_format_test.dart
///
/// Mutation: drop `unknown:` from `ViewBookmark.fromJson` and the
/// bookmark's `x.later` is gone after the round trip; read the version with
/// `toInt()` again and `1e999` throws an `UnsupportedError`.
library;

import 'dart:convert';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show DocumentFormatException;
import 'package:flutter3d_viewer_kit/flutter3d_viewer_kit.dart';
import 'package:test/test.dart';

Map<String, Object?> _bookmark() => <String, Object?>{
  'name': 'front',
  'orbit': <String, Object?>{
    'target': <double>[0.0, 1.0, 0.0],
    'distance': 5.0,
    'yaw': 0.25,
    'pitch': 0.1,
    'x.roll': 0.3,
  },
  'x.note': 'look at the seam',
};

void main() {
  test('a key a later version wrote survives a re-save, on the shelf, on a '
      'bookmark and in its orbit', () {
    final written = <String, Object?>{
      'version': 1,
      'x.owner': 'design review',
      'bookmarks': <Object?>[_bookmark()],
    };
    final shelf = BookmarkShelf.fromJson(
      jsonDecode(jsonEncode(written)) as Map<String, Object?>,
    );
    final front = shelf.named('front')!;
    expect(front.unknown, <String, Object?>{'x.note': 'look at the seam'});
    expect(front.orbitUnknown, <String, Object?>{'x.roll': 0.3});
    expect(front.renamed('side').unknown, front.unknown);

    final again = shelf.toJson();
    expect(again['x.owner'], 'design review');
    final saved =
        (again['bookmarks']! as List<Object?>).single! as Map<String, Object?>;
    expect(saved['x.note'], 'look at the seam');
    expect((saved['orbit']! as Map<String, Object?>)['x.roll'], 0.3);
  });

  final refused = <String, Map<String, Object?>>{
    'a version past any double': <String, Object?>{'version': 1e999},
    'a version that is not whole': <String, Object?>{'version': 1.5},
    'a newer version': <String, Object?>{'version': 2},
    'bookmarks that are not a list': <String, Object?>{'bookmarks': 'x'},
    'a bookmark that is not an object': <String, Object?>{
      'bookmarks': <Object?>[3],
    },
    'a bookmark with no orbit': <String, Object?>{
      'bookmarks': <Object?>[
        <String, Object?>{'name': 'front'},
      ],
    },
    'a target of two numbers': <String, Object?>{
      'bookmarks': <Object?>[
        <String, Object?>{
          ..._bookmark(),
          'orbit': <String, Object?>{
            'target': <double>[0.0, 1.0],
            'distance': 5.0,
            'yaw': 0.0,
            'pitch': 0.0,
          },
        },
      ],
    },
    'a distance that is a string': <String, Object?>{
      'bookmarks': <Object?>[
        <String, Object?>{
          'name': 'front',
          'orbit': <String, Object?>{
            'target': <double>[0.0, 0.0, 0.0],
            'distance': 'far',
            'yaw': 0.0,
            'pitch': 0.0,
          },
        },
      ],
    },
    'hidden paths that are numbers': <String, Object?>{
      'bookmarks': <Object?>[
        <String, Object?>{
          ..._bookmark(),
          'hidden': <Object?>[1, 2],
        },
      ],
    },
  };
  for (final MapEntry(key: what, value: json) in refused.entries) {
    test('$what is refused as a format error', () {
      expect(
        () => BookmarkShelf.fromJson(json),
        throwsA(isA<DocumentFormatException>()),
      );
    });
  }
}
