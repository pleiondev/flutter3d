/// Where an asynchronous load stands, as a cache and the loaders say it.
library;

/// How far a load has come: waiting for a slot, reading, decoded, on the
/// device and ready, or failed.
///
/// **One set for every loader**, so a loading bar, a viewer's progress and
/// a streaming scheduler read a cache's loads and a model's the same way.
/// A load moves forward through them and ends [uploaded] or [failed]; a
/// loader that has no decode of its own goes from [loading] to [uploaded].
///
/// **A failure says nothing here but that it failed.** Why is said once,
/// through the loader's `IssueSink`, the channel every other non-fatal
/// report goes through, and to whoever awaited the load as the error it
/// throws; a state carrying the error too would be a second channel for
/// the same sentence.
///
/// **Open**, a class with constants rather than an enum, so a state added
/// in a minor release (a load streaming its levels of detail, say) does
/// not break a `switch` written against this one: [name] is what a file or
/// a tool writes, and [byName] reads it back.
final class AssetLoadState {
  const AssetLoadState._(this.name, {this.isSettled = false});

  /// Asked for and waiting for a slot (`ResourceCache.maxConcurrentLoads`).
  static const AssetLoadState queued = AssetLoadState._('queued');

  /// Started: the file is being read, or the caller's load runs.
  static const AssetLoadState loading = AssetLoadState._('loading');

  /// Read and decoded into the engine's own types, not yet on the device.
  static const AssetLoadState decoded = AssetLoadState._('decoded');

  /// Done: the value is ready to use, on the device where it is a device's.
  /// The last state of a load that succeeded.
  static const AssetLoadState uploaded = AssetLoadState._(
    'uploaded',
    isSettled: true,
  );

  /// Will not load. Why went to the loader's `IssueSink` and to whoever
  /// awaited it; a cache forgets the entry, so the next request tries
  /// again.
  static const AssetLoadState failed = AssetLoadState._(
    'failed',
    isSettled: true,
  );

  /// Every state this version names, in the order a load goes through
  /// them. A later version appends; nothing is removed or renamed within a
  /// major.
  static const List<AssetLoadState> values = <AssetLoadState>[
    queued,
    loading,
    decoded,
    uploaded,
    failed,
  ];

  /// The state called [name], or null for a name this version does not
  /// know.
  static AssetLoadState? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name: what a tool or a report writes for this state.
  final String name;

  /// Whether a load in this state has finished, one way or the other.
  final bool isSettled;

  @override
  String toString() => 'AssetLoadState.$name';
}

/// One move of a load: [key] went from [previous] to [state].
///
/// What `ResourceCache.loadStates` streams. Final and growing: a later minor
/// adds a field here with a default.
final class AssetLoadTransition<K> {
  /// [key] moved to [state] from [previous], null for a load just asked
  /// for.
  const AssetLoadTransition({
    required this.key,
    required this.state,
    this.previous,
  });

  /// What is being loaded.
  final K key;

  /// Where the load stands now.
  final AssetLoadState state;

  /// Where it stood before, or null when it was just asked for.
  final AssetLoadState? previous;

  @override
  String toString() =>
      'AssetLoadTransition($key: ${previous?.name ?? '-'} -> ${state.name})';
}
