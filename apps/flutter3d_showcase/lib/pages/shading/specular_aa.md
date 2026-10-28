# Specular anti-aliasing

Machined metal is full of detail smaller than a pixel: the grooves on a
turned shaft, the knurling on a knob, the slats of a grille seen from across
the room. Each groove reflects a highlight narrower than the pixel it falls
in. Move the camera or the part by a fraction of a pixel and the highlight
lands in a different pixel, so the surface sparkles and crawls even though
nothing about it changed. MSAA and FXAA do not help, because the edge they
smooth is not there: the flicker is inside the surface.

Since rc.3 the metal-rough model widens its highlight by how fast the normal
turns across the pixel, so a pixel that covers ten ridges shows the light
of all ten instead of whichever one it happened to hit. It is on by default.

## Step 1: Ridges finer than a pixel

The plate is flat. Only its normals lean, half a radian left and right in
alternate strips, which is how a part with fine grooves is usually modelled:
the grooves are in the shading, not the mesh. At this distance there are
about two strips to a pixel.

{{code ridges}}

## Step 2: Polished steel

A highlight only crawls when it is narrow, so the plate is fully metallic
with a roughness of 0.08. A rough plate would look the same either way.

{{code steel}}

## Step 3: Slide it a little

The plate drifts a few millimetres back and forth, which is less than a
pixel per frame. That small move is the one that makes a sub-pixel highlight
jump between pixels, so it is the move to test with.

{{code slide}}

## Step 4: The switch

`specularAntiAliasing` sits on `RenderSettings`. Turn it off and the plate
shimmers the way rc.2 drew it; turn it on and the highlight settles into a
steady band.

{{code setting}}

> **Note.** Surfaces whose normal does not turn within a pixel, such as a
> flat panel or a large smooth sphere, draw exactly the same bits either
> way. Only polished curved or ridged surfaces change, and only slightly.
