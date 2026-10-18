import 'dart:convert';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show Demo, DemoFormatException;

import 'save_file.dart';

/// Where the last run is kept as what the player did.
///
/// The same shape as [SaveFile] and stored the same way — per application, on
/// whatever [Storage] the platform has — but a separate document on purpose,
/// for the reason a save and the settings are separate: a save is where the
/// player got to and is read on the next launch, a demo is how they got there
/// and is read by whoever they send it to. Resuming a launch from a demo would
/// replay the run instead of continuing it.
///
/// **One demo, the last run.** A player who hit something strange has the
/// file that reproduces it as soon as the run ends, without having pressed
/// record beforehand — which is when nobody has. A library of named demos is
/// a different feature, and this file's name is the only thing it would change.
final class DemoFile {
  /// The demo file of [appName], kept in [storage] (the platform's own
  /// when null), saying what it could not read through [onIssue] (printed
  /// when null).
  DemoFile({required this.appName, Storage? storage, IssueSink? onIssue})
    : onIssue = onIssue ?? printIssue,
      storage = storage ?? defaultStorage(appName, onIssue: onIssue);

  /// Which game's demo this is. See [SaveFile.appName].
  final String appName;

  /// Where the document is kept. See [Storage].
  final Storage storage;

  /// Where this says what it could not read.
  final IssueSink onIssue;

  static const String _name = 'demo${Demo.fileExtension}';

  /// The last run as a [DemoRead], or null when no demo is kept.
  ///
  /// A [DemoFound] holds the [Demo]; a demo that is there and does not read
  /// is a [DemoNotRead] saying why, with `newer` set when a later build wrote
  /// it, and the reason is said through [onIssue] as well. [DemoRead.demo] is
  /// the demo or null, for a caller that only plays one or does not.
  ///
  /// **Never throws**, on [SaveFile.read]'s argument: a demo that cannot be
  /// read is a bug report that has to be written in words instead, which is a
  /// smaller loss than a game that will not launch. The reason is kept rather
  /// than swallowed, because "no demo" and "a demo from a newer build" ask the
  /// player to do different things.
  Future<DemoRead?> read() async {
    final text = await storage.read(_name);
    if (text == null) return null;
    final read = parse(text);
    if (read case DemoNotRead(:final reason)) onIssue(Issue('demo: $reason'));
    return read;
  }

  /// What the document [text] holds, as [read] answers it: a [DemoFound], or
  /// a [DemoNotRead] with the reason. Says nothing through [onIssue].
  DemoRead parse(String text) {
    try {
      final json = jsonDecode(text);
      if (json is! Map<String, Object?>) {
        return const DemoNotRead('the document is not an object');
      }
      final newer = switch (json['version']) {
        final num version => version > Demo.formatVersion,
        _ => false,
      };
      try {
        return DemoFound(Demo.fromJson(json));
      } on DemoFormatException catch (error) {
        return DemoNotRead(error.message, newer: newer);
      }
    } on FormatException catch (error) {
      return DemoNotRead('the document is not JSON (${error.message})');
    } catch (error) {
      return DemoNotRead('could not be read ($error)');
    }
  }

  /// Writes the run, and says whether it managed to; a refusal is said
  /// through [onIssue] as well.
  Future<bool> write(Demo demo) async {
    final text = const JsonEncoder.withIndent('  ').convert(demo.toJson());
    try {
      await storage.write(_name, text);
      return true;
    } on StorageException catch (error) {
      onIssue(Issue('demo: could not be written (${error.message})'));
      return false;
    }
  }

  /// Forgets the run.
  Future<void> clear() => storage.remove(_name);
}

/// What [DemoFile.read] made of a demo that is kept.
///
/// **Closed for good**: found or not read, as [SaveRead] is for a save: the
/// two answers to whether a document holds a run, with the reason inside the
/// refusal. It stays sealed, and a `switch` over it may name every case.
sealed class DemoRead {
  const DemoRead();

  /// The demo when one was found, otherwise null: for a caller that only
  /// plays one or does not. A `switch` over the cases also has the reason.
  Demo? get demo;
}

/// The document held a run this build plays.
final class DemoFound extends DemoRead {
  /// A run found as [demo].
  const DemoFound(this.demo);

  /// The run, as [Demo.fromJson] read it.
  @override
  final Demo demo;
}

/// The document is not a run this build can use, and why.
final class DemoNotRead extends DemoRead {
  /// A refusal for [reason]; [newer] when it came from a later build.
  const DemoNotRead(this.reason, {this.newer = false});

  /// A sentence saying what was wrong with the document.
  final String reason;

  /// From a newer build, which can still open it: the player is told to
  /// send it on as it is, not that it is broken.
  final bool newer;

  /// Nothing: the document held no run this build can use.
  @override
  Demo? get demo => null;
}
