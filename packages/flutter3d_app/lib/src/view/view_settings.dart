/// The groups a `Flutter3dView` takes its options in: the device, the view,
/// the loop and the plugins.
///
/// **Groups, so the widget can grow.** A view with thirty-four named
/// parameters is a constructor nobody reads, and every one added later makes
/// it longer. Each group is a final, const class with a complete `copyWith`,
/// so an option added in a minor release lands in one group with a default,
/// and a caller that never named it is untouched.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart'
    show InputState, SeatInput, SimulationFactory, WorldTiming;

import '../surface/scene_surface.dart' show CanvasSize, FramePresenter;
import 'flutter3d_view.dart' show Flutter3dEngine, ViewResolution;

/// Where a `Flutter3dView`'s simulation runs: in the view's own loop, on
/// the thread that draws ([SimulationPlacement.inline]), or in an isolate of
/// its own ([SimulationPlacement.isolate]).
///
/// **An open set**: a later minor may add a placement (a worker of the
/// browser's, a server) without breaking anybody's code, so there is no
/// `switch` to write over it.
final class SimulationPlacement {
  /// In the view's own loop, `Flutter3dEngine.loop`, stepped once a frame
  /// on the thread that draws: the default, and what a game whose systems
  /// `onCreated` adds wants.
  ///
  /// What `Flutter3dEngine.simulation.submit` is handed goes to
  /// [applyInput] at the start of the next step; null drops it, for a game
  /// that writes the loop's `InputState` directly.
  const SimulationPlacement.inline({this.applyInput})
    : factory = null,
      arguments = null,
      debugName = null;

  /// In an isolate spawned for it: [factory], a top-level function or a
  /// static method, builds the loop there from [arguments], which must be
  /// plain values that cross isolates. The view steps it once a frame by
  /// the frame's time (`IsolateSimulation.advance`), so it pauses with the
  /// view, and draws what it publishes (`Flutter3dEngine.simulation`).
  ///
  /// **On the web there is no isolate a package can spawn**, so the same
  /// factory is called in this isolate and its loop stepped by the view, as
  /// `SimulationSetup.local` builds it: one factory, both places, and the
  /// game reads the same handle either way.
  const SimulationPlacement.isolate(
    SimulationFactory this.factory, {
    this.arguments,
    this.debugName,
  }) : applyInput = null;

  /// What builds the simulation where it runs; null for
  /// [SimulationPlacement.inline], which runs in the view's own loop.
  final SimulationFactory? factory;

  /// The plain values [factory] is handed.
  final Object? arguments;

  /// The isolate's name in a debugger.
  final String? debugName;

  /// Inline, what `Flutter3dEngine.simulation.submit` hands on: told each
  /// input and its seat ([SeatInput]) at the start of the next step. Null
  /// drops them.
  final void Function(SeatInput input)? applyInput;

  @override
  String toString() => factory == null
      ? 'SimulationPlacement.inline'
      : 'SimulationPlacement.isolate';
}

/// The device a `Flutter3dView` draws with: one to borrow or where to open
/// one, what shows its frames, and what is done when it is lost.
final class DeviceSettings {
  /// Settings that open a device of the view's own from this platform's
  /// backends, present through the registry it came from and show the
  /// fallback banner, with no callbacks, unless said otherwise.
  const DeviceSettings({
    this.device,
    this.renderer,
    this.devices,
    this.presenter,
    this.fallbackBanner = true,
    this.onDeviceLost,
    this.onDeviceRestored,
    this.canvasSize = const CanvasSize.layout(),
  });

  /// A device to borrow instead of opening one.
  final GraphicsDevice? device;

  /// A renderer to borrow instead of making one; it must be over [device].
  final Renderer? renderer;

  /// Where to open the device from; null uses this platform's backends, in
  /// a registry of this view's own.
  final DeviceRegistry? devices;

  /// What shows a drawn frame; null presents it through the registry the
  /// device came from ([devices]). A test without a backend passes its own.
  final FramePresenter? presenter;

  /// Whether the view says so on screen when the backend it preferred would
  /// not start and another draws instead — Impeller off, so the frames come
  /// from the software rasteriser. True by default: a picture drawn on the
  /// CPU looks like a slow game, and nobody finds the switch from that. The
  /// banner can be closed; the engine's log has the reasons either way.
  final bool fallbackBanner;

