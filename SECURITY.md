# Security policy

Revised 2026-12-09, for the `1.0.0-rc.4` tree.

## Reporting a vulnerability

Report privately through GitHub's
[security advisories](https://github.com/pleiondev/flutter3d/security/advisories/new),
not in a public issue, a discussion or a chat channel. The advisory form is
the only private channel, and it is for security problems only.

Please include what an attacker gains, the smallest input or sequence that
shows it, and the package and version it is in. A failing test is the
clearest report there is.

You get an acknowledgement within a week. This is a small project with one
maintainer and no security team, so a fix can take longer than that; I will
tell you where it stands rather than leave you waiting. Once a fix is
released, the advisory is published with credit to the reporter, unless you
ask otherwise.

## Which versions get fixes

The ones [SUPPORT.md](SUPPORT.md#versions) names under "Which releases get
fixes", for as long as it says. In short: the newest minor gets every fix,
and the minor before it gets security fixes for three months after its
successor ships. A security fix is a patch release of every package it
touches.

Until 1.0.0 ships, that means the release candidate: fixes land on `main`
and go out in the next candidate. The 0.8.x line on pub.dev gets none.

## What is in scope

The engine opens no network port of its own and runs no code it is not
given, so most of the surface is **the data it reads**. The packages that do
talk to a network or load code come after it.

**Data an application may not control:**

- **Asset parsing.** glTF, GLB, OBJ, STL, PLY, LAS, KTX2, Draco, Radiance
  `.hdr` and `.f3d` are read from files an application may not control,
  and since rc.3 a model can arrive over HTTP or from the hub. A
  malformed document must fail, not read out of bounds or allocate without
  limit.
- **The writers on the other side of those decoders.** `F3dWriter`,
  `ObjWriter`, `StlWriter` and `GltfWriter` take a decoded document and
  produce bytes, and a document built from an untrusted import is exactly
  the input a writer sees next. The same rule applies.
- **The model editor's project format**, `.f3dproj` (`readProject` returns a
  sealed `ProjectOpened` or `ProjectRefused`): a file a person can edit by
  hand or send to somebody else.
- **Level, prefab and save documents**: JSON read from disk and from a
  game's own save file, which a player can edit.
- **Recorded runs and traces**: a `.f3drun` or a `.f3dtrace` arrives
  attached to a bug report, and `run.verify` replays one somebody else
  recorded. A tape that names a simulation other than the one playing it is
  refused; one that gets further than that and steps out of bounds is in
  scope.
- **Materials and effects**: `.fmat`, `.f3dmat`, `.f3dfx` and `.f3dsplat`,
  which a model or a plugin brings with it.
- **Shader bundles**: loaded as assets, and tied to the Dart version and,
  where the app knows it, the engine revision that produced them. A bundle
  that does not match is refused as stale.

**The parts that talk to a network or load code:**

- **The relay** (`dart run flutter3d_net:relay`, in `flutter3d_net`). It
  joins sockets by a room code and forwards what they send without parsing
  it. In scope: reading or injecting into a room you did not join, crashing
  the relay or exhausting its memory with less traffic than it forwards,
  and taking another player's slot. Out of scope: a room code somebody
  guesses. A code only tells the relay which sockets to join, and it was
  never meant as a password. A game that needs one belongs behind a relay you run yourself, with your own
  authentication in front of it.
- **The WebRTC transport** (`flutter3d_net_webrtc`). The relay carries only
  the handshake, and game traffic goes from peer to peer. In scope: a peer
  that reaches anything but the session's own messages, and a message that
  crashes the other side.
- **LTI 1.3 and xAPI** (`flutter3d_education_lti`).
  `LtiLaunchValidator` checks an `id_token`'s signature against the
  platform's JWKS, its issuer, audience and expiry, and the `state` and
  `nonce` of the login that started it. In scope: a launch it accepts and
  should refuse, a grade posted for the wrong user or line item, and a
  token or key that reaches a log.
- **The MCP servers** (`flutter3d_mcp`, `flutter3d_sim_mcp`). Over stdio
  they trust the process that started them. `LoopbackMcpServer` listens on
  `127.0.0.1` with a token per server. In scope: reaching a server without
  its token, from a browser page or another machine; a tool call that reads
  or writes a file outside the project it was given; and a document an
  agent makes the editor open that gets past the rules above. The VM
  service extensions an application registers (`ext.flutter3d.*`, which
  since rc.3 also read and edit the running scene for the inspector and
  hot-swap assets on a file change) exist only where the VM service does,
  in debug and profile builds, and are reached only by whoever already
  holds its address and token; one that reads or writes outside the
  application's own assets is in scope.
- **The build tool** (`flutter3d_build`). Its hook runs on the developer's
  machine on every build, reads `assets_src/` and runs `impellerc`,
  `glslangValidator` and `naga` on what it finds there; `migrate` rewrites
  a project's code. In scope: an asset or a material source that makes the
  hook write outside the project's `flutter3d_generated/` or run something
  other than those tools, and a project file that makes `migrate` edit
  outside the project it was pointed at.
- **The model hub's client** (`flutter3d_hub`, and `HubAssetSource` in
  `flutter3d_core`). `HubClient` reads a `<uuid>@<n>` reference from the
  device's cache, then from the hub and its mirrors over HTTPS, and hashes
  every file against the hub's answer and the reference's checksum; `flutter3d
  doctor vendor` copies one into a project the same way. In scope: bytes
  accepted that do not match the hash, a cache entry written outside the
  cache's directory or read back for another reference, a mirror's answer
  trusted where the hub's would be refused, and a server answer that makes
  the client allocate without limit.
