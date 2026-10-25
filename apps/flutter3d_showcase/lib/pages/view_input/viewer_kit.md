# Measure, explode, isolate, bookmark

A product page, a BIM viewer and a CAD review tool all end up writing the same
four tools. Somebody measures between two corners. They pull the assembly
apart to see inside it. They isolate the part they care about. Then they save
the view so they can send it to a colleague. `flutter3d_viewer_kit` has the
arithmetic for all four over an ordinary scene. The panel around them is the
application's.

## Step 1: The tools over the scene

The element tree and the exploded view take the assembly's root node. The
measurements draw into a `MeshOverlay`, the same overlay the modeller draws
its wireframe with, registered with the renderer as a contributor.

{{code tools}}

## Step 2: Taps that miss, snapped

Nobody taps a corner exactly. A `Snapper` casts the ray, looks at the
triangle it hit and moves the point onto a corner or an edge within its
reach. The reach is twelve pixels here, turned into metres at the depth of
the hit by a `ViewScale`. Two snapped points make a `DistanceMeasurement`.

{{code measure}}

> **Note.** A face's triangulation diagonal is never offered as an edge, so
> a tap in the middle of a flat face stays on the face.

## Step 3: Draw it every frame

The overlay is rebuilt for the camera's current pixel size, so the end
marks stay the same size on screen as the camera moves. The measurement's
lines are drawn through the model, faintly where something covers them.

{{code draw}}

## Step 4: Pull it apart

`ExplodedView.factor` moves each part away from the assembly's centre in
proportion to how far out it already was. Parts never pass through each
other on the way, and zero puts them back exactly where they started.

{{code explode}}

## Step 5: Isolate a part

`isolate` hides everything except the given nodes, what is under them and
the path up to them. It sets `SceneNode.isVisible`, so the renderer and the
raycaster agree with the tree. `showAll` ends it.

{{code isolate}}

## Step 6: Cut it open

`ViewSections` holds the cuts a view has: planes, each keeping the side its
normal faces, and at most one box. `toClipping` hands them to the renderer
as `RenderSettings.clipping`, read every frame, so the picture, a tap and a
snap all agree on what is cut away. The section choice offers a cut through
the front of the housing and a box round the gears.

{{code section-choices}}

{{code sections}}

> **Note.** The cut shows the inside of a solid, back faces and all. Flat
> caps over the cut face come in a later version of the renderer.

## Step 7: Save and recall views

A `ViewBookmark` keeps the orbit, the hidden parts (as paths of names, so a
bookmark still applies after the model is re-exported), the sections and the
explode factor. Applying one swings the camera over a fraction of a second
and hands the sections back for the renderer to cut by; the second view
brings the box round the gears with it.

{{code bookmarks}}

{{code apply}}
