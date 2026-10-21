import 'package:flutter/services.dart';

import 'cloud_save_store.dart';

/// A platform service a player is already signed in to.
///
/// **A class a game can make more of**, not an enum: a store this package does
/// not name — Steam Cloud, a console's own — is one more constant and a native
/// side that answers to its [name], with nothing here to change.
final class CloudProvider {
  /// A provider the platform side knows as [name], shown as [title].
  const CloudProvider(this.name, this.title);

  /// What the platform side is told, in the channel's `provider` argument.
  final String name;

  /// As a player knows it.
  final String title;

  /// Google Play Games Services' saved games, on Android.
  static const CloudProvider playGames = CloudProvider(
    'playGames',
    'Play Games',
  );

  /// iCloud, on iOS and macOS.
  static const CloudProvider iCloud = CloudProvider('iCloud', 'iCloud');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<CloudProvider> values = <CloudProvider>[playGames, iCloud];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static CloudProvider? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }
}

/// Saves kept by Play Games or iCloud, through the platform's own side.
///
/// ## The channel
///
/// `dev.flutter3d/cloud_saves`, two methods, each with `provider` (the
/// [CloudProvider]'s name) and `slot`:
///
/// | | |
/// |---|---|
/// | `fetch` | null for no copy, or `{document, version}` |
/// | `put` | also `document` and `replacing` (null to create); `{version}` when written, `{moved: true}` when another device wrote first |
///
/// The versions are the service's own: a Play Games snapshot's revision, an
/// iCloud record's change tag. The Dart side never reads them, it only hands
/// them back, so each platform keeps what its service already compares.
///
/// **A build without the platform side answers, it does not crash.** The
/// method channel throws `MissingPluginException` there, and a game that
/// offered iCloud on a build that cannot reach it should say so on the
/// settings screen rather than in a crash report.
final class PlatformCloudSaves extends CloudSaveStore {
  /// A store kept by [provider], asked over [channel]; by default
  /// `dev.flutter3d/cloud_saves`.
  PlatformCloudSaves(this.provider, {MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('dev.flutter3d/cloud_saves');

  /// The service the saves are kept by, named in every channel call.
  final CloudProvider provider;
  final MethodChannel _channel;

  @override
  String get name => provider.title;

  @override
  Future<CloudFetch> fetch(CloudFetchRequest request) async =>
      switch (await _ask('fetch', <String, Object?>{'slot': request.slot})) {
        _Answer(:final CloudUnavailable failed) => failed,
        _Answer(answer: null) => const CloudEmpty(),
        _Answer(
          answer: {
            'document': final String document,
            'version': final String version,
          },
        ) =>
          CloudDocument(document, version: version),
        _Answer(:final answer) => CloudUnavailable(
          '$name answered a fetch with $answer',
        ),
      };

  @override
  Future<CloudPut> put(CloudPutRequest request) async {
    final slot = request.slot;
    final document = request.document;
    final replacing = request.replacing;
    return switch (await _ask('put', <String, Object?>{
      'slot': slot,
      'document': document,
      'replacing': replacing,
    })) {
      _Answer(:final CloudUnavailable failed) => failed,
      _Answer(answer: {'moved': true}) => const CloudMoved(),
      _Answer(answer: {'version': final String version}) => CloudStored(
        version: version,
      ),
      _Answer(:final answer) => CloudUnavailable(
        '$name answered a write with $answer',
      ),
    };
  }

  /// The platform's answer, or why there was none.
  Future<_Answer> _ask(String method, Map<String, Object?> arguments) async {
    try {
      final answer = await _channel.invokeMethod<Object?>(
        method,
        <String, Object?>{'provider': provider.name, ...arguments},
      );
      return _Answer(answer);
    } on MissingPluginException {
      return _Answer(
        null,
        CloudUnavailable('$name is not available in this build'),
      );
    } on PlatformException catch (error) {
      return _Answer(
        null,
        CloudUnavailable('$name refused: ${error.message ?? error.code}'),
      );
    }
  }
}

/// What the platform answered, or why it could not answer.
final class _Answer {
  const _Answer(this.answer, [this.failed]);

  final Object? answer;
  final CloudUnavailable? failed;
}
