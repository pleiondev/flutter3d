/// How shadows are cast, and what they cost.
///
/// Its own file rather than a section of `render_settings.dart`: shadows carry a
/// vocabulary nothing else in that file uses — cascades, an atlas, the six faces
/// of a cube map, a static bake — and at nearly three hundred lines they were
/// most of it. Nothing here is private and nothing else reads a field of it, so
/// this is a move rather than a design change.
library;

import 'shadow_technique.dart';

export 'shadow_technique.dart';

/// Which faces of a caster are drawn into a shadow map.
///
/// The two ways a shadow map fails are opposites, and this picks which one to
/// risk. Recording the light-facing side means a lit surface is compared
/// against its own depth and shows acne; recording the far side moves the
/// recorded surface inside the solid, which cures the acne and instead lets a
/// thin caster's shadow detach from it.
///
/// **An open set: a minor can add a value.** Front, back and both are every
/// non-empty set of a triangle's two faces, but what is drawn can also be
/// a policy rather than a fixed set: the faces each material's own `side`
/// does not show (a single-sided wall recording its back, a double-sided
/// leaf both), which is a fourth value of this setting rather than another
/// field beside it. So this is a class with constants rather than an enum:
/// [name] is what a file or a snapshot writes, [byName] reads it back, and
/// a `switch` over it ends with a wildcard.
final class ShadowCasterFaces {
  const ShadowCasterFaces._(this.name);

  /// Draw the faces turned towards the light. The general-purpose choice,
  /// and the common default; acne is held off by the biases.
  static const ShadowCasterFaces front = ShadowCasterFaces._('front');

  /// Draw the faces turned away — "second depth". For solid, closed geometry
  /// this removes acne outright, since the recorded distance is the far wall of
  /// the body and the bias hides inside it. This engine's cube pass has always
  /// done this without saying so, which suits a dungeon of blocky brushes.
  static const ShadowCasterFaces back = ShadowCasterFaces._('back');

  /// Draw both. Records the nearest surface as [front] does for closed bodies,
  /// but also catches a one-sided wall or an open shell, which the other two
  /// see straight through.
  static const ShadowCasterFaces both = ShadowCasterFaces._('both');

  /// Every value this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<ShadowCasterFaces> values = <ShadowCasterFaces>[
    front,
    back,
    both,
  ];

  /// The value called [name], or null for a name this version does not know,
  /// which is what a file written by a later version can carry.
  static ShadowCasterFaces? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The stable name, and the wire name: what a file, a report or a snapshot
  /// writes for this value. Never renamed within a major.
  final String name;

  @override
  String toString() => 'ShadowCasterFaces.$name';
}

/// How the directional light's shadow map is filtered into a soft edge —
/// `S2`.
///
/// **A final class with const instances rather than an enum**, for the reason
/// `PassSkip` gives: a published enum is a promise that the list is closed,
/// and a fourth filter should not break somebody's exhaustive `switch`.
///
/// **An open set.** [ShadowFilter.custom] names a filter of one's own. Given
/// a [ShadowTechnique], the renderer draws it with that: the cascades, the
/// moments prefilter and the lookup's parameters are the technique's, and
/// [ShadowTechnique] says what a technique can and cannot change. Without
/// one it is drawn as its [base], so a settings file or a plugin can name
/// the filter it means and a renderer that does not know it still draws a
/// shadow.
final class ShadowFilter {
  const ShadowFilter._(this.name) : _base = null, _technique = null;

  /// A filter called [name], drawn with [technique] when it is given and as
  /// [base] — one of [values] — when it is not.
  const ShadowFilter.custom(
    this.name, {
    required ShadowFilter base,
    ShadowTechnique? technique,
  }) : _base = base, // ignore: prefer_initializing_formals
       _technique = technique; // ignore: prefer_initializing_formals

  /// The name it is written down as.
  final String name;

  final ShadowFilter? _base;

  final ShadowTechnique? _technique;

  /// The built-in filter this one is drawn as when no technique is given,
  /// and what a reader that does not know [name] falls back to: itself for
  /// each of [values].
  ShadowFilter get base => _base?.base ?? this;

  /// The filter this one was declared over — `base:` of
  /// [ShadowFilter.custom] — or null for one of [values]. [base] is the end
  /// of this chain.
  ShadowFilter? get drawnAs => _base;

