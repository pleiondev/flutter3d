---
description: Cobble Hollow, a stone-age valley on the physics core with a river, a quarry crane and a volcano whose eruptions ripple the picture, running in this page.
---

# Demo: Cobble Hollow in a browser

A river runs over a plateau and falls into a lagoon, a quarry waits for its crane, and a volcano in the corner wakes now and then and sets the village alight. Everything in the valley is the physics core's: the river and the lava are shallow liquids, the fires the core's heat, the stone-wheeled car a vehicle and the crane a multibody.

<div class="demo">
  <iframe class="demo-frame" src="/demo/hollow/" title="Cobble Hollow, the valley demo" allow="autoplay" loading="lazy"></iframe>
  <p class="demo-bar">
    <span>WebGPU or WebGL2 · drawn at the frame's own size</span>
    <span><a href="/demo/hollow/" target="_blank" rel="noopener">Open full screen ↗</a></span>
    <span><a href="/assets/samples/hollow.f3drun" download>Download a run (.f3drun)</a></span>
  </p>
</div>

<div class="note">
<p>Click the frame first; the keyboard goes to whatever was clicked last. With reduced motion on, or a quality preset that draws no shockwave, the eruptions leave the picture still.</p>
</div>

## Controls

<dl class="keys">
  <div><dt>W, A, S, D</dt><dd>Drive the car</dd></div>
  <div><dt>Space</dt><dd>Brake, while held</dd></div>
  <div><dt>E</dt><dd>At the water, fill the barrel; at a burning hut, empty it over the fire</dd></div>
  <div><dt>R</dt><dd>Set the car back on its rollers</dd></div>
  <div><dt>C</dt><dd>Take the crane when the car is near it, or leave it</dd></div>
  <div><dt>I and K, J and L</dt><dd>The crane's neck up and down, and its swing</dd></div>
  <div><dt>G</dt><dd>Take a block up on the rope, or let it go</dd></div>
  <div><dt>F5 and F9</dt><dd>Write the run so far to a <code>.f3drun</code>, and play the saved one back from its start against its own checkpoints</dd></div>
</dl>

## What it shows

**An eruption you can see coming across the picture.** A `ShockwaveAddon` sits among the view's plugins. As the volcano wakes a ring starts where the crater falls on the picture, and a fainter one follows each bomb it throws.

**Ribbons behind the bombs.** A pool of six `RibbonTrailNode`s follows the bombs in flight; a bomb that has landed lets its ribbon fade and go back to the pool.

**Stone heard as stone.** The car's rollers go through `ContactSounds` with the standard contact table: a knock as one touches down, a rumble while it rolls, a grind when it slides sideways.

**A run is its tape.** The show reads the run and writes nothing back. The sample above was recorded through the loop the app runs, and `test/replay_test.dart` replays it with the whole show on, so a ring or a ribbon that touched the run would make the replay part from its checkpoints.

The game's source is `apps/flutter3d_demo_hollow`.

## Building it yourself

```bash
# What this site serves.
(cd site && tool/demos.sh hollow)
```

On a desktop:

```bash
(cd apps/flutter3d_demo_hollow && flutter run -d macos)
```
