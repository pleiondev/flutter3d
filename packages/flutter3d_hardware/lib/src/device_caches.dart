/// What a backend keeps to reuse between frames, line by line — a
/// [DeviceExtension] that `Renderer.memoryReport` reads into its `caches`
/// category, since 1.0.0-rc.4.
///
/// **Asked, not tracked**, as the report is: a backend answers what its
/// caches hold when [DeviceCaches.lines] is read — the samplers it made per
/// description, the bind groups it assembled, the pipelines and programs it
/// linked, the staging buffers it keeps for the next read — and nothing
/// counts as they come and go. A backend with no cache of its own publishes
/// none, and a caller reads null from `GraphicsDevice.extension`.
library;

import 'package:meta/meta.dart';

import 'device_extension.dart';

/// One cache a backend keeps: what it is, how many objects it holds, and
/// their bytes where the backend knows them.
@immutable
final class DeviceCacheLine {
  /// A line of [count] objects called [label], holding [bytes] when the
  /// backend can say.
  const DeviceCacheLine({required this.label, required this.count, this.bytes});

  /// What the cache is, in words a reader recognises: `samplers`,
  /// `bind groups`, `staging buffers, free`.
  final String label;

  /// How many objects it holds now.
  final int count;

  /// What they take, or null when the backend cannot say, as for a linked
  /// pipeline.
  final int? bytes;

  @override
  String toString() => 'DeviceCacheLine($label, $count, ${bytes ?? '?'} B)';
}

/// What a backend publishes about its caches; see the library comment.
///
/// A wrapper hands it on with the rest of its inner device's extensions, so
/// `device.extension<DeviceCaches>()` answers through a `ValidatingDevice`
/// or a recorder.
final class DeviceCaches extends DeviceExtension {
  /// The caches [read] answers each time [lines] is asked.
  const DeviceCaches(this._read);

  final List<DeviceCacheLine> Function() _read;

  /// What the caches hold now, one line each.
  List<DeviceCacheLine> get lines => _read();

  @override
  String get name => 'hardware.caches';
}
