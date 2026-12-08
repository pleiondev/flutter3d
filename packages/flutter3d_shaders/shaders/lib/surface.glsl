// Shared material and lighting interface for the lighting models.
//
// flutter_gpu compiles shaders ahead of time into a bundle: there is no runtime
// compilation, so a node-graph material system assembled at run time is
// impossible. Each lighting model is therefore
// its own pre-built fragment shader, and this header is what keeps them
// interchangeable — one identical uniform block, so the Dart binding code never
// needs to know which model is active.
//
// Keep every declaration below byte-identical across models. A member a model
// does not read may be optimized out of the reflected block, which is why the
// Dart side skips absent members instead of failing.
//
// Only include this from a shader that actually reads FragInfo. Declaring the
// block without using it leaves it visible to reflection while the compiled
// shader binds no buffer for it, and binding that phantom block segfaults
// inside Metal. Shaders needing only colour helpers include lib/color.glsl.

#ifndef SURFACE_GLSL_
#define SURFACE_GLSL_

#include <lib/color.glsl>
#include <lib/frag_coord.glsl>
#include <lib/int_ops.glsl>
#include <lib/polygon.glsl>

/// Lights per draw. Must match LightBuffer.maxLights on the Dart side.
///
/// A fixed array with a runtime count, not a shader permutation per light
/// count: turning a light on has to be free, because there is no runtime
/// compilation to fall back on. Verified against the SDK — Impeller keeps
/// `vec4 x[8]` in the compiled Metal struct and reflects the array's base
/// offset, with the std140 stride of 16 bytes.
#define kMaxLights 8

/// How many more lights one draw may be handed — `gfx-74n`.
///
/// **The eight above stay exactly what they were**, which is what keeps this
/// from moving a single recorded frame: a draw with eight lights or fewer runs
/// the loop it has always run, reads the uniform arrays it has always read, and
/// never touches the texture below. The tail is the part that used to be
/// impossible.
///
/// A loop bound rather than a cost. `AccumulateLights` breaks at the draw's own
/// count, so a scene with three lights costs three iterations whatever this
/// says. Twenty-four because the two tables below are `vec4 x[6]` and four
/// lanes fit a `vec4`: two hundred and eight bytes a draw, against the five
/// hundred and twelve the light arrays already cost.
#define kExtraLights 24
#define kTotalLights (kMaxLights + kExtraLights)

#include <lib/light_list.glsl>

uniform FragInfo {
  /// xyz: world position (point and spot). w: type, 0 directional 1 point 2 spot.
  vec4 light_position[kMaxLights];

  /// rgb: linear colour. w: intensity.
  vec4 light_color[kMaxLights];

  /// xyz: the direction the light points, its local -Z. w: range, 0 unbounded.
  vec4 light_direction[kMaxLights];

  /// x: cos(inner cone angle). y: cos(outer cone angle).
  vec4 light_cone[kMaxLights];

  /// rgb: albedo tint applied on top of the texture. w: opacity.
  vec4 base_color;

  /// rgb: emissive factor, already linear. w: flags, summed — one when the
  /// normal map has two channels (x, y) and its z is rebuilt (see
  /// `ApplyNormalMap`), two when the base colour texture holds linear light
  /// and four when the emissive texture does (`TextureColorSpace.linear`,
  /// see `ColorMapToLinear`). They sit here because this was the block's
  /// one unspent lane; nought, every texture sRGB and no normal rebuilt, is
  /// what it held before any of them.
  vec4 emissive;

  /// xyz: camera position in world space, needed for every specular term.
  vec4 camera_position;

  /// x: metallic, y: roughness, z: ambient strength, w: specular strength.
  vec4 material;

  /// x: alpha cutoff (negative when the material is not masked: -1 opaque,
  /// -0.5 blended, -2 hashed; above one the cutoff plus one, drawn as
  /// coverage — `P7`), y: normal scale, z: occlusion strength, w: emissive
  /// strength.
  vec4 material2;

  /// x: exposure, y: active light count, z: index of the shadow-casting light.
  /// w is reserved so adding a frame-wide parameter does not change the offsets
  /// of anything already here.
  vec4 frame_params;

  /// x: one texel of the shadow map, y: how the map stores its depth — the
  /// mode `lib/shadow_storage.glsl` lists, `A2.8` — z: normal offset,
  /// w: strength, zero when shadows are off.
  ///
  /// y was the depth bias once, which no stage read: the cascades' own are in
  /// [shadow_bias], and the lane was free.
  vec4 shadow_params;

  /// World space to the shadow camera's clip space. The first cascade.
  mat4 shadow_matrix;

  /// The second and third cascades. Copies of the first when there is one, so
  /// this block's layout never depends on how many there are.
  mat4 shadow_matrix_far;
  mat4 shadow_matrix_farthest;

  /// x, y: where cascades 0 and 1 end, in metres from the camera. z: how many
  /// cascades there are, 1 to 3. w: one texel of a tile, vertically —
  /// shadow_params.x is one texel of the whole atlas, and with more than one
  /// cascade those differ.
  vec4 shadow_cascades;

  /// rgb: what a surface facing straight up receives from the environment.
  /// w: one when the metal-rough models' diffuse is EON rather than Lambert —
  /// `L8`, `RenderSettings.diffuseModel`; a frame-wide switch in a frame-wide
  /// vector, and the block's offsets stay where four backends agree on them.
  ///
  /// Appended after everything else on purpose: std140 lays a block out in
  /// declaration order, so adding here leaves every offset above unchanged and
  /// the three backends do not have to agree about anything they did not
  /// already agree about.
  vec4 ambient_sky;

  /// rgb: what a surface facing straight down receives — bounce off the ground
  /// rather than the ground itself.
  ///
  /// **w is the directional light's apparent size** — `gfx-15n` — which has
  /// nothing to do with ambient and everything to do with this being the last
  /// unspent component in a block six shaders share. `frame_params.w` was the
  /// slot reserved for a frame-wide parameter and the environment's level
  /// count took it; appending to this block moves offsets four backends have
  /// agreed on. See `shadow.glsl`, which reads it.
  ///
  /// Two colours rather than one is the whole of what makes ambient look like
  /// light instead of like a lifted black level. Outdoors the sky is blue and
  /// bright and the ground is warm and dim, and a flat grey for both leaves
  /// every underside as pale as every upward face — which reads as the model
  /// being flat, and gets blamed on the normals.
  vec4 ambient_ground;

  /// x, y, z: the depth bias of each cascade, in that cascade's own normalized
  /// depth. w: one when the atlas carries what see-through casters let
  /// through and this draw is to be shaded by it, nought otherwise —
  /// `ShadowSettings.translucentCasters`; see `ShadowFactor`.
  ///
  /// `ShadowSettings.bias` is one number and a cascade's depth range is not:
  /// a near cascade is stretched towards the light when a caster stands
  /// further out than its own volume reaches, and the same bias over a longer
  /// range is a longer distance. The renderer converts it per cascade so it
  /// stays the distance it was tuned as; an unstretched cascade gets the
  /// setting unchanged.
  vec4 shadow_bias;

  /// x: the target's rows when its row zero is the bottom of the picture,
  /// zero when it is the top — see `FragCoordFromTop` in `frag_coord.glsl`,
  /// which the shadow kernel's rotation reads through. y: the mip bias every
  /// material map is read with — `R2`: nought, except while a temporal
  /// resolve reconstructs a picture larger than the scene is drawn at, when
  /// the maps are read as sharp as the output they end up in. z: one when
  /// the metal-rough model puts back the energy single scattering loses —
  /// `L1`, `RenderSettings.energyCompensation`. w: the frame's slice of 32
  /// while a temporal resolve runs, minus one otherwise — `S3`, which steps
  /// the soft shadow's rotation by it.
  vec4 target_origin;

  /// x: which debug view replaces the light right of the wipe — `P6`,
  /// `DebugView.code`, nought for none. y: the wipe's column in the target's
  /// pixels; nought is the whole frame. z: the view left of the wipe —
  /// `A5.22`, nought for the light. w: this draw's identity — `A5.21`, see
  /// `DebugIdentity`: the node in its top eleven bits, the material in the
  /// next twelve, and whether the material has a normal map in the lowest,
  /// all below 2^24 so a float holds it exactly.
  ///
  /// Read only by the stages compiled with `F3D_DEBUG_VIEWS`; every other
  /// stage leaves the member unread.
  ///
  /// Appended for the reason `ambient_sky` was: every offset above stays
  /// where the four backends already agree on it.
  vec4 debug_view;

  /// xyz: where the bound reflection probe captured its cube, in scene
  /// space. w: one when the probe's reflections are box-projected — `F1`,
  /// `ReflectionProbeNode.box` — and nought otherwise: the scene's
  /// environment, or a probe with no box, read along the bare direction.
  ///
  /// Appended, with the two after it, for the reason `ambient_sky` was.
  vec4 probe_position;

  /// xyz: the centre of the probe's box, in scene space. w: the box's turn
  /// about +Y, in radians: a room is turned about the vertical, so that is
  /// the one turn a box keeps.
  vec4 probe_box_center;

  /// xyz: half the box's size along its own axes, in metres. w: unused.
  vec4 probe_box_half;

  /// The section cut, `RenderSettings.clipping`: `ClipUniforms`' three
  /// members, read by `ClippedAway` in `clip.glsl`, which says what each
  /// holds.
  ///
  /// **Here and not in a block of their own**, appended for the reason
  /// `ambient_sky` was. A block of its own made a lit stage's tenth uniform
  /// buffer with the mesh vertex stage's two, and WebGPU promises a pipeline
  /// eight; inside FragInfo they cost no binding. Declared in every variant,
  /// the opaque ones too, so the block's layout stays one; only the stages
  /// that may discard read them.
  vec4 clip_params;
  vec4 clip_planes[6];
  mat4 clip_box;
}
frag_info;

