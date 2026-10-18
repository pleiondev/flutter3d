import 'package:flutter3d_hub/flutter3d_hub.dart';

/// A [HubServer] with a catalogue a test hands it: it greets in the
/// protocol this client speaks, answers a reference it has, and refuses the
/// rest the way the hub does.
///
/// **The protocol's refusals, not a test's shortcuts.** A model it does not
/// hold is `HubRefusal.notFound`, a version it was told is withdrawn is
/// `HubRefusal.withdrawn`, and a server told it is [offline] refuses every
/// call with `HubRefusal.offline` — each thrown as [HubRefusedException],
/// as the contract says a refusal is, whatever carried it. So
/// `HubProtocol.greet` and `HubProtocol.resolve` run over it unchanged, the
/// checksum check included.
///
/// [requests] keeps what was asked, hello and resolve alike, oldest first.
///
/// ```dart
/// final hub = FakeHubServer(models: [chair]);
/// final model = await HubProtocol.resolve(hub, chair.pinned);
/// ```
final class FakeHubServer extends HubServer {
  /// A server holding [models], announcing itself as [server], speaking
  /// [protocol].
  FakeHubServer({
    Iterable<HubModel> models = const <HubModel>[],
    this.server = 'fake-hub',
    this.protocol = HubProtocol.version,
    Iterable<HubReference> withdrawn = const <HubReference>[],
  }) : _models = <HubReference, HubModel>{
         for (final model in models) model.reference.withoutChecksum: model,
       },
       _withdrawn = <HubReference>{
         for (final reference in withdrawn) reference.withoutChecksum,
       };

  /// The name [hello] announces.
  final String server;

  /// The protocol [hello] and every model it answers say they speak.
  final HubProtocolVersion protocol;

  /// Whether the server is out of reach: every call refuses with
  /// `HubRefusal.offline`. Settable, so a test can lose the network
  /// between two calls.
  bool offline = false;

  final Map<HubReference, HubModel> _models;
  final Set<HubReference> _withdrawn;
  final List<Object> _requests = <Object>[];

  /// Every request handed to the server, a [HubHelloRequest] or a
  /// [HubResolveRequest], oldest first.
  List<Object> get requests => List<Object>.unmodifiable(_requests);

  /// Adds [model] to the catalogue, in place of one with the same reference.
  void publish(HubModel model) =>
      _models[model.reference.withoutChecksum] = model;

  /// Marks [reference] withdrawn: resolving it refuses from now on.
  void withdraw(HubReference reference) =>
      _withdrawn.add(reference.withoutChecksum);

  @override
  Future<HubHello> hello(HubHelloRequest request) async {
    _requests.add(request);
    _refuseWhenOffline(null);
    return HubHello(protocol: protocol, server: server);
  }

  @override
  Future<HubModel> resolve(HubResolveRequest request) async {
    _requests.add(request);
    final reference = request.reference;
    _refuseWhenOffline(reference);
    final key = reference.withoutChecksum;
    if (_withdrawn.contains(key)) {
      throw HubRefusedException(
        HubRefusal.withdrawn,
        reference: reference,
        detail: '$server withdrew $key.',
      );
    }
    final model = _models[key];
    if (model == null) {
      throw HubRefusedException(
        HubRefusal.notFound,
        reference: reference,
        detail: '$server holds no $key.',
      );
    }
    return model;
  }

  void _refuseWhenOffline(HubReference? reference) {
    if (!offline) return;
    throw HubRefusedException(
      HubRefusal.offline,
      reference: reference,
      detail: '$server cannot be reached.',
    );
  }
}
