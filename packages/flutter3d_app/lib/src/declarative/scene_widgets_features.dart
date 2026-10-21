part of 'scene_widgets.dart';

// -------------------------------------------------------------- materials

/// A material, as a widget — `P10`: the meshes below it that name no
/// material of their own are drawn with it.
///
///     Material3D(
///       baseColor: LinearColor.fromSrgb(0.8, 0.3, 0.2, 1.0),
///       roughness: 0.4,
///       children: <Widget>[
///         Mesh3D(shape: CuboidShape(), position: ...),
///         Mesh3D(shape: SphereShape(), position: ...),
///       ],
///     )
///
/// **One engine [engine.RenderMaterial], made once and changed in place.** A
/// rebuild with other properties writes them into the same object, so the
/// meshes keep drawing with it and the renderer's batching keeps seeing one
/// material — which is what lets a field of crates under one [Material3D] be
/// one draw. As with every widget here, a key keeps it across a rebuild.
///
/// A property left null is left as the material has it, so a game may still
/// change the object imperatively — through [onCreated] — and the widget
/// will not put it back unless it says what it should be.
final class Material3D extends StatefulWidget {
  /// A metal-rough material; every property left as the material has it
  /// unless given.
  const Material3D({
    super.key,
    this.lighting = LightingModel.pbr,
    this.baseColor,
    this.metallic,
    this.roughness,
    this.emissive,
    this.emissiveStrength,
    this.albedo,
    this.normal,
    this.metallicRoughness,
    this.occlusion,
    this.emissiveTexture,
    this.alphaMode,
    this.alphaCutoff,
    this.doubleSided,
    this.extensions,
    this.parameters,
    this.name,
    this.onCreated,
    this.children = const <Widget>[],
  });

  /// How it is lit: one of the engine's models, or one a bundle describes —
  /// `BundledMaterials`.
  final LightingModel lighting;

  /// Linear RGBA (`LinearColor.fromSrgb` for a colour picked by eye).
  final LinearColor? baseColor;

  /// How metallic the surface is, nought to one.
  final double? metallic;

  /// Perceptual roughness, nought to one.
  final double? roughness;

  /// Linear RGB.
  final LinearColor? emissive;

  /// How bright [emissive] is, in nits (candela per square metre) —
  /// `RenderMaterial.emissiveStrength`.
  final double? emissiveStrength;

  /// The base-colour map, multiplied by [baseColor]. Null leaves it.
  final TextureHandle? albedo;

  /// The tangent-space normal map. Null leaves it.
  final TextureHandle? normal;

  /// The map whose blue channel is metallic and green is roughness,
  /// multiplied by [metallic] and [roughness]. Null leaves it.
  final TextureHandle? metallicRoughness;

  /// The ambient-occlusion map, in its red channel. Null leaves it.
  final TextureHandle? occlusion;

  /// The emissive map, multiplied by [emissive]. Null leaves it.
  final TextureHandle? emissiveTexture;

  /// Whether alpha is ignored, cuts the surface away below [alphaCutoff] or
  /// blends it. Null leaves it.
  final MaterialAlphaMode? alphaMode;

  /// The alpha below which a masked surface is cut away, nought to one.
  final double? alphaCutoff;

  /// Whether back faces are drawn too. Null leaves it.
  final bool? doubleSided;

  /// The layers beyond metal-rough — clear coat, sheen, transmission and the
  /// rest — `RenderMaterial.extensions`. Read only by
  /// [LightingModel.pbrLayered], so give that as [lighting] with them. Null
  /// leaves them.
  final MaterialExtensions? extensions;

  /// Values for the `uniform`s of a material written in the language — `P8`:
  /// each one set is written into `RenderMaterial.parameters` on every
  /// build. A name not given is left as the material has it.
  ///
  /// A [MaterialParameters], the one shape a material's parameters have
  /// (since 1.0; it was a map of names to numbers, which
  /// `MaterialParameters.of` takes). Give it the bundle's schema
  /// (`BundledMaterials.schema`) to have a misspelt name refused here.
  final MaterialParameters? parameters;

  /// The material's name, given when it is made.
  final String? name;

  /// Called once with the material, when it is made.
  final void Function(engine.RenderMaterial material)? onCreated;

  /// The widgets below, whose meshes without a material of their own are
  /// drawn in this one.
  final List<Widget> children;

  @override
  State<Material3D> createState() => _Material3DState();
}

