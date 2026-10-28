/// One device, one renderer and one cache of models for many views.
library;

import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show FrameCadence;

import '../backend_native.dart'
    if (dart.library.js_interop) '../backend_web.dart'
    show platformDevices;
import 'asset_cache.dart';
import 'view_settings.dart';

/// What a [Flutter3dScope] shares with the views under it, once its device
/// is open: the device, the renderer over it, the models read on it, and
/// the registry it came from.
///
/// **Replaced, not changed.** A device lost for good, or given back empty,
/// makes a new one of these with a higher [generation], and every view
/// under the scope starts again on it.
final class Flutter3dScopeData {
  Flutter3dScopeData._({
    required this.device,
    required this.renderer,
    required this.assets,
    required this.devices,
    required this.backendRefusals,
    required this.generation,
    required this._frames,
  });

  /// The device every view under the scope draws with.
  final GraphicsDevice device;

  /// The renderer every view under the scope draws through, each with its
  /// own camera view: the frame it answers is a view's until that view's
  /// next frame.
  final Renderer renderer;

  /// The models read on [device], shared by whoever shows them.
  final ModelAssetCache assets;

  /// The backends [device] was chosen from.
  final DeviceRegistry devices;

  /// Why the backends tried before the one that draws would not start, one
  /// line each; empty when the first one did.
  final List<String> backendRefusals;

  /// Why [device] is the one it is, as values: each backend passed over
  /// with its [BackendId] and its reason, the compute devices and adapters
  /// that would not start (`BackendChoice.of`); null for a device no
  /// registry opened. What a diagnostics panel or a bug report reads in
  /// place of parsing [backendRefusals]' lines.
  BackendChoice? get backendChoice => BackendChoice.of(device);

  /// How many times the scope has started over on a device: nought for the
  /// first, one more after each loss it recovered from.
  final int generation;

  final ScopeFrames _frames;
}

/// The scope's frame driver, for the view in this package.
extension Flutter3dScopeInternals on Flutter3dScopeData {
  /// The one ticker the views under the scope draw on.
  ScopeFrames get frames => _frames;
}

/// One device, one renderer, one [ModelAssetCache] and one frame driver for
/// every `Flutter3dView` under it: a grid of product cards, a gallery, a
/// page of figures.
///
/// **A view under a scope reads it** when its `DeviceSettings` name no
/// device, no renderer and no registry, as the default does: it borrows the
/// scope's device and renderer and draws on the scope's ticker. One that
/// names any of them, and every view outside a scope, opens its own as
/// before. `Model3D` reads its models through [Flutter3dScopeData.assets],
/// so a model on twelve cards is decoded and uploaded once.
///
/// **One frame driver with a shared cap.** The views under the scope draw
/// in the same display refreshes, at most [frameRateCap] a second when it
/// is given, each still on its own `FrameDemand`: a card that draws on
/// request costs nothing between requests.
///
/// **On the web** a view shows its device's frame on a canvas of its own,
/// so one device shows in every card, and a page of cards holds one WebGL
/// or WebGPU context rather than one a card, under the browser's cap on
/// live contexts.
///
/// **A device lost** is the scope's to recover: one given back empty has
/// the renderer make what it held again, and one lost for good is opened
/// again from the same registry (only when the scope opened the first), a
/// new cache with it. Either way the views under it start again on it,
/// `onCreated` called again. A borrowed device lost for good, or one that
/// will not open, is every view's failure.
final class Flutter3dScope extends StatefulWidget {
  /// A scope over a device it opens from this platform's backends, unless
  /// [device] names one to borrow.
  const Flutter3dScope({
    super.key,
    required this.child,
    this.device = const DeviceSettings(),
    this.frameRateCap,
    this.decoders,
    this.assetBudget,
    this.maxConcurrentLoads,
  });

  /// The views and the rest of the page.
  final Widget child;

