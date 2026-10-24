# flutter3d_hub

The client contract of the flutter3d model hub, models.pleion.dev: what a
reference to a model is, why the hub refuses one, how a fetched model may be
cached, and what a client and a server say to each other.

```dart
import 'package:flutter3d_hub/flutter3d_hub.dart';

final chair = HubReference.parse('0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3');
final pinned = HubReference.parse(
  '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90@3'
  '#sha256=e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
);
```

## The reference format

`<uuid>@<n>`, optionally followed by `#sha256=<64 lowercase hex digits>`.
The UUID names the model, the number its version on the hub, and the
checksum, when present, is checked against the bytes. A version on the hub
is immutable, so a reference names one file for good.

The format is fixed for good: references are written into code and levels
and stay there for years. `HubReference.parse` is the one function that
reads it, and it refuses anything else with a sentence that says what is
wrong. `test/fixtures/references.json` lists the texts it accepts and the
texts it refuses.

## Refusals

`HubRefusedException` carries a `HubRefusal`: `notFound`, `withdrawn`,
`hashMismatch`, `offline`, `tooLarge` or `protocol`. The set is open, so a
`switch` over it ends with a wildcard.

## The protocol

Every request carries the protocol version the client speaks
(`HubProtocol.version`, `1.0`), and every answer the version the server
speaks. A client reads every minor of its own major and refuses another
major with `HubRefusal.protocol`. Within a major the protocol only grows.
The exchanges and their JSON Schemas are `HubProtocol.endpoints`, and
`api/flutter3d_hub.hub` snapshots them, so a change to what a server
answers is a version decision the structure rules check.

## The client

`HubClient.fetch` turns a reference into the bytes of its file. It reads
the on-device cache first, where files are kept under their SHA-256 and
`resolve` answers under their reference, so a warm cache answers with the
network off. Otherwise it asks the hub, and each mirror in turn while the
one before does not answer. Every file is hashed against the hub's answer
and the reference's checksum, and a mismatch is refused with
`hashMismatch`.

```dart
final bytes = await HubClient.shared.fetch(chair);
```

In the engine, `HubAssetSource` (in `flutter3d_core`) reads through
`HubClient.shared`. To keep the cache somewhere of your own, or to serve a
test from memory, set it before the first load:

```dart
import 'package:flutter3d_hub/io.dart';

HubClient.shared = HubClient(cache: DirectoryHubCache('$support/hub'));
```

Over HTTP, a server and its mirrors share one layout of plain files:
`hello.json`, `models/<uuid>/<n>.json`, and each answer's `url`, read
relative to the answer. A bucket can serve it.

Hub references are for examples and prototypes. An app in production
vendors its models: `flutter3d doctor vendor <reference>` copies one into
`assets/` and rewrites the code that named it.
