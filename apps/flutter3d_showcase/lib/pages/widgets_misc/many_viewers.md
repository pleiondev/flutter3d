# Many viewers on one device

A shop's product grid with a live 3D card for every item, a gallery, a page
of figures in a manual: a dozen small views on one screen. If each view
opened its own device, a browser would run out of WebGL contexts after a
handful and a phone would hold a dozen copies of the same model. A
`Flutter3dScope` holds one device, one renderer, one cache of models and
one ticker, and every `Flutter3dView` under it borrows them.

## Step 1: Meshes for the whole page

The lamp's shade and stand are uploaded once. Every card draws these same
two meshes, each with a material of its own colour.

{{code meshes}}

> **Tip.** With `Model3D` under a scope you get the same thing for files:
> its models are read through the scope's `ModelAssetCache`, so a model on
> twelve cards is decoded and uploaded once.

## Step 2: A scene and a camera per card

Each view draws its own picture, so each card has its own scene and
camera. They are cheap: a few nodes around meshes that already exist.

{{code card}}

## Step 3: The scope

The scope here borrows the device and renderer this page was given. Leave
`device` out and it opens one from the platform's backends instead. Its
`frameRateCap` holds every card under it to one rate, and the cards draw in
the same display refreshes. Pick a rate in the panel and all six change
together.

{{code scope}}

## Step 4: Views that borrow

A view whose `DeviceSettings` name no device, no renderer and no registry,
which is the default, takes the scope's. Each view still has its own frame
demand, so a card that draws only on request costs nothing between
requests.

{{code view}}

> **Note.** On the web each card shows the device's frame on a canvas of
> its own, so a page of cards holds one WebGL or WebGPU context, not one per
> card.
