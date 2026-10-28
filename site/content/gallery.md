---
description: Six games in one page, each running live in the browser through the same web backend as its own demo, with a sample recorded run to download from each.
---

# Gallery

The games below are one engine playing four genres, a dive and a valley.
Each frame is the live game, running on the same web backend as its own demo
page: WebGPU where the browser has it, WebGL2 where it does not.

<div class="demo">
  <iframe class="demo-frame" src="/demo/shooter/" title="Shooter, live demo" allow="autoplay; pointer-lock"></iframe>
  <p class="demo-bar">
    <span>Shooter · <a href="/shooter/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/shooter.f3drun" download>Download a run (.f3drun)</a></span>
  </p>
</div>

<div class="demo">
  <iframe class="demo-frame" src="/demo/platformer/" title="Platformer, live demo" allow="autoplay; pointer-lock"></iframe>
  <p class="demo-bar">
    <span>Platformer · <a href="/platformer/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/platformer.f3drun" download>Download a run (.f3drun)</a></span>
  </p>
</div>

<div class="demo">
  <iframe class="demo-frame" src="/demo/racing/" title="Racing, live demo" allow="autoplay; pointer-lock"></iframe>
  <p class="demo-bar">
    <span>Racing · <a href="/racing/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/racing.f3drun" download>Download a run (.f3drun)</a></span>
  </p>
</div>

<div class="demo">
  <iframe class="demo-frame" src="/demo/strategy/" title="Strategy, live demo" allow="autoplay; pointer-lock"></iframe>
  <p class="demo-bar">
    <span>Strategy · <a href="/strategy/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/strategy.match.f3drun" download>Download a match (.match.f3drun)</a></span>
  </p>
</div>

<div class="demo">
  <iframe class="demo-frame" src="/demo/reef/" title="Wreck Reef, live demo" allow="autoplay"></iframe>
  <p class="demo-bar">
    <span>Wreck Reef · <a href="/reef/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/reef.f3drun" download>Download a dive (.f3drun)</a></span>
  </p>
</div>

<div class="demo">
  <iframe class="demo-frame" src="/demo/hollow/" title="Cobble Hollow, live demo" allow="autoplay"></iframe>
  <p class="demo-bar">
    <span>Cobble Hollow · <a href="/hollow/demo/">full page ↗</a></span>
    <span><a href="/assets/samples/hollow.f3drun" download>Download a run (.f3drun)</a></span>
  </p>
</div>

<div class="note">
<p>Click a frame first, because the keyboard goes to whatever was clicked last. Each game takes a few seconds to fetch its textures and models before the first frame draws.</p>
</div>

## Opening a run

A downloaded `.f3drun` opens in the level editor, on the desktop or in its
web build ([where to get it](/download/)). "Open a run" picks the file, or
drop it on the window, and the editor shows what the file says: the level and
its hash, the build that recorded it, how long it ran and how many
checkpoints it carries.

<div class="note">
<p><strong>A run file is read, not replayed, in the editor.</strong> Stepping through a saved run needs the genre's own simulation, and the editor knows no genre. To pause, step and scrub a run, play it in its game and attach the editor's timeline to the game while it runs, as <a href="/core/editor/">the level editor</a> describes. The web build attaches over the same VM service address the desktop one does.</p>
</div>

## Recording your own

The shooter's sample above came from a real, headless run of the simulation: a second process, driven over a socket, stepped sixty times a second and written out as a `.f3drun`. Nobody edited the file by hand. The platformer's, racing's and strategy's samples are the same idea in a smaller shape: each genre has a `tool/record_sample.dart` that plays a route on the shipped level and writes the result to `site/assets/samples/` and to the game's own tests, which replay it byte for byte. The reef's and the hollow's are recorded the same way, through the loop each app runs, and replayed with every look on.

A strategy match is played through orders rather than presses, so its file carries an order tape instead of an input tape (`.match.f3drun`, read by `MatchDemo`). Every order either side gave is on it, the bot's included, with a checkpoint every 25 steps and where the crowd stood each second. The sample is a match played for the ridge: thirty diggers go up the north-west hill at the first step, outnumber the far side's guards, and hold the ridge for its minute. The file names the simulation it was played on, so a build or a match without objectives refuses to replay it and still opens it.

## Smaller than a game

The [cookbook](https://github.com/pleiondev/flutter3d/tree/main/examples/cookbook) is thirty-six tasks, one file each and no longer than forty lines: a GLB with a buy button, a runner at 60 fps on a phone, a decal where you tap a wall, a level loaded from a file, a pendulum with a length slider, a probe read off the simulation. Each recipe is a whole program you start with `flutter run -t`, and CI draws a frame of every one on the software rasteriser.

## Next

- [Quickstart](/quickstart/): a scene of your own from pub.dev, and the checkout these are built from
- [The level editor](/core/editor/): what opens the run you just downloaded, and [where to get it](/download/)
- [Testing](/reference/testing/): how a run's checkpoints are recorded and compared
