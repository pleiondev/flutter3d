/// `ls-i-02`: `wg-02`'s own operator-panel demo, brought to a full
/// scenario — a recorded incident (`IncidentReplayController`, over a real
/// `DataSourceTrace`) an engineer steps through by name rather than a
/// frame-accurate scrubber, reading exactly what the sensor showed at each
/// named moment on the same panel `wg-02` already proved.
///
/// **Its own application, not a mode of `flutter3d_template_app`**: the
/// incident's own moments are this scenario's feature, not something every
/// new project starting from the seed needs baked in. A live twin, fed by a
/// real source, is `packages/flutter3d_app/example/lib/twin_main.dart`.
///
///     flutter run -d chrome
///     flutter run -d chrome --dart-define=FLUTTER_WEB_USE_SKIA=true
///
/// `?moment=N` opens straight at [spindleOverheatMoments]'s own Nth entry —
/// `ls-i-02`'s own "инженер открывает записанный сбой по ссылке".
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';

import 'src/incident_panel.dart';
import 'src/incident_scenario.dart';

void main() {
  runApp(const _IncidentReplayApp());
}

class _IncidentReplayApp extends StatelessWidget {
  const _IncidentReplayApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ls-i-02: incident replay',
    debugShowCheckedModeBanner: false,
    home: IncidentScreen(
      moment: int.tryParse(Uri.base.queryParameters['moment'] ?? ''),
    ),
  );
}

/// The machine, the operator's panel beside it and the buttons that step
/// through the incident's named moments.
class IncidentScreen extends StatefulWidget {
  /// A screen drawing with [device], opened at the Nth of
  /// [spindleOverheatMoments] when [moment] is given.
  const IncidentScreen({
    super.key,
    this.device = const DeviceSettings(),
    this.moment,
  });

  /// The device the view draws with: its own by default, a test's in a test.
  final DeviceSettings device;

  /// The moment to open at, or null for the first.
  final int? moment;

  @override
  State<IncidentScreen> createState() => _IncidentScreenState();
}

class _IncidentScreenState extends State<IncidentScreen> {
  static Vector3 get _machineAt => Vector3(0.0, 0.5, 0.0);

  static const Color _background = Color(0xFF14161A);

  /// Built once, from the closed-form curve — a recorded incident is read
  /// back the same way every time it is opened, the same determinism
  /// [recordSpindleOverheatIncident]'s own doc comment gives the reason for.
  late final IncidentReplayController _incident = IncidentReplayController(
    trace: recordSpindleOverheatIncident(),
    moments: spindleOverheatMoments,
    bindingPath: spindleTempBindingPath,
  );

  /// The world, lit by the lab's own lamp rather than the view's default.
  final Scene _scene = Scene()
    ..add(
      LightNode(
        type: LightType.point,
        intensity: 8.0 * LightNode.legacyUnit,
        name: 'sun',
      )..setPositionFrom(Vector3(1.0, 4.0, -3.0)),
    );

  WidgetSurface? _panel;

  @override
  void initState() {
    super.initState();
    if (widget.moment case final moment?) _incident.jumpTo(moment);
  }

  void _open(Flutter3dEngine engine) {
    final device = engine.device;
    engine.camera
      ..setPositionFrom(Vector3(0.0, 1.6, -4.2))
      ..lookAt(_machineAt);

    final floor = MeshNode(
      DeviceMesh.upload(
        device,
        CuboidShape(size: Vector3(6.0, 0.1, 6.0)).build(),
      ),
      RenderMaterial(
        lighting: LightingModel.pbr,
        baseColor: LinearColor.fromSrgb(0.32, 0.32, 0.34, 1.0),
        roughness: 0.9,
      ),
      name: 'floor',
    )..setPositionFrom(Vector3(0.0, -0.05, 0.0));

    final machine = MeshNode(
      DeviceMesh.upload(
        device,
        CuboidShape(size: Vector3(1.2, 1.0, 1.2)).build(),
      ),
      RenderMaterial(
        lighting: LightingModel.pbr,
        baseColor: LinearColor.fromSrgb(0.3, 0.32, 0.36, 1.0),
        roughness: 0.55,
      ),
      name: 'machine',
    )..setPositionFrom(_machineAt);

    // `WidgetSurface` content renders rotated a half turn from what its
    // geometry says, root cause open; the panel's widget is flipped back.
    final panel = WidgetSurface(
      device: device,
      width: 1.6,
      height: 1.2,
      name: 'operator-panel',
      child: Transform.flip(
        flipX: true,
        flipY: true,
        child: IncidentPanel(controller: _incident),
      ),
    )..setPosition(Vector3(1.6, 1.7, -1.4));
    _scene
      ..add(floor)
      ..add(machine)
      ..add(panel.node);
    _panel = panel;
  }

  void _go(void Function() move) => setState(move);

  @override
  void dispose() {
    _panel?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: _background,
    body: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Flutter3dView(
          scene: _scene,
          device: widget.device,
          view: ViewSettings(
            placeholder: const Center(child: CircularProgressIndicator()),
            errorBuilder: (context, failure) => DidNotStart(
              failure.error,
              background: _background,
              foreground: const Color(0xFFFF8A80),
            ),
          ),
          onCreated: _open,
          // The panel is drawn into its texture again every frame: the
          // moment it shows changes from the buttons, outside the scene.
          onFrame: (_) {
            if (_panel case final panel?) unawaited(panel.update());
          },
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 24.0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              IconButton(
                icon: const Icon(Icons.arrow_back, color: Colors.white),
                tooltip: 'Previous moment',
                onPressed: _incident.isFirst
                    ? null
                    : () => _go(_incident.previous),
              ),
              const SizedBox(width: 24.0),
              IconButton(
                icon: const Icon(Icons.arrow_forward, color: Colors.white),
                tooltip: 'Next moment',
                onPressed: _incident.isLast ? null : () => _go(_incident.next),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
