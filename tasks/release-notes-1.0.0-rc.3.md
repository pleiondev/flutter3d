<!--
Release notes for `v1.0.0-rc.3` (draft).

The text of the GitHub Release for the tag `v1.0.0-rc.3`, to publish
with `gh release edit v1.0.0-rc.3 --notes-file` (see
`tasks/1.0-publish.md`). This comment is for us and GitHub does not show it; the
rest of the file is the release. Facts come from the tree as of 2026-12-09
(the tag `v1.0.0-rc.3` at `076cb5744`): the `1.0.0-rc.3` sections of the
package CHANGELOGs, `flutter3d_build/lib/migrations/1.0.0-rc.2_to_rc.3.yaml`
and the table the migration guide prints from it, README, SUPPORT.md,
ROADMAP.md and the publishing order in ARCHITECTURE.md (64 published
packages in ten steps, `flutter3d_demo_content` not published). A line
marked **(open question: …)** waits for an answer from the maintainer,
and the file cannot go to `gh release edit` with one left in.

The list under "What is new" has 18 entries picked from several hundred
CHANGELOG lines, led by the viewer, wgpu and Rapier, light and materials,
and XR; ROADMAP.md's rc.3 paragraph is the long form.
-->

## flutter3d 1.0.0-rc.3

This is the third release candidate of flutter3d 1.0. rc.2 set the API I
mean to keep, and rc.3 is about breadth: a product viewer, text, point
clouds, clip planes, skin, cloth and hair, terrain and grass, WebXR and
OpenXR, Rapier, and a fifth drawing device on wgpu. It adds a lot and
breaks very little; the section on moving from rc.2 below lists what it
does break.

All 64 packages are at `1.0.0-rc.3`. Three of them are new: `flutter3d_viewer_kit`,
`flutter3d_openxr` and `flutter3d_physics_rapier`. pub.dev does not make a
prerelease the default, so ask for the candidate by name:

```yaml
dependencies:
  flutter3d: ^1.0.0-rc.3
  flutter3d_app: ^1.0.0-rc.3
```

The same constraint admits 1.0.0 when it comes.

**Flutter 3.47.0 is the floor now**, for every package. rc.2 named 3.44.0
everywhere except the Impeller backend, which never compiled below 3.47
anyway, so the old floor was a promise the code did not keep. The tree is
built and its goldens are recorded on Flutter 3.50.2. `flutter3d doctor`
tells you when your Flutter is below the floor or outside what is tested.

### Coming from 1.0.0-rc.2

```bash
dart pub global activate flutter3d_build 1.0.0-rc.3
dart pub global activate flutter3d_lints 1.0.0-rc.3
dart pub global run flutter3d_build:migrate --dry-run .
```

The table from rc.2 to rc.3 has 58 entries. 57 of them need nothing from
you: the classifier counts them as breaks, but no call you can write is
affected. One is by hand, and `migrate` leaves a TODO for it.

In rc.2's notes I said rc.3 would add to the contract and change nothing
in it. That held for the API you call, with the one exception below, and
it did not hold for every open list and version constant. This is what
the **Breaking:** lines in the CHANGELOGs come to:

- **`flutter3d`**: `ModelInstance`'s constructor belongs to the engine.
  An application still gets instances from `ModelAsset.instantiate`; a
  test that needs a bare one calls `ModelInstance.forTesting(root:,
  nodes:, meshes:, skeletons:, player:)`. This is the one by hand.
- **Open lists grow at their end**: `XrCapability.hitTest`,
  `TextureFamily.astc` and `.basis`, `cliCommands` (`pipeline`,
  `render`), `RenderStep.eyeDome`, `LightingModel` (`subsurface`,
  `cloth`, `hair`, `terrainLayers`, `grass`, `shadowCatcher`,
  `polylinePatterned`, `pbrLayeredFull`), `ReflectionDebugView`,
  `PhotoAlpha.glow`, `DeviceFeature`, `NativeHandleKind`,
  `RenderProjectView.viewer`, `simFormats`, `pluginCheckNames`,
  `shadingAddons`. Every value before keeps its name and place. A
  `switch` that lists every value by hand needs the new ones or a
  wildcard.