#ifndef F3D_OPAQUE
#define F3D_CLIP_BLOCK frag_info
#include <lib/clip.glsl>
#endif

/// [d] corrected for the parallax of the bound probe's box — `F1`.
///
/// A probe's cube is the room seen from one point, and read along [d] alone
/// it shows the wall that point sees in that direction, wherever the
/// fragment stands. With a box, the ray from the fragment along [d] is
/// followed to the box's wall, and the cube is read towards where it hits,
/// from where the probe captured: a floor's reflection shows the wall
/// behind it in place rather than the wall behind the probe. Outside the
/// box, or with no box, [d] comes back as it went in.
vec3 ProbeBoxDirection(vec3 position, vec3 d) {
  if (frag_info.probe_position.w <= 0.0) return d;
  float turn = frag_info.probe_box_center.w;
  float c = cos(turn);
  float s = sin(turn);
  // Into the box's own frame: scene space turned back by its turn.
  vec3 p = position - frag_info.probe_box_center.xyz;
  p = vec3(c * p.x - s * p.z, p.y, s * p.x + c * p.z);
  vec3 r = vec3(c * d.x - s * d.z, d.y, s * d.x + c * d.z);
  vec3 h = frag_info.probe_box_half.xyz;
  if (any(greaterThan(abs(p), h))) return d;
  // Never a division by nought: a lane along no axis reaches its wall at
  // a distance far past the others.
  vec3 safe = r + vec3(equal(r, vec3(0.0))) * 1e-6;
  vec3 far = max((h - p) / safe, (-h - p) / safe);
  float t = max(min(min(far.x, far.y), far.z), 0.0);
  vec3 hit = p + r * t;
  vec3 o = frag_info.probe_position.xyz - frag_info.probe_box_center.xyz;
  o = vec3(c * o.x - s * o.z, o.y, s * o.x + c * o.z);
  vec3 local = hit - o;
  // Back out to scene space: turned forward by the box's turn.
  return vec3(c * local.x + s * local.z, local.y, -s * local.x + c * local.z);
}

/// The bias a material map is read with — see `target_origin.y`.
float MaterialLodBias() { return frag_info.target_origin.y; }

/// The noise a hashed material's alpha is compared with, in [0, 1), at
/// [scenePosition] — `gfx-16n`, readiness review §2.1.14.
///
/// **On the world, not on scene space.** [cutoff] is the hashed sentinel,
/// -2 less the scene's origin in the noise's own cells, each below 128 —
/// `Renderer._hashedCutoffAt` packs them — so the cell a fragment falls in
/// is counted from where the world starts, and `Scene.shiftOrigin` leaves
/// every speck where it was. The noise repeats every 128 cells (eight
/// metres), which is what lets the origin travel in so few numbers.
///
/// **And on numbers a float holds exactly.** The cells are wrapped to
/// [0, 128) by a power of two, which divides without rounding, before the
/// hash sees them. The old `fract(sin(x) · 43758)` met x near 1e5 and was a
/// different number on each GPU's `sin`; this one multiplies, adds and takes
/// `fract` of values under a few hundred (Hoskins' `hash13`).
///
/// Sixteen cells per metre is the whole tuning: finer than the texture's own
/// detail and the noise disappears into aliasing, coarser and the leaf
/// breaks into blotches — about a centimetre of grain at a metre away.
/// `depth_predraw.frag` keeps a copy, to the operation.
float HashedAlphaNoise(vec3 scenePosition, float cutoff) {
  float key = -2.0 - cutoff;
  vec3 origin = vec3(floor(key / 16384.0), mod(floor(key / 128.0), 128.0),
                     mod(key, 128.0));
  vec3 cell = mod(floor(scenePosition * 16.0) + origin, 128.0);
  vec3 p3 = fract(cell * 0.1031);
  p3 += dot(p3, p3.zyx + 31.32);
  return fract((p3.x + p3.y) * p3.z);
}

/// The maps a lit material reads, by the index [MapUv] takes — `C8`. The
/// order `LayerInfo.uv_transform` keeps them in, and `MaterialMap`'s on the
/// Dart side.
#define kMapBaseColor 0
#define kMapMetallicRoughness 1
#define kMapNormal 2
#define kMapOcclusion 3
#define kMapEmissive 4

/// Where map [slot] is read — `C8`, `KHR_texture_transform` at the sampler.
///
/// **A macro everywhere but the one stage that has the matrices.** A stage
/// that defines `F3D_TEXTURE_TRANSFORM` supplies [MapUv] and [MapMatrix] from
/// a block of its own; every other stage reads each map at the vertex's own
/// coordinate, and the macro leaves its source exactly what it was, so none of
/// them compiles to anything new.
#ifdef F3D_TEXTURE_TRANSFORM
vec2 MapUv(int slot);

/// The 2×2 part of map [slot]'s transform: x and y its first row, z and w
/// its second.
vec4 MapMatrix(int slot);
#else
#define MapUv(slot) v_texcoord
#endif

uniform sampler2D base_color_texture;

/// Everything about the surface that does not depend on which light is being
/// evaluated, resolved once per fragment.
struct Surface {
  vec3 albedo;      // linear, already tinted
  float alpha;      // opacity after texture, tint and vertex colour
  vec3 n;           // unit normal, perturbed by the normal map when there is one
  vec3 v;           // unit direction to the camera
  float n_dot_v;
  float metallic;
  float roughness;  // perceptual
  float occlusion;  // 1 means unoccluded
  vec3 emissive;    // linear, added after shading
  vec3 ambient;     // hemispheric, already scaled by the scene's strength
  float exposure;
};

/// One light's contribution geometry, recomputed per light per fragment.
struct LightSample {
  vec3 l;           // unit direction to the light
  vec3 h;           // unit half vector
  vec3 radiance;    // colour * intensity * attenuation
  float n_dot_l;
  float n_dot_h;
  float v_dot_h;

  /// One when the specular below is already integrated over the light —
  /// `L7`, a rectangle under a model that defines `F3D_LTC` — and nought
  /// otherwise. Then `ltc.x` is the GGX lobe over the rectangle, `ltc.y` the
  /// fitted norm and `ltc.z` the Fresnel term; see `LtcRectangle`.
  float integrated;
  vec3 ltc;

  /// `LightNode.radius`: how far a sphere light widens the specular lobe, its
  /// radius over twice its distance, and nought for every other light. A
  /// model that reads it lowers the peak as much, so a larger bulb spreads
  /// the same light wider rather than adding to it.
  float spread;
};

/// The flags in `frag_info.emissive.w` that say a colour slot's texture
/// holds linear light — `TextureColorSpace.linear` on the Dart side.
#define kColorMapBaseColor 2.0
#define kColorMapEmissive 4.0

/// [texel], read from the colour slot whose flag is [flag], in linear light:
/// decoded from sRGB, as every authored texture is, unless the texture was
/// uploaded as linear light — a video frame, a render of the engine's own —
/// which is read as it stands rather than decoded a second time.
///
/// A choice between two values rather than a blend, so a slot holding an
/// sRGB texture computes the very bits `SrgbToLinear` always gave it.
vec3 ColorMapToLinear(vec3 texel, float flag) {
  bool linearLight = mod(floor(frag_info.emissive.w / flag), 2.0) > 0.5;
  return linearLight ? texel : SrgbToLinear(texel);
}