class _Material3DState extends State<Material3D> {
  late final engine.RenderMaterial _material = engine.RenderMaterial(
    name: widget.name,
    lighting: widget.lighting,
  );

  @override
  void initState() {
    super.initState();
    _apply();
    widget.onCreated?.call(_material);
  }

  @override
  void didUpdateWidget(Material3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    _apply();
  }

  void _apply() {
    final m = _material..lighting = widget.lighting;
    if (widget.baseColor case final c?) m.baseColor = c;
    if (widget.metallic case final v?) m.metallic = v;
    if (widget.roughness case final v?) m.roughness = v;
    if (widget.emissive case final c?) m.emissive = c;
    if (widget.emissiveStrength case final v?) m.emissiveStrength = v;
    if (widget.albedo case final t?) m.albedo = t;
    if (widget.normal case final t?) m.normal = t;
    if (widget.metallicRoughness case final t?) m.metallicRoughness = t;
    if (widget.occlusion case final t?) m.occlusion = t;
    if (widget.emissiveTexture case final t?) m.emissiveTexture = t;
    if (widget.alphaMode case final v?) m.alphaMode = v;
    if (widget.alphaCutoff case final v?) m.alphaCutoff = v;
    if (widget.doubleSided case final v?) m.doubleSided = v;
    if (widget.extensions case final e?) m.extensions = e;
    if (widget.parameters case final given?) {
      for (final MapEntry(:key, :value) in given.uniforms.entries) {
        m.parameters[key] = value;
      }
    }
  }

  @override
  Widget build(BuildContext context) =>
      _MaterialScope(material: _material, child: _Children(widget.children));
}

class _MaterialScope extends InheritedWidget {
  const _MaterialScope({required this.material, required super.child});

  final engine.RenderMaterial material;

  static engine.RenderMaterial? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_MaterialScope>()?.material;

  @override
  bool updateShouldNotify(_MaterialScope oldWidget) =>
      !identical(material, oldWidget.material);
}

// ------------------------------------------------------- probes and decals

/// A reflection probe: the scene around [position] captured into a cube that
/// the surfaces within [radius] reflect — `ReflectionProbeNode`.
///
/// [faceSize], [levels], [near] and [far] shape the capture and are read when
/// the probe is first built; [radius] and [intensity] follow every build.
final class ReflectionProbe3D extends Spatial3D {
  /// A probe of 64-pixel faces with four levels, reaching everything,
  /// unless said otherwise.
  const ReflectionProbe3D({
    super.key,
    super.position,
    this.radius = 0.0,
    this.intensity = 1.0,
    this.faceSize = 64,
    this.levels = 4,
    this.near = 0.05,
    this.far = 200.0,
    this.name,
  });

  /// How far the probe reaches, in metres; nought reaches everything.
  final double radius;

  /// A ratio: the light it measured times this, with no unit.
  final double intensity;

  /// The side of each cube face, in pixels; read when first built.
  final int faceSize;

  /// How many convolved levels follow the base, the last the roughest;
  /// read when first built.
  final int levels;

  /// Where each face's view begins, in metres.
  final double near;

  /// Where each face's view ends, in metres.
  final double far;

  /// The probe node's name, given when it is made.
  final String? name;

  @override
  State<ReflectionProbe3D> createState() => _ReflectionProbe3DState();
}

class _ReflectionProbe3DState
    extends _SpatialState<ReflectionProbe3D, ReflectionProbeNode> {
  @override
  ReflectionProbeNode createNode(_Scene3DScope scope) => ReflectionProbeNode(
    radius: widget.radius,
    intensity: widget.intensity,
    faceSize: widget.faceSize,
    levels: widget.levels,
    near: widget.near,
    far: widget.far,
    name: widget.name,
  );

  @override
  void apply(ReflectionProbeNode node, _Scene3DScope scope) {
    node
      ..radius = widget.radius
      ..intensity = widget.intensity;
  }
}

/// A decal: [texture], tinted [color], stamped down the node's local y axis
/// onto whatever lies inside its box — `DecalNode`. The box is the node's
/// scale, a unit cube at scale one: x and z are the picture's size, y how
/// deep it reaches, so one with no rotation lies on the floor.
final class Decal3D extends Spatial3D {
  /// A decal, white, untextured and at order nought, fading over the
  /// default angles and depth, unless said otherwise.
  const Decal3D({
    super.key,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    this.texture,
    this.color,
    this.emissive,
    this.region,
    this.order = 0,
    this.angleLimit = 1.3,
    this.angleFade = 0.2,
    this.depthFade = 0.1,
    this.name,
  });