  /// Told when the device stops working — a WebGL context lost, a WebGPU
  /// device lost — before the view waits for it or opens another. Nothing is
  /// drawn until [onDeviceRestored]; the loop goes on stepping.
  final void Function(DeviceLostEvent event)? onDeviceLost;

  /// Told when the engine draws again after a loss: the device came back, or
  /// the view opened a new one from [devices] (only when it opened the first
  /// itself), and the renderer was made again over it with the loop's
  /// plugins installed again. **What the application uploaded is gone with
  /// the old device**: upload the scene's meshes and textures again here,
  /// on `engine.device`. A loss the view cannot recover from — a borrowed
  /// device or renderer lost for good, a device that will not open — shows
  /// the view's failure instead.
  final void Function(Flutter3dEngine engine)? onDeviceRestored;

  /// How big the frames are, and with them a browser's canvas: the layout's
  /// size times the pixel ratio by default ([CanvasSize.layout], capped
  /// where it says), so a window resized draws a frame of its new size; or
  /// a size the application fixes ([CanvasSize.fixed]), stretched to the
  /// layout — what `fixedResolution` leaves to the application on the web.
  /// A device the view opens is opened at the fixed size, where there is
  /// one.
  final CanvasSize canvasSize;

  /// A copy with the fields given replaced; a `clear…` flag sets that field
  /// back to null.
  DeviceSettings copyWith({
    GraphicsDevice? device,
    Renderer? renderer,
    DeviceRegistry? devices,
    FramePresenter? presenter,
    bool? fallbackBanner,
    void Function(DeviceLostEvent event)? onDeviceLost,
    void Function(Flutter3dEngine engine)? onDeviceRestored,
    CanvasSize? canvasSize,
    bool clearDevice = false,
    bool clearRenderer = false,
    bool clearDevices = false,
    bool clearPresenter = false,
    bool clearOnDeviceLost = false,
    bool clearOnDeviceRestored = false,
  }) => DeviceSettings(
    device: clearDevice ? null : device ?? this.device,
    renderer: clearRenderer ? null : renderer ?? this.renderer,
    devices: clearDevices ? null : devices ?? this.devices,
    presenter: clearPresenter ? null : presenter ?? this.presenter,
    fallbackBanner: fallbackBanner ?? this.fallbackBanner,
    onDeviceLost: clearOnDeviceLost ? null : onDeviceLost ?? this.onDeviceLost,
    onDeviceRestored: clearOnDeviceRestored
        ? null
        : onDeviceRestored ?? this.onDeviceRestored,
    canvasSize: canvasSize ?? this.canvasSize,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is DeviceSettings &&
          other.device == device &&
          other.renderer == renderer &&
          other.devices == devices &&
          other.presenter == presenter &&
          other.fallbackBanner == fallbackBanner &&
          other.canvasSize == canvasSize;

  @override
  int get hashCode => Object.hash(
    device,
    renderer,
    devices,
    presenter,
    fallbackBanner,
    canvasSize,
  );
}

/// Why a `Flutter3dView` shows its failure instead of a picture: what
/// `ViewSettings.errorBuilder` is handed.
final class Flutter3dViewFailure {
  /// A failure of [error], thrown at [stackTrace] where there is one, after
  /// the backends in [refusals] said no.
  const Flutter3dViewFailure({
    required this.error,
    this.stackTrace,
    this.refusals = const <String>[],
  });

  /// What stopped the view: what opening a device threw, or the
  /// `DeviceLoss` of a device lost for good.
  final Object error;

  /// Where [error] was thrown, or null for a loss the device reported.
  final StackTrace? stackTrace;

  /// Why each backend tried before the one that failed refused, in the
  /// order they were tried; empty when the first one was tried and failed.
  final List<String> refusals;

  /// Every backend tried, each with why it was rejected, when [error] is a
  /// registry's refusal to open anything — since 1.0.0-rc.4. What an
  /// [ViewSettings.errorBuilder]'s diagnostics or a support report shows in
  /// place of parsing [refusals]; null for any other failure.
  DeviceReport? get deviceReport => switch (error) {
    DeviceUnavailableException(:final report) => report,
    _ => null,
  };

  @override
  String toString() => 'Flutter3dViewFailure($error)';
}

/// When a `Flutter3dView` draws a frame: on every display refresh
/// ([FrameDemand.continuous]), or when one is asked for
/// ([FrameDemand.onRequest]).
///
/// **An open set**: a minor may add reasons to draw (an orbit settling, an
/// upload landing) as a policy here, without a new field beside this one and
/// without breaking anybody's code, so there is no `switch` to write over it.
final class FrameDemand {
  const FrameDemand._(this.name);