  /// The technique this filter, or a filter it is drawn as, was given, or
  /// null when none was: then a renderer draws it with the technique
  /// registered under its name (`RenderHooks.addShadowTechnique`), or with
  /// [technique].
  ShadowTechnique? get givenTechnique => _technique ?? _base?.givenTechnique;

  /// What the renderer draws this filter with when no technique is
  /// registered under its name (`RenderHooks.techniqueFor`): the technique
  /// it was given, or its [base]'s. [ShadowTechnique.pcf], [ShadowTechnique.pcss] and
  /// [ShadowTechnique.evsm] for the built-ins.
  ShadowTechnique get technique =>
      _technique ??
      _base?.technique ??
      switch (name) {
        'pcss' => ShadowTechnique.pcss,
        'evsm' => ShadowTechnique.evsm,
        _ => ShadowTechnique.pcf,
      };

  /// Nine taps of the depth map in a 3×3 square: a fixed, texel-wide edge,
  /// sharp or soft only as the map's resolution makes it. What this renderer
  /// has always drawn, and cheap.
  static const ShadowFilter pcf = ShadowFilter._('pcf');

  /// Percentage-closer soft shadows: a search for what is blocking, then a
  /// filter as wide as a light of [ShadowSettings.directionalLightRadius]
  /// would leave, so a contact edge is hard and a distant one spreads.
  /// Sixteen taps each way.
  static const ShadowFilter pcss = ShadowFilter._('pcss');

  /// Exponential variance shadow maps: the depth atlas turned into moments,
  /// blurred once for the whole frame, and read back with **one** filtered
  /// tap per fragment.
  ///
  /// A soft edge of even width, [ShadowSettings.evsmBlurRadius] texels
  /// across, that costs the lit pass less than [pcf] does and the frame two
  /// full-atlas passes more — cheap where many fragments are shaded, and the
  /// blur is paid only when the atlas changes. What it trades: where two
  /// casters overlap at very different depths the bound lets a little light
  /// through the nearer one, which [ShadowSettings.evsmBleedReduction] cuts
  /// back.
  ///
  /// It needs a 32-bit float target that can be filtered, which a device
  /// states in `GraphicsDevice.supportsFloat32Filtering`. **A device without
  /// it refuses this filter rather than faking it**: the pass named
  /// `'shadow moments'` is reported in `FrameResult.skipped` as
  /// `PassSkip.unsupported`, and the frame draws [pcf] instead.
  static const ShadowFilter evsm = ShadowFilter._('evsm');

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static ShadowFilter? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The built-in filters.
  static const List<ShadowFilter> values = <ShadowFilter>[pcf, pcss, evsm];

  @override
  String toString() => 'ShadowFilter.$name';
}

/// Shadow mapping settings: the directional cascades and the point and spot
/// cube atlas.
final class ShadowSettings {
  /// Shadows on: three cascades of 1024-pixel tiles and a cube atlas of
  /// 512-pixel faces.
  const ShadowSettings({
    this.enabled = true,
    this.resolution = 1024,
    this.cubeResolution = 512,
    this.bias = 0.0015,
    this.normalOffset = 0.02,
    this.strength = 1.0,
    this.depthPadding = 1.2,
    this.cascades = 3,
    this.cascadeSplit = 0.7,
    this.viewDistance = 60.0,
    this.pointBias = 0.08,
    this.pointNormalOffset = 1.5,
    this.pointSoftness = 4.0,
    this.directionalLightRadius = 0.0,
    this.pointLightRadius = 0.0,
    this.pointMaxSoftness = 16.0,
    this.casterFaces = ShadowCasterFaces.back,
    this.directionalCasterFaces = ShadowCasterFaces.both,
    this.filter,
    this.evsmBlurRadius = 2,
    this.evsmBleedReduction = 0.2,
    this.translucentCasters = false,
    this.caustics = false,
    this.causticPhotons = 128,
  });

  /// How the directional map is filtered — `S2`. Null picks from
  /// [directionalLightRadius], as this renderer did before there was a
  /// choice: [ShadowFilter.pcss] above zero, [ShadowFilter.pcf] at it. See
  /// [directionalFilter] for the answer.
  ///
  /// Only the directional light's map; the cube atlas has its own soft path,
  /// [pointLightRadius].
  final ShadowFilter? filter;

