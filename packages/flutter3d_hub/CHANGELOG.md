## 1.0.0-rc.4

- **Breaking: the Dart floor is 3.14.0**, the Dart that Flutter 3.50 comes
  with; it was 3.12.0. A project on an older Dart moves to 3.14 to take this
  release.

## 1.0.0-rc.3

- **The client: a reference becomes checked bytes.** `HubClient.fetch`
  reads the cache first (a file kept under its SHA-256, found through the
  reference's checksum or the `resolve` answer kept for it), and otherwise
  asks the hub, then each mirror while the one before does not answer:
  `hello`, `resolve`, the file. The bytes are hashed against the answer and
  the reference; a mismatch is refused with `hashMismatch` and nothing is
  kept. A file past `HubCachePolicy.maxBytes` is refused before it is
  downloaded where its size is known, and as it streams where not.
  `HubClient.shared` is the client `HubAssetSource` reads through, with
  models.pleion.dev and its mirror's address (`HubClient.defaultServer`,
  `defaultMirrors`) built in; an application or a test sets another.
- **The protocol over HTTP, in a layout a bucket can serve.**
  `HttpHubServer` asks `hello.json` and `models/<uuid>/<n>.json` under its
  address with the protocol in the query, reads a JSON refusal whatever its
  status, a bare 404 as `notFound` and a 5xx or silence as `offline`, and
  resolves a relative file address against the answer's own, so a mirror is
  a copy of the server's files. A server of the next minor is read, its new
  fields ignored.
- **The seams under it, each with its stand-in.** `HubTransport` (the
  platform's: `dart:io`'s client, or the browser's `fetch`) with
  `MemoryHubTransport`, which serves a table and takes a host or the whole
  network down; `HubCache` (the device's: a directory under the system's
  temporary one, or memory on the web) with `MemoryHubCache`, and
  `DirectoryHubCache` in `package:flutter3d_hub/io.dart` for a directory of
  the application's choosing. No new dependency: SHA-256 is the package's
  own, checked against a second implementation.
- **A refusal says which host gave it.** Every `HubRefusedException` the
  client passes on names the server or mirror that answered (with its port
  where it is not the scheme's): a withdrawn model, a checksum a mirror
  contradicts, a server of another major. A 429, from a server or for a
  file, counts as a host that did not answer, so the client asks the next
  mirror rather than taking a busy host's limit as the answer.

## 1.0.0-rc.2

**Since the 2026-10-14 upload, nothing in the API moved.** A resolve
answer that names no model is refused with the stack trace of the format
error inside it. This version goes up with the rest of the engine.

## 1.0.0-rc.1

- **New: the model hub's client contract, as a package of its own.**
  `HubReference` reads the reference format `<uuid>@<n>` with an optional
  `#sha256=` checksum, fixed for good, through one function, `parse`, that
  refuses anything else with a `HubReferenceFormatException` saying what is
  wrong. `HubRefusedException` carries a `HubRefusal` (`notFound`, `withdrawn`,
  `hashMismatch`, `offline`, `tooLarge`, `protocol`), an open set.
  `HubCachePolicy` says where a model may come from and whether it is kept.
- **New: the server protocol as an interface.** `HubProtocol.version` is
  `1.0`; every request carries it, every answer carries the server's own,
  and `HubProtocol.greet` and `HubProtocol.resolve` refuse a server of
  another major with a sentence. `HubServer` is the side a client calls, one
  request object per exchange. The exchanges' schemas are
  `HubProtocol.endpoints`, snapshotted in `api/flutter3d_hub.hub`. No
  network code yet: the client is an addition on these types.