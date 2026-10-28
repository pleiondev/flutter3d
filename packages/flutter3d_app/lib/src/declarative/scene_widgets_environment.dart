part of 'scene_widgets.dart';

// ------------------------------------------------------------ environment

/// Where an [Environment3D]'s light comes from: a Radiance image, a file's
/// bytes, a Flutter asset, the scene's own sky, a model file's own
/// image-based light, or a cube built some other way.
///
/// **Compared by what it holds**, so a parent that builds the same source
/// again on every frame does not rebuild the cube: the same image, the same
/// bytes object, the same asset key and bundle, the same sky, the same
/// function, the same document. A source that holds something else is
/// another environment.
final class EnvironmentSource {
  /// A Radiance image already decoded, kept in floats where the device
  /// can (`EnvironmentMap.fromHdr`).
  const EnvironmentSource.hdr(HdrImage image)
    : _hdr = image,
      _bytes = null,
      _asset = null,
      _bundle = null,
      _sky = null,
      _load = null,
      _model = null,
      _light = null;

  /// A panorama file's bytes: a Radiance `.hdr`, told apart by its header
  /// and kept in floats where the device can, or any image the engine's
  /// default decoder reads, in eight bits.
  const EnvironmentSource.bytes(Uint8List bytes)
    : _bytes = bytes,
      _hdr = null,
      _asset = null,
      _bundle = null,
      _sky = null,
      _load = null,
      _model = null,
      _light = null;

  /// A panorama in the application's assets under [key], read from
  /// [bundle] (the root bundle when null) and then as
  /// [EnvironmentSource.bytes].
  const EnvironmentSource.asset(String key, {AssetBundle? bundle})
    : _asset = key,
      // A named parameter cannot be private, so the field is set here.
      // ignore: prefer_initializing_formals
      _bundle = bundle,
      _hdr = null,
      _bytes = null,
      _sky = null,
      _load = null,
      _model = null,
      _light = null;

  /// The environment [sky] makes of itself (`EnvironmentMap.fromSky`): no
  /// photograph, the gradient's own light.
  const EnvironmentSource.sky(SkySettings sky)
    : _sky = sky,
      _hdr = null,
      _bytes = null,
      _asset = null,
      _bundle = null,
      _load = null,
      _model = null,
      _light = null;

  /// A cube [load] makes on the scene's device, for one built another way:
  /// [Environment3D]'s size and levels are not consulted, and the cube is
  /// the widget's to release once it is replaced or goes, as a cube built
  /// any other way is.
  const EnvironmentSource.load(
    Future<EnvironmentCube> Function(GraphicsDevice device) load,
  ) : _load = load,
      _hdr = null,
      _bytes = null,
      _asset = null,
      _bundle = null,
      _sky = null,
      _model = null,
      _light = null;

  /// The environment a model file lights itself with
  /// (`EnvironmentMap.fromImageLight`): [light] of the document's
  /// `imageLights`, the one its scene names when null. Its own turn and
  /// strength are added to [Environment3D.rotation] and multiplied into
  /// [Environment3D.intensity]; [Environment3D.size] and
  /// [Environment3D.levels] are the file's, and not consulted.
  const EnvironmentSource.model(ModelDocument document, {int? light})
    : _model = document,
      // A named parameter cannot be private, so the field is set here.
      // ignore: prefer_initializing_formals
      _light = light,
      _hdr = null,
      _bytes = null,
      _asset = null,
      _bundle = null,
      _sky = null,
      _load = null;

  final HdrImage? _hdr;
  final Uint8List? _bytes;
  final String? _asset;
  final AssetBundle? _bundle;
  final SkySettings? _sky;
  final Future<EnvironmentCube> Function(GraphicsDevice device)? _load;
  final ModelDocument? _model;
  final int? _light;

  /// Builds the cube on [device], [size] a side with [levels] convolved
  /// levels, in floats where the source and the device allow, and the
  /// file's own image-based light when the source is a model's.
  Future<(EnvironmentCube, ModelImageLight?)> _build(
    GraphicsDevice device, {
    required int size,
    required int levels,
  }) async {
    if (_model case final document?) {
      final cube = await EnvironmentMap.fromImageLight(
        device,
        document,
        light: _light,
        decodeImage: defaultImageDecoder,
      );
      final index = _light ?? document.sceneImageLight ?? 0;
      return (cube, document.imageLights[index]);
    }
    return (await _cube(device, size: size, levels: levels), null);
  }