  /// The sun's apparent radius, in radians: 0.2666°, half the 0.533° the
  /// disc spans seen from the Earth. What [ShadowFilter.pcss] uses when it is
  /// asked for by name and [directionalLightRadius] is left at zero, since a
  /// light of no size casts no penumbra to search for; and the size of the
  /// sky's disc by default (`SkySettings.sunAngularRadius`), so the disc and
  /// the penumbra are the same sun. 0.004653 rad; the 0.00465 written here
  /// before 1.0 was 0.2664°.
  static const double sunAngularRadius = 0.004653;

  /// The filter the directional map is drawn with: [filter], or what
  /// [directionalLightRadius] implies when that is null.
  ShadowFilter get directionalFilter =>
      filter ??
      (directionalLightRadius > 0.0 ? ShadowFilter.pcss : ShadowFilter.pcf);

  /// What the renderer draws the directional map with: [directionalFilter]'s
  /// [ShadowFilter.technique].
  ShadowTechnique get directionalTechnique => directionalFilter.technique;

  /// How far [ShadowFilter.evsm]'s blur reaches to each side, in texels of
  /// the cascade atlas, nought to eight.
  ///
  /// The width of the soft edge, and the same width everywhere: the blur is
  /// the atlas's, not the receiver's, so unlike [ShadowFilter.pcss] it does
  /// not harden at a contact. Two is a slightly softer edge than the 3×3
  /// kernel; nought leaves only the sampler's own bilinear step.
  final int evsmBlurRadius;

  /// How much of [ShadowFilter.evsm]'s bound is cut off as light bleeding,
  /// from nought to 0.95.
  ///
  /// The bound is an upper limit on the light that reaches a fragment, and
  /// where one caster stands in front of another it admits a faint halo of
  /// light through the nearer. Everything under this share is called shadow
  /// and the rest stretched back over the range, which removes the halo and
  /// darkens the soft edge with it; a fifth is the usual compromise.
  final double evsmBleedReduction;

  /// Whether glass, liquid and other see-through casters shade the sun's
  /// light by what their material lets through, instead of blocking it like
  /// a wall.
  ///
  /// **A shadow map holds one depth per texel**, and a half-transparent caster
  /// has no single depth to give it, so until this every blended or
  /// transmissive material cast a shadow as dark as stone. With this on, such
  /// a caster (`MaterialAlphaMode.blend`, or a transmission above nought) is
  /// drawn after the opaque ones into the three channels of the atlas that
  /// held nothing: how much of each of red, green and blue it lets through,
  /// from its opacity, its transmission, its colour and volume, and the
  /// Fresnel loss its index of refraction gives at that angle — so a clear
  /// glass casts a faint shadow with darker edges, and a coloured solution a
  /// shadow of the deep colour light through it takes. Where refracted light
  /// lands, the bright line down a tube's shadow, is not modelled.
  /// Layers combine: light through two walls and a liquid is what all three
  /// let through.
  ///
  /// What it does not do: a receiver standing between the light and the
  /// translucent caster is shaded as if it were behind it, since the atlas
  /// keeps the transmittance and not where along the light it happened; and
  /// it does nothing with [ShadowFilter.evsm], whose moments take over the
  /// channels this uses. A see-through surface that casts is not shaded by
  /// it, so a glass does not darken itself; one that casts nothing, a glazed
  /// floor, is shaded like any other. Off by default, which draws every frame
  /// exactly as before.
  final bool translucentCasters;

  /// Whether light through a refracting caster is followed to where it lands
  /// — caustics. Needs [translucentCasters].
  ///
  /// A caster with a volume (transmission above nought and a thickness, as
  /// glTF's `KHR_materials_volume` says one has) is drawn from the sun twice
  /// into small maps of its own, its near faces and its far faces, and one
  /// photon per texel of them is bent in by Snell's law at the near face and
  /// out at the far one, dimmed by Fresnel and by what its volume absorbs over
  /// the path, followed to the first opaque surface below, and added into the
  /// atlas there. The caster itself stops all of the sun's light, so what
  /// lands under it is only what the photons bring: the dark rim and the
  /// bright focal line a glass of water throws, in the colour of what is in
  /// it. A thin-walled caster (no thickness) refracts nothing and keeps the
  /// shading [translucentCasters] gives it, which is what a glass's own wall
  /// wants.
  ///
  /// It follows two surfaces, the nearest and the farthest, so a liquid
  /// inside a thin glass is followed as the liquid; a body with more
  /// interfaces than two is followed as if it had two. Static meshes only.
  final bool caustics;

