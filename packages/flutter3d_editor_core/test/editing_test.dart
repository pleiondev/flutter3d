/// A document being changed, and the ways that can lose somebody's work.
///
///     dart test test/editing_test.dart
///
/// Everything here runs without a window, which is the whole reason the editor
/// is split this way: what a level editor is *for* is a picture, and what it
/// can get catastrophically wrong is a file.
library;

import 'dart:convert';

import 'package:flutter3d_editor_core/flutter3d_editor_core.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

/// A small document, written the way a generator writes one.
String _document({String? generatedBy, int brushes = 2}) =>
    jsonEncode(<String, Object?>{
      'version': 1,
      'name': 'test',
      'generatedBy': ?generatedBy,
      'materials': <String, Object?>{
        'stone': <String, Object?>{
          'baseColor': <double>[0.5, 0.5, 0.5, 1.0],
        },
      },
      'brushes': <Object?>[
        for (var i = 0; i < brushes; i++)
          <String, Object?>{
            'at': <double>[i * 4.0, 0.0, 0.0],
            'size': <double>[2.0, 2.0, 2.0],
            'material': 'stone',
          },
      ],
    });

Editing _open({String? generatedBy, int brushes = 2}) => Editing.parse(
  _document(generatedBy: generatedBy, brushes: brushes),
  path: '/levels/test.json',
);

