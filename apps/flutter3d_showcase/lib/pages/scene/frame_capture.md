# Capturing a frame

A frame that comes back black could have failed in any of its passes. A
capture answers which one, by keeping the pixels every pass wrote rather than
only the finished picture.

## Step 1: Build a small scene to capture

A capture is expensive, so it stays off by default and is asked for one frame
at a time. This page uses a separate, tiny scene as the frame it captures,
away from the scene drawn in the viewport.

{{code probe}}

## Step 2: Ask for the next frame, then render one

`captureNextFrame` returns a future for the frame that follows it. It has to
be called before `render`, not after: there is one next frame, and asking late
misses it. Once the future completes, every pass the frame ran is there by
name, with what it read, what it wrote, and the pixels it produced.
`firstBlack` walks them in order and returns the first pass whose output was
already empty, which is normally the one to look at first.

{{code capture}}

## Step 3: Ask which pass wrote a NaN

A frame that comes back black is often a NaN: one pass divides by nought and
every pass after it spreads the hole. Since 1.0.0-rc.3 a `ValueTracer` names
the first pass that left a NaN, an infinity or a value out of its range, with
the resource, the texel and the value (`ValueTrace.first`). Handed to
`Renderer.valueTracer` it checks every frame; `traceCapture` asks the same of
a capture you already have.

It needs the floats each pass wrote, which only some devices can read back.
A resource it cannot read is not skipped in silence: it is listed in
`unchecked` with the reason. This page passes a reader that reads nothing, so
every image lands there, and then shows what a finding looks like with
`ValueTracer.scan` on a tiny picture with one NaN in its green channel.

{{code trace}}

The scan answers the pixel at (1, 1), channel 1, fault `nan`. On a frame it
also says which pass and which resource, and for the engine's scene colour,
bloom and occlusion it knows the range a value has to stay in.

## Step 4: The page you can see

The viewport itself draws an ordinary lit torus, unrelated to the captured
probe. The capture already happened during loading, before this scene existed.

{{code scene}}

## Step 5: Check the capture recorded something

The page looks up the scene pass by name, confirms it was active, and checks
that the colour image it kept is not entirely black. It also checks that the
trace accounted for every image the capture kept, and that the scan named the
NaN where it was put.

{{code check}}
