# Text and billboards

A part's name floating over it in a viewer, a quest marker over a door, a
field of trees that are really flat cards: all of these are quads that turn
to face the camera. `BillboardNode` is that quad. `TextNode` puts a label
on one, `SpriteNode` puts a picture or one frame of a sheet on one, and the
renderer turns every card to each view just before it draws that view.
Because the turn is the node's own rotation, a card is culled, sorted and
picked like any other mesh.

## Step 1: An atlas for the labels

Labels are drawn from a signed distance field, so one raster stays sharp at
any size. The atlas holds the fields for every label on shared pages, and
the platform's text engine sets each run with the app's fonts, shaping and
right-to-left order included.

{{code atlas}}

## Step 2: Labels over the pillars

`FlutterTextRasterizer` answers asynchronously, like `Image.toByteData`, so
labels are made with `TextNode.load` and changed with `setText`. A label is
sized in ems: 0.1 metres to the em by default. `screenHeight` makes it that
many pixels to the em instead, whatever its distance. Orbit away from the
gold label and it keeps its size while the white ones shrink.

{{code labels}}

> **Note.** A right-to-left label needs nothing extra. The default
> direction, `TextDirection3D.auto`, reads the first strong letter, and an
> Arabic or Hebrew label is laid out from the right.

## Step 3: A card that stays upright

`BillboardMode.screen` turns a card parallel to the picture, which is right
for text. A tree should not lean back when you look down on it, so its card
is `axial`: it turns only around the world's up axis. `fixed` leaves the
card as its node placed it. Try all three from the panel and look down at
the tree from above.

{{code tree}}

## Step 4: A sheet of frames

A sprite sheet is one texture holding several frames side by side. The
marker's sheet has four, a ring growing and fading, and the card shows one
at a time.

{{code sheet}}

Setting `frame` rewrites the card's texture coordinates in place. Nothing is
built and nothing is uploaded except four vertices.

{{code frames}}

## Step 5: What the frame did

`Scene.billboards` lists every card. After a frame, a screen card has the
camera's rotation, an upright card's up is still the world's up, and a card
held in pixels has been scaled for the view it was drawn into. This page
checks all three.

{{code check}}