Surface ReadSurface() {
  Surface s;

  vec4 texel = texture(base_color_texture, MapUv(kMapBaseColor), MaterialLodBias());
  // Vertex colour is authored linear per the glTF spec, unlike the base colour
  // texture and the tint, which are sRGB — the texture unless it says it holds
  // linear light (`ColorMapToLinear`).
  s.albedo = ColorMapToLinear(texel.rgb, kColorMapBaseColor) *
             SrgbToLinear(frag_info.base_color.rgb) *
             v_color.rgb;
  s.alpha = texel.a * frag_info.base_color.a * v_color.a;
  // `L5`: the albedo buffer carries it, for the indirect light.
  g_albedo = s.albedo;

  // Alpha masking, glTF's third alpha mode. A negative cutoff means the
  // material is opaque or blended, and discard would then be wrong rather than
  // merely unnecessary. Doing it before anything else is deliberate: a
  // discarded fragment should not pay for the lighting loop.
  //
  // **A cutoff below -1.5 is the fourth mode: hashed** — `gfx-16n`. The
  // sentinel rides in the same component because the alternative is a second
  // number in a block six shaders share, and -1 already meant "not masked";
  // anything more negative was free. See [MaterialAlphaMode.hashed].
  float cutoff = frag_info.material2.x;
  if (cutoff > 1.0) {
    // **Coverage instead of a cut — `P7`.** One above the cutoff says the
    // pass multisamples and turns this fragment's alpha into the share of
    // samples it covers, so nothing is discarded: the alpha is sharpened to
    // run from nought to one across about a pixel either side of the cutoff,
    // and the resolve smooths the edge as it smooths a triangle's. Unsharpened,
    // a texture's soft alpha would cover half the samples of every pixel it
    // fades across and draw a screen door. Branched on a uniform, so the
    // derivative is taken in uniform control flow, as WGSL requires.
    float edge = cutoff - 1.0;
    s.alpha = clamp((s.alpha - edge) / max(fwidth(s.alpha), 1e-4) + 0.5,
                    0.0, 1.0);
  }
#ifdef F3D_OPAQUE
  // **The opaque variant, `A1.2`: the cut was made before this stage ran.**
  // A masked or hashed draw reaches it only through the depth pre-draw
  // (`depth_predraw.frag`), which discarded what this would have, and this
  // draw's `equal` test passes only where the pre-draw wrote. So nothing
  // here may `discard` — that is the point of the variant — and what is left
  // is what the cut left: a mask's survivor is opaque, a hash's keeps its
  // alpha, as below.
  else if (cutoff >= 0.0) {
    s.alpha = 1.0;
  }
#else
  else if (cutoff >= 0.0) {
    if (s.alpha < cutoff) discard;
    // What survives the cut is a surface, and opaque: the texture's alpha has
    // done its work. Written as it was, it went into the frame's alpha, and
    // whatever read the frame as premultiplied — a golden's capture — divided
    // the colour by it and lit the inside of every leaf towards its rim.
    s.alpha = 1.0;
  } else if (cutoff < -1.5) {
    // **Stochastic instead of a threshold.** A leaf texture at 40% opacity is
    // either entirely there or entirely gone under a fixed cutoff, so a fern
    // comes out as a hard-edged cardboard cut-out; sorting would fix it and
    // costs a sort per frame and a draw per layer. Comparing against noise
    // instead keeps 40% of the *pixels*, which resolves as 40% opacity to
    // anything that averages several of them — a higher-resolution target,
    // a downsample, a person standing back.
    //
    // **Hashed on world position, not on the screen.** Screen-space noise is
    // one line shorter and swims: the pattern stays put while the object
    // moves through it, so a moving branch sparkles. Anchoring it to where
    // the surface *is* means a given speck of leaf keeps its verdict from
    // frame to frame, and the camera moving changes nothing.
    //
    // On the world, not on scene space: `HashedAlphaNoise` takes the origin
    // out of the cutoff, so a shift of the origin keeps every speck.
    if (s.alpha < HashedAlphaNoise(v_world_position, cutoff)) discard;
  }
  // The section cut, beside the mask's and after the texel, so the sample's
  // derivatives are taken before any fragment of the quad leaves. What it
  // takes away is gone from the colour, the surface buffer and the lights.
  if (ClippedAway(v_world_position)) discard;
#endif
  // **Between -1 and nought is the blend mode**, which `WriteSurface` weights
  // by its alpha: see [g_premultiply]. The engine writes -0.5 for it, -1 for
  // opaque; neither is masked, and only the blend's source is premultiplied.
  g_premultiply = cutoff < 0.0 && cutoff > -0.75;

  s.n = normalize(v_normal);
  // The back of a double-sided surface is lit from its own side: glTF asks
  // for the normal to be reversed there, and without it the underside of a
  // cloth turned to the sun reads n·l below zero and stays unlit. Only a
  // double-sided material ever draws a back face, since everything else has
  // them culled.
  if (!gl_FrontFacing) s.n = -s.n;
#ifdef F3D_NO_FOG
  // The stages without the fog block — shadows and the id pass — light
  // nothing, and keep the eye's point.
  s.v = normalize(frag_info.camera_position.xyz - v_world_position);
#else
  // `P7`: against the view axis through an orthographic lens, where the
  // eye's point is only where the camera was put.
  s.v = TowardsEye();
#endif
  // Clamped away from zero: a grazing view direction otherwise divides by zero
  // in the specular visibility term.
  s.n_dot_v = max(dot(s.n, s.v), 1e-4);

  s.metallic = clamp(frag_info.material.x, 0.0, 1.0);
  s.roughness = clamp(frag_info.material.y, 0.02, 1.0);
  // Hemispheric: the sky above, the ground below, blended by which way this
  // surface faces. `material.z` stays the overall strength, so the two are
  // separable — a scene dims its ambient without changing its colour, which is
  // what the one control used to do on its own.
  //
  // The blend runs on the geometric normal deliberately, before
  // `ApplyMaterialMaps` perturbs it. A normal map describes millimetres of
  // surface relief, and ambient of this kind describes which half of the world
  // a face can see; letting bump detail swing it makes a brick wall's mortar
  // lines pick up sky and reads as noise.
  s.ambient = mix(frag_info.ambient_ground.rgb, frag_info.ambient_sky.rgb,
                  s.n.y * 0.5 + 0.5) *
              frag_info.material.z;
  s.exposure = max(frag_info.frame_params.x, 0.0);

  // Neutral until ApplyMaterialMaps says otherwise, so a model that samples no
  // maps still has a complete surface.
  s.occlusion = 1.0;
  s.emissive = vec3(0.0);

  return s;
}

int LightCount() {
#ifdef F3D_NO_LIGHT_LIST
  return F3D_CLAMP_TRUNC(frag_info.frame_params.y + 0.5, 0, kMaxLights);
#else
  // `L6`: the tail is the cell's, when the draw reads one.
  float tail = light_list_info.list.x;
  if (Clustered()) {
    FindCluster(v_world_position);
    tail = g_cluster_count;
  }
  return F3D_CLAMP_TRUNC(frag_info.frame_params.y + 0.5, 0, kMaxLights) +
      F3D_CLAMP_TRUNC(tail + 0.5, 0, kExtraLights);
#endif
}

/// Whether light [index] carries a shadow — `gfx-74n`.
///
/// Only the first eight do. The cube atlas holds six rows and the slot table is
/// eight entries wide, so a light from the list has no row to read and asking
/// for one would index past the table. That is a real limit and the right one:
/// the eight a draw keeps in its slots are the eight ranked most relevant to
/// it, which is exactly the set worth a shadow map.
bool LightHasShadow(int index) { return index < kMaxLights; }

/// Distance attenuation for a punctual light, following the glTF spec.
///
/// Inverse square with an optional range window. The window is what stops a
/// lamp with a declared range from contributing a faint haze across the whole
/// scene, which matters far more once there are eight of them.
float PunctualAttenuation(float distance, float range) {
  float attenuation = 1.0 / max(distance * distance, 1e-4);
  if (range > 0.0) {
    float ratio = distance / range;
    float window = clamp(1.0 - ratio * ratio * ratio * ratio, 0.0, 1.0);
    attenuation *= window * window;
  }
  return attenuation;
}

/// One edge of Lambert's sum, from [a] to [b], neither of which need be a
/// unit vector: the angle between them times how much their plane leans into
/// [n].
float LambertEdge(vec3 a, vec3 b, vec3 n) {
  // Normalised with a floor rather than `normalize`: a corner exactly at the
  // shading point, or a horizon crossing that lands there, is a zero vector,
  // and `normalize` of that is a NaN that spreads to the whole pixel and then
  // to the bloom. A zero vector here subtends nothing, which is the answer.
  vec3 ua = a / max(length(a), 1e-12);
  vec3 ub = b / max(length(b), 1e-12);
  // Clamped before the `acos`: two nearly parallel edge directions can give a
  // dot a hair past one through rounding alone, and `acos` of that is the same
  // NaN.
  float angle = acos(clamp(dot(ua, ub), -1.0, 1.0));
  vec3 axis = cross(ua, ub);
  float len = length(axis);
  // A degenerate edge — the shading point lies on the line through it —
  // subtends nothing.
  return len > 1e-6 ? angle * dot(axis, n) / len : 0.0;
}

/// How much of [s]'s sky a rectangle covers, weighted by the cosine —
/// `gfx-77n`.
///
/// **Exact, not fitted.** This is Lambert's own form factor for a polygon, from
/// 1760: for each edge, the angle it subtends at the shading point times how
/// much the edge's plane leans into the surface normal. Summed over the edges
/// and halved, it is the integral of `cos θ` over the polygon's projection on
/// the sphere — the quantity a punctual light approximates with a single
/// `n · l`. So there is no table to ship and nothing to fit: the usual
/// linearly-transformed-cosine approach exists to make the *specular* lobe
/// tractable, and buys nothing here.
///
/// **Clipped to the horizon first.** Lambert's sum is signed: a part of the
/// panel below the surface's horizon counts with a negative cosine and cancels
/// light from the part above it, so a panel standing on the horizon read
/// nought where half of it lights the surface. Irradiance wants the clamped
/// cosine, and for a polygon that means cutting away what lies below before
/// summing. A convex quadrilateral cut by a plane leaves one polygon with at
/// most one edge leaving the hemisphere and one entering it, so the cut is the
/// four edges trimmed where they cross plus one edge along the horizon from
/// the exit back to the entry, with no list of vertices to build.
///
/// Returns irradiance over radiance, so a surface facing a rectangle that fills
/// its whole sky gets π, the same as a uniform hemisphere. [corners] are the
/// four vertices in order, relative to the shading point.
///
/// **The rectangle emits along `cross(halfWidth, halfHeight)`**, and with the
/// corners wound as `SampleLight` winds them the sum comes out *negative* on
/// that side, so the negation below is the convention rather than a fix. It was
/// measured rather than derived: the first version returned `+total * 0.5`, and
/// against the reference integration it read nought where the answer was 0.349
/// and 1.02 where the answer was nought — the two failures a flipped winding
/// produces, and between them they name the sign with no room left to argue.
float RectangleFormFactor(F3D_CORNERS4(corners), vec3 n) {
  float total = 0.0;
  vec3 exit = vec3(0.0);
  vec3 entry = vec3(0.0);
  for (int i = 0; i < 4; i++) {
    vec3 a = F3D_CORNER(corners, i);
    vec3 b = F3D_CORNER(corners, i == 3 ? 0 : i + 1);
    float ha = dot(a, n);
    float hb = dot(b, n);
    // Where the edge meets the horizon; used only when it crosses it, and then
    // the two heights differ in sign, so the division is safe.
    float d = ha - hb;
    vec3 q = a + (b - a) * (abs(d) > 1e-12 ? ha / d : 0.0);
    bool aAbove = ha > 0.0;
    bool bAbove = hb > 0.0;
    total += aAbove || bAbove
                 ? LambertEdge(aAbove ? a : q, bAbove ? b : q, n)
                 : 0.0;
    exit = aAbove && !bAbove ? q : exit;
    entry = !aAbove && bAbove ? q : entry;
  }
  // The horizon edge closing the cut, from where the outline left the
  // hemisphere to where it came back. Nothing when it never crossed: both are
  // still zero and a zero vector subtends nothing.
  total += LambertEdge(exit, entry, n);
  // Clamped: a surface on the panel's dark side sees the outline wound the
  // other way, and the clipped sum comes out negative. `SampleLight` tests the
  // side as well, before any of this is paid for.
  return max(-total * 0.5, 0.0);
}