  /// The picture stamped down; null stamps [color] alone.
  final TextureHandle? texture;

  /// Linear RGBA; white if null.
  final LinearColor? color;

  /// Linear RGB; none if null.
  final LinearColor? emissive;

  /// The part of [texture] it shows, as `(u0, v0, u1, v1)`; all of it if null.
  final Vector4? region;

  /// Higher draws over lower where two decals overlap.
  final int order;

  /// The angle, in radians from the box's up, past which a surface takes
  /// none of the decal.
  final double angleLimit;

  /// How many radians inside [angleLimit] the decal fades in over.
  final double angleFade;

  /// The share of the box's half height, from its top and bottom faces, the
  /// decal fades out over.
  final double depthFade;

  /// The decal node's name, given when it is made.
  final String? name;

  @override
  State<Decal3D> createState() => _Decal3DState();
}

class _Decal3DState extends _SpatialState<Decal3D, DecalNode> {
  @override
  DecalNode createNode(_Scene3DScope scope) => DecalNode(name: widget.name);

  @override
  void apply(DecalNode node, _Scene3DScope scope) {
    node
      ..texture = widget.texture
      ..color = widget.color ?? LinearColor.white
      ..emissive = widget.emissive ?? LinearColor.black
      ..region = widget.region?.clone() ?? Vector4(0.0, 0.0, 1.0, 1.0)
      ..order = widget.order
      ..angleLimit = widget.angleLimit
      ..angleFade = widget.angleFade
      ..depthFade = widget.depthFade;
  }
}

// ----------------------------------------------------------------- mirrors

/// A flat mirror — `PlanarReflectorNode`. The [Mesh3D]s directly below it
/// are the surfaces it is seen in, each joining and leaving as its widget
/// does; the mirror's plane is theirs.
///
/// Planar reflections are drawn when the frame's `ReflectionSettings` ask
/// for them, as for an imperatively built mirror.
final class Mirror3D extends Spatial3D {
  /// A perfect, untinted mirror drawn at half the view's size, unless said
  /// otherwise.
  const Mirror3D({
    super.key,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    this.reflectance = 1.0,
    this.strength = 1.0,
    this.tint,
    this.resolution = 0.5,
    this.clipOffset = 0.01,
    this.name,
    super.children,
  });

  /// F0 at normal incidence, a fraction from nought to one: one is a perfect
  /// mirror.
  final double reflectance;

  /// What the Fresnel term is multiplied by, a unitless multiplier.
  final double strength;

  /// Linear RGB the reflection is multiplied by; white if null.
  final LinearColor? tint;

  /// The reflection's size as a fraction of the view's.
  final double resolution;

  /// How far below the plane the mirrored camera's near plane sits, in
  /// metres.
  final double clipOffset;

  /// The mirror node's name, given when it is made.
  final String? name;

  @override
  State<Mirror3D> createState() => _Mirror3DState();
}

class _Mirror3DState extends _SpatialState<Mirror3D, PlanarReflectorNode> {
  @override
  PlanarReflectorNode createNode(_Scene3DScope scope) =>
      PlanarReflectorNode(name: widget.name);

  @override
  void apply(PlanarReflectorNode node, _Scene3DScope scope) {
    node
      ..reflectance = widget.reflectance
      ..strength = widget.strength
      ..resolution = widget.resolution
      ..clipOffset = widget.clipOffset;
    node.tint = widget.tint ?? LinearColor.white;
  }
}

// ------------------------------------------------- contributors, particles

/// Draws [contributor] with the scene while this widget is in the tree —
/// `RendererSteps.addContributor` and its `Registration`, kept by Flutter's
/// reconciliation. For a contributor this package has no widget for.
final class Contributor3D extends StatefulWidget {
  /// Adds [contributor] to the scene's renderer while this is in the tree.
  const Contributor3D({super.key, required this.contributor});

  /// What draws with the scene; another one on a rebuild replaces it.
  final PassContributor contributor;

  @override
  State<Contributor3D> createState() => _Contributor3DState();
}

