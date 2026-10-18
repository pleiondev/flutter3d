import 'dart:collection';
import 'dart:convert';

import 'package:flutter3d_sim/flutter3d_sim.dart';

/// A [RunTransport] that keeps every request `RunService` makes and answers
/// each with the reply the test queued for it.
///
/// **A transport, not a server.** It answers what it is told to, in order,
/// and checks nothing about the request; what a test reads is what was
/// sent ([requests], [bodies]) and what `RunService` made of the reply.
/// A reply not queued is a 404 with a JSON `message`, the way a server
/// answers a route it does not serve, so a forgotten [reply] fails as a
/// refusal that names the route.
///
/// It sends as a transport sends: asynchronously, and by throwing when the
/// server cannot be reached ([unreachable]), which `RunService` turns into a
/// refusal rather than an exception.
///
/// Hand it in by its call: `RunService(base: base, transport: wire.call)`.
///
/// ```dart
/// final wire = RecordingRunTransport()
///   ..reply(201, {'code': 'K3', 'address': 'ab', 'status': 'published'});
/// final service = RunService(base: base, transport: wire.call);
/// await service.share(bundle);
/// expect(wire.requests.single.method, 'POST');
/// ```
final class RecordingRunTransport {
  /// A transport with no replies queued.
  RecordingRunTransport();

  final List<RunRequest> _requests = <RunRequest>[];
  final Queue<RunResponse> _replies = Queue<RunResponse>();

  /// What the transport throws instead of answering, as a client throws for
  /// a server it cannot reach; null answers. Settable, so a test can take
  /// the network away between two calls.
  Exception? unreachable;

  /// Every request sent, oldest first, the ones that could not be delivered
  /// included.
  List<RunRequest> get requests => List<RunRequest>.unmodifiable(_requests);

  /// Every request's body read as JSON, oldest first; null for a request
  /// with no body.
  List<Object?> get bodies => <Object?>[
    for (final request in _requests)
      if (request.body case final String body) jsonDecode(body) else null,
  ];

  /// How many queued replies are still to be sent.
  int get pending => _replies.length;

  /// Queues [json] with HTTP [status] as the answer to the next request.
  void reply(int status, Map<String, Object?> json) =>
      _replies.add(RunResponse(status, jsonEncode(json)));

  /// Queues [response] as it is, for a reply that is not JSON.
  void replyRaw(RunResponse response) => _replies.add(response);

  /// Sends [request]: keeps it, then answers with the oldest queued reply.
  Future<RunResponse> call(RunRequest request) async {
    _requests.add(request);
    if (unreachable case final Exception error) throw error;
    if (_replies.isNotEmpty) return _replies.removeFirst();
    return RunResponse(
      404,
      jsonEncode(<String, Object?>{
        'message':
            'no reply was queued for ${request.method} ${request.uri.path}',
      }),
    );
  }
}
