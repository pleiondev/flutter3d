/// The model hub over HTTP: the public tree at the root of models.pleion.dev
/// (`hello.json`, `models/<uuid>/<n>.json`, `blobs/<sha256>.<format>`) and
/// publishing under `/api/v1/hub/`.
///
/// **The public tree is the layout a bucket serves**, so the static mirror is
/// a byte copy of it (`tool/hub_mirror.dart`). It is answered ahead of the
/// pages' middleware: no cookie is set on it, since a response with a
/// `Set-Cookie` is one a CDN will not keep, and every answer carries CORS for
/// the web build.
library;

import 'dart:convert';

import 'package:flutter3d_hub/flutter3d_hub.dart' show HubRefusal;
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import '../http/request.dart';
import 'hub_service.dart';

/// Whether [path] (a request's `url.path`, no leading `/`) is the hub's
/// public tree.
bool isHubPath(String path) =>
    path == 'hello.json' ||
    path.startsWith('models/') ||
    path.startsWith('blobs/');

/// [pages] with the hub's public tree answered by [hub] ahead of it.
Handler withHubTree(Handler pages, Handler hub) =>
    (Request request) =>
        isHubPath(request.url.path) ? hub(request) : pages(request);

/// The headers every public answer carries: anybody's page may read it.
const Map<String, String> hubCors = <String, String>{
  'access-control-allow-origin': '*',
  'access-control-allow-methods': 'GET, HEAD, OPTIONS',
  'access-control-max-age': '86400',
};

/// A fixed-window count of requests per address: [limit] in each [window].
///
/// In memory, because the service is one process and a limit forgotten on a
/// restart costs one window's worth of requests.
final class HubRateLimit {
  /// At most [limit] requests from one address per [window].
  HubRateLimit(this.limit, {this.window = const Duration(minutes: 1)});

  final int limit;
  final Duration window;
  final Map<String, int> _counts = <String, int>{};
  DateTime? _started;

  /// Whether [address] may make one more request at [now]; counts it.
  bool allow(String address, DateTime now) {
    final started = _started;
    if (started == null || now.difference(started) >= window) {
      _counts.clear();
      _started = now;
    }
    final count = (_counts[address] ?? 0) + 1;
    _counts[address] = count;
    return count <= limit;
  }

  /// Seconds until the current window ends, from [now].
  int retryAfter(DateTime now) {
    final started = _started ?? now;
    final left = window - now.difference(started);
    return left.inSeconds < 1 ? 1 : left.inSeconds;
  }
}

Response _respond(HubAnswer answer, {Map<String, String> extra = const {}}) {
  final headers = <String, String>{
    ...hubCors,
    'content-type': answer.contentType,
    'cache-control': answer.cache,
    ...extra,
  };
  if (answer.file case final file?) {
    return Response(
      answer.status,
      body: file.openRead(),
      headers: <String, String>{
        ...headers,
        'content-length': '${file.lengthSync()}',
      },
    );
  }
  return Response(
    answer.status,
    body: jsonEncode(answer.body),
    headers: headers,
  );
}

/// The public tree, limited by [limit] per address.
Handler hubTree(
  HubService service, {
  HubRateLimit? limit,
  DateTime Function() clock = DateTime.now,
}) {
  final rate = limit ?? HubRateLimit(service.settings.requestsPerMinute);
  final router =
      Router(
          notFoundHandler: (Request request) => _respond(
            HubService.refusal(
              404,
              HubRefusal.notFound,
              'no such hub address.',
            ),
          ),
        )
        ..get(
          '/hello.json',
          (Request request) =>
              _respond(service.hello(request.url.queryParameters['protocol'])),
        )
        ..get('/models/<uuid>/<file>', (
          Request request,
          String uuid,
          String file,
        ) async {
          if (!file.endsWith('.json')) {
            return _respond(
              HubService.refusal(404, HubRefusal.notFound, 'no such answer.'),
            );
          }
          return _respond(
            await service.resolve(
              uuid,
              file.substring(0, file.length - '.json'.length),
              request.url.queryParameters['protocol'],
            ),
          );
        })
        ..get(
          '/blobs/<name>',
          (Request request, String name) async =>
              _respond(await service.blob(name)),
        );
  return (Request request) async {
    if (request.method == 'OPTIONS') {
      return Response(204, headers: hubCors);
    }
    final now = clock();
    if (!rate.allow(clientIp(request), now)) {
      return Response(
        429,
        body:
            'Too many requests to the hub from this address; the mirror '
            'serves the same files.',
        headers: <String, String>{
          ...hubCors,
          'content-type': 'text/plain; charset=utf-8',
          'cache-control': 'no-store',
          'retry-after': '${rate.retryAfter(now)}',
        },
      );
    }
    return router.call(request);
  };
}