  /// How many photons a refracting caster sends along each side of its
  /// footprint in a cascade: [causticPhotons]² for each, per cascade.
  final int causticPhotons;

  /// How many cascades the directional map is split into, one to three.
  ///
  /// **Three by default, at a thousand-pixel tile.** It was one for a while,
  /// and the argument then was compatibility: one cascade is the exact
  /// behaviour this renderer started with, so every recorded golden held. That
  /// argument expired the moment the goldens were re-recorded deliberately —
  /// and it had been paying for itself with a default nobody chose, since both
  /// shipped applications set cascades themselves.
  ///
  /// The pairing with [resolution] is the whole decision, because the atlas is
  /// `resolution × cascades` wide and eight bytes a pixel:
  ///
  /// | setting | atlas | memory |
  /// |---|---|---|
  /// | 1 × 2048 (the old default) | 2048 × 2048 | 33 MB |
  /// | 3 × 2048 (the naive rise) | 6144 × 2048 | 100 MB |
  /// | **3 × 1024 (this)** | 3072 × 1024 | **25 MB** |
  ///
  /// So the default is better *and* cheaper than what it replaced, and the
  /// trap it avoids is the middle row: raising the count without lowering the
  /// tile triples the bill for a picture that is only a little better.
  ///
  /// What they buy: a directional map fitted to the whole scene spends its
  /// resolution on ground the camera cannot see. On a level a hundred and
  /// twenty metres by two hundred and sixty that is about fourteen centimetres
  /// of world per texel, which draws a character's own shadow as a blurred
  /// slab beside them — it was reported as the character being drawn twice.
  /// Three cascades put the nearest one around the camera instead, at metres
  /// per texel rather than tens.
  ///
  /// They are laid out side by side in one texture, so the pass count does not
  /// change and neither does the number of samplers the fragment shader binds.
  ///
  /// A game that raises this raises its atlas with it, so raise [resolution]
  /// only against a measurement: the platformer asks for 2048 and says in the
  /// same breath which shadow it looked at, which is the form that argument has
  /// to take to be worth a hundred megabytes.
  final int cascades;

  /// How the view distance is divided between cascades, from 0 to 1.
  ///
  /// Zero splits them evenly by distance, one splits them logarithmically —
  /// which is what perspective actually wants, since a texel's world size grows
  /// with distance. The usual practical answer is most of the way towards
  /// logarithmic, and that is the default.
  final double cascadeSplit;

  /// How far from the camera the cascades are fitted for, in metres.
  ///
  /// **The number that decides how sharp a character's own shadow is**, and the
  /// reason it exists: without it the cascades are split across the *scene*, so
  /// the near map grows with the level. On a 22 × 118 m level that put the near
  /// cascade at 14.5 m of radius — 3.4 cm of world per texel at 1024 — and a
  /// penguin's shadow came out as a staircase of blocks beside it, which was
  /// reported, twice and in the same words, as the character being drawn twice.
  /// Doubling the level's length made it worse again. That is the defect
  /// cascades were supposed to remove, surviving with a milder constant.
  ///
  /// Sixty metres by default: far enough that the shadows a player can see are
  /// fitted, near enough that the first cascade is tight. **Nothing goes
  /// unshadowed past it** — the last cascade is still fitted to the whole scene
  /// and every fragment falls through to it, so this trades sharpness near the
  /// camera against sharpness far from it, and never against coverage.
  final double viewDistance;

  /// Distance bias for a point light's cube map, in **metres**.
  ///
  /// Metres rather than normalised depth because the cube faces store radial
  /// distance, not clip depth — see shadow_distance.frag for why they have to.
  final double pointBias;

  /// How far along the normal a cube-map sample moves before being projected,
  /// **in texels of the face it lands on**, before the slope term is added.
  ///
  /// **Texels rather than metres, and the unit is the fix.** What this offset
  /// clears is the width of one texel of the shadow map: that texel covers a
  /// patch of surface, records the whole patch at a single distance, and every
  /// fragment in it that is not the point actually measured compares against a
  /// distance from somewhere else. The patch is a solid angle, so it grows with
  /// range — a fixed 2 cm was enough at two metres from a lamp and a third of
  /// what was needed at ten.
  ///
  /// What that looked like: the golden teapot's floor shadowing itself across
  /// everything its lamp reached, ending in a *straight line* where the floor's
  /// own edge projects, because past that edge the atlas holds nothing and
  /// nothing can occlude. A straight edge across a shadow in a scene that has
  /// no straight edges in it.
  ///
  /// One and a half texels, with the slope term on top of it. Below one the
  /// acne returns at grazing angles; far above it the shadow detaches from what
  /// casts it, which is the failure the cap on the slope term exists for.
  final double pointNormalOffset;