/// [RectangleFormFactor] over an octagon — `F18`'s disc, eight corners
/// wound as the rectangle's four. Convex as the rectangle is, so the same
/// cut holds: one edge leaving the hemisphere, one entering it, and one
/// along the horizon closing it.
float OctagonFormFactor(F3D_CORNERS8(corners), vec3 n) {
  float total = 0.0;
  vec3 exit = vec3(0.0);
  vec3 entry = vec3(0.0);
  for (int i = 0; i < 8; i++) {
    vec3 a = F3D_CORNER(corners, i);
    vec3 b = F3D_CORNER(corners, i == 7 ? 0 : i + 1);
    float ha = dot(a, n);
    float hb = dot(b, n);
    float d = ha - hb;
    vec3 q = a + (b - a) * (abs(d) > 1e-12 ? ha / d : 0.0);
    bool aAbove = ha > 0.0;
    bool bAbove = hb > 0.0;
    total += aAbove || bAbove
                 ? LambertEdge(aAbove ? a : q, bAbove ? b : q, n)
                 : 0.0;
    exit = aAbove && !bAbove ? q : exit;
    entry = !aAbove && bAbove ? q : entry;
  }
  total += LambertEdge(exit, entry, n);
  return max(-total * 0.5, 0.0);
}

/// How far out an octagon's corners sit, in the disc's radii, for the
/// octagon to have the disc's area: `sqrt(π / (2√2))`. An octagon inscribed
/// in the disc would be a tenth dimmer.
#define kDiscOctagonScale 1.0539073

/// Where on the rectangle the specular lobe is really looking — `gfx-77n`.
///
/// **The representative point, which is an approximation, unlike the diffuse
/// above.** The mirror direction leaves the surface and either hits the panel
/// or misses it; the closest point of the panel to that ray is treated as a
/// punctual light standing in for the whole rectangle. It is the standard
/// cheap answer and its one visible property is the one the row asked for: as
/// the view moves the closest point slides along the panel, so the highlight
/// is a streak with the panel's own shape and orientation rather than a dot.
///
/// What it does not do is widen the lobe by the panel's solid angle, so a
/// rough surface under a large panel is a little darker than a full integration
/// would make it. That is a known error of this method and not a bug in this
/// transcription; the fix is the fitted table this function exists to avoid.
vec3 RectangleClosestPoint(vec3 centre, vec3 halfWidth, vec3 halfHeight,
                           vec3 world, vec3 mirror) {
  vec3 n = cross(halfWidth, halfHeight);
  float nLen = length(n);
  // A panel with no area has no surface to find a point on; its centre is the
  // only answer that is not a division by zero.
  if (nLen < 1e-12) return centre;
  n /= nLen;

  vec3 toPlane = centre - world;
  float denom = dot(mirror, n);
  vec3 onPlane;
  // Parallel to the panel, or pointing away from it: the ray never lands, so
  // the nearest thing to it is the centre projected back, which keeps the
  // highlight on the panel instead of sending it to infinity.
  if (abs(denom) < 1e-5) {
    onPlane = toPlane - n * dot(toPlane, n);
  } else {
    float t = dot(toPlane, n) / denom;
    onPlane = t > 0.0 ? mirror * t : toPlane - n * dot(toPlane, n);
  }

  // Clamped into the rectangle in its own axes. Dividing by the squared length
  // turns a projection into a coordinate in units of the half-extent, so the
  // clamp is against one either way round.
  vec3 offset = onPlane - toPlane;
  float wLen2 = max(dot(halfWidth, halfWidth), 1e-12);
  float hLen2 = max(dot(halfHeight, halfHeight), 1e-12);
  float u = clamp(dot(offset, halfWidth) / wLen2, -1.0, 1.0);
  float v = clamp(dot(offset, halfHeight) / hLen2, -1.0, 1.0);
  return centre + halfWidth * u + halfHeight * v;
}

/// [RectangleClosestPoint] for a disc (an ellipse, when its two half-axes
/// differ) — `F18`: the point clamped radially into it, so the highlight is
/// round where the panel's is square.
vec3 DiscClosestPoint(vec3 centre, vec3 halfWidth, vec3 halfHeight,
                      vec3 world, vec3 mirror) {
  vec3 n = cross(halfWidth, halfHeight);
  float nLen = length(n);
  if (nLen < 1e-12) return centre;
  n /= nLen;
  vec3 toPlane = centre - world;
  float denom = dot(mirror, n);
  vec3 onPlane;
  if (abs(denom) < 1e-5) {
    onPlane = toPlane - n * dot(toPlane, n);
  } else {
    float t = dot(toPlane, n) / denom;
    onPlane = t > 0.0 ? mirror * t : toPlane - n * dot(toPlane, n);
  }
  vec3 offset = onPlane - toPlane;
  float wLen2 = max(dot(halfWidth, halfWidth), 1e-12);
  float hLen2 = max(dot(halfHeight, halfHeight), 1e-12);
  vec2 uv = vec2(dot(offset, halfWidth) / wLen2, dot(offset, halfHeight) / hLen2);
  float r = length(uv);
  uv = r > 1.0 ? uv / r : uv;
  return centre + halfWidth * uv.x + halfHeight * uv.y;
}

#ifdef F3D_LTC
#include <lib/ltc.glsl>

#ifdef F3D_LAYERED
/// The corners of the rectangle [SampleLight] resolved last, relative to the
/// shading point — `M1`. The clear coat integrates its own lobe over the same
/// panel with its own normal and roughness, and those live in `pbr.glsl`,
/// after this file; the loop shades each light straight after sampling it,
/// so this is always the light being shaded.
F3D_CORNERS4(g_rect_corners);

/// Whether that light was a disc, whose corners are [g_disc_corners]
/// instead — `F18`.
bool g_disc = false;
F3D_CORNERS8(g_disc_corners);
#endif  // F3D_LAYERED
#endif  // F3D_LTC

#ifdef F3D_LIGHT_TYPE_HOOK
/// Told every light's type code and its row's last vec4 before it is
/// sampled: whether a plugin's light (a code from 16 up) is one the stage
/// lights. Defined by a material lit by the standard model that declares a
/// plugin's light type — see `lib/pbr.glsl`'s injection points.
bool F3dLightTypeHook(float code, vec4 params);
#endif