  /// A frame on every display refresh, the loop stepped before each: the
  /// default, and what a game or a scene with an animation wants.
  static const FrameDemand continuous = FrameDemand._('continuous');

  /// A frame only when one is asked for: when the view is built again — a
  /// still picture whose parent rebuilds it when something changed — or when
  /// `Flutter3dEngine.requestFrame` is called, by a loader whose model
  /// landed or a scroll that moved the camera in.
  ///
  /// **A requested frame draws as a rebuilt one does**: the scene as it
  /// stands, with nothing stepped and no frame callback called between.
  ///
  /// **Motion holds the view** (`Flutter3dEngine.keepDrawing`): while a
  /// hold is live the view draws and steps on every refresh, as
  /// [continuous] does, and when the last goes it draws once more and waits
  /// again. An `OrbitCamera3D` holds while a finger drags it and while a
  /// fling spins down, a `Model3D` while its clip plays, a `Particles3D`
  /// while it emits or has particles in the air.
  static const FrameDemand onRequest = FrameDemand._('onRequest');

  /// Every policy this version names, in declaration order. A later version
  /// appends; nothing is removed or renamed within a major.
  static const List<FrameDemand> values = <FrameDemand>[continuous, onRequest];

  /// The policy called [name], or null for a name this version does not
  /// know, which is what a setting written by a later version can carry.
  static FrameDemand? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The policy's name, as its constant is called.
  final String name;

  @override
  String toString() => 'FrameDemand.$name';
}

/// What a `Flutter3dView` draws and how: the frame's settings, the view's
/// own, the resolution, when it draws, and what shows instead.
final class ViewSettings {
  /// Settings that draw every frame at native resolution, uncapped, with
  /// the default render settings and a warm-up, unless said otherwise.
  const ViewSettings({
    this.settings = const RenderSettings(),
    this.camera = const CameraViewSettings(),
    this.resolution = ViewResolution.native,
    this.views,
    this.frames = FrameDemand.continuous,
    this.frameRateCap,
    this.lowPowerFrameRateCap,
    this.pacing,
    this.quality,
    this.placeholder = const SizedBox.expand(),
    this.errorBuilder,
    this.warmUp = true,
    this.onWarmUpProgress,
  });

  /// What every frame is drawn with, unless [camera] carries settings of
  /// its own.
  final RenderSettings settings;

  /// The settings of the view through the camera: a visibility hook, an
  /// exposure, a label.
  ///
  /// When `camera.settings` is given it overrides [settings] for the view
  /// it belongs to, drawn alone as the view is when [views] is null; null,
  /// the default, draws with [settings].
  final CameraViewSettings camera;

  /// How many device pixels the view draws per logical pixel.
  final ViewResolution resolution;

  /// Several views drawn into one frame, each in its own viewport fraction —
  /// a stereo pair, a split screen — in place of the one through the view's
  /// camera.
  ///
  /// Null, the default, draws `Flutter3dEngine.view`. Given, it holds one
  /// view or more and is read on every frame, so a caller may fit the
  /// views' projections to the size it is laid out at; the views are the
  /// caller's, and the view leaves them undisposed. `onListenerMoved` still
  /// follows the camera; a tap (`Flutter3dView.onTap`,
  /// `Flutter3dEngine.hitTest`) casts through the view under it.
  final List<CameraView>? views;

  /// When the view draws: [FrameDemand.continuous], on every display
  /// refresh with the loop stepped before each, by default;
  /// [FrameDemand.onRequest] only when the view is built again or a frame is
  /// requested (`Flutter3dEngine.requestFrame`), stepping nothing between,
  /// and on every refresh again while something holds it
  /// (`Flutter3dEngine.keepDrawing`).
  final FrameDemand frames;

  /// Frames a second this view is drawn at most, held to a whole number of
  /// the display's refreshes: sixty on a 120 Hz screen is every other
  /// refresh. The loop steps by all the time since the last drawn frame.
  /// Null, the default, draws on every refresh, and so does a cap of nought
  /// or less.
  final double? frameRateCap;

  /// Frames a second this view is drawn at most while the device saves its
  /// battery (Low Power Mode, `DeviceReading.lowPower`), held to whole
  /// refreshes as [frameRateCap] is; the lower of the two caps wins.
  ///
  /// Null, the default, leaves the frame rate alone and never reads the
  /// device. Where the platform cannot say (Android, the web), nothing
  /// changes either.
  final double? lowPowerFrameRateCap;

