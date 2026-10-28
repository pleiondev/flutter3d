/// Which keys of a plugin manifest its plugin API version lets a reader
/// give a meaning to. Not exported: `PluginManifest.fromJson` calls it with
/// `PluginManifest.manifestKeysSince`, and the package's tests with a table
/// of their own, since the engine's is empty until a minor adds a key.
library;

import 'version.dart';

/// The keys of [manifest] that [since] says a later plugin API minor gives
/// a meaning to than the manifest's [declared] version, as written in its
/// `apiVersion`: what a reader keeps unread. Empty when [declared] is not a
/// version, which the reader refuses on its own.
Set<String> laterManifestKeys(
  Map<String, Object?> manifest,
  String declared,
  Map<String, PluginApiVersion> since,
) {
  final PluginApiVersion written;
  try {
    written = PluginApiVersion.parse(declared);
  } on FormatException {
    return const <String>{};
  }
  return <String>{
    for (final key in manifest.keys)
      if (since[key] case final PluginApiVersion arrived
          when written.compareTo(arrived) < 0)
        key,
  };
}