  Future<EnvironmentCube> _cube(
    GraphicsDevice device, {
    required int size,
    required int levels,
  }) async {
    if (_load case final load?) return load(device);
    if (_sky case final sky?) {
      return EnvironmentMap.fromSky(device, sky, size: size, levels: levels);
    }
    if (_hdr case final image?) {
      return _fromHdr(device, image, size: size, levels: levels);
    }
    final bytes =
        _bytes ??
        Uint8List.sublistView(await (_bundle ?? rootBundle).load(_asset!));
    if (_isRadiance(bytes)) {
      final image = await compute(readHdr, bytes);
      return _fromHdr(device, image, size: size, levels: levels);
    }
    return EnvironmentMap.fromEncoded(
      device,
      bytes,
      decodeImage: defaultImageDecoder,
      size: size,
      levels: levels,
    );
  }

  /// Whether [bytes] open as a Radiance file does: `#?RADIANCE`, or the
  /// `#?RGBE` some writers use. The reader decides the rest, and says why
  /// where it will not.
  static bool _isRadiance(Uint8List bytes) =>
      bytes.length > 2 && bytes[0] == 0x23 && bytes[1] == 0x3f;

  /// [image] in floats where [device] draws into mip levels, and through
  /// eight bits where it does not, so a viewer lights its product on every
  /// device rather than only on the ones that keep the sun.
  static EnvironmentCube _fromHdr(
    GraphicsDevice device,
    HdrImage image, {
    required int size,
    required int levels,
  }) => device.features.has(DeviceFeature.renderToMipLevel)
      ? EnvironmentMap.fromHdr(device, image, size: size, levels: levels)
      : EnvironmentMap.fromPanorama(
          device,
          EnvironmentMap.hdrToRgba8(image),
          width: image.width,
          height: image.height,
          size: size,
          levels: levels,
        );

  @override
  bool operator ==(Object other) =>
      other is EnvironmentSource &&
      identical(other._hdr, _hdr) &&
      identical(other._bytes, _bytes) &&
      other._asset == _asset &&
      identical(other._bundle, _bundle) &&
      other._sky == _sky &&
      other._load == _load &&
      identical(other._model, _model) &&
      other._light == _light;

  @override
  int get hashCode => Object.hash(
    identityHashCode(_hdr),
    identityHashCode(_bytes),
    _asset,
    identityHashCode(_bundle),
    _sky,
    _load,
    identityHashCode(_model),
    _light,
  );

  @override
  String toString() => switch (this) {
    EnvironmentSource(_hdr: final image?) => 'EnvironmentSource.hdr($image)',
    EnvironmentSource(_bytes: final bytes?) =>
      'EnvironmentSource.bytes(${bytes.length} bytes)',
    EnvironmentSource(_asset: final key?) => 'EnvironmentSource.asset($key)',
    EnvironmentSource(_sky: final sky?) => 'EnvironmentSource.sky($sky)',
    EnvironmentSource(_model: final document?) =>
      'EnvironmentSource.model($document, light: $_light)',
    _ => 'EnvironmentSource.load()',
  };
}

/// Why an [Environment3D] has no cube: what building it threw, where, and
/// for which source — what [Environment3D.onError] is told, as
/// [Model3DFailure] is for a model.
final class Environment3DFailure {
  /// A failure of [source].
  const Environment3DFailure({
    required this.error,
    required this.stackTrace,
    required this.source,
  });

  /// What the read, the decode or the device threw: an
  /// `AssetNotFoundException` for a missing file, a format exception for
  /// bytes neither reader takes, a refusal from a device without cubes.
  final Object error;

  /// Where [error] was thrown.
  final StackTrace stackTrace;

  /// The source whose cube could not be built.
  final EnvironmentSource source;

  @override
  String toString() => 'Environment3DFailure($source: $error)';
}