/// Resolves light [index] against the surface.
///
/// Returns `n_dot_l == 0` for anything that contributes nothing — behind the
/// surface, out of range, outside the spot cone, the dark face of a panel — so
/// a model can skip it with one test instead of repeating the classification.
LightSample SampleLight(int index, Surface s) {
  LightSample light;
  light.integrated = 0.0;
  light.ltc = vec3(0.0);
  light.spread = 0.0;

  vec4 position;
  vec4 color;
  vec4 direction;
  vec4 cone;
  if (index < kMaxLights) {
    position = frag_info.light_position[index];
    color = frag_info.light_color[index];
    direction = frag_info.light_direction[index];
    cone = frag_info.light_cone[index];
  } else {
#ifdef F3D_NO_LIGHT_LIST
    // Unreachable: `LightCount` stops at the slots without a list.
    position = vec4(0.0);
    color = vec4(0.0);
    direction = vec4(0.0);
    cone = vec4(0.0);
#else
    // A row of the light list — `gfx-74n`. Sampled at texel centres so a
    // driver's rounding cannot land a fetch on a neighbour, and the four texels
    // across the row are the same four vectors the arrays above hold.
    int slot = index - kMaxLights;
    // `L6`: from the cell rather than the draw's own tail, and a light the
    // slots already hold is skipped by its intensity, as a faded one is.
    bool clustered = Clustered();
    float listRow = clustered ? ClusterRow(slot) : LightListRow(slot);
    float v = (listRow + 0.5) * light_list_info.list.z;
    float u = light_list_info.list.y;
    // `textureLod` and not `texture`, for `shadow.glsl`'s own reason: `index`
    // reaches this branch through a function parameter, so a WGSL backend
    // cannot see that every invocation of a draw walks the same light count
    // and refuses the implicit derivative as possibly non-uniform. The atlas
    // has one level, so naming it directly changes no pixel.
    position = textureLod(light_list_texture, vec2(0.5 * u, v), 0.0);
    color = textureLod(light_list_texture, vec2(1.5 * u, v), 0.0);
    direction = textureLod(light_list_texture, vec2(2.5 * u, v), 0.0);
    cone = textureLod(light_list_texture, vec2(3.5 * u, v), 0.0);
    // The intensity and not the colour, for `LightBuffer._pack`'s own reason:
    // the same multiply here, and only one of them is a number nobody authored.
    color.w *= clustered ? (InSlots(listRow) ? 0.0 : 1.0) : LightListScale(slot);
#endif  // F3D_NO_LIGHT_LIST
  }

  float type = position.w;
  // `LightNode.radius`, which a point light carries in the cone it has no
  // use for. Read before a plugin's light is lit as a point, so its own
  // numbers in that vector are never taken for a radius.
  float sphere = type > 0.5 && type < 1.5 ? max(cone.x, 0.0) : 0.0;

#ifdef F3D_LIGHT_TYPE_HOOK
  // Version 3 of the material language: a material lit by the standard
  // model that declares a plugin's light type, or reads the light's row, is
  // told every light's row, and a plugin's light it declares is lit as a
  // point at its row's position, its own numbers in the row's last vec4.
  if (F3dLightTypeHook(type, cone) && type > 15.5) type = 1.0;
#endif

  // **A plugin's light type leaves first.** Codes from 16 up are handed to a
  // `LightTypeHook` once per renderer; its own hook packed the row and its own
  // lighting model reads it, with a falloff this loop does not know. Read here
  // it would pass for a panel, so it gives nothing, as a light on the surface
  // does below.
  if (type > 15.5) {
    light.l = s.n;
    light.h = s.n;
    light.radiance = vec3(0.0);
    light.n_dot_l = 0.0;
    light.n_dot_h = 0.0;
    light.v_dot_h = 0.0;
    return light;
  }

  // **The rectangle leaves before `aim` is taken — `gfx-77n`.** For every other
  // kind `direction.xyz` is a unit vector saying which way the light points;
  // for this one it is an edge of the panel, with its length carrying half the
  // width, and normalising it here would quietly throw the size away.
  if (type > 2.5) {
    vec3 halfWidth = direction.xyz;
    vec3 halfHeight = cone.xyz;
    vec3 toCentre = position.xyz - v_world_position;
    // `F18`: a tube is the rectangle it shows this point, its length along
    // its axis by its diameter across, turned about the axis to face the
    // point; `cone.x` is its radius. Turned so, its face is towards the
    // point from every side, so it is never behind.
    bool tube = type > 3.5 && type < 4.5;
    // And a disc, code 5, an ellipse on the same two half-axes the panel
    // has, integrated as the octagon of its own area.
    bool disc = type > 4.5;
    if (tube) {
      vec3 across = cross(halfWidth, toCentre);
      float acrossLength = length(across);
      halfHeight =
          acrossLength > 1e-9 ? across * (cone.x / acrossLength) : vec3(0.0);
    }

    F3D_CORNERS4(corners);
    F3D_SET_CORNER(corners, 0, toCentre - halfWidth - halfHeight);
    F3D_SET_CORNER(corners, 1, toCentre + halfWidth - halfHeight);
    F3D_SET_CORNER(corners, 2, toCentre + halfWidth + halfHeight);
    F3D_SET_CORNER(corners, 3, toCentre - halfWidth + halfHeight);

    // **The panel emits from one face only**, and a point on the other side
    // gets nothing: the room above a ceiling panel, the outside of the wall a
    // window is set in. Tested here rather than left to the signs below,
    // because the specular's vector form factor keeps the same orientation
    // from either side of the panel, so a surface behind it facing away read
    // as lit as one in front facing it.
    bool behind = !tube && dot(toCentre, cross(halfWidth, halfHeight)) >= 0.0;

    // The cosine-weighted solid angle, which takes the place `n · l` holds for
    // a punctual light: the loop multiplies the shading by `n_dot_l`, so
    // putting the exact integral here makes the diffuse term exact rather than
    // sampled. See [RectangleFormFactor].
    float formFactor = behind ? 0.0 : RectangleFormFactor(corners, s.n);
    F3D_CORNERS8(octagon);
    if (disc) {
      for (int k = 0; k < 8; k++) {
        float angle = float(k) * 0.78539816;
        F3D_SET_CORNER(octagon, k,
                       toCentre + (halfWidth * cos(angle) +
                                   halfHeight * sin(angle)) *
                                      kDiscOctagonScale);
      }
      formFactor = behind ? 0.0 : OctagonFormFactor(octagon, s.n);
    }

    // Radiance rather than intensity: `intensity` means the same thing for
    // every kind of light, so a panel's is spread over its own area here.
    // Enlarging a window at a fixed rating then dims it per square metre and
    // leaves the room as bright, which is what the number is supposed to mean.
    float area =
        length(cross(halfWidth, halfHeight)) * (disc ? 3.14159265 : 4.0);
    float radiance = area > 1e-9 ? 1.0 / area : 0.0;

    // The range window only. A punctual light needs the inverse square as
    // well; the form factor already contains it, because a panel twice as far
    // away subtends a quarter of the sky.
    float distance = length(toCentre);
    if (direction.w > 0.0) {
      float ratio = distance / direction.w;
      float window = clamp(1.0 - ratio * ratio * ratio * ratio, 0.0, 1.0);
      radiance *= window * window;
    }

    vec3 mirror = reflect(-s.v, s.n);
    vec3 representative =
        disc ? DiscClosestPoint(position.xyz, halfWidth, halfHeight,
                                v_world_position, mirror)
             : RectangleClosestPoint(position.xyz, halfWidth, halfHeight,
                                     v_world_position, mirror);
    vec3 toPoint = representative - v_world_position;
    float pointDistance = length(toPoint);
    light.l = pointDistance > 1e-6 ? toPoint / pointDistance : s.n;

    light.h = normalize(light.l + s.v);
    light.n_dot_l = formFactor;
    light.n_dot_h = max(dot(s.n, light.h), 0.0);
    light.v_dot_h = max(dot(s.v, light.h), 0.0);
    light.radiance = color.rgb * color.w * radiance;
#ifdef F3D_LTC
    // `L7`: the specular over the whole panel rather than at one point of
    // it. The diffuse keeps the exact form factor above.
    light.integrated = 1.0;
    light.ltc = disc ? LtcOctagon(s.n, s.v, s.roughness, octagon)
                     : LtcRectangle(s.n, s.v, s.roughness, corners);
#ifdef F3D_LAYERED
    // Kept for the clear coat's own integral; see [g_rect_corners].
    g_rect_corners = corners;
    g_disc = disc;
    if (disc) g_disc_corners = octagon;
#endif
#endif
    return light;
  }

  vec3 aim = normalize(direction.xyz);
  float attenuation = 1.0;
  // Where the specular reads the light from: the centre, except for a sphere.
  vec3 glint = vec3(0.0);
  bool isSphere = false;

  if (type < 0.5) {
    // Directional: no position, no falloff. The direction to the light is the
    // reverse of the direction it points.
    light.l = -aim;
  } else {
    vec3 toLight = position.xyz - v_world_position;
    float distance = length(toLight);
    // A light exactly on the surface has no direction; treat it as contributing
    // nothing rather than producing a NaN that spreads through the frame.
    if (distance < 1e-6) {
      light.l = s.n;
      light.h = s.n;
      light.radiance = vec3(0.0);
      light.n_dot_l = 0.0;
      light.n_dot_h = 0.0;
      light.v_dot_h = 0.0;
      return light;
    }
    light.l = toLight / distance;
    attenuation = PunctualAttenuation(distance, direction.w);

    if (sphere > 0.0) {
      // **A sphere's highlight is where its surface comes nearest the mirror
      // direction** (Karis, "Real Shading in Unreal Engine 4", 2013), so the
      // specular reads the light from that point and its lobe is widened by
      // the angle the sphere subtends. The diffuse keeps the centre.
      vec3 mirror = reflect(-s.v, s.n);
      vec3 toRay = dot(toLight, mirror) * mirror - toLight;
      vec3 nearest =
          toLight + toRay * clamp(sphere / max(length(toRay), 1e-6), 0.0, 1.0);
      glint = normalize(nearest);
      isSphere = true;
      light.spread = clamp(sphere / (2.0 * distance), 0.0, 1.0);
    }

    if (type > 1.5) {
      // Spot: a ramp between the two cone cosines, squared, as
      // KHR_lights_punctual's reference falloff is. The Dart side already
      // guarantees the denominator is non-zero.
      float cosAngle = dot(aim, -light.l);
      float ramp = clamp((cosAngle - cone.y) / (cone.x - cone.y), 0.0, 1.0);
      attenuation *= ramp * ramp;
    }
  }

  light.n_dot_l = max(dot(s.n, light.l), 0.0);
  // A sphere's direction is the point the specular reads, as a panel's is,
  // and its `n_dot_l` the centre's.
  if (isSphere) light.l = glint;
  light.h = normalize(light.l + s.v);
  light.n_dot_h = max(dot(s.n, light.h), 0.0);
  light.v_dot_h = max(dot(s.v, light.h), 0.0);
  light.radiance = color.rgb * color.w * attenuation;

  return light;
}

/// How much of light [index] reaches this fragment, defined by each fragment
/// shader.
///
/// A prototype rather than a call into shadow.glsl, because the models that
/// sample no shadow map must not declare its sampler — the compiler would drop
/// the slot and leave the engine binding one that is not there. A lit model
/// returns `ShadowFactor(...)`; an unlit one returns 1.
float LightVisibility(Surface s, LightSample light, int index);

/// What the see-through casters between the sun and this fragment let
/// through, per channel — `ShadowSettings.translucentCasters`. Set by
/// `ShadowFactor` for the light it shadows and reset to one before every
/// light, so a model that samples no shadow map, and every light but the
/// sun, leaves it white. A colour beside the visibility rather than folded
/// into it, because visibility is one number in every model and coloured
/// light is not.
vec3 light_transmittance = vec3(1.0);

/// A model's per-light term, defined by each fragment shader.
///
/// A prototype here and the definition in the model is what lets the loop below
/// be written once. The alternative — repeating the loop in every model — is
/// six copies of the same three lines, and the place a light would go missing.
vec3 ShadeLight(Surface s, LightSample light);

/// Sums every active light's contribution.
///
/// The loop bound is the compile-time maximum with a runtime break, because GLSL
/// wants a constant trip count and the hardware wants the early exit.
// **The point-shadow half of this header, behind a guard.**
//
// A model that never shadows must not *declare* any of this, and the reason is
// the one `unlit.frag` already gives about the shadow sampler — with one
// backend's failure added to the other's. On Impeller the compiler drops what
// nothing reads, and the engine binding a slot that is no longer there is a
// native crash. On WebGL2 nothing is dropped: an active uniform block with no
// buffer under it makes every draw `INVALID_OPERATION`, discarded with nothing
// logged.
//
// That is what `lighting-unlit` was on this backend. Unlit's own metadata says
// `usesPointShadow` is false, so the engine correctly bound no `PointShadow`
// block — and the translated shader declared one anyway, so the sphere was
// never drawn and the frame came back the clear colour.
#ifndef F3D_NO_POINT_SHADOW

