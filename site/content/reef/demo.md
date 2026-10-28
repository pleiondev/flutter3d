---
description: Wreck Reef, a dive over a reef and a sunken ship on the physics core, with murk in the water, light through the soft coral and caustics over the sand, running in this page.
---

# Demo: Wreck Reef in a browser

A boat rides at anchor over a reef flat. Off its edge the reef drops to a sand plain where a ship went down, and what lies in and around it can be brought up with bags of air before the tank runs dry. The sea is a shallow liquid on the physics core with a current through it, and everything under it is reddened away by the water between it and the eye.

<div class="demo">
  <iframe class="demo-frame" src="/demo/reef/" title="Wreck Reef, the reef demo" allow="autoplay" loading="lazy"></iframe>
  <p class="demo-bar">
    <span>WebGPU or WebGL2 · drawn at the frame's own size</span>
    <span><a href="/demo/reef/" target="_blank" rel="noopener">Open full screen ↗</a></span>
    <span><a href="/assets/samples/reef.f3drun" download>Download a dive (.f3drun)</a></span>
  </p>
</div>

<div class="note">
<p>Click the frame first; the keyboard goes to whatever was clicked last. A phone draws the dive without the three looks below, and the settings' quality preset decides how much of the rest it draws.</p>
</div>

## Controls

<dl class="keys">
  <div><dt>W, A, S, D</dt><dd>Swim</dd></div>
  <div><dt>Space and C</dt><dd>Up and down through the water</dd></div>
  <div><dt>R and Q</dt><dd>Air from the tank into the jacket, and out of it, while held</dd></div>
  <div><dt>E</dt><dd>Tie a bag to the find within reach, or blow air into the bag tied to it</dd></div>
  <div><dt>F5 and F9</dt><dd>Write the dive so far to a <code>.f3drun</code>, and play the saved one back from its start against its own checkpoints</dd></div>
</dl>

## What it shows

**Murk where the water holds silt.** Two `FogVolumeNode`s, one over the sand plain and a darker one in the wreck's hold, marched by the volumetric fog only while the eye is under the surface. The air above has no fog of its own, so the march costs nothing until the diver goes down.

**Light through the soft coral.** The fans, whips and sponges are grown from the same seeded draws as the hard coral, then drawn with `LightingModel.subsurface`: thin tissue the sun comes through, warmed towards red on its way.

**Caustics over the picture.** A run-time render step built from the material language, given `history: true` so its `FullscreenEffect` reads its own last frame. The light it lays drifts and settles instead of flickering, and above the water the step passes the picture through untouched.

**A dive is its tape.** The keys write an `InputState` and the step reads only that. The sample above was recorded through the loop the app runs, and `test/replay_test.dart` replays it with every look on, so a look that wrote to the dive would make the replay part from its checkpoints.

The game's source is `apps/flutter3d_demo_reef`.

## Building it yourself

```bash
# What this site serves.
(cd site && tool/demos.sh reef)
```

On a desktop:

```bash
(cd apps/flutter3d_demo_reef && flutter run -d macos)
```
