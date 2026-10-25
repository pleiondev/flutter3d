import 'hub_refused.dart';
import 'hub_transport.dart';

/// The transport of a platform with neither `dart:io` nor a browser: every
/// request refused with `HubRefusal.offline`.
final class PlatformHubTransport extends HubTransport {
  /// The platform's transport.
  PlatformHubTransport();

  @override
  Future<HubTransportResponse> load(HubTransportRequest request) async =>
      throw HubRefusedException(
        HubRefusal.offline,
        detail: 'this platform has no network client the hub can use.',
      );
}