/// The cube atlas: three tiles across, two down, each a ninety-degree view
/// from a point light, each storing radial distance normalised by range.
uniform sampler2D point_shadow_texture;

/// The same atlas for the things that never move, rendered once at load.
///
/// Two maps rather than one because a dungeon's walls can be baked and a
/// spinning pickup cannot, and there is no way to draw into part of a texture
/// without redrawing the rest of it. Sampling both and keeping the nearer
/// occluder costs one extra read and saves six views of the level every frame.
uniform sampler2D point_shadow_static_texture;

/// How many lights may have a row of the atlas. Six tiles across each.
// Rows of the cube atlas: six faces across, this many lights down. Must
// match `Renderer.kShadowedLights`, which is where the reasoning lives, and
// `shadowSlots` in the software backend's transcription of this file.
const int kShadowSlots = 6;

uniform PointShadow {
  /// The same view-projections the atlas was rendered with, six per slot.
  ///
  /// Passed rather than reconstructed. Deriving cube face coordinates here
  /// would be a second implementation of a decision the renderer already made,
  /// and the two would disagree about handedness or up vectors on some face
  /// and nowhere else — which shows as one face of every shadow being wrong.
  mat4 faces[6 * kShadowSlots];

  /// Per slot. xyz: the light's world position. w: its range.
  vec4 lights[kShadowSlots];

  /// Per light, in the order the lighting knows them.
  ///
  /// x: the atlas row it owns, or negative when it has none — a fifth torch in
  /// a room lands there. z: the tangent of half the frustum's opening angle,
  /// which is what converts a world width into a fraction of a tile. y and w
  /// are unwritten.
  ///
  /// **z is exactly one for a point light**, because a cube face is a ninety
  /// degree frustum and `tan(45°) == 1`. That is not a convention chosen to be
  /// tidy: it is what lets a narrower frustum share this whole path, since
  /// multiplying by one in IEEE 754 changes no bit of the result. Whatever else
  /// a spot light will need, it does not need a second copy of the filter.
  vec4 slots[kMaxLights];

  /// x: half a texel, in tile-local uv. y: distance bias in metres.
  /// z: strength. w: normal offset, **in texels of the face it lands on**.
  vec4 params;

  /// x: smallest kernel radius in tile-local uv, and the fixed radius used
  /// when contact hardening is off. y: the light's own radius in metres; zero
  /// turns contact hardening off. z: largest kernel radius in tile-local uv.
  /// w: non-zero paints the penumbra estimate into the surface buffer instead
  /// of shading with it.
  vec4 params2;

  /// x: non-zero when this backend stores the atlas bottom-up. y: one over the
  /// edge length of a tile in texels, which is what turns a distance into the
  /// world width of one texel there.
  ///
  /// **Appended after everything else on purpose**, the same way FragInfo's
  /// ambient pair was: std140 lays a block out in declaration order, so adding
  /// here leaves every offset above unchanged and the three backends do not
  /// have to agree about anything they already agreed about. y, z and w are
  /// unwritten.
  vec4 params3;

  /// Per atlas row, what its light's own `LightShadow` says — 41 R4. x: the
  /// share of a tile its faces are drawn into, one for the whole tile; the
  /// row's texel is a tile's over it, and so is half a texel and every
  /// kernel radius in `params2`. y: the distance bias in metres, `params.y`
  /// for a light with none. z: the normal offset in texels, `params.w`'s.
  /// w: the light's own radius in metres, `params2.y`'s.
  ///
  /// **A light with no shadow of its own writes the frame's values**, and a
  /// share of exactly one divides and multiplies by one, which changes no
  /// bit: so the arithmetic below reads the row and draws what it drew when
  /// it read the frame's. Appended after `params3` for the reason that was.
  vec4 rows[kShadowSlots];
}
point_shadow;

/// The share of a tile row [slot]'s faces fill — `rows[slot].x`, or the
/// whole tile where the row was left unwritten.
float PointShadowRowScale(int slot) {
  float scale = point_shadow.rows[slot].x;
  return scale > 0.0 ? scale : 1.0;
}

/// Eight points on a Poisson disk, a common set for filtering cascaded
/// shadows.
///
/// A disk rather than a grid because a grid of taps on a straight shadow edge
/// lands every sample on the same side at once, and the edge steps between
/// kernel widths instead of sliding. Eight rather than sixteen because every
/// tap here reads **two** atlases — the static walls and the movers — so the
/// cost is doubled before it is counted.
vec2 PointShadowDiskTap(int i) {
  if (i == 0) return vec2(-0.94201624, -0.39906216);
  if (i == 1) return vec2(0.94558609, -0.76890725);
  if (i == 2) return vec2(-0.09418410, -0.92938870);
  if (i == 3) return vec2(0.34495938, 0.29387760);
  if (i == 4) return vec2(-0.91588581, 0.45771432);
  if (i == 5) return vec2(-0.81544232, -0.87912464);
  if (i == 6) return vec2(-0.38277543, 0.27676845);
  return vec2(0.97484398, 0.75648379);
}

/// One comparison against the atlas, at [uv] offset within the tile.
///
/// The clamp is applied **after** the offset, not before, and that is the whole
/// reason a kernel can be widened here without touching anything else: each tap
/// is held inside its own tile individually. Clamping the centre and then
/// offsetting would let the outer taps walk straight out of the tile and read a
/// distance measured from a different face, or a different light.
///
/// [scale] is the share of the tile the row's faces were drawn into
/// (`PointShadowRowScale`): [uv] runs over that corner, half a texel of it is
/// half a tile's texel over [scale], and the address is the corner's.
float PointShadowDistance(vec2 uv, vec2 offset, vec2 tile, float range,
                          float scale) {
  float inset = point_shadow.params.x / scale;
  vec2 local = clamp(uv + offset, inset, 1.0 - inset);
  vec2 atlas = (local * scale + tile) *
               vec2(1.0 / 6.0, 1.0 / float(kShadowSlots));
  // **The whole atlas, turned over, where row zero of a render target is at the
  // bottom.** Both halves of the address are wrong there and this is the one
  // place that fixes both: the tile the light owns — a light in slot zero is
  // drawn into the row the shader would call three, because the viewport
  // rectangle is flipped to land it — and the picture inside that tile, which
  // was drawn through a projection built for the other origin.
  //
  // Every check of this atlas missed it for the same reason: the debug view
  // composites the texture through a full-screen pass, which turns it over
  // again and puts the row back. The atlas compared equal on both backends
  // across six scenes while the lit pass, which samples it directly and has no
  // such pass to cancel, read a row that had never been drawn into and found
  // nothing in the way of anything.
  if (point_shadow.params3.x > 0.5) atlas.y = 1.0 - atlas.y;
  // Whichever is nearer occludes: a wall in front of a monster shadows, and so
  // does a monster in front of a wall.
  //
  // **`textureLod` at level zero, because every caller of this function stands
  // behind a branch.** The light loop skips a light the surface faces away
  // from, the blocker search `continue`s past a tap that found nothing, and the
  // slot test returns before any of it — so the invocations of a quad do not
  // arrive here together, and a WGSL backend refuses a sample whose implicit
  // derivative would be read where they disagree. Both atlases are distance
  // render targets with one level, so level zero is the level `texture` was
  // choosing anyway; this names it rather than deriving it, and the picture is
  // the same on every backend.
  return min(textureLod(point_shadow_texture, atlas, 0.0).r,
             textureLod(point_shadow_static_texture, atlas, 0.0).r) * range;
}

float PointShadowTap(vec2 uv, vec2 offset, vec2 tile, float range,
                     float receiver, float scale) {
  float stored = PointShadowDistance(uv, offset, tile, range, scale);
  // Nothing was drawn in that direction by either, so nothing is in the way.
  if (stored >= range * 0.999) return 1.0;
  return receiver > stored ? 0.0 : 1.0;
}

/// The disk point for tap [i], rotated by [ca]/[sa] and scaled to [radius].
vec2 PointShadowOffset(int i, float ca, float sa, float radius) {
  vec2 p = PointShadowDiskTap(i);
  return vec2(p.x * ca - p.y * sa, p.x * sa + p.y * ca) * radius;
}

