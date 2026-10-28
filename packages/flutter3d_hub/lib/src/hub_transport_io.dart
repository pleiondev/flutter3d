import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'hub_refused.dart';
import 'hub_transport.dart';

/// `dart:io`'s transport: one `HttpClient` for the transport's life,
/// redirects followed, the body read as it streams so a file past the
/// limit is dropped before it is all down.
final class PlatformHubTransport extends HubTransport {
  /// The platform's transport, giving up on a host that does not answer in
  /// [connectionTimeout].
  PlatformHubTransport({
    Duration connectionTimeout = const Duration(seconds: 10),
  }) : _client = HttpClient()..connectionTimeout = connectionTimeout;

  final HttpClient _client;

  @override
  Future<HubTransportResponse> load(HubTransportRequest request) async {
    final uri = request.uri;
    final HttpClientResponse response;
    try {
      final asked = await _client.getUrl(uri);
      response = await asked.close();
    } on Object catch (error, stackTrace) {
      if (error is! SocketException &&
          error is! HttpException &&
          error is! TimeoutException &&
          error is! HandshakeException) {
        rethrow;
      }
      Error.throwWithStackTrace(
        HubRefusedException(
          HubRefusal.offline,
          detail: '${uri.authority} did not answer ($error).',
          cause: error,
        ),
        stackTrace,
      );
    }
    final total = response.contentLength < 0 ? null : response.contentLength;
    final limit = request.maxBytes;
    if (limit != null && total != null && total > limit) {
      await response.drain<void>().catchError((Object _) {});
      throw tooLargeRefusal(uri, total, limit);
    }
    final body = BytesBuilder(copy: false);
    try {
      await for (final chunk in response) {
        body.add(chunk);
        if (limit != null && body.length > limit) {
          throw tooLargeRefusal(uri, total, limit);
        }
        request.onProgress?.call(body.length, total);
      }
    } on HubRefusedException {
      rethrow;
    } on Object catch (error, stackTrace) {
      if (error is! SocketException && error is! HttpException) rethrow;
      Error.throwWithStackTrace(
        HubRefusedException(
          HubRefusal.offline,
          detail: 'the connection to ${uri.authority} dropped ($error).',
          cause: error,
        ),
        stackTrace,
      );
    }
    return HubTransportResponse(response.statusCode, body.takeBytes());
  }
}