  /// Penumbra width for a point light, as a radius in texels of one cube face.
  ///
  /// Zero collapses the kernel to a single tap and a hard edge.
  ///
  /// Texels, not a fraction of the tile, so a penumbra keeps its width when the
  /// atlas resolution changes. The first value tried here was 0.9, which looked
  /// like a reasonable "small" default and did nothing at all: a face is 1024
  /// texels across, so every tap in the disk landed in the same texel as the
  /// centre and returned the same answer. 62 pixels of the whole frame moved.
  /// A kernel measured in texels has to be wider than one.
  ///
  /// Four is measured rather than judged: against an unfiltered edge, a radius
  /// of 2.5 texels moved 69 pixels of the frame and 20 texels moved 4861. The
  /// first is invisible and the second smears a contact shadow, so the default
  /// sits between them, at about the width a comparable engine gives a spot.
  /// This is a fixed radius, and with contact hardening on it becomes the *floor* on
  /// the width rather than the whole story: it is then only how sharp a
  /// contact edge is allowed to get.
  final double pointSoftness;

  /// The emitter's own radius, in metres. Zero uses a fixed kernel instead.
  ///
  /// **Off by default: at this map resolution the extra taps buy about a
  /// pixel.** An honest cost against an honest benefit, not a defect — which
  /// this paragraph used to say it was, and then spent fifty lines below
  /// disproving. The lead sentence is what an IDE tooltip and a generated
  /// dartdoc show, so a working feature was being announced as broken to
  /// everybody who never scrolled.
  ///
  /// What follows is the investigation, kept because its two dead ends are
  /// worth not walking again. It starts from a symptom that is real: the
  /// estimate collapses to [pointSoftness] almost everywhere, and raising this
  /// from 0.05 to 0.6 — twelve times — moves twenty pixels of the frame, where
  /// the width should scale with it directly.
  ///
  /// Two explanations were written down and both were measured wrong, which is
  /// worth recording so they are not proposed again:
  ///
  /// * *The blocker search finds the receiver's own floor.* No: the atlas holds
  ///   the caster only. `cube-shadow` shows one teapot silhouette and no
  ///   ground, because a single-sided floor is culled by [casterFaces].
  /// * *Second-depth recording defeats it* — PCSS wants the distance to the
  ///   near side of a blocker and [ShadowCasterFaces.back] records the far one,
  ///   which would shrink `receiver - blocker` for any thick body. Plausible,
  ///   and false: switching to [ShadowCasterFaces.front] moves 99 pixels
  ///   against the fixed kernel, the same as before.
  ///
  /// * *The ceiling pins it* — [pointMaxSoftness] clamps the estimate, so two
  ///   light radii could both be resting on the same maximum. Also false:
  ///   raising the ceiling from 16 to 64 texels moves 102 pixels.
  ///
  /// [RenderSettings.showPointShadowDebug] settled it, and the answer is that
  /// there was no collapse. Measured off the debug picture — in linear space,
  /// which is a correction in itself, since the surface buffer is linear and
  /// the composite writes sRGB — the radius spans 4 to 16 texels across the
  /// shadow, a quarter of the fragments at the floor and the rest spread above
  /// it. That is contact hardening doing its job.
  ///
  /// The premise was wrong instead. Widening the kernel in this scene moves
  /// about a hundred pixels whatever drives it: a *fixed* kernel tripled from
  /// 4 to 12 texels moves 110, contact hardening against a fixed 4 moves 96,
  /// and the ceiling raised fourfold moves 102. One early measurement said
  /// 4861 for a fixed 2.5 against 20 and every careful repeat since contradicts
  /// it; treat that number as suspect rather than as the target.
  ///
  /// `cube-shadow-gap` was then built for the one condition still missing — a
  /// caster well clear of the floor, where a penumbra has room to open — and it
  /// answers 27 pixels, less than the on-floor scene. So the premise itself was
  /// the error, and it is a matter of scale rather than of correctness: a face
  /// is 1024 texels across ninety degrees, the shadow covers a small part of
  /// the screen, and a few texels of extra blur in that map is worth about a
  /// pixel of softening on screen. Nothing was ever going to move thousands.
  ///
  /// Left off, then, because a second set of taps buys about a pixel at this
  /// map resolution — an honest cost/benefit, not a defect. It earns its place
  /// when a face covers less of the world per texel, or when the emitter is
  /// genuinely large; both are worth measuring before switching it on.
  ///
  /// This is what makes a shadow sharp where its caster meets the floor and
  /// soft a metre away, which one radius cannot be. A point light is a point
  /// only in the maths; a torch flame is about ten centimetres across, and that
  /// width is exactly what decides how fast its shadows spread.
  ///
  /// It costs a second set of taps — a search for what is blocking, before the
  /// filter that softens it — so it is a real expense rather than free realism.
  final double pointLightRadius;

