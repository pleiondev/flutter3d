/// Gameplay captions: a footstep cue shows a caption, through the same
/// spoken table a screen reader hears, and the strip over the game shows
/// the lines a log holds.
///
///     flutter test test/access/gameplay_captions_test.dart
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart';
import 'package:flutter3d_game/flutter3d_game.dart'
    show Caption, CaptionLog, CaptionTable;
import 'package:flutter3d_game_ui/access.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_plugin_api/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' show Vector3;

const SoundDef _footstep = SoundDef(name: 'footstep', asset: 'step.ogg');
const SoundDef _hum = SoundDef(name: 'hum', asset: 'hum.ogg');

final class _Stepped extends BusEvent {
  const _Stepped();

  @override
  String get name => 'test.stepped';
}

final class _Hummed extends BusEvent {
  const _Hummed();

  @override
  String get name => 'test.hummed';
}

/// What the game's cue sheet makes of an event: the sounds it is heard as.
List<Heard> _cues(BusEvent event) => switch (event) {
  _Stepped() => <Heard>[Heard(_footstep, Vector3.zero())],
  _Hummed() => <Heard>[Heard(_hum, Vector3.zero())],
  _ => const <Heard>[],
};

final class _Host extends PluginHost {
  _Host(this.manifest);

  @override
  final PluginManifest manifest;

  @override
  final TestEvents events = TestEvents();

  @override
  PluginApiVersion get apiVersion => PluginApiVersion.current;

  @override
  String? get backend => null;

  /// Where the captions' clock goes: it takes each line down once its hold
  /// is over by the frame's step.
  @override
  final TestLoop loop = TestLoop();

  @override
  R registry<R extends PluginRegistry>() => throw StateError('$R');

  @override
  R? maybeRegistry<R extends PluginRegistry>() => null;
}

void main() {
  final captions = CaptionTable(const <String, String>{
    'footstep': '[Footsteps]',
  });

  test('a footstep cue shows a caption, and is said to a screen reader', () {
    // Mutation: SpokenEvents not writing to its log leaves the strip empty.
    final log = CaptionLog();
    final said = <String>[];
    final plugin = SpokenEvents(
      <Spoken<BusEvent>>[
        Spoken<_Stepped>.sounds(_cues, captions),
        Spoken<_Hummed>.sounds(_cues, captions),
      ],
      announce: said.add,
      captions: log,
    );
    final host = _Host(plugin.manifest);
    plugin.install(host);
    host.events
      ..show(const _Stepped(), step: 12)
      ..show(const _Hummed(), step: 13);
    expect(log.lines, const <Caption>[Caption('[Footsteps]', step: 12)]);
    expect(said, <String>['[Footsteps]']);
  });

  test('captions only: nothing said, every line shown', () {
    final log = CaptionLog();
    final plugin = SpokenEvents(
      <Spoken<BusEvent>>[Spoken<_Stepped>.sounds(_cues, captions)],
      announce: null,
      captions: log,
      speak: false,
      quietSteps: 60,
    );
    final host = _Host(plugin.manifest);
    plugin.install(host);
    host.events
      ..show(const _Stepped(), step: 1)
      ..show(const _Stepped(), step: 30);
    // A repeat inside the quiet steps is not said again, but the caption
    // is held from it.
    expect(log.lines.single.step, 30);
  });

  testWidgets('the strip shows the log\'s lines and follows it', (
    tester,
  ) async {
    final log = CaptionLog();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GameplayCaptions(log: log),
      ),
    );
    expect(find.text('[Footsteps]'), findsNothing);
    log.add('[Footsteps]', step: 3);
    await tester.pump();
    // Mutation: a strip that does not listen keeps showing nothing.
    expect(find.text('[Footsteps]'), findsOneWidget);
    log.stepTo(1000);
    await tester.pump();
    expect(find.text('[Footsteps]'), findsNothing);
  });
}