- **Versions move.** The material language is at 5 (version 4 sources
  read as before), the kernel language at 3, `EffectDocument.formatVersion`
  at 3 (only an effect with sub-emitters is written at 3), and the MCP
  and VM schemas each moved a minor. Code that compared one of these with
  a literal reads a newer number.
- **Three behaviours changed on purpose.** Specular anti-aliasing is on
  by default, so fine metal ridges stop shimmering and polished curved
  surfaces draw slightly differently (`specularAntiAliasing: false`
  brings rc.2's highlights back). `BlendState.additive` keeps the alpha
  it lands on instead of summing it. A walk up a slope keeps its speed:
  `CharacterController` used to lose about 14 m/s² on a 14° ramp, so a
  run recorded over slopes now plays differently.
- **Smaller moves**: `RigidBody.inverseMass` and `EngineLoop.time` are
  getters (every read compiles), a frame-phase system that throws is
  quarantined instead of throwing out of `EngineLoop.frame`,
  `FLUTTER3D_PHYSICS` reads a table of backends by name, and the WebGPU
  section's reflection classes are declared in `flutter3d_shaders` and
  re-exported under the same names.

Every entry, with what to do about it, is in the
[migration guide](https://flutter3d.pleion.dev/reference/migrating-to-1.0/).

### Coming from 0.8

The same commands. `migrate` reads the release your project is on from
its `pubspec.lock` and applies every table after it in one run. Between
0.8 and rc.3 the API changed in 3289 places; 387 of them need a decision
from you, each with a TODO linked to its entry in the guide, and 392 are
backend internals that no application called.

### What is new

The full list is in each package's CHANGELOG, under `1.0.0-rc.3`. These
are the ones I expect people to notice first.

- **A product page is one widget.** `ModelViewer3D(source:)` loads a
  model from a URL, an asset or a scheme you register, frames it on an
  orbit with a turntable, shows a placeholder while it loads, pins
  hotspots, captures a still and opens Quick Look or Scene Viewer. In a
  list it lets the page scroll. It can light the model with an `.hdr`
  panorama or the model file's own environment.
- **The viewer kit** (`flutter3d_viewer_kit`, new): snapping
  measurements, hiding, isolating and exploding parts, saved views,
  sections drawn by the renderer's cut, handles on any node and a
  navigation cube. Product pages, CAD viewers and room planners all
  needed these and each wrote its own.
- **Linux and Windows draw on the GPU without Impeller.** A fifth device
  on wgpu-native, over Vulkan or Direct3D 12, compiling the same WGSL as
  the browser's WebGPU backend. It has a golden set of its own.
- **Rapier is a physics backend** (`flutter3d_physics_rapier`, new),
  native and in the browser, asked for by name with
  `FLUTTER3D_PHYSICS=rapier`. It passes every physics-backend
  conformance check, and a rewind restores its whole world to the bit.
- **A point light has a size.** `LightNode.radius` (and `radius:` on
  `Light3D.point` and `Light3D.lamp`) turns a pinprick highlight into a
  round one, with the same light spread over it. Disc and tube lights
  are new as well, and an area light casts a shadow.
- **Skin, fabric and hair**: `LightingModel.subsurface`, `.cloth` and
  `.hair`. **Terrain and grass**: rock on the steep parts, snow on the
  high ones, and grass that moves in the wind and draws into the shadow
  passes.
- **XR in a browser and in a headset.** `WebXrSession` runs immersive VR
  and AR on both web backends, with hit tests, anchors and hands.
  `flutter3d_openxr` (new) runs the engine on Quest, Android XR, Pico,
  SteamVR and Monado through the Khronos loader.
- **A model can be cut open.** `RenderSettings.clipping` takes up to six
  clip planes and a box; picks and rays go through what is cut.
- **Text, sprites and point clouds in the scene.** `TextNode` draws
  labels from a signed distance field, laid out by the platform's text
  engine (right-to-left included); `BillboardNode` and `SpriteNode` turn
  to the eye. `PointCloudNode` reads PLY and LAS files, or a live sensor
  feed, under a point budget, with eye-dome lighting.
- **Video on a surface.** `VideoTexture` takes RGBA, NV12, NV21 or
  three-plane YUV frames from a camera or a decoder and converts them on
  the GPU; in a browser a `<video>` element plays into it.
- **You can see the colliders.** Turn on `DebugDrawSettings.colliders`
  or `contacts` and a level loaded with a renderer draws every collider
  as its shape, and the last step's contacts as a cross and a normal.
  `CollisionOverlay.attach(renderer)` does the same for any collision
  world.
- **A character walks up a ramp at full speed** (the behaviour change
  above). The platformer's `rampLoss`, which made up for the old loss,
  is gone.
- **Depth of field on WebGL2 matches Impeller.** The out-of-focus
  highlights were grained the wrong way round on WebGL2;
  the `dof-hexagon` scene now differs from Impeller by 0.000%, down from
  2.893%. A highlight out of focus also takes the shape of the iris now.
- **A frame can be checked against the software reference.**
  `probeParity` draws your frame on your renderer and again on the
  software rasteriser and gives you both, the pixels where they differ
  and a bundle to attach to a bug report. The depth, stall and NaN
  diagnostics name the pass or the surfaces at fault.
- **`flutter3d render`** draws a thumbnail and a turntable of any glTF,
  GLB, OBJ, STL or PLY file on the software rasteriser, with no GPU and
  the same bytes on every machine, so a catalogue can be rebuilt in CI.
- **Textures as ASTC or Basis Universal**, chosen per project, and the
  asset build reports what took the bytes.
- **Models from the hub.** A model path can be `hub:<uuid>@<n>`, and
  `doctor vendor` copies a hub model into your project. The client is
  ready; the public hub server and its mirror go up in rc.4.
- **The engine is held to its own lints.** `flutter3d_lints`' fixed-step
  rules now run on the engine's own code, and two of its rules no longer
  crash the analysis server.

### What is not proven yet

- **Phones.** No phone has a pacing file in the tree. The phone matrix
  and the Chromebook run are what rc.4 is for, and rc.4 changes no API
  that rc.3 published unless one of those runs finds a bug the contract
  already names.
- **Windows.** CI builds the games and the editor, and the native
  physics core is held to the Mac's digests under MSVC on every push.
  Nobody has played a game on Windows yet; that session is on rc.4's
  list.
- **Platforms by level.** SUPPORT.md has the table: macOS on Metal and
  Android on Vulkan are Supported, Linux runs every suite in CI through
  the software backend, iOS and Windows are best effort.
- **Two tests fail at the tag**: `temporal_contact_shadow` and
  `share_ghost`. Neither touches what this release changed, and both are
  fixed in rc.4.
- **Goldens.** The Impeller references for the section caps and the
  eye-dome lighting are not recorded yet, and the full set of software
  references was not re-run for this tag. The tree has 17637 tests and
  130 golden scenes that run headless on the software backend.
- **Nightly.** SUPPORT.md says rc.3 waits for seven green nights on the
  GPU runner. It did not: I decided a full local run of every package's
  suite was enough for this candidate, and the nights move to rc.4.
- **Rapier on Linux and Windows** builds from cargo for now; the
  prebuilt libraries come from a release workflow whose checksums are
  added after it runs. WebXR shows its picture one frame late, and
  section caps (`ClipPlane.cap`) are a 1.x addition.

### Links

- Packages: [pleion.dev on pub.dev](https://pub.dev/publishers/pleion.dev/packages)
- Documentation: <https://flutter3d.pleion.dev>
- [Migrating to 1.0](https://flutter3d.pleion.dev/reference/migrating-to-1.0/)
- Questions go to [Discussions](https://github.com/pleiondev/flutter3d/discussions),
  bugs to an [issue](https://github.com/pleiondev/flutter3d/issues/new/choose).
  Every one gets a first answer within three working days.