/// How wide the penumbra should be here, in tile-local uv.
///
/// Contact hardening, and the reason a fixed kernel looks wrong: a shadow is
/// sharp where its caster touches the floor and soft a metre away, and one
/// radius for both makes the contact mushy or the distant edge hard.
///
/// The similar-triangles estimate is the standard one — a light of radius `L`
/// with a blocker at `b` and a receiver at `r` throws a penumbra `L * (r - b) /
/// b` wide at the receiver. Converting that to tile uv is exact rather than
/// tuned, because a face is a ninety degree frustum: at distance `r` from the
/// light the face spans `2 * r` in world units across the full `0..1` of uv,
/// so a world width `w` is `w / (2 * r)` of a tile.
///
/// The blocker search runs at the **widest** penumbra allowed, since a blocker
/// outside that circle cannot widen the result anyway, and searching narrower
/// would miss the very blockers that make an edge soft.
///
/// [tanHalf] is where the ninety degrees stop being assumed. The span above is
/// `2 * r` only for a right-angled frustum; in general it is `2 * r * tan(θ/2)`,
/// and for a cube face that factor is one. A narrower frustum covers less world
/// per tile, so the same world width is a *larger* fraction of it — which is
/// why this divides rather than multiplies, and why getting it upside down
/// would make a tight cone's shadows harden instead of soften.
///
/// The light's radius and the row's share of a tile are its row's
/// (`rows[slot]`): the radii in `params2` are a tile's texels, and the row's
/// texel is a tile's over its share.
float PointShadowPenumbra(vec2 uv, vec2 tile, float range, float receiver,
                          float ca, float sa, float tanHalf, int slot,
                          out float blockerOut) {
  blockerOut = -1.0;
  float scale = PointShadowRowScale(slot);
  float lightRadius = point_shadow.rows[slot].w;
  float minRadius = point_shadow.params2.x / scale;
  float maxRadius = point_shadow.params2.z / scale;
  if (lightRadius <= 0.0) {
    // **The debug channel is filled even though the search is skipped**, and
    // leaving it unfilled cost a session. `blockerOut` starts at −1 to mean
    // "nothing was measured"; the debug encoding clamps it into a colour, where
    // −1 becomes zero — the same green as a blocker touching the surface, which
    // reads as the most alarming answer available. A whole theory was built on
    // that zero, and the search it described had never run.
    //
    // The centre tap is what the filter below would use anyway, so this reports
    // a distance the atlas really returned rather than a sentinel.
    blockerOut = PointShadowDistance(uv, vec2(0.0), tile, range, scale);
    return minRadius;
  }


  float sum = 0.0;
  float count = 0.0;
  for (int i = 0; i < 8; i++) {
    float stored =
        PointShadowDistance(uv, PointShadowOffset(i, ca, sa, maxRadius), tile,
                            range, scale);
    if (stored >= range * 0.999) continue;
    if (stored >= receiver) continue;
    sum += stored;
    count += 1.0;
  }
  // Nothing in front of this fragment anywhere in the search: fully lit, and
  // the caller can skip the filter entirely.
  if (count < 0.5) return -1.0;

  float blocker = max(sum / count, 1e-4);
  blockerOut = blocker;
  float world = lightRadius * max(receiver - blocker, 0.0) / blocker;
  return clamp(world / (2.0 * receiver * tanHalf), minRadius, maxRadius);
}

/// How lit [world] is by the point light that owns the cube atlas.
///
/// One, fully lit, when this is not that light or the atlas has nothing to say.
float PointShadowFactor(vec3 world, vec3 normal, int lightIndex) {
  int slot = int(point_shadow.slots[lightIndex].x + 0.5);
  if (point_shadow.slots[lightIndex].x < 0.0) return 1.0;
  float strength = point_shadow.params.z;
  if (strength <= 0.0) return 1.0;

  // Offset along the normal before measuring, and scaled by how steeply the
  // surface leans away from the light.
  //
  // A soft kernel on a tilted surface straddles a depth gradient: the taps at
  // one end of the disk are further from the light than the fragment itself,
  // so a flat offset that clears the surface head-on leaves acne at a grazing
  // angle. The slope term lifts the whole kernel clear instead, and is capped
  // because it runs away as the surface turns edge-on to the light — an
  // uncapped lift detaches the shadow from its caster.
  vec3 toLight = point_shadow.lights[slot].xyz - world;
  float toLightLength = max(length(toLight), 1e-6);
  float nDotL = max(dot(normal, toLight / toLightLength), 0.15);
  float slope = min(sqrt(max(1.0 - nDotL * nDotL, 0.0)) / (nDotL * nDotL), 8.0);

  // **How wide one texel of the face is, out where this fragment is.** The
  // error a normal offset exists to clear is exactly that: a texel of the
  // shadow map covers a patch of surface, the whole patch is recorded at one
  // distance, and a fragment anywhere else in it compares against a distance
  // measured somewhere it is not. That patch grows with range — it is a solid
  // angle, not a length — so an offset fixed in metres is right at one distance
  // and wrong everywhere else.
  //
  // What it was: `params.w` metres, flat. On the golden teapot, at 9.6 m from
  // the lamp, a texel is 3.7 cm and the flat offset was 2 cm, so the floor
  // shadowed itself across everything the light reached — and the acne stopped
  // dead at the *projection of the floor's own edge*, because past it the atlas
  // holds nothing and nothing can occlude. A straight line across a shadow with
  // no straight edge anywhere in the scene.
  //
  // The row's own texel, a tile's over the share of it the row is drawn
  // into (`rows[slot].x`), so a light drawn at half the resolution lifts
  // twice as far.
  float scale = PointShadowRowScale(slot);
  float texel =
      2.0 * toLightLength * max(point_shadow.slots[lightIndex].z, 1e-4) *
      (point_shadow.params3.y / scale);
  // Both terms are metres. The slope term used to be the kernel radius, which
  // is a fraction of a tile — a unit mismatch carried over from an estimate
  // where a softness radius genuinely was the right quantity. Here it meant
  // widening the kernel also lifted the sample off the surface, by up to ten
  // centimetres at the wider settings, so the softening and the lift
  // cancelled: tripling the kernel moved 184 pixels of the frame,
  // where the kernel alone moves thousands. It is what made contact hardening
  // look inert, and it was hiding in a comparison rather than in the estimate.
  vec3 origin =
      world + normal * texel * point_shadow.rows[slot].z * (1.0 + slope);
  vec3 toFragment = origin - point_shadow.lights[slot].xyz;
  float distance = length(toFragment);
  float range = max(point_shadow.lights[slot].w, 1e-4);
  if (distance >= range) return 1.0;

  // The dominant axis picks the face, in the order the renderer wrote them:
  // +X, -X, +Y, -Y, +Z, -Z, left to right then top to bottom.
  //
  // A spot has one column and no choice to make. Asking the dominant axis
  // anyway would be worse than pointless: a fragment below and to the side of
  // a downlight has −Y dominant, which is column 3, and column 3 of a spot's
  // row is deliberately blank — so the whole cone would read as unshadowed
  // except for the wedge where the aim happens to be the dominant axis.
  int face = 0;
  if (point_shadow.slots[lightIndex].y < 0.5) {
    vec3 a = abs(toFragment);
    if (a.x >= a.y && a.x >= a.z) {
      face = toFragment.x > 0.0 ? 0 : 1;
    } else if (a.y >= a.z) {
      face = toFragment.y > 0.0 ? 2 : 3;
    } else {
      face = toFragment.z > 0.0 ? 4 : 5;
    }
  }

  vec4 clip = point_shadow.faces[slot * 6 + face] * vec4(origin, 1.0);
  if (clip.w <= 0.0) return 1.0;
  vec2 ndc = clip.xy / clip.w;
  if (abs(ndc.x) > 1.0 || abs(ndc.y) > 1.0) return 1.0;

  // v is flipped, the same way the directional map does it: the texture's
  // origin is at the top, where row zero of the render target is. Getting this
  // wrong does not tilt the shadow — it makes the top row of faces read the
  // bottom row, so a whole region compares against an unrelated distance and
  // comes out as a black slab.
  vec2 uv = vec2(ndc.x * 0.5 + 0.5, 0.5 - ndc.y * 0.5);
  // The face across, the light down: six tiles wide, four tall.
  vec2 tile = vec2(float(face), float(slot));

  float receiver = distance - point_shadow.rows[slot].y;

  // One rotation, shared by the blocker search and the filter. Per fragment,
  // so eight samples read as a soft edge rather than as eight copies of the
  // silhouette: without it every fragment along an edge tests the same eight
  // directions and the pattern shows.
  //
  // **The three constants are not arbitrary and are not ours.** This is Jorge
  // Jimenez's interleaved gradient noise, from "Next Generation Post
  // Processing in Call of Duty: Advanced Warfare" (SIGGRAPH 2014):
  //
  //   IGN(x, y) = frac(52.9829189 * frac(0.06711056 * x + 0.00583715 * y))
  //
  // The pair inside the dot is a direction whose gradient walks the unit
  // interval as slowly as it can while never repeating over a screen, and the
  // multiplier outside stretches that walk so neighbouring pixels land far
  // apart in the result. What it buys over a hash is the cost: one dot and two
  // fracts, no integer arithmetic, no texture. What a blue-noise texture buys
  // over it is a better spectrum, at a sampler and a fetch — worth it for
  // dithering a whole frame, not for rotating eight taps.
  //
  // Written down because three unexplained decimals read as a magic spell, and
  // the next person to touch this line has no way to tell which of them may be
  // changed. The answer is none of them.
  float noise = fract(52.9829189 * fract(dot(FragCoordFromTop(
                                                frag_info.target_origin.x),
                                            vec2(0.06711056, 0.00583715))));
  float angle = noise * 6.28318530718;
  float ca = cos(angle);
  float sa = sin(angle);

  // Guarded rather than read straight, because a zero here divides by zero and
  // a NaN radius poisons the filter into a black fragment. Zero is what an
  // unwritten channel holds, and "unwritten" is a state this block has been in
  // before: every slot is cleared to −1 each frame.
  float tanHalf = max(point_shadow.slots[lightIndex].z, 1e-4);

  float blocker = -1.0;
  float radius = PointShadowPenumbra(uv, tile, range, receiver, ca, sa,
                                     tanHalf, slot, blocker);

  // The debug channel, and the reason it exists: two explanations for why the
  // estimate collapses were argued from the finished picture and both were
  // wrong, because the number that decides it never leaves this function.
  //
  // Red is how wide the penumbra came out, against the widest allowed. Green
  // is how far away the blocker was, against the light's range. Blue marks
  // the fragments where the search found nothing at all — which is a different
  // answer from "found something very close", and telling those two apart is
  // most of the question.
  if (point_shadow.params2.w > 0.5) {
    g_debug_surface_on = true;
    g_debug_surface = radius < 0.0
        ? vec3(0.0, 0.0, 1.0)
        : vec3(clamp(radius / max(point_shadow.params2.z / scale, 1e-6), 0.0,
                     1.0),
               clamp(blocker / range, 0.0, 1.0), 0.0);
  }

  // The search found nothing between here and the light.
  if (radius < 0.0) return 1.0;

  float lit = PointShadowTap(uv, vec2(0.0), tile, range, receiver, scale);
  if (radius > 0.0) {
    for (int i = 0; i < 8; i++) {
      lit += PointShadowTap(uv, PointShadowOffset(i, ca, sa, radius), tile,
                            range, receiver, scale);
    }
    lit *= 1.0 / 9.0;
  }

  // Strength lerps towards fully lit, so the control is "how dark", not "how
  // much of the kernel" — the same convention the directional map uses.
  return mix(1.0, lit, clamp(strength, 0.0, 1.0));
}

