# Cut-out stills and turntables

A catalogue wants pictures of each product with nothing behind it, so
the shop's page shows through, and often a short turn of it that plays
in an `<img>`. Both are photos of the scene with the background kept
transparent. `capturePhoto` and `capturePhotoImage` take
`alpha: PhotoAlpha.keep` for that; without it a photo is opaque, as a
photo usually is.

## Step 1: A product on nothing

A product shot has no floor. Whatever is not the product is background,
and the background is what a cut-out takes away.

{{code product}}

## Step 2: Where the camera stands

The still's camera goes round the bottle at one distance and one height.
A turn made from these stills keeps the same size from every side
instead of breathing in and out.

{{code aim}}

## Step 3: Take the still, rows and all

`capturePhoto` draws in tiles and hands out the finished picture a strip
of rows at a time, so a picture larger than the device's targets still
works. With `PhotoAlpha.keep` the frame's alpha stays, and the colour is
premultiplied by it. Clear the view to transparent, or there is nothing
for the alpha to keep.

{{code rows}}

`savePhoto` writes the same rows straight into a PNG on a `PhotoShelf`
and keeps the transparent background there too.

## Step 4: The still as an image

For a picture that goes on screen, `capturePhotoImage` is
`capturePhoto` gathered into one buffer and decoded once. It answers a
`ui.Image` the caller draws and disposes. The page draws it over a
checkerboard so the cut-out is visible; switch the background off and
the same still comes back on a studio grey.

{{code image}}

## Step 5: A turntable

A turn is a row of cut-outs from evenly spaced angles. The last frame is
one step short of the first, so the loop has no repeated frame at its
seam. The page plays the frames at twelve a second.

{{code turntable}}

For a whole catalogue there is a command that does the same with no
window and no GPU:

    flutter3d render --size 512x512 --turntable=24 assets/products/

Each model becomes `<name>.png` and, with `--turntable`, a looping
`<name>.turntable.png` animated PNG, drawn on the software rasteriser, so
CI rebuilds the catalogue and gets the same bytes on every machine.

## Step 6: The catalogue's turn from code

The command is a loop over `ModelStudio` from `flutter3d_model_core`,
which a build script or a service can call itself. `ModelStudio.open`
decodes and uploads a model once, on whatever device it is handed (here
the software one, as the command does), and frames it so its bounding
sphere fills the picture. `turntable` photographs it from evenly spaced
angles, transparent behind it unless a `background` is given, and
`encodeTurntable` writes the frames as one animated PNG that loops in an
`<img>`. The page turns the textured box of the samples this way while it
opens.

{{code catalogue}}

## Step 7: What the page checks

The cut-out has to be clear in a corner where nothing was drawn and solid
on the bottle in the middle. The still on a backdrop has to be solid
everywhere. Every frame of the turn has to be a cut-out, and no two
frames in a row can be the same view. The catalogue's four frames have
to be cut-outs of the box, and the animated PNG has to say it holds
four.

{{code check}}
