# Spring bones

Hair, a tail, an ear or a strip of cloth should swing after the body that
carries it, and no clip can know how the player will move. `SpringBoneGoal`
is a chain laid on an `AnimationGraph`'s pose as one of its goals. Each
bone's end carries on its last swing, minus its drag. Its stiffness pulls it
back towards the clip's pose and gravity pulls it down. Then it is put back
at the bone's length and outside every collider. The settings are VRM's,
under VRM's names, and `SpringBoneGoal.fromVrm` reads them from a file.

## Step 1: A rig with a tail

A head 1.5 m up, and six bones that stick straight back from it. The clip
holds them there, so anything that bends them is the spring.

{{code rig}}

## Step 2: The chain

Each `SpringJoint` names a joint and says how the bone from it to the next
joint swings. The last joint is the tip: it marks where the last bone ends
and is not turned itself. The ball round the head keeps the tail from
swinging through it.

{{code goal}}

## Step 3: Move the head

The ends are carried in the space `modelToScene` takes the pose to. Your game
writes the model's world matrix there before each step, the same way it
writes a goal's target. A head that moves leaves the tail behind, and the
tail swings after it. If you never write `modelToScene`, the tail swings
only after the clip.

{{code move}}

## Step 4: What the page checks

The check builds its own rig and carries the head a metre in a fifth of a
second. The tail lags behind, swings past once the head stops, and settles.
No bone ends up longer or shorter than it started.

{{code check}}

> **Note.** The chain moves only on the steps the graph hands it, using
> sums, products and square roots, and `AnimationGoal.save` keeps where
> every end is. A replay swings the same way, and so does a run restored
> from a snapshot. `AnimationGraphJson.keepGoals` stores a graph's springs
> in a document's `extras`.
