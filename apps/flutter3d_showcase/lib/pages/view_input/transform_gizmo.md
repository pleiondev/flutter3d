# Transform gizmo and navigation cube

A configurator placing a lamp and a room planner turning a sofa both need the
editor's handles: arrows to move, rings to turn, arms to scale. Neither of
them has an editor document. `TransformGizmo` works on any `SceneNode` and a
ray, and `NavCube` turns the camera to a face, an edge or a corner of the
model.

## Step 1: A gizmo with snapping steps

The gizmo moves in quarter-metre steps and turns in fifteen-degree steps.
The steps apply to how far the node travels, not to where it ends up, so a
part its author placed off any grid moves by whole steps from where it was.

{{code gizmo}}

## Step 2: Press, drag, release

`begin` takes hold of the handle under the ray and returns false when there
is none, which leaves that press to the camera. `drag` moves the node live in
its parent's frame. `end` hands back a single change for the undo stack, or
null if the node never moved. The slider does all three for you, aiming at
the X arrow the way a pointer would.

{{code drag}}

> **Note.** Scale always runs along the node's own axes, even in world space,
> because stretching a turned node along the world's X would shear it.

## Step 3: Draw it every frame

The arms are sized in pixels through a `ViewScale` taken from the camera, so
they keep their size on screen at any distance. They are drawn through the
model, so a handle inside the lamp still reads as a ghost.

{{code draw}}

## Step 4: Swing the camera from the cube

Each of the cube's 26 regions knows the orbit angles that look from its
direction. Looking straight down keeps the current yaw, so the picture does
not spin as it arrives.

{{code cube}}

## Step 5: Drag the handles with a pointer

The same three calls take a real pointer. A press on a handle is claimed
and its moves drag the lamp; a press anywhere else is left alone and turns
the camera, so the handles and the orbit share one viewport without a mode
switch.

{{code pointer}}

## Step 6: Paint the cube in the corner

`NavCube.faces` gives the six faces for the camera's angles, farthest first,
and `NavCube.hit` turns a tap on the cube into a region. The widget in the
corner is drawn from those two calls, and the colours and labels are its
own. Tap a corner of it to look from that corner.

{{code paint}}