class _Contributor3DState extends State<Contributor3D> {
  _SceneHost? _host;
  Registration? _added;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = _Scene3DScope.of(context).host;
    if (identical(host, _host)) return;
    _added?.cancel();
    _added = host.renderer.renderSteps.addContributor(widget.contributor);
    _host = host;
  }

  @override
  void didUpdateWidget(Contributor3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (identical(oldWidget.contributor, widget.contributor)) return;
    final renderer = _host?.renderer;
    if (renderer == null) return;
    _added?.cancel();
    _added = renderer.renderSteps.addContributor(widget.contributor);
  }

  @override
  void dispose() {
    _added?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Particles emitted at this node's place — `P10`: [effect] at [perSecond]
/// a second, simulated between frames and drawn as billboards, through a
/// `ParticleSystem` and a `ParticleContributor` this widget owns.
///
/// [perSecond] and [effect] follow every build, so a torch is lit by raising
/// one and a different flame by passing another; emission stops at nought
/// and what was already in the air finishes its life. Moving the node moves
/// where new particles are born. [system], when given, is simulated and
/// drawn in place of one of this widget's own — for a game that also bursts
/// into it imperatively.
///
/// **It holds a view that draws on request** (`Flutter3dEngine.keepDrawing`)
/// while it emits or has particles in the air, so they fly and die out;
/// once the last has gone the view rests again. A burst a game makes into
/// [system] by hand is the game's to hold.
final class Particles3D extends Spatial3D {
  /// Particles of [effect], emitting none until [perSecond] says, in a
  /// system of 512 seeded with nought unless said otherwise.
  const Particles3D({
    super.key,
    super.position,
    super.visible,
    required this.effect,
    this.perSecond = 0.0,
    this.capacity = 512,
    this.seed = 0,
    this.texture,
    this.system,
    this.respectReduceMotion = true,
    super.children,
  });

  /// How each new particle is born and lives: speed, life, colour, size.
  final ParticleEffect effect;

  /// How many particles it emits, per second.
  final double perSecond;

  /// How many particles can be alive at once; read when first built.
  final int capacity;

  /// Makes the simulation reproducible; read when first built.
  final int seed;

  /// A sprite for every particle; the procedural disc if null.
  final TextureHandle? texture;

  /// A system the caller owns, simulated and drawn in place of one made
  /// here; [capacity] and [seed] are then not read.
  final ParticleSystem? system;

  /// Whether the particles hold still while the platform asks for less
  /// motion (`MediaQuery.disableAnimations`): nothing is emitted and the
  /// live ones stop where they are. True by default, since a fire or a
  /// fountain is decoration; false runs them anyway, for particles that
  /// show something (a flow, a field) which stopped would mislead.
  final bool respectReduceMotion;

  @override
  State<Particles3D> createState() => _Particles3DState();
}

class _Particles3DState extends _SpatialState<Particles3D, SceneNode>
    implements _Animated {
  late final ParticleSystem _system =
      widget.system ??
      ParticleSystem(capacity: widget.capacity, seed: widget.seed);
  Registration? _contributor;
  _SceneHost? _host;
  Registration? _followsOrigin;

  @override
  SceneNode createNode(_Scene3DScope scope) {
    final host = scope.host;
    _contributor = host.renderer.renderSteps.addContributor(
      ParticleContributor(_system, texture: widget.texture),
    );
    host.animated.add(this);
    _host = host;
    // The particles live in the scene's space and are not nodes: a floating
    // origin moves them as it moves the nodes, so none jumps in the world.
    // Through the system's own handler, which a game following it too
    // (`Flutter3dEngine.carryWithOrigin`) shares rather than doubles.
    _followsOrigin = _system.followOrigin(host.scene);
    return SceneNode(name: 'particles');
  }

  @override
  void advance(double seconds) {
    final node = _node;
    if (node == null) return;
    if (widget.respectReduceMotion && _reduceMotion(context)) return;
    _system
      ..emit(
        this,
        widget.effect,
        node.readScenePosition(),
        perSecond: widget.visible ? widget.perSecond : 0.0,
      )
      ..update(seconds);
    _followMotion();
  }

  /// The particles' hold on the view while they move.
  final _FrameHold _hold = _FrameHold();

  /// Holds the view while new particles are born or live ones are still in
  /// the air, unless reduce motion stops them; lets go otherwise.
  void _followMotion() => _hold.follow(
    _host?.engine,
    moving:
        mounted &&
        !(widget.respectReduceMotion && _reduceMotion(context)) &&
        ((widget.visible && widget.perSecond > 0.0) || _system.aliveCount > 0),
  );

  @override
  void apply(SceneNode node, _Scene3DScope scope) => _followMotion();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Reduce motion turned on or off.
    _followMotion();
  }

  @override
  void dispose() {
    _hold.release();
    _followsOrigin?.cancel();
    _contributor?.cancel();
    _host?.animated.remove(this);
    super.dispose();
  }
}