- **Models over HTTP** (`NetworkAssetSource` in `flutter3d_app`), registered
  by an application under a scheme it chooses; plugins cannot register one.
  In scope: a read that reaches a host or a path other than the one the
  model and its sibling files resolve to, and a `NetworkAssetCache` entry
  served for another URL.
- **Native libraries a build hook fetches.** Four hooks download code
  that ends up linked into an application, each from a pinned release whose
  SHA-256 is written in the package:
  - `flutter3d_wgpu` takes wgpu-native's release archive for the target,
    and builds without wgpu when the checksum differs. With the `multiview`
    user define it takes the release's source archive instead, checked the
    same way, and builds it with cargo;
  - `flutter3d_window` takes GLFW's release archive and links it into its
    small C library, and builds without a window when the checksum differs;
  - `flutter3d_physics_rapier` takes the prebuilt Rapier library from this
    repository's own release, and builds it with cargo from the package's
    `Cargo.lock` when the binary is missing or its checksum differs;
  - `flutter3d_openxr` takes the OpenXR SDK and the Vulkan headers it
    builds its shim against, and builds no shim when a checksum differs.

  In scope: a hook that uses bytes other than the pinned ones, or writes
  outside the build's own output.
- **XR runtimes** (`WebXrSession` in `flutter3d_app`, `OpenXrSession` in
  `flutter3d_openxr`). They read poses, hands, hit tests, anchors and depth
  from the browser or the headset's runtime. In scope: a session that asks
  for a feature the application did not request, and data from the runtime
  that reads out of bounds.
- **Wasm plugins** (`flutter3d_plugin_runtime`), loaded by a game and, since
  rc.3, installed into the released level editor from a project without a
  rebuild. A module reaches the world
  only through the `f3d` imports and has no I/O. The default runtime is the
  package's own interpreter, which meters fuel per step, call depth and
  memory pages; the browser's own WebAssembly runtime holds the memory
  limit but cannot count fuel. A data plugin gets only the permissions its
  manifest declares and the application grants, and a file it fetches from
  a URL is read only as the bytes its SHA-256 pin names. In scope: a module
  that escapes the interpreter, outruns a limit the runtime says it
  enforces, or reaches anything an import does not hand it; a plugin that
  uses a permission it was not granted; and a remote file that is read
  without a pin, or for bytes other than the ones pinned.
- **The hosted services** built from `cloud/` (the model library at
  [models.pleion.dev](https://models.pleion.dev)) and the documentation
  site. Report them the same way.

## What is not

- Anything that needs an attacker who already runs code in your process,
  or who can replace your application's assets or its Dart code.
- Denial of service by asking the renderer to draw something enormous. A
  scene budget is the application's decision, and the engine takes what it
  is given.
- A player editing the save files of a single-player game. They are the
  player's to edit.
- Cheating in a multiplayer game by a player who runs a modified client.
  Rollback and the relay keep honest machines in agreement; they do not
  make a client trustworthy. An authoritative server (`AuthorityServer` in
  `flame_multiplayer`) is the tool for that.
- Vulnerabilities in Flutter, Dart, `flutter_gpu` or a pub dependency.
  Report those upstream. If flutter3d uses one in a way that makes it
  worse, that part is in scope here.