  /// How far the view's renderer lets the CPU run ahead of the GPU — the
  /// frames in flight, whether a frame is held while the GPU is behind, the
  /// pipeline-stall threshold — set on `Renderer.pacing` before each frame
  /// is drawn; since 1.0.0-rc.4.
  ///
  /// **On the view, because the view owns the renderer.** A game that wanted
  /// two frames in flight on a phone had to reach into
  /// `Flutter3dEngine.renderer` from `onCreated`, and a later change of mind
  /// had nowhere to go. Read before every frame, so a rebuild with another
  /// pacing takes effect on the next one. Null, the default, leaves the
  /// renderer's own pacing alone, which is how a renderer shared through a
  /// `Flutter3dScope` keeps what its owner set.
  final FramePacing? pacing;

  /// The controller that picks the quality row of every frame this view
  /// draws, or null, the default, to draw [settings] as they are — since
  /// 1.0.0-rc.3.
  ///
  /// Given, each frame is drawn at `AdaptiveQuality.apply` of the frame's
  /// settings, and each frame drawn is fed back to
  /// `AdaptiveQuality.recordFrame`: its time (the passes' GPU time where
  /// the device measured every one, else `FrameResult.cpuMicros`), its
  /// passes, and the device's heat, `DeviceReading.thermalPressure` from
  /// `DeviceReadings.instance`, read at most once a second. So a phone that
  /// warms draws cheaper rows before the system throttles it. The
  /// controller is the caller's and holds its state across rebuilds; equal
  /// settings hold the same one.
  final AdaptiveQuality? quality;

  /// What shows while the device opens.
  final Widget placeholder;

  /// What shows when the view cannot draw — no device would open, or one
  /// was lost for good — built under the view's context with why; null
  /// shows `Flutter3dAppLocalizations.viewDidNotStart` with the reason.
  ///
  /// The shape of `Model3D.errorBuilder` and of Flutter's own
  /// `Image.errorBuilder`: a context for the theme, and the failure with its
  /// stack.
  final Widget Function(BuildContext context, Flutter3dViewFailure failure)?
  errorBuilder;

  /// Whether the view links the scene's pipelines once the device is open
  /// and the first frame is laid out, a little at a time between frames
  /// (`Renderer.warmUpInSlices`), so the first seconds of play do not stall
  /// on each material's first draw. True by default; what `onCreated` added
  /// is what gets linked.
  final bool warmUp;

  /// Told the share of the warm-up done, from just above nought to one:
  /// what a loading bar over the view draws.
  final void Function(double done)? onWarmUpProgress;

  /// A copy with the fields given replaced; a `clear…` flag sets that field
  /// back to null.
  ViewSettings copyWith({
    RenderSettings? settings,
    CameraViewSettings? camera,
    ViewResolution? resolution,
    List<CameraView>? views,
    FrameDemand? frames,
    double? frameRateCap,
    double? lowPowerFrameRateCap,
    FramePacing? pacing,
    AdaptiveQuality? quality,
    Widget? placeholder,
    Widget Function(BuildContext context, Flutter3dViewFailure failure)?
    errorBuilder,
    bool? warmUp,
    void Function(double done)? onWarmUpProgress,
    bool clearViews = false,
    bool clearFrameRateCap = false,
    bool clearLowPowerFrameRateCap = false,
    bool clearPacing = false,
    bool clearQuality = false,
    bool clearErrorBuilder = false,
    bool clearOnWarmUpProgress = false,
  }) => ViewSettings(
    settings: settings ?? this.settings,
    camera: camera ?? this.camera,
    resolution: resolution ?? this.resolution,
    views: clearViews ? null : views ?? this.views,
    frames: frames ?? this.frames,
    frameRateCap: clearFrameRateCap ? null : frameRateCap ?? this.frameRateCap,
    lowPowerFrameRateCap: clearLowPowerFrameRateCap
        ? null
        : lowPowerFrameRateCap ?? this.lowPowerFrameRateCap,
    pacing: clearPacing ? null : pacing ?? this.pacing,
    quality: clearQuality ? null : quality ?? this.quality,
    placeholder: placeholder ?? this.placeholder,
    errorBuilder: clearErrorBuilder ? null : errorBuilder ?? this.errorBuilder,
    warmUp: warmUp ?? this.warmUp,
    onWarmUpProgress: clearOnWarmUpProgress
        ? null
        : onWarmUpProgress ?? this.onWarmUpProgress,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ViewSettings &&
          other.settings == settings &&
          other.camera == camera &&
          other.resolution == resolution &&
          _sameList(other.views, views) &&
          other.frames == frames &&
          other.frameRateCap == frameRateCap &&
          other.lowPowerFrameRateCap == lowPowerFrameRateCap &&
          other.pacing == pacing &&
          identical(other.quality, quality) &&
          other.placeholder == placeholder &&
          other.warmUp == warmUp;

  @override
  int get hashCode => Object.hash(
    settings,
    camera,
    resolution,
    views == null ? null : Object.hashAll(views!),
    frames,
    frameRateCap,
    lowPowerFrameRateCap,
    pacing,
    quality == null ? null : identityHashCode(quality),
    placeholder,
    warmUp,
  );
}

/// How a `Flutter3dView`'s loop runs: its step, its input, its profile,
/// where the simulation is, and when the origin follows the camera.
final class LoopSettings {
  /// Settings that step the default timing deterministically, inline, and
  /// shift the origin past [defaultOriginShift], unless said otherwise.
  const LoopSettings({
    this.timing = const WorldTiming(),
    this.input,
    this.drainLook,
    this.originShift = defaultOriginShift,
    this.simulation = const SimulationPlacement.inline(),
    this.profile = SimulationProfile.deterministic,
  });

