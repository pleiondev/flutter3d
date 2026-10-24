import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart'
    show AssetCancel, ResourceLoadCanceledException;

import 'network_reply.dart';

/// GETs [uri] with [headers] through a `dart:io` client of its own, telling
/// [onChunk] the bytes so far and the length where the server says it, and
/// aborting the request when [cancel] is called.
///
/// **A client per request**, closed when it answers: the source that calls
/// this is sent to the isolate that decodes, and a client held in it would
/// not cross.
Future<NetworkReply> networkFetch(
  Uri uri,
  Map<String, String> headers, {
  required void Function(int received, int? total) onChunk,
  AssetCancel? cancel,
}) async {
  final client = HttpClient();
  HttpClientRequest? request;
  final aborted = cancel?.whenCanceled.then((_) {
    request?.abort(ResourceLoadCanceledException(uri.toString()));
    client.close(force: true);
  });
  try {
    cancel?.throwIfCanceled(uri.toString());
    final opened = request = await client.getUrl(uri);
    headers.forEach(opened.headers.set);
    final response = await opened.close();
    final total = response.contentLength >= 0 ? response.contentLength : null;
    final body = BytesBuilder(copy: false);
    await for (final chunk in response) {
      body.add(chunk);
      onChunk(body.length, total);
    }
    return NetworkReply(
      status: response.statusCode,
      bytes: body.takeBytes(),
      etag: response.headers.value(HttpHeaders.etagHeader),
      lastModified: response.headers.value(HttpHeaders.lastModifiedHeader),
    );
  } catch (error) {
    // An abort surfaces as whatever the socket threw when it closed.
    cancel?.throwIfCanceled(uri.toString());
    rethrow;
  } finally {
    unawaited(aborted);
    client.close(force: true);
  }
}