/// The light the scene's surfaces reflect, from [source] — `Scene.environment`
/// as a widget, turned by [rotation] and scaled by [intensity].
///
///     Scene3D(
///       children: <Widget>[
///         Environment3D(
///           source: EnvironmentSource.asset('assets/studio.hdr'),
///           rotation: math.pi / 2,
///         ),
///         Model3D(source: 'models/chair.glb'),
///       ],
///     )
///
/// **The cube is built once per source and device**, off the frame: a
/// Radiance file is decoded on a background isolate and kept in floats
/// where the device can draw into mip levels, so the softboxes of a studio
/// photograph stay brighter than white in a metal's reflection; any other
/// image, and a device that cannot, go through eight bits. Until it is
/// ready the scene keeps the light it had, and [onLoaded] is told once it
/// is drawn; a cube that cannot be built tells [onError] an
/// [Environment3DFailure] naming the source, as a [Model3D] tells its
/// [Model3DFailure]. A device lost and recovered builds it again.
///
/// **[rotation] and [intensity] follow every build** without building
/// anything: `Scene.environmentRotation` turns the light about +Y, in
/// radians, and `Scene.environmentIntensity` scales it, so a slider turning
/// the studio round a product is a rebuild a frame.
///
/// One per scene: the scene has one environment, and the last
/// [Environment3D] built sets it. When it goes, the scene goes back to its
/// flat ambient and the cube is released.
final class Environment3D extends StatefulWidget {
  /// An environment from [source], unturned at its own brightness, 128
  /// pixels a side with five convolved levels, unless said otherwise.
  const Environment3D({
    super.key,
    required this.source,
    this.rotation = 0.0,
    this.intensity = 1.0,
    this.size = 128,
    this.levels = 5,
    this.onLoaded,
    this.onError,
  });

  /// Where the light comes from; another one builds another cube.
  final EnvironmentSource source;

  /// How far the light is turned about +Y, in radians — positive carries
  /// +Z towards +X (`Scene.environmentRotation`).
  final double rotation;

  /// The environment's brightness as a ratio, over the scene's ambient
  /// strength (`Scene.environmentIntensity`).
  final double intensity;

  /// The edge of the cube's sharpest level, in pixels; read when a cube is
  /// built.
  final int size;

  /// How many convolved levels follow it, the last the roughest; read when
  /// a cube is built.
  final int levels;

  /// Told with the cube once it lights the scene, as [Model3D.onLoaded] is
  /// told with its instance.
  final void Function(EnvironmentCube cube)? onLoaded;

  /// Told when the cube could not be built: a file neither reader takes, a
  /// device without cubes, with the [source] that failed. Null reports it
  /// in the view's log, and the scene keeps the light it had.
  final void Function(Environment3DFailure failure)? onError;

  @override
  State<Environment3D> createState() => _Environment3DState();
}

class _Environment3DState extends State<Environment3D> {
  _Scene3DScope? _scope;
  EnvironmentCube? _cube;

  /// The source's own turn and strength, a model file's light's; nought
  /// and one for every other source.
  double _turn = 0.0;
  double _strength = 1.0;

