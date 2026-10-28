# Terrain and grass

A landscape is two jobs. The ground has to be grass where it is flat, rock
where it is steep and snow where it is high, without anybody painting every
square metre of it. Then grass has to grow on the green part and nowhere
else, thick near the eye and thin far off, moving in the wind. Here a
lighting model does the first and a field of instanced blades does the
second, and both follow the same rules of height and slope.

## Step 1: Ground in layers

`LightingModel.terrainLayers` lays four layers over each other. The first is
the ground everywhere, and each of the others is laid over it by a band of
heights and a band of slopes, or by a painted mask. Out of the box that is
grass, rock on what is steeper than about 25 degrees, and snow above 60
metres. This page moves the snow's rule, `rule2`, down to the hill, and
`soften` blurs each band's edge over a few centimetres.

{{code ground}}

> **Note.** An atlas of four tiles goes in through `extraTextures` as
> `material_layers`, and a splat map as `material_layer_mask`. Without them
> each layer is its tint and roughness alone, as here.

## Step 2: A blade that sways

`LightingModel.grass` brings its own vertex stage, which bends each blade by
`wind` and thins blades out with distance from `eye`. The depth and shadow
passes draw through the same stage, so a blade casts the shadow of where it
is now. The blades are lit as thin leaves, so the light behind them comes
through.

{{code blades}}

## Step 3: A field streamed round the eye

`GrassField` from `flutter3d_game_kit` scatters blades in chunks round the
eye, each chunk one instanced draw. Where a blade may stand is a
`GrassGround`: no steeper than `maxSlope`, between `minHeight` and
`maxHeight`, and where a mask lets it. That keeps the blades off the rock and
under the snow line, the same rules the ground is painted by. A chunk is
keyed on the seed and its cell, so it grows the same blades every time it
comes back.

{{code field}}

## Step 4: Every frame

Each frame the field covers the chunks round the camera and thins each one
for its distance. The blades' material is told where the eye is and what
time it is. Writing into `parameters` costs the next frame and nothing else.

{{code every-frame}}

## Step 5: Move the snow and the wind

The snow line is one number in one rule; the wind is how far it pushes a
blade's tip. Both are uniforms, so the sliders rebuild nothing.

{{code controls}}

> **Tip.** Neither model is in `LightingModel.builtIn`, so a project lists
> `terrainLayers` and `grass` under `shaders:` in `flutter3d_assets.yaml`.
