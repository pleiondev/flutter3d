import 'hub_cache.dart';

/// The device's cache where there is no file system: memory.
HubCache deviceHubCache() => MemoryHubCache();
