# An effect that reads its last frame

Some effects need their own previous output: a motion trail, an afterimage,
a feedback blur, or a picture that gets better the longer it holds still
because each frame adds a few more samples. The engine keeps a history for
its own temporal resolve, but you could not name that one. Since rc.3 a
`FullscreenEffect` made with `history: true` keeps its own. Each frame it
binds what it drew the frame before as `history_texture`.

The screen on this page gets new noise every frame, as strong as the
picture under it. The effect blends each frame into its history, and the
noise averages out into a clean disc on a gradient. Turn the blend off and
the noise comes back at once.

## Step 1: A picture that is mostly noise

This is a stand-in for a renderer that takes one sample per pixel per frame,
like a path tracer or a cheap occlusion pass. Every frame the texels are
drawn again with fresh noise.

{{code noise}}

## Step 2: The effect, with history on

The stage here is the engine's own accumulation stage, which every backend
already carries, so the page needs no shader of its own. A stage you write
in the material language samples its history under the same name.
`FullscreenEffect.present` runs after tone mapping, on the picture you see;
`FullscreenEffect.overlay` runs before it, on linear light.

{{code effect}}

> **Note.** A device that cannot copy one texture into another draws the
> stage a second time into the kept texture. The history is the same either
> way.

## Step 3: The stage's numbers

The uniform block is a list the effect keeps hold of, so the page writes new
values into it and never hands over a new map.

{{code params}}

## Step 4: Switch it, and start over

When the blend is switched back on, the old history belongs to a picture
that is gone, so `resetHistory()` makes the next frame start from the
picture alone. A camera cut, a teleport or a new model in a viewer calls it
for the same reason. `historyFrames` says how many frames the history
spans, which is what a stage that takes a true average divides by.

{{code switch}}

## Step 5: What the frame says

The effect shows up in `FrameResult.passes` under its own name, next to the
engine's passes, and after a frame its history spans at least one frame.

{{code check}}