  /// The device: one to borrow ([DeviceSettings.device], with
  /// [DeviceSettings.renderer]), or where to open one
  /// ([DeviceSettings.devices]) and at what size
  /// ([DeviceSettings.canvasSize]; 1280×720 when it follows the layout).
  /// What shows frames and the banner are each view's.
  final DeviceSettings device;

  /// Frames a second every view under the scope is held to at most, or
  /// null for every display refresh. A view's own cap
  /// (`ViewSettings.frameRateCap`) holds it lower still.
  final double? frameRateCap;

  /// The readers the scope's models are read with; null reads the formats
  /// and schemes the engine knows.
  final ModelDecoders? decoders;

  /// The account the scope's models are charged to; null charges none, and
  /// a model nobody holds stays until [ModelAssetCache.evictUnused].
  final MemoryBudget? assetBudget;

  /// How many models are read at once, or null for as many as are asked.
  final int? maxConcurrentLoads;

  /// What the nearest scope above [context] shares, or null when there is
  /// no scope or its device is not open yet; [context] is rebuilt when it
  /// changes.
  static Flutter3dScopeData? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedScope>()?.data;

  /// Whether there is a scope above [context], open or not; [context] is
  /// rebuilt when what it shares changes.
  static bool isUnder(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedScope>() != null;

  /// Why the nearest scope above [context] has no device, or null.
  static Flutter3dViewFailure? failureOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_InheritedScope>()?.failure;

  @override
  State<Flutter3dScope> createState() => _Flutter3dScopeState();
}

/// The one ticker of a [Flutter3dScope], which the views under it draw on.
///
/// **Held to one cap for all.** A refresh the cap skips is skipped by every
/// view together, so the cards of a page draw in the same refreshes; the
/// views each hand the frame to their own cadence, which applies their own
/// cap and their own clock.
final class ScopeFrames {
  ScopeFrames._(TickerProvider vsync, double? cap)
    : _cadence = FrameCadence(cap: cap) {
    _ticker = vsync.createTicker(_tick);
  }

  late final Ticker _ticker;
  final FrameCadence _cadence;
  final List<void Function(Duration vsync)> _listeners =
      <void Function(Duration vsync)>[];

  /// What the ticker's own count is added to: it counts from nought each
  /// time it starts, and the listeners are handed one clock that only goes
  /// forward.
  Duration _ticks = Duration.zero;
  Duration _vsync = Duration.zero;

  /// Frames a second at most, or null for every refresh.
  double? get cap => _cadence.cap;
  set cap(double? perSecond) => _cadence.cap = perSecond;

  /// How many views draw on this ticker now.
  int get listening => _listeners.length;

  /// Calls [onFrame] with the refresh's time on every refresh the cap lets
  /// through, until the registration is cancelled.
  Registration listen(void Function(Duration vsync) onFrame) {
    _listeners.add(onFrame);
    if (!_ticker.isActive) {
      _ticks = _vsync;
      unawaited(_ticker.start());
    }
    var cancelled = false;
    return Registration(() {
      if (cancelled) return;
      cancelled = true;
      _listeners.remove(onFrame);
      if (_listeners.isEmpty) _ticker.stop();
    });
  }

  void _tick(Duration elapsed) {
    final vsync = _vsync = _ticks + elapsed;
    if (_cadence.due(vsync) == null) return;
    for (final listener in List<void Function(Duration)>.of(_listeners)) {
      listener(vsync);
    }
  }

