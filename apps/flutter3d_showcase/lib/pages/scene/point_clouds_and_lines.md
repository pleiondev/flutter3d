# Point clouds and lines

A survey, a lidar sweep or a depth camera's frame is points, not triangles,
and what goes over it is usually lines: the cells of an index, a robot's
rays, a route. This page draws twelve thousand points of a scanned dune
coloured by height through a colour map, finds one of them with a ray, draws
the cloud's octree as lines one window of a buffer at a time, and lays a
dashed route over the dune that flows the way it was walked.

## Step 1: A scan

Positions are float32, three a point, measured from the scan's own origin.
A real one comes from `decodePointPly` or `decodeLas`, which return the same
`PointCloud` with its origin in the world.

{{code scan}}

## Step 2: Colour it through a colour map

`colormap(lut, value, lo, hi)` is new in version 5 of the material language:
the colour a table holds for a value on a scale, clamped to its ends. A heat
map, a stress plot and height bands are all this one call. The evaluator
runs the same tree the GLSL is written from, so here it colours the points
on the host. On a mesh the same material colours every pixel on the GPU.

{{code colormap}}

## Step 3: Points under a budget

`PointCloudNode` keeps an octree of its points and draws at most `budget` of
them a frame. Each visible cell gets as many points as its size on screen is
worth, so a cloud of a million points costs what the budget says from
anywhere. `PointCloudContributor` draws them as squares turned to the eye,
`pointSize` pixels across or metres with `PointSizing.scene`.

{{code cloud}}

> **Note.** `PointCloudNode.live(capacity:)` takes `write(positions,
> colors:)` as frames arrive from a sensor, and has no octree.

## Step 4: A ray finds a point

`Raycaster.intersectPoints` answers the point nearest the eye among those
within `radius` metres of the ray, by its index in `positions`, the same
index whatever the budget drew. A file's cloud walks its octree, so a ray
through a million points opens only the cells it passes near.

{{code find}}

## Step 5: Lines in one draw

`LineSetNode` draws separate segments, each pair of points an index list
names, in one draw. The width is pixels by default or metres with
`PointSizing.scene`, and changing it rebuilds nothing. Here every cell of
the octree is a box of twelve segments, root first and a level at a time.

{{code boxes}}

## Step 6: A window of the buffer

`MeshNode.drawRange` draws a run of a mesh's indices, through the hardware's
index window on every backend. A line set is a mesh, six indices a segment,
so the slider shows the first boxes by moving one number. A slicer that shows
layers 1 to N of a print does the same, and what the range hides cannot be
picked or hit by a ray.

{{code window}}

## Step 7: A patterned route

`RenderMaterial.polyline(segment:, gap:, flowSpeed:)` cuts a line into dashes
measured in metres along it. They run towards its end at `flowSpeed` metres
a second by the frame's time, so a route shows its direction and a replay
draws the same dashes.

{{code route}}
