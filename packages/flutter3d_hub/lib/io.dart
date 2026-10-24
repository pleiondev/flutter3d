/// The hub's cache in a directory of the application's choosing, for a
/// platform with a file system.
///
/// ```dart
/// HubClient.shared = HubClient(
///   cache: DirectoryHubCache('${support.path}/hub'),
/// );
/// ```
///
/// A library of its own because it reaches `dart:io`, which the web does
/// not have; the client's own default (`HubCache.device`) picks a directory
/// or memory by itself.
library;

export 'src/hub_cache_io.dart' show DirectoryHubCache;