  /// The **directional** light's apparent size — `gfx-15n`'s own row.
  ///
  /// **Zero is the 3×3 kernel this renderer has always had**, and that is
  /// what every recorded golden holds. Above zero the directional map is
  /// sampled on a disc whose radius comes from how far the occluder is from
  /// what it shadows: a box on the floor keeps a hard edge
  /// where it touches and its shadow spreads as it climbs a wall. A fixed
  /// kernel cannot be both, and the ROADMAP promised the first one for long
  /// enough that it was worth measuring rather than promising again.
  ///
  /// The counterpart of [pointLightRadius], and off for the same honest
  /// reason: it costs a second set of taps — a search for what is blocking,
  /// before the filter — so it is a real expense rather than free realism.
  /// Sixteen taps search and sixteen filter (below) where the kernel it
  /// replaces takes nine; a fragment the search finds nothing in front of is
  /// lit after the sixteen of the search, with no filter at all. It was five
  /// fixed taps for both until the disc was turned per pixel.
  ///
  /// **The light's apparent radius, in radians**, since 0.8 (`S3`). The
  /// sun's is about 0.0047. The penumbra a caster leaves is twice its tangent
  /// times the gap between the caster and what it shadows, in metres, and
  /// the shader turns that into texels of whichever cascade the fragment
  /// lands in, so a shadow keeps its softness crossing from one into the
  /// next. It used to be texels per unit of the cascade's own stored depth,
  /// which was a different length in every cascade and in every scene.
  ///
  /// Sixteen taps search for what is blocking and sixteen filter, on a disc
  /// turned per pixel (and per frame while a temporal resolve runs, which
  /// then averages the grain away).
  ///
  /// Capped at sixteen texels inside the shader, which is what stops an
  /// occluder near the light from smearing its shadow across a cascade.
  final double directionalLightRadius;

  /// The widest a penumbra may get, in texels of one cube face.
  ///
  /// Two jobs: it stops a blocker close to the light from spreading a shadow
  /// across the whole room, and it sets how far the blocker search reaches,
  /// since a blocker beyond the widest allowed penumbra cannot widen anything.
  final double pointMaxSoftness;

  /// Which side of a caster the cube pass records.
  final ShadowCasterFaces casterFaces;

  /// Which side of a caster the sun's cascades record.
  ///
  /// **Both, where the lamps' cube pass keeps the back.** Recording the far
  /// side leaks light wherever a lit surface touches the inside of a solid:
  /// the floor at the foot of a wall sits at exactly the depth of the wall's
  /// inner face, the comparison calls it lit, and every inside corner of a
  /// sunlit room showed a dotted line of light along it, however thick the
  /// walls, whatever the resolution and whatever the normal offset.
  ///
  /// Both rather than the front, which also closes the corners: the map then
  /// holds the nearest surface whichever way a triangle is wound, so a model
  /// whose winding is not consistent keeps its whole shadow (the teapot
  /// golden lost patches of its shadow under the front alone), and a
  /// one-sided wall turned away from the sun still casts. The cost is a map
  /// that draws every face.
  ///
  /// The sun's normal offset, flat part and kernel reach both, was sized for
  /// a surface compared against its own depth, which is what a double-sided
  /// material has always written, so the 3×3 PCF kernel shows no new acne.
  /// PCSS reaches further than that kernel: on a lit slope its blocker search
  /// now finds the surface's own depth, so it loses its early out there and
  /// reads a slightly narrower penumbra; visible self-shadowing needs a sun
  /// far larger than the real one and a slope near grazing. A lamp keeps the
  /// back: its dungeon of blocky brushes is where second depth was chosen,
  /// and its offsets were tuned against it.
  final ShadowCasterFaces directionalCasterFaces;

