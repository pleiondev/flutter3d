# Picking one copy of a batch

Four hundred blocks drawn as one batch are one draw, which is the point of
instancing, and until now they were also one thing to click. A molecule
viewer with fifty thousand atoms, a warehouse of crates or a forest needs a
tap to name the copy under it, and a selection needs to outline that copy and
not the whole field. Both ways of asking, a ray on the host and the frame's
id pass, now answer with `instanceIndex`.

## Step 1: One batch

An `InstancedMeshNode` holds one mesh and one material, and a transform and
a colour for each copy. The index `addInstance` hands back is the copy's
name from now on, the one `readTransform` takes.

{{code batch}}

## Step 2: A ray names the copy, now

`Raycaster` tests a batch one copy at a time, on that copy's own triangles,
so a ray through the gap between two blocks misses both, as the picture
does. `HitResult.instanceIndex` is the copy it hit, and an `InstanceRef`
holds the batch and the index together as a value.

{{code ray}}

## Step 3: The id pass names it too, with its depth

`Renderer.pick` draws the frame once more as ids. Each copy of a batch gets
its own number, and the depth of the surface is written beside it.
`PickResult.instanceIndex` is the copy, and `depth` and `point` are read off
that same pixel, so they are where the drawn surface is: skinned, morphed or
cut as it was drawn. The answer comes a frame or two later on a GPU. Here it
moves a bead to the point it found.

{{code pick}}

> **Note.** `depth` is null on a device with one colour attachment, and with
> a shader bundle older than rc.3. The node and the copy are still answered.

## Step 4: A tap

A press on the picture asks again where it landed. It does not claim the
pointer, so a drag still turns the camera.

{{code tap}}

## Step 5: Outline that copy alone

`RenderSettings.highlightedInstances` takes the references and draws a box
round each copy, as `highlighted` draws one round a node. A reference past
the batch's drawn copies is skipped, so a selection can outlive a batch that
shrank.

{{code outline}}
