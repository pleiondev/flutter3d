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
/// not have: there it is a stand-in that refuses every call. The client's
/// own default (`HubCache.device`) picks a directory or memory by itself.
library;

export 'src/hub_cache_io.dart'
    if (dart.library.js_interop) 'src/hub_cache_io_web.dart'
    show DirectoryHubCache;
