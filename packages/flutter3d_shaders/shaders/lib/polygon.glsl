// The corners of an area light, four for a panel and eight for a disc, held
// so that GLSL ES 1.00 accepts them.
//
// Every other target keeps them in `vec3` arrays. Impeller's OpenGL ES
// backend compiles the bundle as `#version 100`, and `impellerc` starts every
// array it does not take from a uniform — locals and the globals the coat
// reads alike — from a zero written as an array constructor, which GLSL ES
// 1.00 does not have; the driver refuses the stage. So on that one target the
// corners are a structure, read and written by index through the functions
// below, and the code that walks them names the type and the access through
// these macros. Elsewhere the macros are the array spelling itself, so the
// SPIR-V those targets compile is the one they compiled before.
// `lib/int_ops.glsl` is the same arrangement for integer arithmetic.

#ifndef POLYGON_GLSL_
#define POLYGON_GLSL_

#ifdef IMPELLER_TARGET_OPENGLES

struct Corners4 {
  vec3 c0;
  vec3 c1;
  vec3 c2;
  vec3 c3;
};

struct Corners8 {
  vec3 c0;
  vec3 c1;
  vec3 c2;
  vec3 c3;
  vec3 c4;
  vec3 c5;
  vec3 c6;
  vec3 c7;
};

/// Corner [i] of [c].
vec3 CornerAt(Corners4 c, int i) {
  if (i == 0) return c.c0;
  if (i == 1) return c.c1;
  if (i == 2) return c.c2;
  return c.c3;
}

vec3 CornerAt(Corners8 c, int i) {
  if (i == 0) return c.c0;
  if (i == 1) return c.c1;
  if (i == 2) return c.c2;
  if (i == 3) return c.c3;
  if (i == 4) return c.c4;
  if (i == 5) return c.c5;
  if (i == 6) return c.c6;
  return c.c7;
}

/// Writes [p] as corner [i] of [c].
void SetCorner(inout Corners4 c, int i, vec3 p) {
  if (i == 0) c.c0 = p;
  else if (i == 1) c.c1 = p;
  else if (i == 2) c.c2 = p;
  else c.c3 = p;
}

void SetCorner(inout Corners8 c, int i, vec3 p) {
  if (i == 0) c.c0 = p;
  else if (i == 1) c.c1 = p;
  else if (i == 2) c.c2 = p;
  else if (i == 3) c.c3 = p;
  else if (i == 4) c.c4 = p;
  else if (i == 5) c.c5 = p;
  else if (i == 6) c.c6 = p;
  else c.c7 = p;
}

#define F3D_CORNERS4(name) Corners4 name
#define F3D_CORNERS8(name) Corners8 name
#define F3D_CORNER(c, i) CornerAt(c, i)
#define F3D_SET_CORNER(c, i, p) SetCorner(c, i, p)

#else

#define F3D_CORNERS4(name) vec3 name[4]
#define F3D_CORNERS8(name) vec3 name[8]
#define F3D_CORNER(c, i) c[i]
#define F3D_SET_CORNER(c, i, p) c[i] = p

#endif

#endif  // POLYGON_GLSL_
