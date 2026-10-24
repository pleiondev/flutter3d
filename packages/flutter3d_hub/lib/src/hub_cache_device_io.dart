import 'dart:io';

import 'hub_cache.dart';
import 'hub_cache_io.dart';

/// The device's cache on a platform with a file system: `flutter3d_hub/`
/// under the system's temporary directory, which on a phone is the
/// application's own.
HubCache deviceHubCache() =>
    DirectoryHubCache('${Directory.systemTemp.path}/flutter3d_hub');
