# Sub-emitters, ribbons and depth collision

A firework is several effects, and each one starts the next. The rocket
leaves embers on its way up and bursts into sparks when it burns out. Each
spark that lands strikes a glint. In a `.f3dfx` file you write that chain as
data: an effect lists `subEmitters`, and each one names another effect in the
same file and the moment that sets it off.

## Step 1: Write the chain in the file

There are four triggers. `birth` fires once when a particle is born, `trail`
fires `perSecond` times a second while it lives, `death` fires where its
lifetime runs out, and `collision` fires each time it lands on something.
`inheritVelocity` is how much of the parent's speed a child keeps, so the
sparks carry on a little in the direction the rocket was going. A file with
`subEmitters` in it is version 3.

{{code document}}

## Step 2: Read it

The reader builds each child before the effects that set it off, so the
rocket you get back already holds the sparks, and the sparks hold the glint.
If a sub-emitter names an effect the file doesn't describe, or two effects
set each other off in a ring, the file is refused, and the message names the
effects.

{{code read}}

## Step 3: Land on what the camera saw

A collision `"against": "depth"` needs no collider. The particles are
simulated on the CPU before the frame has a depth buffer, so they collide
with the last depth the renderer read back. The renderer reads it for as
long as the reading is open. The page closes it when you leave.

{{code depth}}

## Step 4: A ribbon behind every particle

`ParticleTrails` gives each live particle a `RibbonTrail` and tints it with
the particle's colour. When the particle dies, its ribbon stays where it was
laid and fades out. The node draws every ribbon as one mesh and rewrites the
vertices in place each frame, turned to face the eye.

{{code ribbons}}

## Step 5: Step it

Turn the switch off and the system has no depth reading. The sparks then
fall through the crate and the floor, nothing lands, and no glint is struck.

{{code step}}

## Step 6: What the page checks

The file is written back at version 3, because a version-2 reader would
otherwise open it and draw rockets that never burst. The rocket's chain is
the one the file describes, and after one frame each rocket in the air
already drags a ribbon.

{{code check}}

> **Note.** A chain stops `SubEmitter.maxDepth` generations below the burst
> your game made, so an effect that sets itself off can't fill the pool. A
> file with no sub-emitters is still written at version 2, so readers from
> rc.2 can still open it.
