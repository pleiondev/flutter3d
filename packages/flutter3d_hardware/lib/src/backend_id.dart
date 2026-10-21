/// The one name a backend is matched by: [BackendId], which lives in
/// `flutter3d_foundation` since 1.0.0-rc.2 so the plugin manifest and a
/// shader compiler's refusal can name it too. Re-exported here, where a
/// backend author looks for it.
library;

export 'package:flutter3d_foundation/flutter3d_foundation.dart' show BackendId;
