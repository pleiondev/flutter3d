# Video and camera on a surface

A screen in a level that plays a trailer, a product page that shows the
live camera behind the model, a video call on a wall in a meeting room: in
each of them a texture shows a new picture every frame. `VideoTexture` is
that texture. It is made once, every frame overwrites it in place, and the
material holding it never has to be told.

The left screen here plays RGBA frames, which is what a decoded video or an
iOS camera usually hands over. The right screen plays the same picture as
NV12, a luma plane and an interleaved chroma plane at half size, with the
padding at the end of each row that Android cameras add.

## Step 1: One texture per stream

A `VideoTexture` has a fixed size; a frame of another size is refused with
a message telling you to make a new one. Given the renderer, YUV frames are
converted on the GPU by the `VideoPlanes` stage wherever the device can draw
into the texture, and on the host everywhere else. `convertsOnGpu` says
which one you got.

{{code textures}}

## Step 2: A material holds it

The screens are unlit, so the picture shows as it was recorded and the
room's light does not change it. The texture handle is the same for every
frame, so the material is built once.

{{code screens}}

## Step 3: RGBA frames

A frame describes bytes the caller already has. Nothing is copied until it
is written, and the conversion happens before `write` returns its future,
so the same buffer can be filled again for the next frame.

{{code rgba}}

## Step 4: A camera's frames

This is the layout an Android camera hands over: a luma plane, and a chroma
plane of U and V pairs, each row `rowStride` bytes long rather than the
picture's width. The colour equation (BT.601, BT.709 or BT.2020) and the
range are part of the frame, because a camera knows them and a texture
cannot guess.

{{code yuv}}

> **Tip.** For a three-plane frame (`YUV_420_888` in Android's camera
> plugin) use `VideoFrame.threePlane` and pass each plane's own
> `bytesPerRow` and `bytesPerPixel`.

## Step 5: Write every frame

`write` answers false and does nothing while the previous frame is still on
its way to the device. A camera that streams faster than the device takes
frames then shows the newest frame it can instead of falling further and
further behind. `framesDropped` counts the frames that were let go.

{{code stream}}

## Step 6: What the texels mean

Video is encoded in sRGB, so by default a `VideoTexture` records that on
its texture with `TextureColorSpace.assign`, and a colour slot decodes it.
A source that delivers linear light is made with
`colorSpace: TextureColorSpace.linear` and read as it stands. Switch the left
screen to linear and the same bytes come out brighter, because nothing
decodes them any more. A linear source declared as sRGB has the opposite
problem: it gets decoded once too often and comes out dark and crushed.

{{code textures}}
