import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart'
    show AssetCancel, ResourceLoadCanceledException;
import 'package:web/web.dart' as web;

import 'network_reply.dart';

/// GETs [uri] with [headers] through the browser's `fetch`, reading the body
/// a chunk at a time so [onChunk] hears it arrive, and aborting the request
/// through an `AbortController` when [cancel] is called.
///
/// **The browser's rules apply**: a file on another origin is read only
/// where its server allows it (CORS), and the browser's own HTTP cache sits
/// under the engine's.
Future<NetworkReply> networkFetch(
  Uri uri,
  Map<String, String> headers, {
  required void Function(int received, int? total) onChunk,
  AssetCancel? cancel,
}) async {
  final key = uri.toString();
  cancel?.throwIfCanceled(key);
  final controller = web.AbortController();
  final aborted = cancel?.whenCanceled.then((_) => controller.abort());
  try {
    final response = await web.window
        .fetch(
          key.toJS,
          web.RequestInit(
            method: 'GET',
            headers: headers.jsify()! as JSObject,
            signal: controller.signal,
          ),
        )
        .toDart;
    final total = int.tryParse(response.headers.get('content-length') ?? '');
    final body = BytesBuilder(copy: false);
    final stream = response.body;
    if (stream != null) {
      final reader = stream.getReader() as web.ReadableStreamDefaultReader;
      while (true) {
        final chunk = await reader.read().toDart;
        if (chunk.done) break;
        final value = chunk.value;
        if (value == null) continue;
        body.add((value as JSUint8Array).toDart);
        onChunk(body.length, total);
      }
    }
    return NetworkReply(
      status: response.status,
      bytes: body.takeBytes(),
      etag: response.headers.get('etag'),
      lastModified: response.headers.get('last-modified'),
    );
  } catch (error, stack) {
    if (cancel?.isCanceled ?? false) {
      Error.throwWithStackTrace(ResourceLoadCanceledException(key), stack);
    }
    rethrow;
  } finally {
    unawaited(aborted);
  }
}
