# The material expression language

A material written in this language reads like the GLSL it compiles down
to: `clamp`, `pow`, the swizzles and the broadcasting rules all mean what
they mean there, because the emitted shader has to read like the source it
came from. What a material may not do is declare a uniform block, sample a
texture the engine does not bind, or loop. Those are refusals with a
sentence attached, not omissions.

A file may start with `f3dmat 5`, the language version it is written in.
Without that line it is read as version 1. A build reads every version up
to its own and refuses a newer one with the version to update to. Since
1.0.0-rc.3 the language is at version 5, and a version 4 source reads
exactly as it did before.

## Step 1: A material, as source

Rim lighting: a glow that grows at the edge of a surface as it turns away
from the eye. Two parameters, one input read from the surface, one
returned colour.

{{code source}}

## Step 2: Pick a variant, and emit GLSL

`specializeMaterial` folds a variant's values into the parsed tree; a
parameter nobody set keeps its default. `emitMaterialFragment` turns the
result into the `.frag` source the shader build already compiles.

{{code specialise}}

## Step 3: Run it without a GPU

The same tree `emitMaterialFragment` reads from is also something
`evaluateMaterial` can run directly, one fragment at a time, in plain Dart.
This is what backends with no shading language read instead of GLSL.

{{code evaluate}}

## Step 4: Write it at version 5

The first line asks for version 5, which brings five more builtins: `exp`,
`atan2`, `reflect`, `refract` and `cross`. Here `exp` makes a glow that
falls off smoothly as the surface turns towards the eye. Version 5 can also
read the frame a material is drawn in (`time`, `frame`, `fragCoord`), share
`globals` every material reads alike, look up a colour table with
`colormap`, and hold arrays of its own numbers. A source that leaves the
line out, or says an older version, cannot use any of those names, so a
material written before keeps meaning what it meant.

{{code version5}}

The software evaluator runs the new builtins as well, so the page checks
the result against `dart:math` without a GPU.

## Step 5: The report

Which surface inputs the body actually reads, what it evaluates to at one
sample point, and the GLSL that came out of the same source.

{{code report}}

## Step 6: What this page checks

The evaluated colour has to match the rim-lighting formula worked out by
hand, the version 5 glow has to match `exp` from `dart:math`, and the
emitted GLSL has to actually have an entry point.

{{code check}}