  /// Whether anything casts a shadow. On by default.
  final bool enabled;

  /// Edge length of **one cascade's tile**, not of the whole atlas.
  ///
  /// A thousand rather than two, and that is a reduction only on paper. The
  /// atlas is `resolution × cascades` wide, so the pairing is what matters:
  /// three tiles of a thousand cover a level far better than one tile of two
  /// thousand, and cost less doing it — see [cascades] for the arithmetic.
  ///
  /// **The cube atlas no longer reads this**, and the arithmetic of why is
  /// worth the paragraph. It used to: the same number was clamped to
  /// [minCubeTile]–[maxCubeTile] and used for a cube tile as well. A game
  /// asking for a 1024 sun therefore got a cube atlas six tiles across and
  /// `Renderer.shadowedLights` rows down of the same size — at six rows,
  /// 6144 × 6144 texels of `r16g16b16a16Float`, **302 MB**, and there are two
  /// of them, the movers and the bake. Six hundred megabytes of video memory
  /// for shadows nobody asked to be that sharp, on a platform where the whole
  /// browser tab has less.
  ///
  /// So a cube tile is [cubeResolution] now, with its own default, and one
  /// number no longer sets a budget six times larger than the one it is named
  /// for.
  final int resolution;

  /// Edge length of **one cube face**, of which the atlas holds thirty-six.
  ///
  /// Separate from [resolution] because the two buy very different amounts of
  /// picture for the same texels. A cascade tile covers the part of a level the
  /// camera can see; a cube face covers a ninety-degree cone out to a lamp's
  /// range, which for a torch is a few metres of wall. Five hundred and twelve
  /// texels across that is about a centimetre per texel at two metres — finer
  /// than the shadow's own penumbra — while the same number for the sun would
  /// be visibly blocky.
  ///
  /// The atlas is `cubeResolution × 6` square — six faces across and
  /// `Renderer.shadowedLights` rows down. At the default that is 3072 × 3072,
  /// or 75 MB in the HDR format, twice. Deriving the tile from [resolution]
  /// instead, as it used to, would make the same atlas 302 MB.
  final int cubeResolution;

  /// What the cascade pass will accept as a tile size.
  ///
  /// The upper limits are getters, not constants, so a later release may
  /// raise them without breaking code that reads them.
  static const int minResolution = 256;

  /// The largest [resolution] accepted, in pixels: 4096.
  static int get maxResolution => 4096;

  /// What the cube atlas will accept, which is lower for the reason in
  /// [cubeResolution]: the atlas holds thirty-six of these — six faces across,
  /// six lights down.
  static const int minCubeTile = 128;

  /// The largest [cubeResolution] accepted, in pixels: 1024.
  static int get maxCubeTile => 1024;

  /// Depth bias, in the shadow camera's normalized depth. Fights the acne that
  /// comes from a surface being sampled at a slightly different depth than it
  /// was rendered at.
  ///
  /// Normalized over the nearest cascade's own depth. The cascades past it
  /// keep the same bias in metres, not the same share of their depth — the
  /// last one's depth is the whole level, and a share of that lifted a
  /// metre-high caster's shadow off the ground — and none goes below one
  /// step of what the map stores, which is what a half float can tell apart
  /// over that cascade's depth.
  final double bias;

  /// How far along the surface normal the sample point moves before being
  /// projected, in world units. Fixes the acne a depth bias cannot, because that
  /// error scales with the surface's slope rather than with depth.
  ///
  /// Held to one texel of the cascade the lookup lands in, on top of what the
  /// filter's own reach needs. Past a texel it no longer clears the surface's
  /// own depth, it only moves the lookup sideways onto whatever lies next to
  /// it: under a low sun, a sheet folded a centimetre or two over itself was
  /// lit through its upper layer.
  final double normalOffset;

  /// How dark a fully shadowed fragment gets, from 0 to 1.
  final double strength;

