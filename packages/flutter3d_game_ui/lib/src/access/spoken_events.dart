import 'dart:ui' show FlutterView;

import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter/widgets.dart'
    show BuildContext, Directionality, TextDirection, View, WidgetsBinding;
import 'package:flutter3d_audio_core/flutter3d_audio_core.dart' show Heard;
import 'package:flutter3d_game/flutter3d_game.dart'
    show CaptionLog, CaptionTable;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

/// Where a sentence goes to be read out.
typedef Announce = void Function(String sentence);

/// One row of a [SpokenEvents] table: an event type, and what is said when
/// one arrives.
///
/// [say] answers null for an event of the type that is not worth a sentence
/// — a scratch, a door that was already open — so one row can cover a type
/// and still be choosy about it.
final class Spoken<T extends BusEvent> {
  /// A row for events of type `T`, put into words by [say].
  const Spoken(this.say);

  /// A row that says what an event of type `T` sounds like: the sounds
  /// [heard] makes of it — a cue sheet's `cuesFor` — put into words by
  /// [captions], or nothing when none of them has a caption.
  ///
  /// **Gameplay captions from the sound cues**, so a footstep a hearing
  /// player hears is `[Footsteps]` to one who cannot, with no second table
  /// of events beside the cue sheet.
  Spoken.sounds(Iterable<Heard> Function(T event) heard, CaptionTable captions)
    : say = ((T event) => captions.sentenceFor(heard(event)));

  /// The sentence for one event, or null to say nothing for it.
  final String? Function(T event) say;

  Registration _listen(
    EventRegistry events,
    String label,
    void Function(String? sentence, int step) heard,
  ) => events.onFrame<T>(
    label,
    (Delivered<T> delivered) => heard(say(delivered.event), delivered.step),
  );
}

/// Events spoken to a screen reader: what happened in the game, said aloud
/// through the platform's own reader as it happens.
///
/// **A view plugin on the bus's frame channel.** It reads events after the
/// frame's steps, once each, with a step run again on a rollback reconciled
/// rather than said twice, and it writes nothing back: a sighted player's
/// game is the same frame for frame with it installed. It is not written
/// into a replay.
///
/// **Through Flutter's semantics, not a voice of its own.** A sentence is an
/// announcement on the view ([SemanticsService.sendAnnouncement]), so it is
/// read by whatever the player already uses — VoiceOver, TalkBack, Narrator,
/// Orca — in their voice and at their rate, and goes nowhere when nothing is
/// listening.
///
/// **Rate-limited by step, not by clock.** The same sentence is not said
/// again within [quietSteps] steps of the last time, so a hurt that lands
/// every step of a fire is one sentence, not sixty a second. A different
/// sentence is said at once. Steps rather than seconds, so the limit is the
/// same on a replay and needs no clock.
///
/// **On screen as well, with [captions].** Every sentence is also a line of
/// that `CaptionLog`, which `GameplayCaptions` draws over the game: a
/// repeat inside the quiet steps is not said again but holds its line up
/// longer. The plugin keeps the log's clock as well, stepping it to
/// each frame's step, so a line goes when its hold is over. With [speak] false the table only captions, for a player who
/// reads rather than listens.
///
/// ```dart
/// final loop = EngineLoop(
///   input: input,
///   plugins: <Flutter3dPlugin>[
///     genre,
///     SpokenEvents(<Spoken<BusEvent>>[
///       Spoken<PlayerDied>((_) => 'You died.'),
///       Spoken<SecretFound>((_) => 'You found a secret.'),
///     ]),
///   ],
/// );
/// ```
final class SpokenEvents extends Flutter3dPlugin {
  /// A plugin that speaks the rows of [table] through [announce], the
  /// application's implicit view when not given, keeping a repeated sentence
  /// quiet for [quietSteps] steps, and shows each in [captions] when given;
  /// with [speak] false it only shows them. [table] is copied.
  SpokenEvents(
    List<Spoken<BusEvent>> table, {
    Announce? announce,
    this.quietSteps = 60,
    this.id = 'flutter3d_game_ui.spoken_events',
    this.captions,
    this.speak = true,
  }) : table = List<Spoken<BusEvent>>.unmodifiable(table),
       _announce = announce ?? announceToImplicitView();

