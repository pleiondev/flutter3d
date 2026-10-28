# A product page in one widget

Most of what a shop needs from 3D is one model on a page: it should
arrive without the page jumping, sit in the middle of its box at a size
that fits, be lit so its colour reads true, turn slowly until somebody
grabs it, and then turn the way the hand says. `ModelViewer3D` is all of
that in one widget. Give it a `source` and it opens a view, reads the
file, frames it and draws it only when something changes.

## Step 1: Say where the model is

`source` is read wherever it says. An `http:` or `https:` URL is fetched
by the viewer's own network source, with nothing registered, through a
cache that revalidates by `ETag`. A path with a scheme the app registered
on its `ModelDecoders` (a CDN of its own, a pak) goes to that source. Any
other path is an asset of the app.

This page runs in a browser and on the desktop, so it picks: in a browser
the robot is a URL next to the page, and the viewer reads it over the
network and counts the bytes as they arrive; on the desktop the same file
is a bundled asset.

{{code source}}

## Step 2: The viewer, with a poster and a light

Everything a product page sets is a value on the widget, read on every
build. The `placeholder` stands over the view until the model is in the
scene, so the page shows a picture of the right size from the first
frame. `environment` is one of four presets (`neutral`, `studio`,
`outdoor`, `none`), each a small cube the model's surfaces reflect.
`showsEnvironment` puts that light behind the model instead of
`clearColor`. `autoRotate` idles on a turntable. The pitch limits keep
the camera above the floor, since nobody wants to see the underside of a
product.

{{code viewer}}

The view draws on request, so a page of viewers at rest costs nothing. A
viewer inside a list gives way to it: a vertical drag scrolls the list,
the turntable holds while the page moves, and the mouse wheel scrolls the
page instead of zooming.

> **Note.** Moving from the web's `<model-viewer>` element? The attributes
> are here under the names the other widgets use: `src` is `source`, `alt`
> is `semanticsLabel`, `poster` is `placeholder`, `background-color` is
> `clearColor`, `auto-rotate` is `autoRotate` and `variant-name` is
> `variant`.

## Step 3: Show how far the load has come

Without a `progressBuilder` the viewer draws a thin bar along the bottom
edge. This page draws its own: while the bytes arrive it prints how many
have come and fills the bar by the share the server announced, then names
each stage after them (decoded, then uploaded). `fraction` is null when
the server sent no length, and the bar then stays at a third.

{{code progress}}

The same `ModelViewerProgress` goes to `onProgress` and to the
controller's listeners, for a page that wants to show it somewhere else.

## Step 4: The turntable and the hand

A drag stops the turntable, which is what the person expects: they took
the view. The widget reads `autoRotate` only when it changes, so the
switch here also sets the controller's `orbit.isAutoRotating` to start
the turn again after a drag.

{{code turntable}}

The controller also frames the model again (`frame`), flies to a point
(`orbit.flyTo`), goes back to the start (`orbit.reset`) and takes a still
(`capture`).

## Step 5: Where the camera stands, and what the page checks

When the model lands, the viewer turns the camera round the middle of
its box, from where its bounding sphere fills a 45-degree view with a
quarter to spare. The page frames the same file the same way for the
frame its test draws:

{{code framing}}

The check is that rule's promise: from there, every corner of the
model's box is inside the picture at the size the frame was drawn, and
the preset's light is on the scene wherever the device has cube
textures.

{{code check}}