  /// How much room to leave around the scene bounds along the light's axis, as
  /// a multiplier. A caster just outside the fitted volume would otherwise be
  /// clipped out of the map and stop casting.
  final double depthPadding;

  /// A copy with the given fields replaced. A `clear…` flag resets that
  /// nullable field to null, which passing null cannot say.
  ShadowSettings copyWith({
    bool? enabled,
    int? resolution,
    int? cubeResolution,
    double? bias,
    double? normalOffset,
    double? strength,
    double? depthPadding,
    int? cascades,
    double? cascadeSplit,
    double? viewDistance,
    double? pointBias,
    double? pointNormalOffset,
    double? pointSoftness,
    double? directionalLightRadius,
    double? pointLightRadius,
    double? pointMaxSoftness,
    ShadowCasterFaces? casterFaces,
    ShadowCasterFaces? directionalCasterFaces,
    ShadowFilter? filter,
    int? evsmBlurRadius,
    double? evsmBleedReduction,
    bool? translucentCasters,
    bool? caustics,
    int? causticPhotons,
    bool clearFilter = false,
  }) => ShadowSettings(
    enabled: enabled ?? this.enabled,
    resolution: resolution ?? this.resolution,
    cubeResolution: cubeResolution ?? this.cubeResolution,
    bias: bias ?? this.bias,
    normalOffset: normalOffset ?? this.normalOffset,
    strength: strength ?? this.strength,
    depthPadding: depthPadding ?? this.depthPadding,
    cascades: cascades ?? this.cascades,
    cascadeSplit: cascadeSplit ?? this.cascadeSplit,
    viewDistance: viewDistance ?? this.viewDistance,
    pointBias: pointBias ?? this.pointBias,
    pointNormalOffset: pointNormalOffset ?? this.pointNormalOffset,
    pointSoftness: pointSoftness ?? this.pointSoftness,
    directionalLightRadius:
        directionalLightRadius ?? this.directionalLightRadius,
    pointLightRadius: pointLightRadius ?? this.pointLightRadius,
    pointMaxSoftness: pointMaxSoftness ?? this.pointMaxSoftness,
    casterFaces: casterFaces ?? this.casterFaces,
    directionalCasterFaces:
        directionalCasterFaces ?? this.directionalCasterFaces,
    filter: clearFilter ? null : (filter ?? this.filter),
    evsmBlurRadius: evsmBlurRadius ?? this.evsmBlurRadius,
    evsmBleedReduction: evsmBleedReduction ?? this.evsmBleedReduction,
    translucentCasters: translucentCasters ?? this.translucentCasters,
    caustics: caustics ?? this.caustics,
    causticPhotons: causticPhotons ?? this.causticPhotons,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ShadowSettings &&
          other.filter == filter &&
          other.evsmBlurRadius == evsmBlurRadius &&
          other.evsmBleedReduction == evsmBleedReduction &&
          other.translucentCasters == translucentCasters &&
          other.caustics == caustics &&
          other.causticPhotons == causticPhotons &&
          other.cascades == cascades &&
          other.cascadeSplit == cascadeSplit &&
          other.viewDistance == viewDistance &&
          other.pointBias == pointBias &&
          other.pointNormalOffset == pointNormalOffset &&
          other.pointSoftness == pointSoftness &&
          other.pointLightRadius == pointLightRadius &&
          other.directionalLightRadius == directionalLightRadius &&
          other.pointMaxSoftness == pointMaxSoftness &&
          other.casterFaces == casterFaces &&
          other.directionalCasterFaces == directionalCasterFaces &&
          other.enabled == enabled &&
          other.resolution == resolution &&
          other.cubeResolution == cubeResolution &&
          other.bias == bias &&
          other.normalOffset == normalOffset &&
          other.strength == strength &&
          other.depthPadding == depthPadding;

  @override
  int get hashCode => Object.hashAll(<Object?>[
    filter,
    evsmBlurRadius,
    evsmBleedReduction,
    translucentCasters,
    caustics,
    causticPhotons,
    cascades,
    cascadeSplit,
    viewDistance,
    pointBias,
    pointNormalOffset,
    pointSoftness,
    pointLightRadius,
    directionalLightRadius,
    pointMaxSoftness,
    casterFaces,
    directionalCasterFaces,
    enabled,
    resolution,
    cubeResolution,
    bias,
    normalOffset,
    strength,
    depthPadding,
  ]);
}
