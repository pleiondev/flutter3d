# Many copies in one draw

Repeating one mesh with ordinary nodes costs a draw call per copy. An
`InstancedMeshNode` stores many transforms and colours in one vertex buffer, so
the renderer can submit the whole field together.

## Step 1: Allocate the batch

The node owns one capsule mesh, one material, and enough room for 64 instance
records. Capacity is explicit, which keeps a known-size field from reallocating
while it is filled.

{{code batch}}

## Step 2: Add transforms and colours

Each record contains a transform in the batch's local space and an RGBA colour.
The colour multiplies the mesh's vertex colour, letting copies differ without
separate materials.

{{code instances}}

## Step 3: Add one node to the scene

The scene receives the batch rather than 64 mesh nodes. Culling treats its
bounds as the union of every instance, while the scene renderer encodes one
instanced draw for the visible field.

{{code scene}}

## Step 4: Move the whole field

Instance transforms stay unchanged while the node rotates. Moving the batch
therefore changes one node transform instead of rewriting all 64 records.

{{code motion}}

## Step 5: Outline one copy

A selection in an editor or a strategy game is usually one copy, not the
whole batch. Since 1.0.0-rc.3 `RenderSettings.highlightedInstances` takes
`InstanceRef`s, a batch and an index, and draws a box round each copy the way
`highlighted` draws one round a node. A tap that comes back with
`PickResult.instanceIndex` gives you exactly the index to put here.

{{code select}}

Move **Selected copy** and the box jumps from capsule to capsule while the
field keeps turning: the ref names a slot of the batch, and its box is read
from that slot's transform inside the node's every frame.

## Step 6: Read the frame count

`FrameResult.instances` counts each copy even though they share a draw. The
page checks that all 64 records are present and reached the rendered frame,
and that the outline round the selected copy was drawn as lines.

{{code check}}
