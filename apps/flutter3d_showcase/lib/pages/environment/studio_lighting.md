# Studio lighting

A product shot needs three things the engine now has. Light from a studio
photograph that keeps its softboxes brighter than white. A floor you cannot
see but that still shows the shadow. And a backdrop, a flat picture behind
the product that stays put when the camera turns.

## Step 1: A studio photograph

A Radiance `.hdr` file decodes to an `HdrImage`: linear floats, three per
pixel, with no ceiling at one. This page draws its own so it has no file
to load. Most of it is a dim grey room. The softbox up and to the right is
24 times white, and there are two strip lights at 6.

{{code photograph}}

## Step 2: Light the scene with it

`EnvironmentMap.fromHdr` cuts the faces out of the floats, uploads them as
half floats and convolves them on the device, one roughness per mip level.
Nothing is squeezed through eight bits, so the chrome shows the softbox as
a real highlight. It needs a device that can draw into a mip level.

{{code environment}}

The scene's `ambientIntensity` is the environment's base strength, and
`environmentIntensity` is a ratio on top of it.

## Step 3: The product

A chrome ball and a painted block. Neither material says anything about
the studio: a physical material reads `Scene.environment` on its own.

{{code product}}

## Step 4: A light that casts

The photograph lights the surfaces but casts no shadow. A sun from the
softbox's side draws one.

{{code key}}

## Step 5: A floor that shows only its shadow

`LightingModel.shadowCatcher` is see-through where the light reaches and
darkens by how much of it a shadow takes. The base colour is the shadow's
colour and its alpha is how dark a full shadow gets. It must be drawn
blended, and it should not cast.

{{code catcher}}

## Step 6: A backdrop

The backdrop is any 2D texture. Here it is a sheet of grey paper drawn in
code.

{{code print}}

`SkySettings.backdrop` draws it in the sky's place, pinned to the view and
fitted by `backdropFit`: `cover` crops it to fill the view, `contain` shows
all of it, `stretch` changes its shape. Switch it off and
`showsEnvironment` shows the studio itself behind the product.

{{code backdrop}}

## Step 7: Turn and dim the studio

`environmentRotation` turns the light about the vertical, and
`environmentIntensity` scales it. Neither builds anything, so a slider
can drive them every frame.

{{code live}}

Drag **Studio turn** and the highlight slides round the ball while the
backdrop stays still. Bring **Shadow strength** to nought and the floor
disappears entirely. The ball looks like it is floating on the paper.

{{code check}}

> **Tip.** In a widget tree the same studio is two widgets inside a
> `Scene3D`: `Environment3D(source: EnvironmentSource.asset('assets/studio.hdr'))`
> decodes the file off the frame and keeps it in floats where the device
> can, and `ShadowCatcher3D(size: 4, opacity: 0.8)` is the floor.