#else

/// The stand-in for a model that declares none of the above.
///
/// Fully lit, which is what a model with no shadow term means, and a constant
/// the compiler folds rather than a branch anything pays for.
float PointShadowFactor(vec3 world, vec3 normal, int lightIndex) {
  return 1.0;
}

#endif  // F3D_NO_POINT_SHADOW

vec3 AccumulateLights(Surface s) {
  vec3 total = vec3(0.0);
  int count = LightCount();

  for (int i = 0; i < kTotalLights; i++) {
    if (i >= count) break;
    LightSample light = SampleLight(i, s);
    if (light.n_dot_l <= 0.0) continue;
    light_transmittance = vec3(1.0);
    // A light from the list has no shadow row to read — see `LightHasShadow`.
    // A branch rather than something folded into the two calls, because both
    // index tables eight entries wide and the ninth light would read past them
    // rather than read a one.
    float visibility = LightHasShadow(i)
        ? LightVisibility(s, light, i) *
              PointShadowFactor(v_world_position, s.n, i)
        : 1.0;
    if (visibility <= 0.0) continue;
    total += ShadeLight(s, light) * light.radiance * light.n_dot_l * visibility *
             light_transmittance;
  }

  return total;
}

// **The debug views, in their own stages only — `F3D_DEBUG_VIEWS`.** A branch
// on a uniform that no frame takes still costs a phone: the driver keeps the
// registers the views would need, and the price measured on one phone's GPU
// was a tenth of the frame with every view off. So the views are compiled
// into a twin of each lit stage and of each opaque variant (`pbr_debug.frag`
// beside `pbr.frag`, `pbr_opaque_debug.frag` beside `pbr_opaque.frag`), the
// renderer draws through the twin only while a view is on, and the stages
// every other frame draws hold neither the call nor what it calls.
#ifdef F3D_DEBUG_VIEWS

/// Whether any channel of [c] is NaN or infinite.
///
/// **Comparisons, not `isnan` and not the bits.** WGSL has no `isNan`, and
/// reading the exponent through `floatBitsToUint` takes `impellerc` down in
/// its GLSL ES output, which has no bit casts. A NaN is the one value unequal
/// to itself, and an infinity the one above every finite float.
bool NonFinite(vec3 c) {
  return any(notEqual(c, c)) || any(greaterThan(abs(c), vec3(3.0e38)));
}

/// `A5.21`: a colour for an identity key — a node or a material, unpacked
/// from `FragInfo.debug_view.w` — spread round the hue circle by the golden
/// ratio so neighbouring keys land far apart.
vec3 DebugIdentityColour(float key) {
  float hue = fract(key * 0.6180340 + 0.13);
  vec3 k = clamp(abs(fract(vec3(hue) + vec3(0.0, 2.0 / 3.0, 1.0 / 3.0)) *
                         6.0 -
                     3.0) -
                     1.0,
                 0.0, 1.0);
  return mix(vec3(1.0), k, 0.7) * 0.95;
}

/// `P6`: the material channel `FragInfo.debug_view` asks for, written in
/// place of [lit]. False, and nothing written, when no view is on or the
/// fragment sits left of the split; the caller then writes the light.
///
/// **Display values, through the same exits the light takes.** The channel
/// is what an artist would read off the texture — an albedo as its sRGB
/// colour, a roughness as a grey — converted to linear so the composite's
/// encode hands it back unchanged; the composite leaves this side of the
/// split out of the exposure and the tone curve (`CompositeInfo.lens.y`).
/// The surface buffer and the weighted-blended targets are written as
/// [WriteSurface] writes them, so a debug view changes what the frame shows
/// and nothing the passes after it read. No fog: a channel seen through fog
/// is not the channel.
///
/// [lit] is read by one view only, [DebugView.nonFinite], which shows a NaN
/// or an infinity as magenta over the light's own luminance in grey.
///
/// **Two views, one each side of the wipe — `A5.22`.** Left of the column
/// in `debug_view.y` the view is `debug_view.z`, right of it
/// `debug_view.x`; either may be nought, the light. A subtree with a view of
/// its own (`SceneNode.debugView`) arrives with both the same and the column
/// at nought.
bool WriteDebugView(Surface s, vec3 lit) {
  float view = gl_FragCoord.x < frag_info.debug_view.y
                   ? frag_info.debug_view.z
                   : frag_info.debug_view.x;
  if (view < 0.5) return false;
  int code = int(view + 0.5);
  vec3 shown = vec3(0.0);
  // `A5.21`: what the geometry, identity and validation views share — the
  // vertex tangent made square to the vertex normal, and the draw's identity
  // unpacked from `debug_view.w`.
  vec3 geometric_n = normalize(v_normal);
  vec3 tangent = v_tangent.xyz - geometric_n * dot(geometric_n, v_tangent.xyz);
  bool tangent_usable = dot(tangent, tangent) > 1e-12 &&
                        abs(abs(v_tangent.w) - 1.0) < 0.01;
  float identity = frag_info.debug_view.w;
  float identity_object = floor(identity / 8192.0);
  float identity_rest = identity - identity_object * 8192.0;
  float identity_material = floor(identity_rest / 2.0);
  bool normal_mapped = identity_rest - identity_material * 2.0 > 0.5;
  if (code == 1) {
    shown = LinearToSrgb(clamp(s.albedo, vec3(0.0), vec3(1.0)));
  } else if (code == 2) {
    shown = s.n * 0.5 + vec3(0.5);
  } else if (code == 3) {
    shown = vec3(clamp(s.roughness, 0.0, 1.0));
  } else if (code == 4) {
    shown = vec3(clamp(s.metallic, 0.0, 1.0));
  } else if (code == 5) {
    shown = vec3(clamp(s.occlusion, 0.0, 1.0));
  } else if (code == 6) {
    shown = LinearToSrgb(clamp(s.emissive, vec3(0.0), vec3(1.0)));
  } else if (code == 7) {
    shown = vec3(fract(MapUv(kMapBaseColor)), 0.0);
  } else if (code == 8) {
    float grey = dot(LinearToSrgb(clamp(lit, vec3(0.0), vec3(1.0))),
                     vec3(0.2126, 0.7152, 0.0722));
    shown = NonFinite(lit) ? vec3(1.0, 0.0, 1.0) : vec3(grey * 0.5);
  } else if (code == 9) {
    shown = tangent_usable ? normalize(tangent) * 0.5 + vec3(0.5) : vec3(0.0);
  } else if (code == 10) {
    // Eight squares a unit, alternating, tinted by where in the unit square
    // the cell sits so a mirrored island reads backwards.
    vec2 uv = MapUv(kMapBaseColor);
    vec2 cell = floor(uv * 8.0);
    float odd = fract((cell.x + cell.y) * 0.5) * 2.0;
    vec2 within = fract(uv);
    shown = mix(vec3(0.22), vec3(0.92), odd) *
            vec3(0.55 + 0.45 * within.x, 0.55 + 0.45 * within.y, 0.85);
  } else if (code == 11) {
    shown = gl_FrontFacing ? vec3(0.2, 0.35, 0.95) : vec3(0.95, 0.15, 0.15);
  } else if (code == 12) {
    shown = LinearToSrgb(clamp(v_color.rgb, vec3(0.0), vec3(1.0)));
  } else if (code == 13 || code == 14) {
    float key = code == 13 ? identity_object : identity_material;
    shown = DebugIdentityColour(key) * (0.55 + 0.45 * s.n_dot_v);
  } else if (code == 15) {
    vec3 srgb = LinearToSrgb(clamp(s.albedo, vec3(0.0), vec3(1.0)));
    float luma = dot(srgb, vec3(0.2126, 0.7152, 0.0722));
    bool metal = s.metallic > 0.5;
    shown = !metal && luma < 30.0 / 255.0
                ? vec3(0.1, 0.3, 1.0)
            : !metal && max(srgb.r, max(srgb.g, srgb.b)) > 240.0 / 255.0
                ? vec3(1.0, 0.1, 0.1)
            : metal && luma < 180.0 / 255.0 ? vec3(1.0, 0.85, 0.1)
                                            : vec3(luma);
  } else if (code == 16) {
    float m = s.metallic;
    shown = m > 0.05 && m < 0.95 ? vec3(1.0, 0.5, 0.0)
                                 : vec3(m > 0.5 ? 1.0 : 0.15);
  } else if (code == 17) {
    shown = !normal_mapped    ? vec3(0.5)
            : tangent_usable ? vec3(0.2, 0.8, 0.3)
                             : vec3(1.0, 0.1, 0.1);
  }
  float weight = g_premultiply ? s.alpha : 1.0;
  frag_color = vec4(SrgbToLinear(shown) * weight, s.alpha);
  WriteSurfaceGeometry(s.roughness);
  WriteWeightedBlended();
  return true;
}

#endif  // F3D_DEBUG_VIEWS

#endif  // SURFACE_GLSL_
