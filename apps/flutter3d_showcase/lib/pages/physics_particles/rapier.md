# Rapier as the physics backend

`flutter3d_physics_rapier` steps a world's bodies in rapier3d. The bodies are
still `flutter3d_physics` `RigidBody` objects, so a game's code, the character
controller and the queries see them wherever Rapier put them. The same
`QueryFilter`, kinematic switch, joint motors and combine rules hold on it as
on the reference, and the physics-backend conformance checks run against it
in its tests. On this page a red crate is carried round in a circle, a stack
stands in its way, and a ray is fired across both through a pane of glass.

## Step 1: Load it, or fall back

Natively, the package's build hook fetches the prebuilt library for the
target or builds it with cargo. In a browser it is a WebAssembly module that
the package carries, loaded once. Where neither exists, `isAvailable` stays
false and the page runs on the Dart reference.

{{code load}}

## Step 2: Name it on the world

The world says which backend steps it. Nothing after this line knows which
one it got.

{{code world}}

## Step 3: Bodies, one of them held

A kinematic body moves only as you drive it. Gravity, impulses and contacts
don't move it, and it pushes whatever it meets as if it had no end of mass.

{{code bodies}}

## Step 4: Drive it, and let it go

You can flip `isKinematic` at any time, and the rule for its velocity is
stated. Made kinematic, the body stops where it is. Released, it keeps the
speed it was carried at, so a crate let go mid-circle flies off along it
before it falls.

{{code drive}}

## Step 5: A pane on a layer of its own

The glass stands in the level as a collider. It isn't a body, and the ray is
the only thing that cares which layer it is on.

{{code glass}}

## Step 6: A ray that passes the glass

The filter's layers go to Rapier along with the ray. Leave a layer out of
the mask and the ray passes it by. A filter with an `allow` predicate or
triggers stays on the Dart side, as `QueryFilter` says.

{{code ray}}

## Step 7: What the page checks

Where Rapier is built, the page is really on it. The filtered ray reaches a
crate behind the glass, the unfiltered one stops at the glass, and the held
crate is still at its height with gravity on.

{{code check}}

> **Note.** Rapier steps to its own bits. They are the same on every
> platform, but they aren't the reference's or the C core's, so a recording
> made on Rapier replays only on Rapier. A recording names the backend it was
> made on, and `FLUTTER3D_PHYSICS=rapier` picks Rapier for a whole run.
