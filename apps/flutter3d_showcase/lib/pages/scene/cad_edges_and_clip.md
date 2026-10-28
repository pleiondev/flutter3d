# CAD edges and a section

An engineer reads a part by its edges. Shading alone turns a machined
housing into soft grey blobs, and the first thing a CAD review tool does is
ink every crease. The second is cut the part open to see what is inside.
Both are render settings here. Neither needs a pass of its own, and the cut
holds for a tap as it does for the eye.

## Step 1: A part

A housing, a hexagonal shaft through it and a round boss beside it. The
shaft is marked `clippable = false`, so the cut will leave it whole. The
floor is moved to a layer of its own so that its rim is not inked.

{{code parts}}

## Step 2: Ink the edges

`RenderSettings.edges` takes an `EdgeSettings`. Where two faces turn by more
than `creaseAngle` an edge is drawn, `width` pixels across in `color`, on
every opaque mesh whose layer shares a bit with `layerMask`. The rims of open
surfaces are drawn too while `boundaries` is on. The edges are found from the
geometry once per mesh and drawn as line sets in the scene pass, so they
need no surface buffer and work with any look.

{{code settings}}

> **Note.** The boss is a cylinder of 48 segments. Its sides turn by 7.5
> degrees from one to the next, so its wall stays smooth and only its rims
> are inked, until the crease angle is brought below that.

## Step 3: The finder on its own

`findFeatureEdges` is the same finder, for a tool that wants the segments:
pairs of points in the layout a `LineSetNode` takes. Corners are welded by
position first, so a flat-shaded mesh that writes each corner once per face
still has edges.

{{code finder}}

## Step 4: Cut it open

`ClippingSettings` holds up to six `ClipPlane`s and a `ClipBox`. A plane
keeps the side its normal faces, so this one keeps the back half of the
housing. The cut is made where the surface is read, so the depth pre-pass
and the pick's id pass follow it as well as the picture.

{{code section}}

## Step 5: A ray that sees what the eye sees

`Raycaster.clipping` takes the same cut. A ray passes through the part of
the housing that was cut away and lands on the shaft inside, which the cut
leaves whole. The renderer's pick needs nothing extra: its id pass discards
what the cut takes away, as the picture does.

{{code ray}}

> **Tip.** `ClipPlane.ofNode` reads a plane from a node, through its origin
> and along its local +Y, so a transform gizmo on that node drags the cut.
