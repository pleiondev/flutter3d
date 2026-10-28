# Skin, fabric and hair

Metal-rough draws most of a product catalogue and almost nothing alive. Wax,
skin and a leaf let light in and give it back somewhere else; velvet has no
highlight at all, only a sheen at its rim; a strand of hair has two
highlights that do not sit where the normal says. Each of these is a lighting
model of its own, with its numbers in a block of its own, set through
`RenderMaterial.parameters` like any other material's.

## Step 1: Wax that glows from behind

`LightingModel.subsurface` keeps the metal-rough lobes in front and adds the
light that scatters back and carries through to the far side.
`thickness` runs from a sheet of paper at nought to solid stone at one, and
`subsurfaceColor` is the colour the light comes out in: a warm red here, as
it is through a fingertip.

{{code wax}}

> **Note.** A thickness map goes in through `extraTextures` as
> `material_thickness`; its red channel multiplies the number.

## Step 2: Velvet that shines at the rim

`LightingModel.cloth` is a sheen over a soft base, with no metal and no
sharp highlight. With `sheenFromAlbedo` at one the sheen is a paler shade
of the cloth's colour; at nought it takes `sheenColor` as it is, white by
default, which reads as satin.

{{code velvet}}

## Step 3: Hair with two highlights

`LightingModel.hair` lights a strand along the mesh's tangent. The white
highlight comes off the cuticle and the coloured one from light that went
through the hair, and `primaryShift` and `secondaryShift` slide them apart
along the strand. The mesh needs tangents, which every built-in shape has.

{{code hair}}

## Step 4: Every layer texture

The layered model draws a clear coat, sheen and anisotropy, but it leaves
out three textures to stay inside WebGL2's sampler limit. These are the
coat's own normal map, the anisotropy direction map and the specular map.
`LightingModel.pbrLayeredFull` draws them, at the cost of the point lights'
shadows and the lightmap. A loader hands it out only when asked, with
`layerTextures: true`.

{{code lacquer}}

## Step 5: Light it from behind

A light behind the balls is where these models part company with
metal-rough: the wax glows, the velvet's rim lights up and the hair's
light comes through. The weak fill from the front keeps their faces
readable.

{{code light}}

## Step 6: Turn the numbers

Each control writes one value into a material's parameters, and the next
frame draws with it. Nothing is rebuilt. The last switch moves the lacquer
between the two layered models, so the ripples, the turning brush marks and
the bands in its reflection come and go.

{{code controls}}

> **Tip.** None of these models is in `LightingModel.builtIn`, so a project
> lists the ones it uses under `shaders:` in `flutter3d_assets.yaml`
> (`subsurface`, `cloth`, `hair`) and its bundle carries them.