/// Who a publishing request comes from, or null for nobody the hub knows.
typedef HubCallerOf = Future<HubCaller?> Function(Request request);

/// Publishing and moderation, mounted at `/api/v1/hub/`.
///
/// `POST models?license=…&name=…&author=…[&uuid=…]` with the file as the
/// body publishes; `POST models/<uuid>/<n>/state` with
/// `{"state": "hidden", "note": "…"}` changes where a version stands;
/// `POST models/<uuid>/<n>/report` with `{"reason": …, "details": …}` files a
/// report anybody may make, and `GET reports` lists them for a moderator.
Router hubPublishing(
  HubService service,
  HubCallerOf callerOf, {
  HubRateLimit? reportLimit,
  DateTime Function() clock = DateTime.now,
}) {
  // Reports need no account, so they are the one thing here anybody can
  // write; a few an hour from one address is plenty for a person.
  final reportRate =
      reportLimit ?? HubRateLimit(10, window: const Duration(hours: 1));
  return Router()
  ..post('/models', (Request request) async {
    final caller = await callerOf(request);
    if (caller == null) {
      return json(401, <String, Object?>{
        'error': 'Sign in with a confirmed address to publish to the hub.',
      });
    }
    final limit = service.settings.uploadLimitBytes;
    final bytes = await readBody(request, limit: limit);
    if (bytes == null) {
      return json(413, <String, Object?>{
        'error': 'The file is larger than $limit bytes.',
      });
    }
    final query = request.url.queryParameters;
    return _respond(
      await service.publish(
        HubPublish(
          caller: caller,
          bytes: bytes,
          license: query['license'],
          uuid: query['uuid'],
          name: query['name'],
          author: query['author'],
        ),
      ),
    );
  })
  ..post('/models/<uuid>/<version|[1-9][0-9]{0,8}>/report', (
    Request request,
    String uuid,
    String version,
  ) async {
    final now = clock();
    if (!reportRate.allow(clientIp(request), now)) {
      return json(429, <String, Object?>{
        'error': 'Too many reports from this address; try again later.',
      });
    }
    final body = await readBody(request, limit: 8192);
    final Object? said;
    try {
      said = body == null ? null : jsonDecode(utf8.decode(body));
    } on FormatException {
      return json(400, <String, Object?>{'error': 'The body is not JSON.'});
    }
    if (said is! Map<String, Object?>) {
      return json(400, <String, Object?>{
        'error':
            'Send {"reason": "copyright" | "illegal" | "abuse" | "other", '
            '"details": …, "contact": …}.',
      });
    }
    return _respond(
      await service.report(
        uuid,
        int.parse(version),
        reason: said['reason'] is String ? said['reason']! as String : null,
        details: said['details'] is String ? said['details']! as String : null,
        contact: said['contact'] is String ? said['contact']! as String : null,
      ),
    );
  })
  ..get('/reports', (Request request) async {
    final caller = await callerOf(request);
    if (caller == null) {
      return json(401, <String, Object?>{'error': 'Sign in again.'});
    }
    return _respond(await service.reports(caller));
  })
  ..post('/models/<uuid>/<version|[1-9][0-9]{0,8}>/state', (
    Request request,
    String uuid,
    String version,
  ) async {
    final caller = await callerOf(request);
    if (caller == null) {
      return json(401, <String, Object?>{'error': 'Sign in again.'});
    }
    final body = await readBody(request, limit: 4096);
    final Object? said;
    try {
      said = body == null ? null : jsonDecode(utf8.decode(body));
    } on FormatException {
      return json(400, <String, Object?>{'error': 'The body is not JSON.'});
    }
    if (said is! Map<String, Object?> || said['state'] is! String) {
      return json(400, <String, Object?>{
        'error':
            'Send {"state": "public" | "hidden" | "withdrawn", "note": …}.',
      });
    }
    return _respond(
      await service.changeState(
        caller,
        uuid,
        int.parse(version),
        said['state']! as String,
        note: said['note'] is String ? said['note']! as String : null,
      ),
    );
  });
}
