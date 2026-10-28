# Room lighting

An interior is lit by things with a size. A softbox in the ceiling is a
disc or a panel, a neon bar is a tube, and the shadow under a table is soft
because the light is big. The air near a lamp can hang thick, and a shiny
thing reflects the room it is in, which changes when it walks through a
door. This page puts all of that in two small rooms side by side.

## Step 1: Two rooms and a doorway

Boxes for the floor, the back wall, the ceiling and a dividing wall with a
gap in it. The rooms are open towards the camera so you can look in. A
table in the left room gives the ceiling light something to cast from.

{{code rooms}}

## Step 2: A softbox in the ceiling

`LightType.area` with `areaShape` set. A disc is `width` across along the
light's +X and `height` along +Y, and its highlight is round. A tube is
`width` long and `height` across and lights all the way round its axis. The
panel faces the node's local -Z, so `lookAt` a point on the floor turns it
to shine down.

{{code softbox}}

`castsShadow: true` is all an area light needs to cast. It gets a cube row
from its centre, like a point light, and the penumbra is as wide as the
light itself: the radius of a disc of the panel's area.

## Step 3: Its own shadow settings

`LightNode.shadow` takes a `LightShadow`. Each field you leave null is read
from the frame's `ShadowSettings`, so one light can have a sharper map or a
bigger bias without touching any other.

{{code shadow}}

## Step 4: A neon bar next door

The right room gets a tube 2 m long and 6 cm thick on its back wall, aimed
into the room. A tube is lit as the rectangle it shows each point, turned
about its axis to face it, so the floor and the ceiling both catch it.

{{code neon}}

## Step 5: A cloud of fog where it stands

`FogVolumeNode` is a box or a sphere of thicker air. The node's scale is
the volume's size, and it has its own `density`, `color` and soft `edge`.
Here it is a blue-white haze round the neon bar.

{{code fog}}

A volume is drawn by the volumetric fog's march, so the march has to be
on. With the air's own density at nought the volume is the only fog there
is, and the rest of the room stays clear.

{{code march}}

## Step 6: A probe boxed to each room

A `ReflectionProbeNode` with a `ProbeBox` reflects its room in place: the
reflected ray is followed to the box's wall, so the floor by the door
reflects the wall behind itself. The box also says which meshes take the
probe, and `blendDistance` is how far inside the walls its weight fades
out. The two boxes reach a little past the doorway, so in the doorway both
have some weight.

{{code probes}}

## Step 7: Something to reflect them

A chrome ball. In the doorway it stands in both boxes' fading bands, and
the renderer mixes the two probes' cubes for it on the device.

{{code ball}}

## Step 8: Moving things

The controls write into the light, the fog and the ball every frame. When
you pick the tube the light gets a tube's proportions, long and thin.

{{code live}}

Roll **Ball** from the left room to the right. The reflection crosses from
the warm room to the blue one over the doorway instead of jumping at it.
Switch **Ceiling light** between the shapes and watch the highlight on the
floor turn round, square or long. Raise **Shadow softness** past the
light's own size and the table's shadow spreads further from its feet.

{{code check}}

> **Note.** The probes are captured on the first frame they are seen, and
> the mixed cube for the doorway is made from the next frame on.