  /// The rows, in the order their subscriptions are made.
  final List<Spoken<BusEvent>> table;

  /// How many steps the same sentence stays unsaid after it is said.
  final int quietSteps;

  /// The plugin's id: the default, or another for a second table in one
  /// engine.
  final String id;

  /// Where each sentence is shown as a caption, or null to show none.
  final CaptionLog? captions;

  /// Whether sentences are said to the screen reader; false only captions.
  final bool speak;

  final Announce _announce;

  final Map<String, int> _lastSaid = <String, int>{};

  @override
  PluginManifest get manifest => PluginManifest(
    id: id,
    apiVersion: const PluginApiVersion(1, 0),
    touches: PluginTouches.view,
    description: 'What happens in the game, said to a screen reader.',
  );

  Registration? _clock;

  @override
  void install(PluginHost host) {
    for (var i = 0; i < table.length; i++) {
      table[i]._listen(host.events, '$id.$i', _heard);
    }
    // The captions' clock, since 1.0.0-rc.3: a line goes once its hold is
    // over by the frame's step, with no call from the game, and a rewind
    // drops the lines said after the step it went back to.
    final log = captions;
    if (log != null) {
      _clock = host.loop.addSystem(
        '$id.captions',
        LoopPhase.animate,
        (LoopContext frame) => log.stepTo(frame.step),
      );
    }
  }

  @override
  void uninstall(PluginHost host) {
    _clock?.cancel();
    _clock = null;
    _lastSaid.clear();
  }

  void _heard(String? sentence, int step) {
    if (sentence == null || sentence.isEmpty) return;
    captions?.add(sentence, step: step);
    if (!speak) return;
    final last = _lastSaid[sentence];
    if (last != null && step >= last && step - last < quietSteps) return;
    _lastSaid[sentence] = step;
    _announce(sentence);
  }
}

/// An [Announce] that speaks on [view], as a polite announcement in
/// [direction] — the platform's own when not given, see
/// [platformTextDirection].
Announce announceTo(FlutterView view, {TextDirection? direction}) =>
    (String sentence) => SemanticsService.sendAnnouncement(
      view,
      sentence,
      direction ?? platformTextDirection(),
    );

/// An [Announce] that speaks on the view [context] is in, in the direction
/// its text runs there — the ambient [Directionality], which is the one the
/// app already lays its words out in.
///
/// Read once, when this is called: the announcement itself happens later,
/// outside any build, where there is no context to ask.
Announce announceIn(BuildContext context) => announceTo(
  View.of(context),
  direction: Directionality.maybeOf(context) ?? platformTextDirection(),
);

/// An [Announce] that speaks on the application's implicit view, looked up
/// each time; with none (a multi-view embedding) it says nothing. The
/// default of [SpokenEvents], for a game with one window.
///
/// [direction] is the platform's own by default, read at each announcement
/// — see [platformTextDirection] — rather than left to right: a sentence in
/// Arabic or Hebrew read as left to right is read in the wrong order. A game
/// that lays its text out in another direction than the platform's builds
/// its [Announce] with [announceIn] instead.
Announce announceToImplicitView({TextDirection? direction}) =>
    (String sentence) {
      final view = WidgetsBinding.instance.platformDispatcher.implicitView;
      if (view != null) {
        SemanticsService.sendAnnouncement(
          view,
          sentence,
          direction ?? platformTextDirection(),
        );
      }
    };

/// The direction text runs in the platform's own language: right to left
/// for the scripts written that way, left to right for everything else.
TextDirection platformTextDirection() =>
    _rightToLeft.contains(
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    )
    ? TextDirection.rtl
    : TextDirection.ltr;

/// The languages whose script runs right to left.
const Set<String> _rightToLeft = <String>{
  'ar',
  'dv',
  'fa',
  'he',
  'iw',
  'ku',
  'ps',
  'sd',
  'ug',
  'ur',
  'yi',
};