  /// How far, in metres, the camera wanders before the view moves the
  /// origin to it by default: a kilometre, where float32 still has a tenth
  /// of a millimetre between neighbours.
  static const double defaultOriginShift = 1000.0;

  /// The loop's fixed step.
  final WorldTiming timing;

  /// The input the loop reads; null makes one.
  final InputState? input;

  /// The view movement a game's devices gathered since the last call, added
  /// into `out`: the loop's `EngineLoop.drainLook`, spread over the frame's
  /// steps and written onto the tape with them. Null drains nothing.
  final void Function(Vector2 out)? drainLook;

  /// How far, in metres, the camera may wander from the origin before the
  /// view moves the origin to it; null leaves the origin where the game puts
  /// it. [defaultOriginShift], a kilometre, by default.
  ///
  /// **Precision is the camera's, not the origin's.** A scene's nodes, the
  /// GPU and the simulation's bodies hold float32 offsets from one origin,
  /// and float32 has a millimetre between neighbours at about 8 km and
  /// half a metre at 4000 km. So after each frame, when the camera stands
  /// further than this from the origin, the view calls
  /// `EngineLoop.shiftOrigin` with the camera's place rounded to whole
  /// metres: the loop's hooks move the bodies (`EngineLoop.carryWithOrigin`),
  /// the scene its nodes and the particles that follow it, and nothing
  /// moves in the world.
  ///
  /// **What the game holds in the old frame stays there.** A game that
  /// copies its bodies' float32 positions onto nodes each frame registers
  /// its world with `EngineLoop.carryWithOrigin`, so the bodies move with the
  /// shift; one that does not passes null here until it does.
  ///
  /// The shift happens between steps, at the view's camera, which is not on
  /// a run's tape: a game that records runs for replay and moves far shifts
  /// the origin from inside a step itself, and passes null here.
  final double? originShift;

  /// Where the simulation runs: [SimulationPlacement.inline], the default,
  /// or [SimulationPlacement.isolate].
  final SimulationPlacement simulation;

  /// What the view's own loop promises about its numbers:
  /// [SimulationProfile.deterministic], the one a game is played on, by
  /// default; [SimulationProfile.accurate] runs a laboratory in the view
  /// without an isolate. The loop hands it to every plugin and names it in
  /// its `simulationVersion`.
  ///
  /// The view's loop is the one it steps inline. A simulation placed with
  /// [SimulationPlacement.isolate] builds its own loop in its factory and
  /// says its profile there.
  final SimulationProfile profile;

