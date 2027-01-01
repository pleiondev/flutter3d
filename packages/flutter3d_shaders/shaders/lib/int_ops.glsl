// Integer clamp, max, remainder and bit reads that GLSL ES 1.00 accepts. The
// bundle is ES 3.00 since 1.0.0-rc.5; the spellings stay until tried without.
//
// Impeller's OpenGL ES backend compiles the bundle as `#version 100`, and
// GLSL ES 1.00 has no integer `clamp`, `min` or `max`, no `%` and no bit
// operators: all of them are GLSL ES 3.00. `impellerc` writes them into the
// `#version 100` text anyway, and the driver refuses the stage when the
// pipeline is built, so a phone on the OpenGL ES path, or the emulator's
// swangle, drew nothing with it.
//
// So on that one target each is spelt in float arithmetic, which is exact
// for every integer below 2^24 and gives the integer answer bit for bit.
// Every other target keeps the integer spelling, token for token: these are
// macros rather than functions so the SPIR-V the other targets compile is
// the one they compiled before, and no picture moves there.
// `flutter3d_impeller`'s `gles_language_test.dart` compiles every stage in
// the bundle for that target and hands the text to glslang as GLSL ES 1.00.

#ifndef INT_OPS_GLSL_
#define INT_OPS_GLSL_

#ifdef IMPELLER_TARGET_OPENGLES

/// `clamp(int(t), lo, hi)` for a float [t] and integer bounds. The same
/// answer as truncating first: a bound is a whole number, so truncation
/// toward zero never crosses one.
#define F3D_CLAMP_TRUNC(t, lo, hi) int(clamp((t), float(lo), float(hi)))

/// `max(int(t), lo)`, the same way.
#define F3D_MAX_TRUNC(t, lo) int(max((t), float(lo)))

/// `clamp(v, lo, hi)` for an integer [v].
#define F3D_CLAMP_INT(v, lo, hi) int(clamp(float(v), float(lo), float(hi)))

/// `max(a, b)` and `abs(v)` for integers.
#define F3D_MAX_INT(a, b) int(max(float(a), float(b)))
#define F3D_ABS_INT(v) int(abs(float(v)))

/// `a % b` for `a >= 0` and `b > 0`. The half keeps a quotient that is a
/// whole number from landing a rounding error below it: ES 1.00 lets a
/// division be 2.5 ULP out.
#define F3D_MOD_INT(a, b) ((a) - (b) * int(floor((float(a) + 0.5) / float(b))))

/// `v & 1` for `v >= 0`.
#define F3D_ODD(v) ((v) - 2 * ((v) / 2))

/// `(v >> k) & 1` for `v >= 0` and a literal [k] from one to three.
#define F3D_BIT(v, k) ((v) / F3D_POW2_(k) - 2 * ((v) / (2 * F3D_POW2_(k))))
#define F3D_POW2_(k) ((k) == 1 ? 2 : (k) == 2 ? 4 : 8)

/// `v >> k` for `v >= 0` and a literal [k] from one to three.
#define F3D_SHIFT_DOWN(v, k) ((v) / F3D_POW2_(k))

#else

#define F3D_CLAMP_TRUNC(t, lo, hi) clamp(int(t), lo, hi)
#define F3D_MAX_TRUNC(t, lo) max(int(t), lo)
#define F3D_CLAMP_INT(v, lo, hi) clamp(v, lo, hi)
#define F3D_MAX_INT(a, b) max(a, b)
#define F3D_ABS_INT(v) abs(v)
#define F3D_MOD_INT(a, b) ((a) % (b))
#define F3D_ODD(v) ((v) & 1)
#define F3D_BIT(v, k) (((v) >> (k)) & 1)
#define F3D_SHIFT_DOWN(v, k) ((v) >> (k))

#endif

#endif  // INT_OPS_GLSL_
