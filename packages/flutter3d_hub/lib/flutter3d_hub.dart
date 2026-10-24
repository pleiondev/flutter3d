/// The model hub's client contract: what a reference to a model on the hub
/// is, why the hub refuses one, how a fetched model may be cached, and what
/// a client and a server say to each other.
///
/// ```dart
/// final chair = HubReference.parse(
///   '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3',
/// );
/// ```
///
/// **The types and the protocol**, frozen with 1.0 because references live
/// in other people's code for years, and **the client on top of them**:
/// [HubClient] downloads, checks the hash, keeps an on-device cache keyed by
/// it, reads from that cache offline, and asks the mirrors when the hub does
/// not answer. Plain Dart with no engine package and no package beneath it
/// but the foundation, so a server, a tool and the renderer's core can all
/// name a reference; the network is reached through the SDK's own client
/// (`dart:io`, or the browser's `fetch`).
library;

export 'src/http_hub_server.dart' show HttpHubServer;
export 'src/hub_cache.dart' show HubCache, MemoryHubCache;
export 'src/hub_cache_policy.dart' show HubCachePolicy;
export 'src/hub_client.dart' show HubClient;
export 'src/hub_protocol.dart'
    show
        HubEndpoint,
        HubHello,
        HubHelloRequest,
        HubModel,
        HubProtocol,
        HubProtocolVersion,
        HubResolveRequest,
        HubServer,
        hubRefusalFromJson,
        hubRefusalToJson;
export 'src/hub_reference.dart' show HubReference, HubReferenceFormatException;
export 'src/hub_refused.dart' show HubRefusal, HubRefusedException;
export 'src/hub_transport.dart'
    show
        HubTransport,
        HubTransportRequest,
        HubTransportResponse,
        MemoryHubTransport;
