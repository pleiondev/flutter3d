import 'dart:typed_data';

import 'hub_refused.dart';
import 'hub_transport_stub.dart'
    if (dart.library.io) 'hub_transport_io.dart'
    if (dart.library.js_interop) 'hub_transport_web.dart';

/// One `GET` the hub's client asks a transport for: [uri], and what to do
/// as its bytes arrive.
///
/// **One request object per call**, as [HubTransport.load] takes it, so a
/// field a later minor adds reaches a transport without changing a
/// signature.
final class HubTransportRequest {
  /// A request for [uri].
  const HubTransportRequest(this.uri, {this.maxBytes, this.onProgress});

  /// The address, absolute.
  final Uri uri;

  /// The most bytes the caller takes; a transport stops as soon as a body
  /// passes it (or its announced length does) and refuses with
  /// `HubRefusal.tooLarge`. Null for no limit.
  final int? maxBytes;

  /// Told as the body arrives: [received] bytes of [total], null when the
  /// answer did not say its length.
  final void Function(int received, int? total)? onProgress;
}

/// What a transport got back: the status and the whole body.
final class HubTransportResponse {
  /// An answer with [status] and [body].
  const HubTransportResponse(this.status, this.body);

  /// The HTTP status code.
  final int status;

  /// The body, whole.
  final Uint8List body;

  /// Whether [status] is a success (2xx).
  bool get isOk => status >= 200 && status < 300;
}

/// How the hub's client reaches an address: the one place it touches the
/// network.
///
/// **Refuses with `HubRefusal.offline` when nothing answered** (no
/// network, no such host, a connection dropped, a timeout); any answer, a
/// 404 or a 500 included, comes back as a [HubTransportResponse], and the
/// caller decides what it means. [HubTransport.platform] is the one every
/// client uses unless given another: `dart:io`'s client where there is one,
/// the browser's `fetch` on the web. [MemoryHubTransport] answers from a
/// table, for a test or for files the application already holds.
///
/// `base`: extend it, so a call a later minor adds arrives with a default
/// body.
abstract base class HubTransport {
  /// A transport.
  const HubTransport();

  /// This platform's transport: `dart:io`'s `HttpClient`, or the browser's
  /// `fetch`; on a platform with neither, one that refuses every request
  /// with `HubRefusal.offline`.
  factory HubTransport.platform() = PlatformHubTransport;

  /// Asks for [request]'s address.
  Future<HubTransportResponse> load(HubTransportRequest request);
}

/// A transport answering from a table of addresses, with no network.
///
/// The stand-in for [HubTransport]: a test serves a hub's files from it and
/// takes a host down with [down], or the whole network with [offline]; an
/// application can serve files it already holds.
final class MemoryHubTransport extends HubTransport {
  /// A transport serving [files], each address answered with status 200
  /// and its bytes; any other address is answered with 404.
  MemoryHubTransport({Map<Uri, Uint8List> files = const <Uri, Uint8List>{}})
    : _files = <Uri, Uint8List>{...files};

  final Map<Uri, Uint8List> _files;
  final Map<Uri, int> _statuses = <Uri, int>{};
  final Set<String> _down = <String>{};
  final List<Uri> _requests = <Uri>[];

  /// Whether nothing answers at all: every request refuses with
  /// `HubRefusal.offline`. Settable, so a test can lose the network
  /// between two loads.
  bool offline = false;

  /// Every address asked for, oldest first.
  List<Uri> get requests => List<Uri>.unmodifiable(_requests);

  /// Serves [bytes] at [uri] from now on, in place of what was there.
  void serve(Uri uri, Uint8List bytes) {
    _files[uri] = bytes;
    _statuses.remove(uri);
  }

  /// Answers [uri] with [status] and an empty body from now on.
  void answer(Uri uri, int status) => _statuses[uri] = status;

  /// Takes [host] out of reach: every request to it refuses with
  /// `HubRefusal.offline` until [up].
  void down(String host) => _down.add(host);

  /// Brings [host] back.
  void up(String host) => _down.remove(host);

  @override
  Future<HubTransportResponse> load(HubTransportRequest request) async {
    final uri = request.uri;
    _requests.add(uri);
    if (offline || _down.contains(uri.host)) {
      throw HubRefusedException(
        HubRefusal.offline,
        detail: '${uri.authority} did not answer.',
      );
    }
    if (_statuses[uri] case final int status) {
      return HubTransportResponse(status, Uint8List(0));
    }
    // A query (the protocol version a request carries) is ignored, as a
    // static host ignores it.
    final body =
        _files[uri] ?? _files[Uri.parse(uri.toString().split('?').first)];
    if (body == null) return HubTransportResponse(404, Uint8List(0));
    if (request.maxBytes case final int limit when body.length > limit) {
      throw tooLargeRefusal(uri, body.length, limit);
    }
    request.onProgress?.call(body.length, body.length);
    return HubTransportResponse(200, body);
  }
}

/// The refusal a transport throws for a body past [limit].
HubRefusedException tooLargeRefusal(Uri uri, int? bytes, int limit) =>
    HubRefusedException(
      HubRefusal.tooLarge,
      detail:
          '$uri ${bytes == null ? 'passed' : 'has $bytes bytes, past'} the '
          'limit of $limit.',
    );
