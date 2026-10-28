# A configurator written as widgets

A configurator is a model and a panel: pick a finish, take the arms
off, plump the cushion, try another fabric. In `flutter3d_app` each of
those is a value on `Model3D`, given on every build like any other
widget property. A rebuild with other values changes the instance that
is already in the scene, and a value taken away puts back what the file
had.

This page shows one armchair twice. The left one wears what the panel
says; the right one is the same file as it ships. They come from one
read.

## Step 1: A model with names, variants and a target

A configurator leans on what the file names. Parts are nodes or meshes
by name. Finishes are material variants (`KHR_materials_variants` in a
glTF). Shape changes are morph targets with names. A shipped product reads
all of that from a `.glb`; this page writes the same thing out in code so
it needs no download. The chair has four named nodes (`legs`, `frame`,
`arms`, `cushion`), two variants (`walnut` and `steel`) and a target
called `plump` that lifts the cushion's top by eight centimetres.

{{code chair}}

## Step 2: Read it once, show it twice

`ModelAssetCache` keeps the models of one device by source. `acquire`
reads a source the first time and hands everyone after that the same
asset, counting holders. A model nobody holds stays until a budget needs
the room or `evictUnused` drops it, so a card scrolled away and back does
not read again. Here both chairs hold `armchair`, and the loader runs
once.

{{code cache}}

> **Tip.** Under a `Flutter3dScope` you get one of these for free: the
> scope keeps a `ModelAssetCache` over the device its views share, and a
> `ModelViewer3D` reading an `assets_src/` model takes it from there.

## Step 3: The look, as values

`variant` names the finish, or null for the file's own look. `parts`
maps a name to a `Part3D`: hidden, tinted, or put on other layers. A
node's entry reaches every mesh under it, so `arms` hides both arms at
once. `morphs` sets targets by name on every mesh that has one. Both
chairs are handed the same `asset`, and the right one is given nothing
else.

{{code look}}

A name the model does not have is ignored in `parts` and `morphs`, so one
map can serve a family of products. A `variant` the model does not have
throws, and the error lists the ones it has.

## Step 4: Put them in a scene

`Scene3D` with an `OrbitCamera3D` is the whole view. The panel only
changes a field of the page, and the next build hands both models their
new values.

{{code view}}

## Step 5: What the page checks

One read for two holders. The left chair wears the variant and the right
one the file's linen. The `plump` weight is the slider's on the left
cushion and nought on the right. Then the page rebuilds with the arms
hidden, then with the entry gone, and the arms have to disappear and come
back while the right chair keeps its own.

{{code check}}
