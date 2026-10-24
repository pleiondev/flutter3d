import 'dart:typed_data';

/// What one GET answered: the status, the body, and the two validators a
/// cache revalidates with.
final class NetworkReply {
  /// A reply of [status] carrying [bytes].
  const NetworkReply({
    required this.status,
    required this.bytes,
    this.etag,
    this.lastModified,
  });

  /// The HTTP status: 200 for a whole file, 206 for a range, 304 for a
  /// cached copy still good.
  final int status;

  /// The body, empty for a 304.
  final Uint8List bytes;

  /// The `ETag` header, or null.
  final String? etag;

  /// The `Last-Modified` header, or null.
  final String? lastModified;
}