  void _dispose() => _ticker.dispose();
}

class _Flutter3dScopeState extends State<Flutter3dScope>
    with SingleTickerProviderStateMixin {
  Flutter3dScopeData? data;
  Flutter3dViewFailure? failure;

  late final ScopeFrames _frames = ScopeFrames._(this, widget.frameRateCap);
  StreamSubscription<DeviceLoss>? _losses;
  bool _ownsDevice = false;
  bool _ownsRenderer = false;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  Future<void> _open() async {
    // Never inside `initState`: the views told of the device rebuild.
    await Future<void>.value();
    if (!mounted) return;
    final options = widget.device;
    final refusals = <String>[];
    try {
      final devices = options.devices ?? platformDevices();
      final borrowed = options.device;
      final device =
          borrowed ??
          await devices.open(
            width: options.canvasSize.width ?? 1280,
            height: options.canvasSize.height ?? 720,
            onIssue: (Issue issue) => refusals.add(issue.message),
          );
      if (!mounted) {
        if (borrowed == null) device.dispose();
        return;
      }
      _ownsDevice = borrowed == null;
      _ownsRenderer = options.renderer == null;
      final renderer = options.renderer ?? Renderer.create(device: device);
      _adopt(
        device: device,
        renderer: renderer,
        devices: devices,
        refusals: refusals,
      );
    } on Object catch (error, stack) {
      if (mounted) {
        setState(
          () => failure = Flutter3dViewFailure(
            error: error,
            stackTrace: stack,
            refusals: List<String>.unmodifiable(refusals),
          ),
        );
      }
    }
  }

  /// Shares [device] and [renderer] with the views, as a new generation.
  void _adopt({
    required GraphicsDevice device,
    required Renderer renderer,
    required DeviceRegistry devices,
    required List<String> refusals,
  }) {
    final previous = data;
    setState(() {
      failure = null;
      data = Flutter3dScopeData._(
        device: device,
        renderer: renderer,
        assets: ModelAssetCache(
          device: device,
          decoders: widget.decoders,
          lightingModels: renderer.lightingModels,
          budget: widget.assetBudget,
          maxConcurrentLoads: widget.maxConcurrentLoads,
        ),
        devices: devices,
        backendRefusals: List<String>.unmodifiable(refusals),
        generation: previous == null ? 0 : previous.generation + 1,
        frames: _frames,
      );
    });
    unawaited(_losses?.cancel());
    _losses = device.lost.listen((DeviceLoss loss) => unawaited(_lost(loss)));
  }

  Future<void> _lost(DeviceLoss loss) async {
    final shared = data;
    if (!mounted || shared == null) return;
    if (loss.restored) {
      // The same device, emptied: the renderer makes what it held again,
      // and the models are read again into a new cache.
      if (_ownsRenderer) shared.renderer.recoverFromLoss();
      _adopt(
        device: shared.device,
        renderer: shared.renderer,
        devices: shared.devices,
        refusals: shared.backendRefusals,
      );
      return;
    }
    if (loss.isRecoverable) return;
    if (!_ownsDevice || !_ownsRenderer) {
      setState(() => failure = Flutter3dViewFailure(error: loss));
      return;
    }
    try {
      final canvas = widget.device.canvasSize;
      final device = await shared.devices.open(
        width: canvas.width ?? 1280,
        height: canvas.height ?? 720,
      );
      if (!mounted) {
        device.dispose();
        return;
      }
      // What the old device held went with it: the old cache and renderer
      // are dropped, not disposed onto a device that no longer has them.
      _adopt(
        device: device,
        renderer: Renderer.create(device: device, replacing: shared.renderer),
        devices: shared.devices,
        refusals: shared.backendRefusals,
      );
    } on Object catch (error, stack) {
      if (mounted) {
        setState(
          () => failure = Flutter3dViewFailure(error: error, stackTrace: stack),
        );
      }
    }
  }

  @override
  void didUpdateWidget(Flutter3dScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    _frames.cap = widget.frameRateCap;
  }

  @override
  void dispose() {
    unawaited(_losses?.cancel());
    _frames._dispose();
    if (data case final shared?) {
      shared.assets.dispose();
      if (_ownsRenderer) shared.renderer.dispose();
      if (_ownsDevice) shared.device.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _InheritedScope(data: data, failure: failure, child: widget.child);
}

final class _InheritedScope extends InheritedWidget {
  const _InheritedScope({
    required this.data,
    required this.failure,
    required super.child,
  });

  final Flutter3dScopeData? data;
  final Flutter3dViewFailure? failure;

  @override
  bool updateShouldNotify(_InheritedScope oldWidget) =>
      !identical(data, oldWidget.data) ||
      !identical(failure, oldWidget.failure);
}
