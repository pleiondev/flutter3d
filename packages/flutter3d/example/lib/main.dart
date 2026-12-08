// An example's frame code, not a fixed step.
// ignore_for_file: flutter3d_lints/step_reads_no_clock, flutter3d_lints/step_uses_portable_math

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter3d/flutter3d.dart' as engine;
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_particles/flutter3d_particles.dart';
import 'package:vector_math/vector_math.dart' as vm show Matrix4;

import 'src/spike/backend.dart';
import 'src/spike/control_panel.dart';
import 'src/spike/error_panels.dart';
import 'src/spike/frame_to_png.dart';
import 'src/spike/golden_extras.dart';
import 'src/spike/golden_runner.dart';
import 'src/spike/golden_scene.dart';
import 'src/spike/orbit_gestures.dart';
import 'src/spike/sample_sources.dart';
import 'src/spike/scene_surface.dart';

void main() => runApp(const _Flutter3dApp());

class _Flutter3dApp extends StatelessWidget {
  const _Flutter3dApp();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'flutter3d spike',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark(useMaterial3: true),
      home: const _SpikePage(),
    );
  }
}

class _SpikePage extends StatefulWidget {
  const _SpikePage();

  @override
  State<_SpikePage> createState() => _SpikePageState();
}

class _SpikePageState extends State<_SpikePage>
    with SingleTickerProviderStateMixin {
  Renderer? _renderer;

  /// Kept because the asset loader needs one long after `initState`.
  GraphicsDevice? _device;
  Object? _initError;
  StackTrace? _initStack;

  TextureHandle? _checkerAlbedo;

  /// `qa-10`'s own golden: populated once the scene is staged and the camera
  /// has its final position, since `MeshOverlay.lookFrom` needs both.
  MeshOverlay? _meshOverlay;

  late final Scene _scene;
  late final SceneNode _modelPivot;
  late final CameraNode _camera;
  late final LightNode _sun;
  late final LightNode _light;
  late final LightNode _fill;

  /// Additional shadow-casting point lights, only for the multi-row golden.
  final List<LightNode> _extraPoints = <LightNode>[];

  /// A second camera, added only by the golden that draws camera frusta.
  ///
  /// The overlay skips the camera being looked through — its frustum is the
  /// edge of the screen and outlines nothing — so a scene with one camera in it
  /// draws no frusta however the option is set. That is why the debug frame
  /// could name a frustum in its caption for as long as it did without anyone
  /// noticing there was none in the picture.
  CameraNode? _frustumCamera;

  /// Whether the model has landed and the scene has been built around it.
  ///
  /// **A golden run draws nothing until this is true, and the reason is a
  /// measurement.** Everything the model decides about the scene is decided
  /// when its load returns, in `_selectSource`: where the point lights stand,
  /// where the camera sits, how wide the floor is. A frame drawn before that
  /// sees every point light stacked at the origin — all the same distance from
  /// the camera, therefore all of the same relevance — and the cube shadow
  /// atlas hands its six rows out in the order the lights were added to the
  /// scene. Then it keeps them: `ShadowSlotAllocator` leaves an incumbent in
  /// the row it already holds, because moving a row costs a full static
  /// re-bake. So the rows of the second frame are the rows of the ninetieth,
  /// and the ninetieth is the one that gets recorded.
  ///
  /// Which frame the load lands on is a race, and it is not always won the same
  /// way. Ten runs of `cube-shadow-many` through WebGPU, timed from the page:
  /// in eight the load finished between 36 and 61 ms and the first frame
  /// arrived at about 90 ms, so the scene was staged first; in the other two
  /// the load took 169 and 271 ms, four frames went out ahead of it, and those
  /// two put the four teapots in different atlas rows — 1346 of 172800 pixels
  /// away from the other eight, every time, because there are only two answers
  /// and not a spread of them. Through WebGL2 the same load lands between 236
  /// and 316 ms, always behind the first frames, which is the whole reason that
  /// backend draws one picture and this one drew two. The allocator is not
  /// loose: it is being asked about a scene that is still being built.
  ///
  /// Held in `build` rather than by awaiting the load in `_openScene`, because
  /// awaiting it leaves a gap. `_selectSource` calls `setState` on the way in,
  /// which rebuilds and draws a frame of the unstaged scene before anything is
  /// awaited — one such frame is harmless today only because the atlas texture
  /// is created during it and creating it resets the allocator, which is luck
  /// rather than a guarantee. A surface that is not mounted cannot draw.
  ///
  /// A load that fails never sets this, so a golden whose model cannot be read
  /// posts no verdict at all and the stand reports it as a stall rather than as
  /// a mismatch. That is the right way round: a picture of a scene with no model
  /// in it is a comparison of two empty rooms.
  bool _staged = false;

  /// Frames elapsed, for the golden whose caster has to move. See build().
  int _moverFrame = 0;
  late final LightNode _spot;

  /// A plane under the model, so the shadow has somewhere to land.
  late final MeshNode _ground;
  bool _showGround = GoldenRunner.fromEnvironment()?.scene.ground ?? true;

  /// Set when the ground was wanted but the scene could not be measured yet.
  bool _groundPending = false;
  late final OrbitController _orbit;
  late final CameraView _view;

  /// Nullable, because the backend may never open.
  ///
  /// It used to be `late final`, assigned only at the end of `_openScene` — and
  /// `dispose` called it unconditionally. Tear the page down while the backend
  /// was still opening, or after it had failed, and the
  /// `LateInitializationError` thrown from `dispose` skipped every release
  /// below it, `super.dispose()` included. The platformer's `_ticker` learned
  /// the same lesson first.
  Ticker? _ticker;
  Duration _elapsed = Duration.zero;

  /// Ref-counted cache, so returning to a source neither re-decodes nor
  /// re-uploads it, and two quick selections of the same model share one load.
  late final ResourceCache<String, ModelAsset> _assets;
  ResourceHandle<ModelAsset>? _held;

  /// Wall-clock time of the last load, to show that decoding moved off this
  /// isolate.
  int _lastLoadMillis = 0;

  int _sourceIndex = 0;
  ModelAsset? _asset;
  ModelInstance? _instance;
  String? _loadError;

  /// Frame time of the previous tick, so the animation player gets a delta
  /// rather than an absolute time — that is what lets speed and ping-pong work.
  Duration _lastTick = Duration.zero;

  LightingModel _lighting =
      GoldenRunner.fromEnvironment()?.scene.lighting ?? LightingModel.pbr;
  double _roughness = 0.35;
  double _metallic = 0.0;
  double _specular = 1.0;
  double _exposure = 1.6;
  bool _wireframe = false;
  // A golden must not move between the frame it is recorded on and the frame it
  // is compared on, so the turntable is off for every scene.
  bool _spinning =
      GoldenRunner.fromEnvironment() == null && startupSpinFromEnvironment();
  bool _culling = true;
  DebugDrawSettings _debug =
      GoldenRunner.fromEnvironment()?.scene.debug ?? debugDrawFromEnvironment();

  /// Set only by a golden that wants to look at the surface buffer.
  final bool _showSurfaceBuffer =
      GoldenRunner.fromEnvironment()?.scene.surfaceBuffer ?? false;

  /// The sky the golden scene asks for, or none at all — which is what every
  /// scene but one asks for, and what this application shows when it is being
  /// driven by hand rather than by the golden runner.
  final SkySettings _sky =
      GoldenRunner.fromEnvironment()?.scene.sky ?? const SkySettings();

  final bool _showShadowMap =
      GoldenRunner.fromEnvironment()?.scene.shadowMap ?? false;

  /// Metered exposure, on for the one golden that asks and off otherwise —
  /// the viewer's own exposure slider is the setting the meter would replace.
  final AutoExposureSettings _autoExposure =
      GoldenRunner.fromEnvironment()?.scene.autoExposure ??
      const AutoExposureSettings();

  /// The silhouettes the golden scene asks for, or none.
  final XraySettings _xray =
      GoldenRunner.fromEnvironment()?.scene.xray ?? const XraySettings();

  /// Screen-space reflections, on for the one golden that asks.
  ///
  /// Off everywhere else, and that is worth stating rather than assuming: the
  /// effect attaches the surface buffer, which turns MSAA off for the whole
  /// scene pass, so it would change every reference in the set and not only the
  /// floors in it.
  final ReflectionSettings _reflections =
      GoldenRunner.fromEnvironment()?.scene.reflections ??
      const ReflectionSettings();

  /// Ambient occlusion, on for the one golden that asks, and off elsewhere for
  /// the reason [_reflections] is.
  final AmbientOcclusionSettings _ambientOcclusion =
      GoldenRunner.fromEnvironment()?.scene.ambientOcclusion ??
      const AmbientOcclusionSettings();

  BloomSettings _bloom = BloomSettings(
    enabled: GoldenRunner.fromEnvironment()?.scene.bloom ?? true,
  );
  ShadowSettings _shadows = ShadowSettings(
    enabled:
        GoldenRunner.fromEnvironment()?.scene.shadows ??
        startupShadowsFromEnvironment(),
  );
  FrameResult? _lastFrame;

  /// Set only when `--dart-define=FLUTTER3D_CAPTURE=...` asked for a PNG.
  final FrameToPng? _capture = FrameToPng.fromEnvironment();

  /// Set only when `--dart-define=FLUTTER3D_GOLDEN=...` named a scene.
  final GoldenRunner? _golden = GoldenRunner.fromEnvironment();

  /// What the scene's `GoldenScene.stage` built, once it has — null for every
  /// scene that draws the model.
  GoldenStaged? _stagedContent;

  /// Reused across taps: picking allocates nothing per cast, and the result
  /// object is owned by the caster.
  final Raycaster _raycaster = Raycaster();
  final List<SceneNode> _selection = <SceneNode>[];
  String? _pickDescription;

  /// Flutter's own frame timings, which are the numbers that actually say
  /// whether the app is dropping frames. The renderer's `cpuMicros` is only a
  /// slice of `buildDuration`, and neither of them is the GPU time.
  int _uiMicros = 0;
  int _rasterMicros = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_openScene());
  }

  /// Builds the backend and the whole demo scene under it.
  ///
  /// Asynchronous for one reason: loading the shader bundle is, since
  /// flutter_gpu 3.47. Everything after the first line runs exactly as it did
  /// when `initState` ran it directly, in the same order, and the ticker at the
  /// end is what puts the finished scene on screen.
  Future<void> _openScene() async {
    // The backend, before anything that needs one. It used to be built inline
    // at `Renderer.create`, which was fine while meshes and textures reached a
    // global to upload themselves; now that they take a device, it has to exist
    // first. A failure here is the same failure as a missing shader bundle, so
    // it lands in the same place and `build` shows the same panel.
    final GraphicsDevice device;
    try {
      device = await createBackend(width: 480, height: 360);
    } catch (error, stack) {
      // Inside `setState` because the failing frame is no longer the first
      // one: `build` has already run and shown the empty gap.
      if (mounted) {
        setState(() {
          _initError = error;
          _initStack = stack;
        });
      }
      return;
    }
    if (!mounted) return;
    _device = device;

    _scene = Scene(name: 'demo');

    // A pivot the model hangs under, so "spin" animates the scene rather than
    // being baked into the renderer.
    _modelPivot = _scene.add(SceneNode(name: 'model pivot'));

    // Added before the camera's key light so it is the first directional in the
    // registry, and therefore the one that casts. A shadow from a
    // camera-parented light would swing with the orbit, which makes it useless
    // for judging whether the pass is right.
    // The dominant source, and the only one that casts. It has to out-light the
    // other three put together, or its shadow is a few percent of the total and
    // reads as nothing — which is exactly what happened when it was set to 1.6
    // against a combined 17.
    _sun = LightNode(
      type: LightType.directional,
      color: LinearColor(1.0, 0.95, 0.85),
      intensity: 4.0 * LightNode.legacyUnit,
      name: 'sun',
    );
    _scene.add(_sun);
    // Low and oblique, roughly 30 degrees above the horizon. A sun overhead
    // drops the shadow directly under the object, where the object itself
    // covers it — the shadow is still being cast, it is just never visible. An
    // oblique sun throws it out to the side, which is the only reason to have a
    // ground plane in the demo at all.
    _sun.setLocalForward(Vector3(-0.85, -0.5, -0.2));

    _ground = MeshNode(
      // Uploaded, not a CpuMesh: this one is drawn, and the renderer refuses
      // geometry that never reached the GPU rather than skipping it quietly.
      DeviceMesh.upload(device, const PlaneShape().build()),
      engine.RenderMaterial(
        lighting: LightingModel.pbr,
        // Mid grey, not white: a white floor under a lit model saturates and
        // the shadow lands on a surface with no headroom to darken.
        baseColor: LinearColor.fromSrgb(0.45, 0.45, 0.47, 1.0),
        roughness: 0.9,
      ),
      name: 'ground',
    );
    // Receives shadows without casting one: a plane's own back face in the
    // shadow map would fight the surface it is meant to darken.
    _ground.castsShadow = false;
    // The one scene that looks at the floor rather than past it. The plane,
    // its size and its place are the demo's; only the surface changes.
    if (_golden?.scene.anisotropicFloor ?? false) {
      _ground.material = GoldenExtras.checkerFloor(device);
    }

    _camera = _scene.add(CameraNode(name: 'main camera'));

    // The key light is a CHILD OF THE CAMERA, which is the whole point of lights
    // being scene nodes: it follows the orbit for free, so whatever the user
    // turns towards stays lit. A world-fixed light would leave the far side of
    // the model in near-darkness, since ambient is deliberately low.
    _light = LightNode(
      type: LightType.directional,
      color: LinearColor(1.0, 0.97, 0.92),
      // Dim, because a light parented to the camera is a headlight: it fills in
      // every shadow the viewer can see, which is the one place a shadow needs
      // to survive. It earns its keep as a fill, not as a key.
      intensity: 0.35 * LightNode.legacyUnit,
      name: 'key light',
    );
    _camera.add(_light);
    // Local direction, so it is relative to wherever the camera looks: shining
    // forward, from the upper left of the view.
    _light.setLocalForward(Vector3(0.35, -0.45, -0.82));

    // Two world-fixed lights of the other two types, so the demo actually
    // exercises attenuation and the spot cone rather than only the directional
    // path. They are placed from the model's bounds on load, because a scene
    // that fits in one unit and one that spans two hundred need very different
    // distances for the same look.
    _fill = LightNode(
      type: LightType.point,
      color: LinearColor(0.35, 0.62, 1.0),
      intensity: 4.0 * LightNode.legacyUnit,
      name: 'fill light',
      // Set only by the golden that wants to look at the cube atlas, because
      // the atlas costs six views of the scene and nothing else here needs it.
      castsShadow: GoldenRunner.fromEnvironment()?.scene.pointShadow ?? false,
    );
    _spot = LightNode(
      type: LightType.spot,
      color: LinearColor(1.0, 0.45, 0.25),
      intensity: 12.0 * LightNode.legacyUnit,
      innerConeAngle: 0.25,
      outerConeAngle: 0.5,
      name: 'spot light',
      // Same reasoning as the fill light above: a caster takes a row of the
      // cube atlas, and only the golden that wants to look at one asks for it.
      castsShadow: GoldenRunner.fromEnvironment()?.scene.spotShadow ?? false,
    );
    _scene
      ..add(_fill)
      ..add(_spot);

    // Extra point casters for the golden that checks more than one atlas row.
    // Placed in _placeSceneLights with the others, since the distance that
    // suits a model depends on its bounds.
    final extras = _golden?.scene.extraPointShadows ?? 0;
    for (var i = 0; i < extras; i++) {
      final light = LightNode(
        type: LightType.point,
        color: LinearColor(1.0, 0.72, 0.4),
        intensity: 4.0 * LightNode.legacyUnit,
        name: 'extra point $i',
        castsShadow: true,
      );
      _extraPoints.add(light);
      _scene.add(light);
    }

    final enabled = _golden?.scene.lights ?? startupLightsFromEnvironment();
    if (enabled.isNotEmpty) {
      for (final light in <LightNode>[_light, _fill, _spot]) {
        light.isVisible = enabled.contains(light.name?.toLowerCase());
      }
    }

    _orbit = OrbitController(_camera, distance: 3.0, yaw: 0.6, pitch: 0.35);
    _view = CameraView(camera: _camera);

    try {
      _checkerAlbedo = const CheckerboardTexture().upload(device);
      // A golden that names a bundle gets it loaded first and layered under
      // the engine's, so its lighting model can name a stage only the bundle
      // has. Inside the same `try` as the renderer: a refused bundle is a
      // sentence naming the file, and it belongs on the same panel as a
      // missing engine shader.
      final ShaderLibrary? materials = switch (_golden?.scene.shaderBundle) {
        null => null,
        final String asset => await device.loadShaders(
          await rootBundle.load(asset),
        ),
      };
      if (!mounted) return;
      _renderer = Renderer.create(device: device, materials: materials);
    } catch (error, stack) {
      _initError = error;
      _initStack = stack;
    }

    // What a golden draws besides the world. Registered here rather than per
    // frame, because a plugin is a property of the renderer now — and built
    // from GoldenExtras, where every input is fixed, because a reference image
    // of a random burst compares against nothing.
    final goldenScene = _golden?.scene;
    final renderer = _renderer;
    if (goldenScene != null && renderer != null) {
      if (goldenScene.name == 'particles-textured') {
        renderer.renderSteps.addContributor(
          ParticleContributor(
            GoldenExtras.texturedParticles(),
            texture: GoldenExtras.particleSprite(device),
          ),
        );
      } else if (goldenScene.name == 'particles-mesh') {
        // A different contributor, not a mode of the other one: the mesh path
        // binds two vertex buffers where the billboard path binds one.
        renderer.renderSteps.addContributor(
          MeshParticleContributor(
            GoldenExtras.meshParticles(),
            mesh: GoldenExtras.meshParticleShape(device),
          ),
        );
      } else if (goldenScene.particles) {
        renderer.renderSteps.addContributor(
          ParticleContributor(switch (goldenScene.name) {
            'particle-one' => GoldenExtras.oneParticle(),
            'particles-recycled' => GoldenExtras.recycled(),
            'particle-stack' => GoldenExtras.stackedParticles(),
            _ => GoldenExtras.burst(),
          }),
        );
      }
      if (goldenScene.viewModel) {
        renderer.renderSteps.addNode(GoldenExtras.viewModel(device));
      }
      if (goldenScene.name == 'mesh-overlay') {
        // Content is filled in once the scene is staged and the camera has
        // its final position — see `_populateMeshOverlayGolden`. Added empty
        // here so the contributor's own frame ordering is fixed from the
        // first frame like every other one above; `isActive` is false until
        // then, so an empty overlay draws nothing and costs nothing.
        _meshOverlay = MeshOverlay(
          vertexShader: renderer.shaders['DebugLineVertex']!,
          fragmentShader: renderer.shaders['DebugLine']!,
        );
        renderer.renderSteps.addContributor(_meshOverlay!);
      }
    }

    _assets = ResourceCache<String, ModelAsset>(
      load: (label) {
        final source = kSources.firstWhere((s) => s.label == label);
        return source.load(device: _device!, checkerAlbedo: _checkerAlbedo!);
      },
    );

    // Deliberately not awaited: the first frame must not wait for a model to
    // decode. `unawaited` says so rather than leaving it to be read as a
    // forgotten `await`. A golden run does wait for it, but it waits in
    // `build` rather than here — see [_staged].
    if (_renderer != null) unawaited(_selectSource(_startupSourceIndex()));

    if (const bool.fromEnvironment('FLUTTER3D_MRT_PROBE')) {
      unawaited(_renderer?.probeMultipleRenderTargets().then(debugPrint));
    }

    SchedulerBinding.instance.addTimingsCallback(_onFrameTimings);

    _ticker = createTicker((elapsed) {
      setState(() => _elapsed = elapsed);
    })..start();

    // A golden run draws whether or not the window is on a screen — see
    // `GoldenRunner.drive`.
    _golden?.drive();
  }

  /// Selects whatever the tap landed on, or clears the selection.
  ///
  /// The ray is built from logical widget coordinates, not physical pixels: the
  /// two differ by the device pixel ratio, and the ray only depends on the
  /// aspect ratio, which they share.
  void _handleTap(Offset position, Size size) {
    _raycaster.setFromScreen(
      _camera,
      position.dx,
      position.dy,
      width: size.width,
      height: size.height,
    );
    final hit = _raycaster.intersectScene(_scene);

    setState(() {
      _selection.clear();
      if (hit == null) {
        _pickDescription = null;
        return;
      }
      _selection.add(hit.requireNode);
      _pickDescription =
          '${hit.requireNode.name ?? 'mesh'} · '
          'tri ${hit.triangleIndex} · '
          '${hit.distance.toStringAsFixed(2)} away · '
          'uv ${hit.uv.x.toStringAsFixed(2)},${hit.uv.y.toStringAsFixed(2)}'
          '${hit.approximate ? ' (bounds only)' : ''}';
    });
  }

  /// Replaces a loaded model with a batch of it, for `GoldenScene.instances`.
  ///
  /// The first mesh of the model, drawn that many times on a grid under the
  /// same pivot, each copy turned, scaled and tinted by its index so that no
  /// two agree and a stage reading the wrong float shows it. The model itself
  /// leaves the scene: the batch is the picture, not an addition to it.
  void _batchForGolden(ModelInstance instance) {
    if (_stagedContent case final staged?) {
      // A 0.8 scene's own arrangement, built before this `setState` because
      // building it may have waited on a file. The lights and the ambient are
      // the builder's to set; see `GoldenStages`.
      if (!staged.keepModel) instance.removeFromScene();
      staged.nodes.forEach(_modelPivot.add);
      return;
    }
    if (_golden?.scene.reflectionProbe ?? false) {
      // The room is the picture, as the lightmapped one is. The ambient
      // strength goes to one for the *capture*: a probe binds no probe to
      // what it draws, so inside the six faces the walls are lit by the flat
      // term, and at six per cent they would be walls nobody could read in
      // the ball. The balls themselves read the probe at its own strength —
      // see `ReflectionProbeNode.intensity` — and this knob does not reach
      // them.
      instance.removeFromScene();
      _scene.ambientIntensity = 1.0 * LightNode.legacyUnit;
      _modelPivot.add(GoldenExtras.probeRoom(_device!));
      return;
    }
    if (_golden?.scene.lightmapped ?? false) {
      // The room is the picture; the model was only ever a way in. And the
      // sun goes out: `GoldenScene.lights` toggles the three lamps and never
      // the sun, which every other scene wants on, and a lightmap lit by a
      // sun as well is a lightmap nobody can see.
      instance.removeFromScene();
      _sun.isVisible = false;
      _modelPivot.add(GoldenExtras.lightmappedRoom(_device!));
      return;
    }
    if (_golden?.scene.reflections.enabled ?? false) {
      // The floor is the picture, and the model was only ever a way in — the
      // same trade the probe and lightmapped rooms make.
      //
      // The sun goes out and the ambient comes up a little. A polished floor
      // under a directional light is a specular streak, and a streak and a
      // reflection look alike enough that one has been mistaken for the other
      // in this repository before: see `ReflectionSettings.debugOnly`. With no
      // sun, everything on the floor that is not the floor is the march's.
      instance.removeFromScene();
      _sun.isVisible = false;
      _scene.ambientIntensity = 0.25 * LightNode.legacyUnit;
      for (final node in GoldenExtras.mirrorRoom(_device!)) {
        _modelPivot.add(node);
      }
      return;
    }
    if (_golden?.scene.ambientOcclusion.enabled ?? false) {
      // The corner is the picture. Ambient well up and the sun out, for the
      // reason written on `GoldenExtras.occlusionCorner`: occlusion multiplies
      // the ambient term, and at the demo's 0.06 a correct pass takes six per
      // cent off the corners and is invisible.
      instance.removeFromScene();
      _sun.isVisible = false;
      _scene.ambientIntensity = 0.9 * LightNode.legacyUnit;
      for (final node in GoldenExtras.occlusionCorner(_device!)) {
        _modelPivot.add(node);
      }
      return;
    }
    if (_golden?.scene.xray.enabled ?? false) {
      // The wall and its two cubes are the picture, as the lightmapped room
      // is; the model was only ever a way in.
      instance.removeFromScene();
      for (final node in GoldenExtras.xrayRoom(_device!)) {
        _modelPivot.add(node);
      }
      return;
    }
    final count = _golden?.scene.instances ?? 0;
    if (count <= 0 || instance.meshes.isEmpty) return;
    final first = instance.meshes.first;
    final batch = InstancedMeshNode(
      first.mesh,
      first.material,
      capacity: count,
      name: 'batch',
    );
    final side = math.sqrt(count).ceil();
    final half = (side - 1) / 2.0;
    for (var i = 0; i < count; i++) {
      final row = i ~/ side;
      final col = i % side;
      final scale = 0.5 + 0.15 * (i % 4);
      batch.addInstance(
        vm.Matrix4.identity()
          ..setTranslationRaw((col - half) * 1.6, 0.0, (row - half) * 1.6)
          ..rotateY(i * 0.37)
          ..scaleByDouble(scale, scale, scale, 1.0),
        color: LinearColor(
          0.55 + 0.45 * ((i * 7) % 5) / 4.0,
          0.55 + 0.45 * ((i * 3) % 5) / 4.0,
          0.55 + 0.45 * ((i * 11) % 5) / 4.0,
          1.0,
        ),
      );
    }
    instance.removeFromScene();
    _modelPivot.add(batch);
  }

  /// Index of the model named by `FLUTTER3D_SOURCE`, or 0.
  ///
  /// Matched case-insensitively on a substring so a capture command can say
  /// `teapot` instead of quoting the full chip label.
  int _startupSourceIndex() {
    final wanted = (_golden?.scene.source ?? startupSourceFromEnvironment())
        .trim()
        .toLowerCase();
    if (wanted.isEmpty) return 0;
    for (var i = 0; i < kSources.length; i++) {
      if (kSources[i].label.toLowerCase().contains(wanted)) return i;
    }
    debugPrint(
      'FLUTTER3D_SOURCE: no model matches "$wanted"; using the first.',
    );
    return 0;
  }

  /// Records the most recent frame's UI and raster durations.
  ///
  /// Deliberately without `setState`: the ticker already rebuilds every frame,
  /// and asking for another build from inside a timings callback schedules a
  /// frame from within frame reporting.
  void _onFrameTimings(List<FrameTiming> timings) {
    if (timings.isEmpty) return;
    final last = timings.last;
    _uiMicros = last.buildDuration.inMicroseconds;
    _rasterMicros = last.rasterDuration.inMicroseconds;
  }

  @override
  void dispose() {
    SchedulerBinding.instance.removeTimingsCallback(_onFrameTimings);
    _ticker?.dispose();
    _held?.release();
    // The rest is keyed on the device, in dependency order: the cache, the
    // checker texture and the renderer all hold objects the device owns, so
    // the device goes last. One guard rather than one per field, because
    // everything below the device in `_openScene` is assigned synchronously
    // once it exists — a null device means none of those `late final`s were
    // ever touched.
    final device = _device;
    if (device != null) {
      _assets.clear();
      final checker = _checkerAlbedo;
      if (checker != null) device.releaseTexture(checker);
      _renderer?.dispose();
      device.dispose();
    }
    super.dispose();
  }

  Future<void> _selectSource(int index) async {
    final renderer = _renderer;
    if (renderer == null) return;

    final source = kSources[index];
    setState(() {
      _sourceIndex = index;
      _loadError = null;
    });

    final stopwatch = Stopwatch()..start();
    final ResourceHandle<ModelAsset> handle;
    try {
      handle = await _assets.acquire(source.label);
    } catch (error) {
      if (!mounted) return;
      // Log as well as show: a message that only reaches the UI is invisible when
      // the failure happens during automated checks.
      debugPrint('Model load failed for ${source.label}: $error');
      if (_sourceIndex == index) setState(() => _loadError = '$error');
      return;
    }
    stopwatch.stop();

    // A late load must not replace what the user has since selected — but the
    // reference still has to go back, or the cache would hold it forever.
    if (!mounted || _sourceIndex != index) {
      handle.release();
      return;
    }

    _held?.release();
    _held = handle;
    final asset = handle.value;
    _lastLoadMillis = stopwatch.elapsedMilliseconds;

    // A staged scene's content, awaited here rather than inside the
    // `setState` below: the first frame counted is the first one after that
    // block, and it has to find the content already in place.
    if (_golden?.scene.stage case final stage?) {
      _stagedContent = await stage(
        GoldenStage(
          device: renderer.device,
          renderer: renderer,
          scene: _scene,
          camera: _camera,
          view: _view,
          orbit: _orbit,
          sun: _sun,
        ),
      );
      if (!mounted) return;
    }

    setState(() {
      _instance?.removeFromScene();
      _selection.clear();
      _pickDescription = null;

      final instance = asset.instantiate(_scene, parent: _modelPivot);
      _instance = instance;
      _asset = asset;
      _batchForGolden(instance);

      // An animated model plays by default: a viewer that loads a clip and then
      // shows a still frame looks broken. A capture can pin it instead.
      final frozen =
          _golden?.scene.animationTime ?? startupAnimationTimeFromEnvironment();
      if (frozen != null) {
        instance.player
          ?..play()
          ..pause()
          ..seek(frozen);
      } else {
        instance.player?.play();
      }

      // After the seek, because a weights track would otherwise write over
      // these on the very frame they were set. See `GoldenScene.morphWeights`
      // for why a scene sets them by hand at all.
      final weights = _golden?.scene.morphWeights ?? const <double>[];
      if (weights.isNotEmpty) {
        for (final mesh in instance.meshes) {
          mesh.morph?.setWeights(weights);
        }
      }

      // Every material a newly loaded model brought with it arrives on the
      // engine default, which is PBR. Pushing the chosen model onto them here
      // rather than only from the control panel is what makes the lighting
      // switchable at all from outside the UI — and its absence is why five of
      // the six lighting goldens recorded byte-identical PBR images and then
      // passed against each other's references.
      //
      // Not for a staged scene, whose materials name their own models — the
      // layered model, unlit cards, Lambert floors — and would all be turned
      // back into plain PBR here.
      if (_stagedContent == null) {
        final parameters = _golden?.scene.materialParameters ?? const {};
        for (final mesh in _scene.meshes) {
          mesh.material.lighting = _lighting;
          for (final MapEntry(:key, :value) in parameters.entries) {
            mesh.material.parameters[key] = Float32List.fromList(value);
          }
        }
      }

      // Show what the model actually uses, so the numbers on the sliders are not
      // a lie the moment a new model loads. A file with no materials at all — the
      // teapot, for instance — lands on the engine defaults, which is exactly the
      // case where the sliders are most useful.
      final first = _scene.meshes.isEmpty ? null : _scene.meshes.first.material;
      if (first != null) {
        _roughness = first.roughness;
        _metallic = first.metallic;
      }

      // Measure the model in its rest pose, whatever the pivot happens to be
      // holding right now.
      //
      // The floor, the camera distance and the scene lights are all derived
      // from these bounds, once, here — on whichever build the asynchronous
      // load happened to finish on. `cube-shadow-mover` turns the pivot a
      // little on every build, so the bounds it was measured by used to be a
      // function of how long the load took, and the whole frame moved with
      // them. Measured: the load normally lands on build 3 and the camera sits
      // at 13.994; delayed by 400 ms it lands on build 14, the camera goes to
      // 15.884, and 9878 of 172800 pixels disagree with the reference — 5.7%
      // against a 0.2% limit. It is a race that this machine simply keeps
      // winning the same way.
      //
      // Zeroing the pivot makes the measurement a function of the model
      // instead. Nothing else reads the pivot in this method, and the next
      // build puts the turn straight back — see the mover block in build().
      _modelPivot.setRotationYawPitchRoll(0.0, 0.0, 0.0);

      // Frame the newly placed model, and tie the depth range to it so small
      // models do not z-fight.
      // The ground is sized from the model, so it must not be in the bounds the
      // model is measured by — nor in the ones the camera frames, or every
      // scene would be viewed from far enough away to fit a floor six times its
      // width.
      _ground.removeFromParent();
      final bounds = _scene.computeBounds();
      _placeGround(bounds);

      _orbit.frameBounds(bounds);
      // After framing, because frameBounds sets the distance but leaves the
      // angles alone — a capture that names an angle has to keep it.
      final golden = _golden?.scene;
      final orbit = golden != null
          ? (yaw: golden.yaw, pitch: golden.pitch)
          : startupOrbitFromEnvironment();
      if (orbit != null) {
        _orbit
          ..yaw = orbit.yaw
          ..pitch = orbit.pitch
          ..apply();
      }
      _orbit.syncProjectionDepth(_camera);
      _placeSceneLights(bounds);
      _placeGoldenCamera(bounds);
      _populateMeshOverlayGolden(bounds);
      // Last, inside the same setState as the placing: a golden's first frame
      // is the first frame after this line, and it must see everything above
      // it already done. See [_staged].
      _staged = true;
    });
  }

  /// `qa-10`'s own golden: a wireframe cube (lines), two vertex handles and
  /// one selected edge as a ribbon (handles), and a translucent wash over one
  /// face at the design's own `#004F58` (fill) — all three of `MeshOverlay`'s
  /// batches populated in one scene, so the frame proves out `view-05`'s own
  /// "N edges, 3 draws" in a picture rather than only in a unit test.
  ///
  /// Called once the camera has its final, frozen position for this golden —
  /// `lookFrom` needs the eye and basis vectors, and nothing here moves again
  /// before the frame is captured.
  void _populateMeshOverlayGolden(Aabb3 bounds) {
    final overlay = _meshOverlay;
    final golden = _golden?.scene;
    if (overlay == null || golden == null) return;
    if (!bounds.min.x.isFinite) return;

    overlay.lookThrough(
      _camera,
      golden.width.toDouble(),
      golden.height.toDouble(),
    );

    // Drawn on the model's own bounds rather than an assumed unit cube: the
    // pivot that frames the model onto the camera moves and scales it, and
    // the overlay's positions are world-space, not the model's local space.
    final lo = bounds.min;
    final hi = bounds.max;
    final c000 = Vector3(lo.x, lo.y, lo.z);
    final c001 = Vector3(lo.x, lo.y, hi.z);
    final c010 = Vector3(lo.x, hi.y, lo.z);
    final c011 = Vector3(lo.x, hi.y, hi.z);
    final c100 = Vector3(hi.x, lo.y, lo.z);
    final c101 = Vector3(hi.x, lo.y, hi.z);
    final c110 = Vector3(hi.x, hi.y, lo.z);
    final c111 = Vector3(hi.x, hi.y, hi.z);

    // High-contrast, chosen for legibility against the checkerboard rather
    // than to match any UI palette — this is a technical scene, not a
    // rendering of the app's own selection colours.
    final wire = LinearColor.fromSrgb(0.0, 1.0, 1.0);
    overlay
      ..edge(c000, c100, wire)
      ..edge(c100, c110, wire)
      ..edge(c110, c010, wire)
      ..edge(c010, c000, wire)
      ..edge(c001, c101, wire)
      ..edge(c101, c111, wire)
      ..edge(c111, c011, wire)
      ..edge(c011, c001, wire)
      ..edge(c000, c001, wire)
      ..edge(c100, c101, wire)
      ..edge(c110, c111, wire)
      ..edge(c010, c011, wire);

    // Two vertex handles and one selected edge, distinct from the wireframe.
    final selected = LinearColor.fromSrgb(1.0, 1.0, 0.0);
    overlay
      ..point(c111, selected)
      ..point(c110, selected)
      ..ribbon(c111, c110, selected);

    // `#004F58` — the design's own fill colour, converted from sRGB bytes.
    overlay.wash(
      c010,
      c110,
      c111,
      LinearColor.fromSrgb(0 / 255, 79 / 255, 88 / 255),
    );
  }

  /// Puts the second camera where the overlay can draw its whole frustum.
  ///
  /// Only for the golden that asks for camera frusta; nothing else in the demo
  /// has a use for a camera it does not look through.
  ///
  /// Scaled by the model, as the lights and the ground are, and the near and
  /// far planes with it: `PerspectiveProjection`'s defaults reach a thousand
  /// units, and a frustum a thousand units deep drawn around a one-unit cube is
  /// four lines leaving the frame in four directions. Sized to the model, it is
  /// a wedge the size of the thing it is pointed at, which is what makes the
  /// picture readable.
  ///
  /// The far plane is put *past* the model rather than short of it, so the
  /// wedge encloses the cube instead of stopping beside it — a frustum that
  /// shares no screen space with what the frame is otherwise about reads as
  /// four stray lines.
  void _placeGoldenCamera(Aabb3 bounds) {
    if (!(_golden?.scene.debug.cameraFrustums ?? false)) return;
    if (!bounds.min.x.isFinite) return;

    final center = (bounds.min + bounds.max)..scale(0.5);
    final radius = math.max(
      ((bounds.max - bounds.min)..scale(0.5)).length,
      1e-3,
    );

    // Roughly opposite the orbit camera, which sits up and to the +x, +z side
    // at the golden's yaw of 0.7 — so the apex is on the far left of the frame
    // and the wedge opens across it towards the viewer.
    final camera = _frustumCamera ??= CameraNode(
      projection: PerspectiveProjection(
        fieldOfView: 0.7,
        near: radius * 0.35,
        far: radius * 3.0,
      ),
      name: 'frustum camera',
    );
    if (camera.parent == null) _scene.add(camera);
    camera
      ..setPosition(
        center.x - radius * 1.5,
        center.y + radius * 1.0,
        center.z - radius * 1.15,
      )
      ..lookAt(center);
  }

  /// Sits the ground plane just under the model and scales it to suit.
  ///
  /// Recomputed per model because the scenes range from a one-unit cube to a
  /// two-hundred-unit wall, and a fixed plane would either be invisible or fill
  /// the frame.
  void _placeGround(Aabb3 bounds) {
    _ground.removeFromParent();
    if (!_showGround) {
      _groundPending = false;
      return;
    }
    if (!bounds.min.x.isFinite) {
      // Nothing measurable yet. A skinned mesh has no world bounds until its
      // skeleton has been posed, and the pose happens during the first draw —
      // so a rigged model installed here measures as empty and, before this
      // flag existed, silently never got a floor at all. Which floor a frame
      // had then depended on load timing, and the golden for the rigged figure
      // failed about one run in three.
      _groundPending = true;
      return;
    }
    _groundPending = false;
    if (!bounds.min.x.isFinite) return;

    final center = (bounds.min + bounds.max)..scale(0.5);
    final extent = (bounds.max - bounds.min)..scale(0.5);
    final radius = math.max(extent.length, 1e-3);

    // Dropped for the golden that needs a gap between caster and receiver; see
    // GoldenScene.groundDrop. Widened with it so the shadow still lands on it,
    // and stretched for the golden that looks along it rather than past it —
    // see GoldenScene.groundScale.
    final golden = _golden?.scene;
    final drop = radius * (golden?.groundDrop ?? 0.0);
    final reach = radius * ((golden?.groundScale ?? 3.0) + drop);
    _scene.add(_ground);
    _ground
      ..setPosition(center.x, bounds.min.y - radius * 0.02 - drop, center.z)
      ..setScale(reach, 1.0, reach);
  }

  /// Puts the point and spot lights at a sensible distance for this model.
  ///
  /// Scaled by the model rather than fixed: inverse-square falloff means a
  /// distance that flatters a one-unit cube leaves a two-hundred-unit scene in
  /// the dark, and the intensity would have to be retuned per model instead.
  void _placeSceneLights(Aabb3 bounds) {
    final center = (bounds.min + bounds.max)..scale(0.5);
    final radius = ((bounds.max - bounds.min)..scale(0.5)).length;
    final distance = radius <= 0.0 ? 1.5 : radius * 2.0;

    _fill.setPosition(
      center.x - distance,
      center.y + distance * 0.35,
      center.z + distance * 0.6,
    );
    // Intensity is in candela, so with inverse-square falloff it has to grow
    // with the square of the distance to keep the same brightness on the model.
    // The factor on each is the one the constructor gives these lights, and
    // without it they are some five thousand times too dim to show.
    _fill
      ..intensity = 1.0 * LightNode.legacyUnit * distance * distance
      ..range = distance * 6.0;

    // Spread around the model, each at a different distance and height, so no
    // two rows of the atlas hold the same view.
    //
    // The radius **shrinks** with the index, which is the whole point when
    // there are more casters than rows: the lights added last are the nearest,
    // so choosing by relevance and choosing by scene order pick different sets.
    // The first attempt had the radius fixed and the height rising with the
    // index, which made scene order agree with distance — and
    // `cube-shadow-crowded` passed with the ranking stubbed out to a constant,
    // pinning nothing at all.
    for (var i = 0; i < _extraPoints.length; i++) {
      final angle = (i + 1) * math.pi * 2.0 / (_extraPoints.length + 1);
      final radius = distance * (1.7 - 0.22 * i);
      _extraPoints[i]
        ..setPosition(
          center.x + math.cos(angle) * radius,
          center.y + distance * (0.9 - 0.12 * i),
          center.z + math.sin(angle) * radius,
        )
        ..intensity = 1.0 * LightNode.legacyUnit * distance * distance
        ..range = distance * 6.0;
    }

    _spot.setPosition(
      center.x + distance * 0.4,
      center.y + distance * 1.6,
      center.z + distance * 0.4,
    );
    _spot
      ..lookAt(center)
      ..intensity = 2.5 * LightNode.legacyUnit * distance * distance
      ..range = distance * 6.0;
  }

  /// [settings] as the golden scene changes them — see
  /// `GoldenScene.configure`. Unchanged for every scene that asks for nothing
  /// and for a person driving the demo.
  RenderSettings _configured(RenderSettings settings) =>
      _golden?.scene.configure?.call(settings) ?? settings;

  void _applyLighting(LightingModel model) {
    setState(() {
      _lighting = model;
      for (final mesh in _scene.meshes) {
        mesh.material.lighting = model;
      }
    });
  }

  /// Pushes the slider values onto every material in the scene.
  ///
  /// Deliberately unconditional: a viewer's sliders are overrides, and blocking
  /// them for files that ship materials was wrong twice over — it left a dead
  /// control, and it did so even for files with no materials at all, where there
  /// was nothing to protect.
  ///
  /// The trade-off is that a multi-material model gets flattened to one roughness
  /// while dragging. Reselecting the model restores the authored values, since
  /// materials are rebuilt per asset.
  void _applyMaterialSliders() {
    for (final mesh in _scene.meshes) {
      mesh.material
        ..roughness = _roughness
        ..metallic = _metallic;
    }
  }

  @override
  Widget build(BuildContext context) {
    final renderer = _renderer;
    final initError = _initError;
    if (renderer == null) {
      return Scaffold(
        backgroundColor: const Color(0xFF0E1014),
        // No renderer and no error is the gap while the backend is being
        // built, which exists because loading the shader bundle became
        // asynchronous. It used to be impossible, and `_initError!` used to say
        // so; an empty frame is the honest thing to show for the one frame it
        // usually lasts.
        body: SafeArea(
          child: initError == null
              ? const SizedBox.shrink()
              : ErrorPanel(error: initError, stack: _initStack),
        ),
      );
    }

    // Animate the pivot, not the renderer: the spin is now a property of the
    // scene, so one object could spin while another stays put.
    final seconds = _elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    if (_spinning) {
      _modelPivot.setRotationYawPitchRoll(seconds * 0.7, 0.0, 0.0);
    }

    // A caster that moves, for the golden that has to prove a moving shadow
    // follows it. Driven by a frame count and then held still, not by the
    // clock: a golden must be identical on the frame it is compared on, which
    // is why the turntable above is off for every scene. Counting frames and
    // stopping well before the capture gives motion *and* a settled pose, so
    // the atlas must have been redrawn after the opening one.
    if (_golden?.scene.moverFrames case final int frames when frames > 0) {
      _moverFrame++;
      final held = _moverFrame < frames ? _moverFrame : frames;
      _modelPivot.setRotationYawPitchRoll(held * 0.02, 0.0, 0.0);
    }

    // `G0`: a golden that moves its camera, by frame count rather than by the
    // clock, for the reason the mover above counts frames. The renderer's
    // index rather than a count of builds, as a staged scene's motion is: a
    // build whose frame the renderer held drew nothing, and a count of builds
    // would run ahead of the frames drawn.
    if (_golden?.scene.cameraAt case final at? when _staged) {
      final orbit = at(renderer.frameIndex);
      _orbit
        ..yaw = orbit.yaw
        ..pitch = orbit.pitch
        ..apply();
      _orbit.syncProjectionDepth(_camera);
    }

    // A staged scene's motion, keyed to the index of the frame about to be
    // drawn — see `GoldenStaged.everyFrame`.
    final instance = _instance;
    if (_stagedContent?.everyFrame case final every?
        when _staged && instance != null) {
      every(renderer.frameIndex, instance);
    }

    // The model's own clips advance on the same clock. A delta rather than the
    // elapsed total, so pausing the player actually pauses it instead of making
    // it jump on resume.
    final delta =
        (_elapsed - _lastTick).inMicroseconds / Duration.microsecondsPerSecond;
    _lastTick = _elapsed;
    if (delta > 0.0 && delta < 0.5) _instance?.player?.advance(delta);

    // A golden run holds its surface back until the scene is staged, so that
    // the frame it counts as its first is the first one drawn of the scene it
    // names. A person watching gets the surface immediately, empty, as before.
    // See [_staged] for what a frame drawn ahead of the staging decides, and
    // for the two pictures that came of it.
    final holdingForStaging = _golden != null && !_staged;
    // A golden run checking occlusion marks every mesh, the hardest case for
    // "leaves out only what is hidden" — see `GoldenRunner.occlusion`.
    final occlusion = _golden?.occlusion ?? OcclusionMode.none;
    if (occlusion != OcclusionMode.none) {
      for (final node in _scene.meshes) {
        node.occluder = true;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0E1014),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => Column(
            children: <Widget>[
              Expanded(
                child: _loadError != null
                    ? LoadErrorPanel(message: _loadError!)
                    : holdingForStaging
                    ? const SizedBox.shrink()
                    : OrbitGestureDetector(
                        controller: _orbit,
                        onChanged: () => setState(() {
                          _orbit.syncProjectionDepth(_camera);
                        }),
                        onTapPoint: _handleTap,
                        child: SceneSurface(
                          renderer: renderer,
                          scene: _scene,
                          view: _view,
                          // A golden renders at a size it names, or the
                          // reference depends on the window it was recorded on
                          // and no two machines agree.
                          fixedSize: _golden == null
                              ? null
                              : Size(
                                  _golden.scene.width.toDouble(),
                                  _golden.scene.height.toDouble(),
                                ),
                          settings: _configured(
                            RenderSettings(
                              specular: _specular,
                              exposure: _exposure,
                              wireframe: _wireframe,
                              backfaceCulling: _culling,
                              debug: _debug,
                              highlighted: _selection,
                              bloom: _bloom,
                              shadows: _shadows,
                              // The normals view is not light, so the display
                              // transform would corrupt it: a normal encoded as
                              // RGB has no business being rolled off or exposed.
                              tonemap: _lighting != LightingModel.normals,
                              showSurfaceBuffer: _showSurfaceBuffer,
                              showShadowMap: _showShadowMap,
                              sky: _sky,
                              autoExposure: _autoExposure,
                              xray: _xray,
                              reflections: _reflections,
                              ambientOcclusion: _ambientOcclusion,
                              occlusion: occlusion,
                            ),
                          ),
                          onFrame: (frame) {
                            _lastFrame = frame;
                            if (_groundPending) {
                              // Retried rather than given up on. By now the
                              // first draw has posed any skeleton, so the
                              // bounds are real.
                              //
                              // In the rest pose, for the same reason as at the
                              // load site above: which frame the measurement
                              // lands on must not decide how big the floor is.
                              _modelPivot.setRotationYawPitchRoll(
                                0.0,
                                0.0,
                                0.0,
                              );
                              _placeGround(_scene.computeBounds());
                            }
                            _capture?.offer(renderer.device, frame);
                            // Missing this was why the first recording run
                            // never finished: the scene's settings were being
                            // applied, but nothing counted frames, so the app
                            // simply ran for ever.
                            _golden?.offer(renderer.device, frame);
                          },
                        ),
                      ),
              ),
              // Bounded and scrollable: the panel grows with every feature, and an
              // unbounded one squeezed the viewport down to a single pixel row on
              // a short window — which looks exactly like a renderer that stopped
              // drawing.
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: constraints.maxHeight * 0.55,
                ),
                child: SingleChildScrollView(
                  child: ControlPanel(
                    sources: kSources,
                    sourceIndex: _sourceIndex,
                    onSource: _selectSource,
                    lighting: _lighting,
                    onLighting: _applyLighting,
                    roughness: _roughness,
                    onRoughness: (v) => setState(() {
                      _roughness = v;
                      _applyMaterialSliders();
                    }),
                    metallic: _metallic,
                    onMetallic: (v) => setState(() {
                      _metallic = v;
                      _applyMaterialSliders();
                    }),
                    specular: _specular,
                    onSpecular: (v) => setState(() => _specular = v),
                    exposure: _exposure,
                    onExposure: (v) => setState(() => _exposure = v),
                    // The slider is a share of the old unit; the scene's
                    // ambient is lux.
                    ambient: _scene.ambientIntensity / LightNode.legacyUnit,
                    onAmbient: (v) => setState(
                      () => _scene.ambientIntensity = v * LightNode.legacyUnit,
                    ),
                    wireframe: _wireframe,
                    onWireframe: (v) => setState(() => _wireframe = v),
                    spinning: _spinning,
                    onSpinning: (v) => setState(() => _spinning = v),
                    culling: _culling,
                    onCulling: (v) => setState(() => _culling = v),
                    debug: _debug,
                    onDebug: (v) => setState(() => _debug = v),
                    lights: <LightNode>[_sun, _light, _fill, _spot],
                    onLightsChanged: () => setState(() {}),
                    bloom: _bloom,
                    onBloom: (v) => setState(() => _bloom = v),
                    shadows: _shadows,
                    onShadows: (v) => setState(() => _shadows = v),
                    ground: _showGround,
                    onGround: (v) => setState(() {
                      _showGround = v;
                      _ground.removeFromParent();
                      _placeGround(_scene.computeBounds());
                    }),
                    uiMicros: _uiMicros,
                    rasterMicros: _rasterMicros,
                    pick: _pickDescription,
                    player: _instance?.player,
                    onPlayerChanged: () => setState(() {}),
                    // Every drawn node that morphs, not the instance's list:
                    // the panel is about what is on screen, and a model
                    // reloaded leaves the old instance behind.
                    morphNodes: <MeshNode>[
                      for (final mesh in _scene.meshes)
                        if (mesh.morph != null) mesh,
                    ],
                    onFrameAll: () => setState(() {
                      _orbit.frameBounds(_scene.computeBounds());
                      _orbit.syncProjectionDepth(_camera);
                    }),
                    renderer: renderer,
                    scene: _scene,
                    asset: _asset,
                    frame: _lastFrame,
                    loadMillis: _lastLoadMillis,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