void main() {
  group('who owns the document', () {
    test('a generated one is not written back over', () {
      // **The rule the format was already carrying and nothing enforced.**
      // `generatedBy` is written by the Python that produced every level in
      // this repository, and `Level`'s own doc calls it "the question an editor
      // has to ask before it is allowed to save". Editing `crypt.json` by hand
      // and saving it produces a file that looks edited right up until somebody
      // runs `make_crypt.py`, at which point the afternoon is gone and nothing
      // ever said so.
      final editing = _open(generatedBy: 'tool/make_crypt.py');

      expect(editing.generatedBy, 'tool/make_crypt.py');
      expect(editing.canOverwrite, isFalse);
    });

    test('and one nobody generated is', () {
      expect(_open().canOverwrite, isTrue);
      expect(_open().generatedBy, isNull);
    });

    test('and a copy of a generated one takes ownership of itself', () {
      // The other half of the rule. A file saved beside `crypt.json` still
      // saying it was written by `make_crypt.py` invites somebody to run that
      // again — which is the very thing that throws the work away.
      final editing = _open(generatedBy: 'tool/make_crypt.py');

      final copy =
          jsonDecode(editing.write(claiming: 'apps/flutter3d_editor'))
              as Map<String, Object?>;

      expect(copy['generatedBy'], 'apps/flutter3d_editor');
    });
  });

  group('what a write keeps', () {
    test(
      'everything the document said that this editor has never heard of',
      () {
        // Write-through is `Level`'s, not this editor's — but an editor is the
        // one program that will lose a key if it ever stops working, so the
        // guarantee is asserted where the risk is.
        final text = jsonEncode(<String, Object?>{
          'version': 1,
          'name': 'test',
          'somethingNewer': <String, Object?>{'weather': 'rain'},
          'brushes': <Object?>[],
        });

        final back =
            jsonDecode(Editing.parse(text, path: 'x').write())
                as Map<String, Object?>;

        expect(back['somethingNewer'], <String, Object?>{'weather': 'rain'});
      },
    );

    test('and it is indented, because people read these files', () {
      // The generators write them indented and `git diff` compares them line by
      // line. An editor that collapsed one onto a single line would turn a
      // two-line change into a whole-file one.
      expect(_open().write(), contains('\n  '));
      expect(_open().write(), endsWith('\n'));
    });
  });

  group('moving a brush', () {
    test('moves it', () {
      final editing = _open()..select(Piece.brush, 1);

      editing.nudge(Vector3(0.0, 1.0, 0.0));

      expect(editing.brush!.center.y, 1.0);
    });

    test('a drag puts it where it is told, and writing into where it is '
        'moves nothing', () {
      final editing = _open()..select(Piece.brush, 1);
      final id = editing.brush!.id;

      // A place is immutable now: the answer is a copy, as a drag's first
      // frame found when it wrote into it and the brush stayed put.
      editing.where!.setValues(9.0, 9.0, 9.0);
      expect(editing.brush!.center.x, isNot(9.0));

      editing.moveSelectedTo(Vector3(0.3, 1.7, -2.1));

      expect(editing.brush!.id, id);
      expect(editing.brush!.center.x, closeTo(0.3, 1e-6));
      expect(editing.brush!.center.y, closeTo(1.7, 1e-6));
      expect(editing.brush!.center.z, closeTo(-2.1, 1e-6));
    });

    test('and nothing happens with nothing selected', () {
      final editing = _open();
      final where = editing.level.brushes[0].center;

      editing.nudge(Vector3(0.0, 1.0, 0.0));

      expect(editing.level.brushes[0].center, where);
      expect(
        editing.isDirty,
        isFalse,
        reason: 'it recorded an edit that never happened',
      );
    });

    test('and it lands on the grid', () {
      // **An editor without a grid writes documents full of 3.0000001.** Every
      // level here came out of a generator writing rounded numbers, and a brush
      // sitting a millionth of a metre off is a diff nobody can read and a seam
      // a player can see light through.
      final editing = _open()..select(Piece.brush, 0);
      editing.level.brushes[0] = Brush.fromJson(<String, Object?>{
        ...editing.level.brushes[0].toJson(),
        'at': <double>[0.31, 0.0, 0.0],
      });

      editing.nudge(Vector3(0.0, 0.0, 0.0));

      expect(editing.brush!.center.x, 0.25);
    });

    test('and the grid can be turned off for something that needs it', () {
      final editing = _open()..select(Piece.brush, 0);
      editing.grid = 0.0;

      editing.nudge(Vector3(0.31, 0.0, 0.0));

      // Close rather than equal, and the reason is a second argument for the
      // grid: a `Vector3` holds floats, so 0.31 comes back as 0.3100000023 —
      // a document full of numbers off the grid is a document full of that.
      // Quarters survive exactly, because a quarter is exact in binary.
      expect(editing.brush!.center.x, closeTo(0.31, 1e-6));
    });
  });

  group('resizing one', () {
    test('grows and shrinks it about its own centre', () {
      final editing = _open()..select(Piece.brush, 0);
      final where = editing.brush!.center;

      editing.grow(Vector3(2.0, 0.0, 0.0));

      expect(editing.brush!.size.x, 4.0);
      expect(editing.brush!.center, where);
    });

    test('and never past nothing', () {
      // A brush of zero is invisible, unclickable and impossible to get back.
      final editing = _open()..select(Piece.brush, 0);

      editing.grow(Vector3(-100.0, -100.0, -100.0));

      expect(editing.brush!.size.x, Editing.minimumSize);
      expect(editing.brush!.size.y, Editing.minimumSize);
    });
  });

  group('adding one', () {
    test('gives it the material the level is mostly made of', () {
      // A brush naming a material the level does not have draws as grey and
      // reads as a bug, and the validator says so. An editor whose first act is
      // a warning is an editor nobody trusts.
      final editing = _open();

      editing.add(Vector3(10.0, 0.0, 0.0));

      expect(editing.brush!.material, 'stone');
      expect(
        editing.level.materials.containsKey(editing.brush!.material),
        isTrue,
      );
    });

    test('and selects it, because the next thing anybody does is move it', () {
      final editing = _open();

      editing.add(Vector3(10.0, 0.0, 0.0));

      expect(editing.selected, editing.level.brushes.length - 1);
    });

    test('and a duplicate lands beside the original, not inside it', () {
      // Two brushes in the same place are one brush as far as anybody can see,
      // and an editor whose duplicate is invisible appears not to have worked.
      final editing = _open()..select(Piece.brush, 0);
      final from = editing.level.brushes[0];

      editing.duplicate();

      expect(editing.level.brushes.length, 3);
      expect(editing.brush!.center.x, from.center.x + from.size.x);
      expect(editing.brush!.material, from.material);
    });

    test('and a duplicate keeps every field the brush carried', () {
      // Every key a brush writes, set off its default, and one this build
      // does not know (as a later version's field arrives). Mutation:
      // rebuild the copy field by field and the next field added is lost.
      final brush = <String, Object?>{
        'id': 'wall',
        'at': <double>[1.0, 2.0, 3.0],
        'size': <double>[2.0, 1.0, 0.5],
        'material': 'stone',
        'surface': 'moss',
        'solid': true,
        'shadowCasting': 'doubleSided',
        'layer': 3,
        'ramp': '+z',
        'drawOrder': 2,
        'depthLayer': 1,
        'physicalMaterial': 'f3d.granite',
      };
      final editing = Editing.parse(
        jsonEncode(<String, Object?>{
          'version': 1,
          'brushes': <Object?>[brush],
        }),
        path: '/levels/copy.json',
      )..select(Piece.brush, 0);

      editing.duplicate();

      final copy = editing.brush!.toJson();
      expect(copy['id'], isNot('wall'));
      expect(copy['at'], <double>[3.0, 2.0, 3.0]);
      expect(
        <String, Object?>{...copy}
          ..remove('id')
          ..remove('at'),
        <String, Object?>{...brush}
          ..remove('id')
          ..remove('at'),
      );
    });
  });

  group('undo', () {
    test('puts a move back', () {
      final editing = _open()..select(Piece.brush, 0);
      final where = editing.brush!.center;

      editing.nudge(Vector3(4.0, 0.0, 0.0));
      editing.undo();

      expect(editing.brush!.center, where);
    });

    test('and brings back a deleted brush', () {
      // The one an editor is judged on. Delete is the only key that can lose
      // work in a keystroke.
      final editing = _open()..select(Piece.brush, 1);

      editing.remove();
      expect(editing.level.brushes.length, 1);

      editing.undo();

      expect(editing.level.brushes.length, 2);
      expect(editing.level.brushes[1].center.x, 4.0);
    });

    test('and goes back more than one step', () {
      final editing = _open()..select(Piece.brush, 0);

      editing.nudge(Vector3(1.0, 0.0, 0.0));
      editing.nudge(Vector3(1.0, 0.0, 0.0));
      editing.undo();
      editing.undo();

      expect(editing.brush!.center.x, 0.0);
      expect(editing.canUndo, isFalse);
    });

    test('and does nothing at the start rather than throwing', () {
      final editing = _open();
      expect(editing.undo, returnsNormally);
      expect(editing.level.brushes.length, 2);
    });

    test('and drops a selection that undo has removed', () {
      // The reason the selection is an index and not a brush: a reference into
      // a list that has just been replaced is a reference to something that is
      // no longer in the document.
      final editing = _open()..add(Vector3(20.0, 0.0, 0.0));
      expect(editing.selected, 2);

      editing.undo();

      expect(editing.selected, isNull);
      expect(editing.brush, isNull);
    });
  });

  group('redo', () {
    test('puts back what undo took away', () {
      // **There was an undo stack and no redo**, which is half a mechanism —
      // and the cheap half was the one that was missing, because the design
      // here is whole-document snapshots and going forward is the same
      // snapshot read the other way.
      //
      // Mutation: drop the `_redo.add` in `undo`. There is nothing to go
      // forward to and the brush stays where undo left it.
      final editing = _open()..select(Piece.brush, 0);

      editing.nudge(Vector3(4.0, 0.0, 0.0));
      editing.undo();
      expect(editing.brush!.center.x, 0.0);
      expect(editing.canRedo, isTrue);

      editing.redo();

      expect(editing.brush!.center.x, 4.0);
      expect(editing.canRedo, isFalse);
    });

    test('and a new change makes the old future unreachable', () {
      // Otherwise redo puts back a document that never followed from what is
      // on screen.
      //
      // Mutation: drop the `_redo.clear()` in `_remember`. The redo below
      // brings back a nudge the editor has already been taken off.
      final editing = _open()..select(Piece.brush, 0);

      editing.nudge(Vector3(4.0, 0.0, 0.0));
      editing.undo();
      editing.nudge(Vector3(0.0, 1.0, 0.0));

      expect(editing.canRedo, isFalse);
    });

    test('and does nothing at the front rather than throwing', () {
      final editing = _open();
      expect(editing.redo, returnsNormally);
    });
  });

  group('what counts as unsaved', () {
    test('undoing back to the last save is not unsaved work', () {
      // `undo` set `_dirty = true` unconditionally, so undoing back to the
      // state that is on the disk still read "— unsaved" in the bar — and now
      // that closing the window asks, it would have asked a question it
      // already knew the answer to.
      //
      // Mutation: set `_dirty = true` in `_restore`. This fails, and every
      // close of an undone document raises a dialog for nothing.
      final editing = _open()..select(Piece.brush, 0);
      editing.saved();

      editing.nudge(Vector3(4.0, 0.0, 0.0));
      expect(editing.isDirty, isTrue);

      editing.undo();

      expect(editing.isDirty, isFalse);
    });

    test('and redoing past it is unsaved again', () {
      final editing = _open()..select(Piece.brush, 0);
      editing.saved();
      editing.nudge(Vector3(4.0, 0.0, 0.0));
      editing.undo();

      editing.redo();

      expect(editing.isDirty, isTrue);
    });

    test('a change made after undoing past the save is unsaved, even back at '
        'the depth the save was made at', () {
      // Mutation: compare the undo stack's depth with the depth at the save.
      // Save at one step, undo to none, change something else (one step
      // again), undo, redo: the stack is exactly as deep as when the file was
      // written and the document on screen is the change nobody wrote down —
      // and closing the window would drop it without asking.
      final editing = _open()..select(Piece.brush, 0);
      editing.nudge(Vector3(1.0, 0.0, 0.0));
      editing.saved();

      editing.undo();
      editing.nudge(Vector3(0.0, 0.0, 4.0));
      editing.undo();
      expect(editing.isDirty, isTrue);

      editing.redo();

      expect(editing.isDirty, isTrue);
    });
  });

  test('and the document knows it has been changed', () {
    final editing = _open()..select(Piece.brush, 0);
    expect(editing.isDirty, isFalse);

    editing.nudge(Vector3(1.0, 0.0, 0.0));
    expect(editing.isDirty, isTrue);

    editing.saved();
    expect(editing.isDirty, isFalse);
  });

  test('and a level it changed still loads', () {
    // The round trip that matters: whatever the editor wrote has to be
    // something the game can open. A writer that produced a document its own
    // reader rejects would be found out by a player rather than by this.
    final editing = _open()..select(Piece.brush, 0);
    editing
      ..nudge(Vector3(1.0, 0.0, 0.0))
      ..add(Vector3(8.0, 2.0, 0.0));

    final reopened = Level.fromJson(
      jsonDecode(editing.write()) as Map<String, Object?>,
    );

    expect(reopened.brushes.length, 3);
    expect(reopened.brushes[0].center.x, 1.0);
    expect(reopened.materials.keys, contains('stone'));
  });

  group('editing a field', () {
    test('reads every field the document holds, not every field we know', () {
      // From the row rather than from the object: `Brush` and `LevelLight` are
      // immutable value types whose fields are `final`, and both write through
      // a `_source` map — so a document can carry something this build has
      // never heard of, and an editor that read the object would not show it.
      final editing = _open()..select(Piece.brush, 0);

      expect(
        editing.fields.keys,
        containsAll(<String>['at', 'size', 'material']),
      );
      expect(editing.fields['material'], 'stone');
    });

    test('and nothing selected reads nothing', () {
      expect(_open().fields, isEmpty);
    });

    test('sets a field the editor had no other way to touch', () {
      // **The gap this closes.** The editor could move any of the three kinds,
      // resize a brush, brighten a light and turn an entity — and could not
      // touch a brush's material, `solid`, `castsShadow`, `layer` or `ramp`.
      // Those are the one-way platforms and the non-solid decoration the level
      // format documents as its point.
      //
      // Mutation: return false from `setField` without writing. The brush
      // keeps the material it was generated with and the assertion fails.
      final editing = _open()..select(Piece.brush, 0);

      expect(editing.setField('solid', false), isTrue);

      expect(editing.brush!.solid, isFalse);
      expect(
        editing.brush!.material,
        'stone',
        reason: 'it changed the wrong field',
      );
    });

    test('and removes one when handed null', () {
      final editing = _open()..select(Piece.brush, 0);
      editing.setField('castsShadow', false);
      expect(editing.brush!.castsShadow, isFalse);

      editing.setField('castsShadow', null);

      expect(editing.fields.containsKey('castsShadow'), isFalse);
      expect(editing.brush!.castsShadow, isTrue, reason: 'back to the default');
    });

    test('and leaves every other field of the row alone', () {
      // Through the document and back rather than field by field, which is what
      // makes this true without a case per field: everything the row carried is
      // still there, including anything this build does not understand.
      final editing = _open()..select(Piece.brush, 1);
      final before = Map<String, Object?>.of(editing.fields);

      editing.setField('layer', 3);

      for (final key in before.keys) {
        expect(editing.fields[key], before[key], reason: '$key changed');
      }
      expect(editing.fields['layer'], 3);
    });

    test('and a value the format cannot read is refused, not written', () {
      // The tool whose job is producing documents that load must not produce
      // one that does not. Refused *and* rolled back: a half-applied edit would
      // be worse than either.
      //
      // Mutation: drop the `try`/`catch` in `setField`. The throw comes out of
      // a keystroke and takes the editor with it.
      final editing = _open()..select(Piece.brush, 0);

      expect(editing.setField('at', 'not a vector'), isFalse);

      expect(editing.brush!.center.x, 0.0);
      expect(editing.fields['at'], isA<List<Object?>>());
    });

    test('and one edit is one undo', () {
      // `_remember` only after the rebuild succeeded, so a refused edit does
      // not leave an undo step that puts back what is already there.
      final editing = _open()..select(Piece.brush, 0);
      editing.setField('material', 'default');
      expect(editing.canUndo, isTrue);

      editing.setField('at', 'not a vector');
      editing.undo();

      expect(editing.brush!.material, 'stone');
      expect(editing.canUndo, isFalse, reason: 'a refused edit left a step');
    });
  });
}
