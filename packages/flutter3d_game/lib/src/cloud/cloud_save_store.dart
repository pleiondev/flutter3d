/// Somewhere other than this device that a save can be kept.
///
/// ## Answers, not exceptions
///
/// A network that is down, a player signed out of Play Games, an iCloud
/// account with no space: all ordinary, all reached on a launch the player
/// expects to work. So every call answers, and an answer that is not the
/// document says why in a sentence [SaveSync] can show. Nothing here throws
/// for a reason the network gave.
///
/// ## Versions
///
/// Every copy comes back with a version the store chose — an HTTP `ETag`,
/// Play Games' snapshot revision, an iCloud change token — and a write names
/// the version it means to replace. A store that has moved on since answers
/// [CloudMoved] rather than writing, so two devices syncing at once cannot
/// both win and silently lose one of the runs.
library;

/// **Implementable outside this package, as a base class**: a member added in
/// a minor release arrives with a default body, so a store written against
/// 1.0 keeps compiling — `extends CloudSaveStore`, not `implements`.
abstract base class CloudSaveStore {
  /// Lets a subclass be a `const` value; the base holds no state.
  const CloudSaveStore();

  /// The store's name as a player knows it — "Play Games", "iCloud" — for
  /// the sentences a sync answers with.
  String get name;

  /// The copy kept under the request's slot, if there is one.
  Future<CloudFetch> fetch(CloudFetchRequest request);

  /// Keeps the request's document under its slot in place of the copy at
  /// [CloudPutRequest.replacing], or only if there is no copy at all when
  /// that is null.
  Future<CloudPut> put(CloudPutRequest request);
}

/// What [CloudSaveStore.fetch] is handed.
///
/// **One object, so a minor can ask a store more**, as [CloudPutRequest]
/// can, without breaking a store written against 1.0.
final class CloudFetchRequest {
  /// A request for the copy kept under [slot].
  const CloudFetchRequest({required this.slot});

  /// The name the copy is kept under.
  final String slot;
}

/// What [CloudSaveStore.put] is handed.
///
/// **One object, so a minor can hand a store more** — a description for
/// the platform's save list, a cover picture — without breaking a store
/// written against 1.0.
final class CloudPutRequest {
  /// A request to keep [document] under [slot], replacing the copy at
  /// [replacing] or, when that is null, only where there is none.
  const CloudPutRequest({
    required this.slot,
    required this.document,
    this.replacing,
  });

  /// The name the copy is kept under.
  final String slot;

  /// The save, as `SaveFile.encode` writes it.
  final String document;

  /// The version of the copy this replaces; null to write only where there
  /// is no copy yet.
  final String? replacing;
}

/// What [CloudSaveStore.fetch] found.
///
/// **An open set: a minor can add an answer.** Today a fetch finds a copy,
/// none, or a store that could not say, but the platforms behind a store
/// answer more than that: Play Games and iCloud both hand back a conflict,
/// two copies of one slot for the caller to choose between, which a store
/// can only fold into one of these three. So this is `abstract final`
/// rather than sealed: only this package adds a case, a store outside
/// answers with the cases here, and a `switch` over it ends with a named
/// wildcard that says what it was given, as [SaveSync]'s does, so a case it
/// does not know is reported rather than a run silently lost.
abstract final class CloudFetch {
  /// Lets the cases be `const` values.
  const CloudFetch();
}

/// What [CloudSaveStore.put] did.
///
/// **An open set, for the reason [CloudFetch] is.** Kept, overtaken by
/// another device, or not reachable is what a write can say today; a store
/// that writes locally first and uploads later (iCloud's ubiquity
/// container does) has a fourth, accepted and not yet kept, which a minor
/// can add. A `switch` over it ends with a named wildcard.
abstract final class CloudPut {
  /// Lets the cases be `const` values.
  const CloudPut();
}

/// A copy is kept there: its document and the version the store gave it.
final class CloudDocument extends CloudFetch {
  /// A fetched copy, [document] at [version].
  const CloudDocument(this.document, {required this.version});

  /// The save, as `SaveFile.encode` wrote it.
  final String document;

  /// The store's own version of the copy, to name in
  /// [CloudPutRequest.replacing] when writing over it.
  final String version;
}

/// Nothing is kept there yet.
final class CloudEmpty extends CloudFetch {
  /// The answer for a slot with no copy.
  const CloudEmpty();
}

/// The write was kept, and the version the store gave the new copy.
final class CloudStored extends CloudPut {
  /// A kept write, now at [version].
  const CloudStored({required this.version});

  /// The store's version of the copy just written, to name in the next
  /// [CloudPutRequest.replacing].
  final String version;
}

/// Another device wrote since the version a write meant to replace.
final class CloudMoved extends CloudPut {
  /// The answer for a write that was overtaken and not kept.
  const CloudMoved();
}

/// The store could not be reached, or would not do it, and why.
final class CloudUnavailable implements CloudFetch, CloudPut {
  /// An answer that is not the document, with [reason] for the player.
  const CloudUnavailable(this.reason);

  /// Why, in a sentence [SaveSync] can show the player.
  final String reason;
}

/// A [CloudSaveStore] in memory, for a test of what syncs and what is
/// kept: one place, shared by however many devices a test plays.
///
/// **Versions as a real store keeps them.** Each copy gets a new version
/// when it is written, and a write naming a version that is no longer the
/// copy's — or naming none where a copy already is — answers [CloudMoved]
/// and keeps nothing, so two devices racing to sync are caught here as they
/// are by Play Games or an `ETag`. [writeElsewhere] is the other device.
/// [unavailable], when set, answers every call with [CloudUnavailable], as a
/// network that is down does; nothing here throws.
final class MemoryCloudSaves extends CloudSaveStore {
  /// A store called [name], empty.
  MemoryCloudSaves({this.name = 'the test cloud'});

  @override
  final String name;

  /// Why the store cannot be reached; null when it can. Settable.
  String? unavailable;

  final Map<String, CloudDocument> _copies = <String, CloudDocument>{};
  final List<CloudPutRequest> _puts = <CloudPutRequest>[];
  int _versions = 0;

  /// Every write asked of the store, kept or not, oldest first.
  List<CloudPutRequest> get puts => List<CloudPutRequest>.unmodifiable(_puts);

  /// The copy kept under [slot], or null.
  CloudDocument? copyOf(String slot) => _copies[slot];

  /// Writes [document] under [slot] as another device would, moving the
  /// copy's version past whatever this device last saw.
  CloudDocument writeElsewhere(String slot, String document) =>
      _copies[slot] = CloudDocument(document, version: _nextVersion());

  @override
  Future<CloudFetch> fetch(CloudFetchRequest request) async {
    if (unavailable case final String why) return CloudUnavailable(why);
    return _copies[request.slot] ?? const CloudEmpty();
  }

  @override
  Future<CloudPut> put(CloudPutRequest request) async {
    _puts.add(request);
    if (unavailable case final String why) return CloudUnavailable(why);
    final kept = _copies[request.slot];
    if (kept?.version != request.replacing) return const CloudMoved();
    final copy = writeElsewhere(request.slot, request.document);
    return CloudStored(version: copy.version);
  }

  String _nextVersion() => 'v${++_versions}';
}
