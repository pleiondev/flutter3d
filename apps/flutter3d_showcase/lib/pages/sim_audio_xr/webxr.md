# WebXR and hit testing

`WebXrSession` is WebXR in a browser, on both web backends: immersive VR in
a headset's browser, immersive AR on a phone's, and inline in a page. The
part a product page needs is hit testing. You cast a ray from the phone
into the room, the browser says where it meets the floor, you draw a ring
there and put the product down where the person taps.

This page runs on any machine. It makes the same calls on `FakeXrSession`,
whose room is a flat floor, and shows that room from the side so you can
see the phone, the ring and the lamp.

## Step 1: Ask for a session that can hit test

A session is asked for with an `XrSessionRequest`: the mode, the space and
what it needs. Hit testing is required here and anchors are optional.

{{code session}}

On a phone the session is a `WebXrSession`. Call `begin` from a button's
`onPressed`, because a browser grants an immersive session only inside a
gesture, and hand the session to `Flutter3dView(xr:)`, which draws each of
its frames. A headset that is not a browser runs the same contract through
`OpenXrSession` from the `flutter3d_openxr` package.

## Step 2: Ask the browser first

`WebXrSession.isAvailable` says whether the page can ask at all: a browser
with `navigator.xr` in a secure context. `query` says which modes and
features it supports. Off the web both answer no and nothing, so you can
decide whether to show the button without a platform check of your own.

{{code browser}}

## Step 3: Cast a ray

`XrHitTestRequest` is a ray in a space. In the viewer's space with no
arguments it goes straight ahead from between the eyes. Here it is tilted
down by the slider. `hitTest` answers the hits nearest first, and each
`XrHit` is a pose on the surface with its +y along the surface's normal.

{{code aim}}

## Step 4: Keep the spot

`XrHit.anchor` is a request for an anchor at that spot, and `placeAnchor`
gives back an `XrAnchor` the runtime keeps fixed to the room as it learns
more of it. A browser that persists anchors keeps them between sessions.

{{code place}}

## Step 5: Draw the ring and the lamp

Every frame the ring goes to the last hit, a thin rod is stretched from
the phone to it so you can see the ray, and the lamp goes to its anchor. A
new aim casts again, and the ring moves when the answer comes.

{{code follow}}

Drag **Aim below level** and the ring slides along the floor: further out
as the phone points closer to level. Switch **Place the lamp at the
reticle** off and on again and the lamp moves to where the ring is.

{{code check}}

> **Note.** What a browser session does not give yet (light estimation,
> scene meshes, eye gaze, quad and cylinder layers) is refused by name
> before the browser is asked.
