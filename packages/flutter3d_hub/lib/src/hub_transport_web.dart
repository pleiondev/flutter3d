import 'dart:js_interop';

import 'hub_refused.dart';
import 'hub_transport.dart';

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url);

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external _Headers get headers;
  external JSPromise<JSArrayBuffer> arrayBuffer();
}

extension type _Headers._(JSObject _) implements JSObject {
  external JSString? get(JSString name);
}

/// The browser's transport: `fetch`, which follows redirects and keeps the
/// browser's own cache (the hub serves its files `immutable`). A request
/// that never got an answer (no network, a refused CORS check) rejects,
/// and is refused as `HubRefusal.offline`.
final class PlatformHubTransport extends HubTransport {
  /// The platform's transport.
  PlatformHubTransport();

  @override
  Future<HubTransportResponse> load(HubTransportRequest request) async {
    final uri = request.uri;
    final _Response response;
    try {
      response = await _fetch(uri.toString().toJS).toDart;
    } on Object catch (error, stackTrace) {
      Error.throwWithStackTrace(
        HubRefusedException(
          HubRefusal.offline,
          detail: '${uri.authority} did not answer ($error).',
          cause: error,
        ),
        stackTrace,
      );
    }
    final length = response.headers.get('content-length'.toJS)?.toDart;
    final total = length == null ? null : int.tryParse(length);
    final limit = request.maxBytes;
    if (limit != null && total != null && total > limit) {
      throw tooLargeRefusal(uri, total, limit);
    }
    final body = (await response.arrayBuffer().toDart).toDart.asUint8List();
    if (limit != null && body.length > limit) {
      throw tooLargeRefusal(uri, body.length, limit);
    }
    request.onProgress?.call(body.length, total ?? body.length);
    return HubTransportResponse(response.status, body);
  }
}