  /// A copy with the fields given replaced; a `clear…` flag sets that field
  /// back to null.
  LoopSettings copyWith({
    WorldTiming? timing,
    InputState? input,
    void Function(Vector2 out)? drainLook,
    double? originShift,
    SimulationPlacement? simulation,
    SimulationProfile? profile,
    bool clearInput = false,
    bool clearDrainLook = false,
    bool clearOriginShift = false,
  }) => LoopSettings(
    timing: timing ?? this.timing,
    input: clearInput ? null : input ?? this.input,
    drainLook: clearDrainLook ? null : drainLook ?? this.drainLook,
    originShift: clearOriginShift ? null : originShift ?? this.originShift,
    simulation: simulation ?? this.simulation,
    profile: profile ?? this.profile,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LoopSettings &&
          other.timing == timing &&
          other.input == input &&
          other.originShift == originShift &&
          other.simulation == simulation &&
          other.profile == profile;

  @override
  int get hashCode =>
      Object.hash(timing, input, originShift, simulation, profile);
}

/// What a `Flutter3dView`'s loop installs and the registries it hands them.
final class PluginSettings {
  /// Settings that install no plugins, formats or registries and read
  /// lighting-model bundles from the application's assets, unless said
  /// otherwise.
  const PluginSettings({
    this.plugins = const <Flutter3dPlugin>[],
    this.formats = const <FormatSpec>[],
    this.registries = const <PluginRegistry>[],
    this.readBundle,
  });

  /// The plugins the loop installs, in order, with the renderer's steps as
  /// one of their registries.
  final Iterable<Flutter3dPlugin> plugins;

  /// Formats beyond the engine's own for the loop's `FormatRegistry`: a
  /// game's (`gameFormats` from `flutter3d_game`) and the application's.
  /// The registry always holds `coreFormats` and `simFormats`, and a plugin
  /// registers its own into it.
  final Iterable<FormatSpec> formats;

  /// The application's own registries, handed to the loop ahead of the
  /// view's. A registry is found by its type, so a `FormatRegistry` or a
  /// `VmExtensions` here is used in place of the one the view would build.
  ///
  /// A `RuntimeShaders` here is what a data plugin's materials and render
  /// steps compile through, in place of the one the view builds for its
  /// device (`Flutter3dEngine.runtimeShaders`). Without one they draw all
  /// the same. On Impeller one of the application's takes `readPluginStage`
  /// as `prebuilt`.
  final Iterable<PluginRegistry> registries;

  /// Reads the bundle the build hook compiled for a plugin's lighting model,
  /// by its asset key (`pluginMaterialAssetFor`), or answers null when there
  /// is none. Null reads the application's asset bundle, which is where the
  /// hook's `flutter3d_generated/shaders/` is; a test stands its own in.
  ///
  /// The view asks it once for every lighting model a plugin registers, and
  /// hands what it answers to the renderer, so a lit-model plugin draws by
  /// being installed. Its own run-time shaders read through it too: on
  /// WebGL2 the engine's GLSL headers (`runtimeShaderHeadersAsset`), and on
  /// Impeller the stage the hook compiled for a data plugin's material or
  /// render step.
  final Future<ByteData?> Function(String asset)? readBundle;

  /// A copy with the fields given replaced; [clearReadBundle] goes back to
  /// the application's bundle.
  PluginSettings copyWith({
    Iterable<Flutter3dPlugin>? plugins,
    Iterable<FormatSpec>? formats,
    Iterable<PluginRegistry>? registries,
    Future<ByteData?> Function(String asset)? readBundle,
    bool clearReadBundle = false,
  }) => PluginSettings(
    plugins: plugins ?? this.plugins,
    formats: formats ?? this.formats,
    registries: registries ?? this.registries,
    readBundle: clearReadBundle ? null : readBundle ?? this.readBundle,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PluginSettings &&
          _sameList(other.plugins, plugins) &&
          _sameList(other.formats, formats) &&
          _sameList(other.registries, registries);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(plugins),
    Object.hashAll(formats),
    Object.hashAll(registries),
  );
}

/// What `DeviceSettings.onDeviceLost` is told: the [engine] whose device
/// stopped working, and the [loss].
///
/// **One object, so a later minor can say more** (what the view will try
/// next) without breaking a handler.
final class DeviceLostEvent {
  /// [engine]'s device was lost, as [loss] says.
  const DeviceLostEvent({required this.engine, required this.loss});

  /// The engine of the view that lost its device.
  final Flutter3dEngine engine;

  /// Why, as the backend said.
  final DeviceLoss loss;
}

/// Whether [a] and [b] hold equal elements in the same order.
bool _sameList<T>(Iterable<T>? a, Iterable<T>? b) {
  if (identical(a, b)) return true;
  if (a == null || b == null || a.length != b.length) return false;
  final ib = b.iterator;
  for (final x in a) {
    ib.moveNext();
    if (x != ib.current) return false;
  }
  return true;
}
