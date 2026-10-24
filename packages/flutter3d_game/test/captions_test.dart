/// Captions for what a game sounds like: a table from a sound's name to the
/// words for it, and the log of the lines on screen, held by step.
///
///     flutter test test/captions_test.dart
library;

import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter_test/flutter_test.dart';

const SoundDef _step = SoundDef(name: 'footstep', asset: 'step.ogg');
const SoundDef _door = SoundDef(name: 'door', asset: 'door.ogg');
const SoundDef _wind = SoundDef(name: 'wind', asset: 'wind.ogg');

void main() {
  group('a caption table', () {
    final table = CaptionTable(const <String, String>{
      'footstep': '[Footsteps]',
      'door': '[A door creaks]',
    });

    test('names the sounds it has words for, and not the others', () {
      expect(table.captionOf(_step), '[Footsteps]');
      expect(table.captionOf(_wind), isNull);
    });

    test('puts what was heard into one line, each caption once', () {
      // Mutation: one line per sound — three footsteps in a step are three
      // captions that say the same thing.
      final heard = <Heard>[
        Heard(_step, Vector3.zero()),
        Heard(_wind, Vector3.zero()),
        Heard(_step, Vector3(1, 0, 0)),
        Heard(_door, Vector3.zero()),
      ];
      expect(table.sentenceFor(heard), '[Footsteps] [A door creaks]');
      expect(table.sentenceFor(<Heard>[Heard(_wind, Vector3.zero())]), isNull);
    });

    test('a translation reads its words through a lookup', () {
      final keyed = CaptionTable(const <String, String>{
        'footstep': 'caption.footsteps',
      }, translate: (key) => key == 'caption.footsteps' ? '[Шаги]' : key);
      expect(keyed.captionOf(_step), '[Шаги]');
    });
  });

  group('a caption log', () {
    test('shows a line for its hold, then drops it', () {
      final log = CaptionLog(holdSteps: 120);
      var told = 0;
      log.addListener(() => told++);
      log.add('[Footsteps]', step: 10);
      expect(log.lines.map((c) => c.text), <String>['[Footsteps]']);
      expect(told, 1);
      log.advance(129);
      expect(log.lines, hasLength(1));
      // Mutation: never expire — the first footstep of a level stays up
      // for the whole run.
      log.advance(130);
      expect(log.lines, isEmpty);
      expect(told, 2);
    });

    test('the same line again is held longer, not shown twice', () {
      final log = CaptionLog(holdSteps: 60)
        ..add('[Footsteps]', step: 10)
        ..add('[Footsteps]', step: 50);
      expect(log.lines, hasLength(1));
      log.advance(100);
      expect(log.lines, hasLength(1), reason: 'held from step 50');
    });

    test('keeps the newest lines when there are more than it shows', () {
      final log = CaptionLog(maxLines: 2)
        ..add('one', step: 1)
        ..add('two', step: 2)
        ..add('three', step: 3);
      expect(log.lines.map((c) => c.text), <String>['two', 'three']);
    });

    test('a run scrubbed back clears what was ahead of it', () {
      final log = CaptionLog()..add('[Footsteps]', step: 500);
      log.advance(20);
      expect(log.lines, isEmpty);
    });
  });
}
