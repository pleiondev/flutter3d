# flame_multiplayer_dashwire

*Outside the 1.0 semver promise. It carries the engine's number to say which engine it goes with, and a release of a package its signatures name may break it in a minor, labelled in its CHANGELOG (SUPPORT.md says which).*

A [dashwire](https://pub.dev/packages/dashwire) connection as a
[`flame_multiplayer`](https://pub.dev/packages/flame_multiplayer) wire.

```dart
import 'package:dashwire/dashwire.dart';
import 'package:flame_multiplayer/flame_multiplayer.dart';
import 'package:flame_multiplayer_dashwire/flame_multiplayer_dashwire.dart';

final wire = DashwireWire(await connectWebSocket(roomUri));
final room = PeerRoom(wire, slot: 0);
```

A reliable message goes on dashwire's reliable channel and an unreliable one
on its unreliable channel, so a rollback frame or a ghost's position is not
held up behind a lost packet on a transport that has both. Messages travel
as JSON in UTF-8.

dashwire's own `LoopbackConnection` and `SimulatorConnection` work too, and
the simulator — latency, jitter, loss and duplication — is a harder test than
`flame_multiplayer`'s loopback: this package's tests run a rollback, a
handshake and a turn through it.

dashwire's WebSocket sends binary frames, and `flutter3d_net`'s relay passes
them on as they are, so two games connected through dashwire meet in a room
of that relay. One test starts the relay and checks exactly that.

A package of its own so that `flame_multiplayer` keeps no dependencies, and
a game that talks through `flutter3d_net` does not carry dashwire as well.

## Versions

**`flame_multiplayer_dashwire` is numbered after Flame, not with the engine.** It goes out as a
candidate with flutter3d up to 1.0.0, which ships with the engine; from then
on its major follows Flame's: Flame 1.x goes with 1.x of this package, and
Flame 2.0 brings 2.0.0 of it, while flutter3d stays where it is. A minor or
a patch here follows this package's own changes, under the same semver as
the engine, and a new major comes only with a major of Flame or a break of
its own, labelled in the CHANGELOG.

It names no Flame type today, and keeps the bridges' line all the same, as
a package for Flame games.
It stays outside the 1.0 promise while dashwire is before 1.0.
flutter3d itself is asked for with a caret on its major (`^1.0.0-rc.4`), so
every 1.x of the engine resolves under every 1.x of this package.
[SUPPORT.md](https://github.com/pleiondev/flutter3d/blob/main/SUPPORT.md#versions)
says the same for all four Flame bridges.