  /// Which build is the current one: a build that finishes after another
  /// has started, or after the widget has gone, releases its cube instead
  /// of drawing it.
  int _generation = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = _Scene3DScope.of(context);
    final before = _scope;
    _scope = scope;
    if (before == null ||
        !identical(before.device, scope.device) ||
        !identical(before.host.scene, scope.host.scene)) {
      if (before != null) _letGo(before);
      _start(scope);
    }
  }

  @override
  void didUpdateWidget(Environment3D oldWidget) {
    super.didUpdateWidget(oldWidget);
    final scope = _scope;
    if (scope == null) return;
    if (oldWidget.source != widget.source) {
      _start(scope);
    } else {
      _applyKnobs(scope);
    }
  }

  @override
  void dispose() {
    if (_scope case final scope?) _letGo(scope);
    super.dispose();
  }

  void _start(_Scene3DScope scope) {
    final generation = ++_generation;
    final device = scope.device;
    unawaited(
      widget.source
          ._build(device, size: widget.size, levels: widget.levels)
          .then(
            (built) => _arrived(scope, generation, built.$1, built.$2),
            onError: (Object error, StackTrace stackTrace) =>
                _failed(scope, generation, error, stackTrace),
          ),
    );
  }

  void _arrived(
    _Scene3DScope scope,
    int generation,
    EnvironmentCube cube,
    ModelImageLight? light,
  ) {
    if (!mounted || generation != _generation) {
      scope.device.releaseTexture(cube.texture);
      return;
    }
    final previous = _cube;
    _cube = cube;
    _turn = light?.yaw ?? 0.0;
    _strength = light?.intensity ?? 1.0;
    scope.host.scene
      ..environment = cube.texture
      ..environmentLevels = cube.levels;
    _applyKnobs(scope);
    if (previous != null) scope.device.releaseTexture(previous.texture);
    widget.onLoaded?.call(cube);
  }

  void _failed(
    _Scene3DScope scope,
    int generation,
    Object error,
    StackTrace stackTrace,
  ) {
    if (!mounted || generation != _generation) return;
    if (widget.onError case final onError?) {
      onError(
        Environment3DFailure(
          error: error,
          stackTrace: stackTrace,
          source: widget.source,
        ),
      );
      return;
    }
    final message = 'Environment3D could not build ${widget.source}';
    if (scope.host.log case final log?) {
      log.error(
        message,
        source: 'Environment3D',
        error: error,
        stackTrace: stackTrace,
      );
    } else {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'flutter3d_app',
          context: ErrorDescription(message),
        ),
      );
    }
  }

  /// [Environment3D.rotation] and [Environment3D.intensity] into the
  /// scene, and a frame to show them.
  void _applyKnobs(_Scene3DScope scope) {
    if (_cube == null) return;
    scope.host.scene
      ..environmentRotation = widget.rotation + _turn
      ..environmentIntensity = widget.intensity * _strength;
    scope.host.engine?.requestFrame();
  }

  /// Takes this widget's cube out of [scope]'s scene, if it is still the
  /// one lighting it, and releases it.
  void _letGo(_Scene3DScope scope) {
    _generation++;
    final cube = _cube;
    if (cube == null) return;
    _cube = null;
    final scene = scope.host.scene;
    if (identical(scene.environment, cube.texture)) {
      scene
        ..environment = null
        ..environmentLevels = 0
        ..environmentRotation = 0.0
        ..environmentIntensity = 1.0;
      scope.host.engine?.requestFrame();
    }
    scope.device.releaseTexture(cube.texture);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

// --------------------------------------------------------- shadow catcher

/// A floor that shows only the shadows on it — `LightingModel.shadowCatcher`
/// on a square of [size] metres in the node's XZ plane, facing +Y.
///
///     Scene3D(
///       clearColor: const LinearColor(0.0, 0.0, 0.0, 0.0),
///       children: <Widget>[
///         Light3D.directional(castsShadow: true, ...),
///         Model3D(source: 'models/chair.glb'),
///         const ShadowCatcher3D(size: 4.0),
///       ],
///     )
///
/// **What grounds a product on a page.** Over a transparent clear colour
/// the page shows through everywhere but under the product, where the
/// shadows its lights cast fall: [color] at [opacity] where every light is
/// blocked, fading with the share of the light that still arrives. It casts
/// nothing itself and is drawn blended, after the opaque scene.
///
/// [opacity] and [color] follow every build, written into one material
/// made once, as [Material3D]'s are; [size] is the square's edge, and a new
/// one uploads another square.
final class ShadowCatcher3D extends Spatial3D {
  /// A black catcher of full strength, two metres square, unless said
  /// otherwise.
  const ShadowCatcher3D({
    super.key,
    super.position,
    super.rotation,
    super.scale,
    super.visible,
    this.size = 2.0,
    this.opacity = 1.0,
    this.color = LinearColor.black,
    this.name,
  });

  /// The square's edge, in metres.
  final double size;

  /// How dark a full shadow is, nought to one: the shadow's alpha.
  final double opacity;

  /// The shadow's colour, in linear light; its alpha is ignored for
  /// [opacity].
  final LinearColor color;

  /// The mesh node's name, given when it is made.
  final String? name;

  @override
  State<ShadowCatcher3D> createState() => _ShadowCatcher3DState();
}

class _ShadowCatcher3DState extends State<ShadowCatcher3D> {
  late final engine.RenderMaterial _material = engine.RenderMaterial(
    name: widget.name,
    lighting: LightingModel.shadowCatcher,
  )..alphaMode = MaterialAlphaMode.blend;

  /// The square, kept while [ShadowCatcher3D.size] is: [Mesh3D] uploads
  /// again for a shape that is not the one it built.
  PlaneShape? _shape;

  @override
  Widget build(BuildContext context) {
    final size = widget.size;
    final shape = switch (_shape) {
      final kept? when kept.width == size => kept,
      _ => _shape = PlaneShape(width: size, depth: size),
    };
    final c = widget.color;
    _material.baseColor = LinearColor(
      c.r,
      c.g,
      c.b,
      widget.opacity.clamp(0.0, 1.0),
    );
    return Mesh3D(
      shape: shape,
      material: _material,
      position: widget.position,
      rotation: widget.rotation,
      scale: widget.scale,
      visible: widget.visible,
      castsShadow: false,
      name: widget.name,
    );
  }
}
