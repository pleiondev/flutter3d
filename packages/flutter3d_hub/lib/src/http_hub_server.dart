import 'dart:convert';

import 'hub_protocol.dart';
import 'hub_reference.dart';
import 'hub_refused.dart';
import 'hub_transport.dart';

/// The hub's protocol over HTTP, against a server or a mirror at [base].
///
/// **One layout for both, plain files a bucket can serve:**
///
/// ```text
/// GET <base>/hello.json?protocol=1.0
/// GET <base>/models/<uuid>/<n>.json?protocol=1.0
/// GET <the answer's url, relative to the answer's own address>
/// ```
///
/// The query carries the protocol the client speaks (a static host ignores
/// it, a server reads it), and every answer names the server's. A `resolve`
/// answer's `url` may be relative, so a mirror is a copy of the server's
/// files with no address in them rewritten. An answer with a JSON body
/// holding `reason` is a refusal, whatever its status, except a 429, which
/// like a 5xx is a server that did not answer this time; a 404 without one is
/// `HubRefusal.notFound` (a static mirror has no refusal to send); a 5xx,
/// or nothing at all, is `HubRefusal.offline`, which is what makes the
/// client try the next mirror.
final class HttpHubServer extends HubServer {
  /// The server at [base], reached through [transport].
  HttpHubServer(Uri base, {HubTransport? transport})
    : base = base.path.endsWith('/')
          ? base
          : base.replace(path: '${base.path}/'),
      transport = transport ?? HubTransport.platform();

  /// The server's address, ending in `/`.
  final Uri base;

  /// How it is reached.
  final HubTransport transport;

  /// Where [request]'s `hello` is asked.
  Uri helloUri(HubHelloRequest request) => base
      .resolve('hello.json')
      .replace(
        queryParameters: <String, String>{'protocol': '${request.protocol}'},
      );

  /// Where [request]'s `resolve` is asked.
  Uri resolveUri(HubResolveRequest request) => base
      .resolve(
        'models/${request.reference.uuid}/${request.reference.version}.json',
      )
      .replace(
        queryParameters: <String, String>{'protocol': '${request.protocol}'},
      );

  @override
  Future<HubHello> hello(HubHelloRequest request) async =>
      HubHello.fromJson(await _json(helloUri(request), request: null));

  @override
  Future<HubModel> resolve(HubResolveRequest request) async {
    final at = resolveUri(request);
    final model = HubModel.fromJson(await _json(at, request: request));
    // Relative to the answer's own address, so a mirror's copy of an answer
    // points at the mirror's copy of the file.
    final url = at.resolveUri(model.url);
    return url == model.url
        ? model
        : HubModel(
            protocol: model.protocol,
            reference: model.reference,
            sha256: model.sha256,
            bytes: model.bytes,
            format: model.format,
            url: url,
            license: model.license,
            author: model.author,
            name: model.name,
          );
  }

  Future<Map<String, Object?>> _json(
    Uri uri, {
    required HubResolveRequest? request,
  }) async {
    final response = await transport.load(HubTransportRequest(uri));
    final reference = request?.reference;
    if (response.status == 429) throw rateLimitedRefusal(uri, reference);
    Object? json;
    try {
      json = jsonDecode(utf8.decode(response.body));
    } on FormatException {
      json = null;
    }
    if (json is Map<String, Object?> && json.containsKey('reason')) {
      throw hubRefusalFromJson(json, reference: reference);
    }
    if (response.status >= 500) {
      throw HubRefusedException(
        HubRefusal.offline,
        reference: reference,
        detail: '${uri.authority} answered ${response.status}.',
      );
    }
    if (response.status == 404 || response.status == 410) {
      throw HubRefusedException(
        HubRefusal.notFound,
        reference: reference,
        detail: '${uri.authority} has nothing at ${uri.path}.',
      );
    }
    if (!response.isOk || json is! Map<String, Object?>) {
      throw HubRefusedException(
        HubRefusal.protocol,
        reference: reference,
        detail:
            '${uri.authority} answered ${response.status} with '
            '${json is Map ? 'an object' : 'no JSON object'} at ${uri.path}.',
      );
    }
    return json;
  }
}

/// The refusal for a 429 from [uri]: `HubRefusal.offline`, so the client
/// asks the next mirror rather than taking a busy server's limit as the
/// answer about the model.
HubRefusedException rateLimitedRefusal(Uri uri, HubReference? reference) =>
    HubRefusedException(
      HubRefusal.offline,
      reference: reference,
      detail: '${uri.authority} answered 429: too many requests from here.',
    );
