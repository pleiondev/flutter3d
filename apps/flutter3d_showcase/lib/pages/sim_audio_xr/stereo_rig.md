# The stereo rig

A headset reports where the head is inside a room, which leaves nowhere to
put walking, riding a vehicle, or a level that starts somewhere other than
the origin. `StereoRig` is three nodes for that reason: a stage the
application moves, a head the tracker points, and two eyes under it, a fixed
distance apart.

## Step 1: Build the rig

{{code rig}}

## Step 2: Draw it as a pair

`StereoSurface` renders both eyes into one frame, left half and right, and
applies the settings a stereo pair needs, `RenderSettings.forStereo()`, so a
caller does not have to remember to.

{{code surface}}

## Step 3: Both eyes in one pass

Drawing a pair a view at a time records every draw twice. Since 1.0.0-rc.3
`RenderSettings.multiview` draws the frame's views into the layers of one
target in a single scene pass, on a device that answers
`DeviceFeature.multiview`: one render list culled against both eyes, each
draw recorded once and carried to the other eye by its view transform. It is
off by default. Where the frame cannot do it, on a device without multiview
or with views of different sizes among other reasons, it draws as before and
`FrameResult.multiviewDeclined` says why.

{{code multiview}}

The page hands the rig's two views to the host as well, so its own frame is
the pair too.

## Step 4: Check the split

{{code views}}

The rig always draws exactly two views, the left filling the left half of
the frame and the right filling the right half, whatever runtime is driving
the head.

## Step 5: Each view knows its eye

Since 1.0.0-rc.3 the rig's views carry `CameraViewSettings.eye`, `left` and
`right`. A pipeline file can then switch a pass on for one eye with
`when: {eye: [right]}`, and nobody has to tag the views by hand.

{{code eyes}}

The page checks both, and that the pair either drew in one pass
(`FrameResult.multiviewViews` is 2) or said why it could not.
