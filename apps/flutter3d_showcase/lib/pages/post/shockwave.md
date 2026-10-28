# Shockwave

A grenade goes off, a spell lands, a shopper taps a product card: a ring
runs out from the spot, bends the picture behind it and splits it into a
thin fringe of colour at its crest. It is an event, not a setting. A ring
starts, grows, fades and is gone, and none of that belongs in a level's
render settings. `ShockwaveAddon` from `flutter3d_post` keeps the rings
alive and adds one full-screen step that draws them. When no ring is in
flight the step is placed but draws nothing.

Tap the picture to start a ring where you tapped.

## Step 1: Keep the addon

The addon is a plugin, and the rings are spawned on the instance, so keep
it in a field. Its `thickness` and `fringe` are fixed when it is made: how
wide a ring's band is, and how far apart red and blue are read at the
crest.

{{code addon}}

## Step 2: Hand it to the view

The view installs it with the rest of its plugins. The stage is written in
the material language and is built at run time on the software rasteriser,
WebGL2 and WebGPU. On Impeller the build compiles it ahead of time from the
package's `assets_src/`, because Impeller compiles no shader while the app
runs.

{{code view}}

## Step 3: Spawn a ring

A ring is measured in the picture, not in the world. `x` and `y` are
fractions of the picture from its top left corner, the way a tap or a
projected point arrives. Speed, strength and thickness are in picture
heights, so a ring keeps its shape whichever way the phone is held. A ring
spawned between frames starts its clock on the next frame, so it is never
drawn half grown.

{{code spawn}}

## Step 4: Where the finger lands

A tap becomes a fraction of the view's size and a ring starts there.

{{code tap}}

> **Note.** Up to four rings run at once. A fifth lets the oldest go, and
> the frame that let it go reports it in `FrameResult.overflows` under
> `ShockwaveAddon.overflowResource`.
