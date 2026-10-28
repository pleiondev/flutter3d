/// Handing a product to the phone's own AR viewer: Quick Look with a USDZ on
/// an iPhone or an iPad, Scene Viewer with a GLB on Android, from an app and
/// from a web page, and nothing on a desktop.
///
/// Quoted by `ar_handoff.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// Where the page pretends to run: a platform, and whether in a browser.
typedef _Where = ({String label, TargetPlatform platform, bool web});

/// The `ar-handoff` page: a product on a turntable and the address its AR
/// button opens on each platform. Its check is that each platform gets the
/// viewer and the file it reads, a launcher is handed a `ViewerArLaunch`
/// naming its route, and a desktop is offered nothing.
final class ArHandoffDemo extends ShowcaseDemo {
  /// Which of [_places] the panel shows.
  int placeChoice = 0;

  static const List<_Where> _places = <_Where>[
    (label: 'iPhone', platform: TargetPlatform.iOS, web: false),
    (label: 'Android app', platform: TargetPlatform.android, web: false),
    (label: 'Android browser', platform: TargetPlatform.android, web: true),
    (label: 'Desktop', platform: TargetPlatform.macOS, web: false),
  ];

  late final MeshNode _product;
  double _turn = 0.0;

  /// What the overlay prints, rebuilt when the choice or a launch changes.
  final ValueNotifier<String> _readout = ValueNotifier<String>('');

  /// The launches the page's launcher was handed, newest last.
  final List<ViewerArLaunch> launches = <ViewerArLaunch>[];

  // #region ar
  // The files AR opens: a USDZ for Quick Look and a GLB for Scene Viewer,
  // each at an address the phone can fetch. The GLB here is one the
  // showcase itself serves; the USDZ is a stand-in for your own.
  late final ViewerAr _ar = ViewerAr(
    usdz: Uri.parse('https://example.com/models/lamp.usdz'),
    glb: Uri.parse(
      'https://flutter3d.pleion.dev/showcase/assets/packages/'
      'flutter3d_samples/assets/BoxTextured.glb',
    ),
    title: 'Desk lamp',
    fallback: Uri.parse('https://flutter3d.pleion.dev/showcase/'),
    launch: _launch,
  );
  // #endregion ar

  // #region launch
  /// What an app hands the address to. A real one is url_launcher's
  /// `(ViewerArLaunch ar) => launchUrl(ar.uri)`; this page keeps what it
  /// was handed and prints it, so nothing leaves the showcase.
  Future<bool> _launch(ViewerArLaunch ar) async {
    launches.add(ar);
    _refresh();
    return true;
  }
  // #endregion launch

  @override
  void configureView(DemoContext context) {
    context.orbit
      ..distance = 4.0
      ..yaw = 0.4
      ..pitch = 0.35;
    context.orbit.target.setValues(0.0, 0.5, 0.0);
  }

  @override
  Scene build(DemoContext context) {
    // #region product
    // The product on a turntable; AR takes the file, not this scene.
    final RenderMaterial brass = RenderMaterial(
      name: 'brass',
      baseColor: LinearColor.fromSrgb(0.85, 0.65, 0.3, 1.0),
      metallic: 1.0,
      roughness: 0.3,
    );
    final RenderMaterial shade = RenderMaterial(
      name: 'shade',
      baseColor: LinearColor.fromSrgb(0.9, 0.88, 0.8, 1.0),
      roughness: 0.8,
    );
    _product = MeshNode(
      DeviceMesh.upload(
        context.device,
        CylinderShape(radiusTop: 0.3, radiusBottom: 0.3, height: 0.06).build(),
      ),
      brass,
      name: 'lamp base',
    );
    _product
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CylinderShape(
              radiusTop: 0.03,
              radiusBottom: 0.03,
              height: 0.8,
            ).build(),
          ),
          brass,
          name: 'lamp stem',
        )..setPosition(0.0, 0.4, 0.0),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CylinderShape(
              radiusTop: 0.15,
              radiusBottom: 0.35,
              height: 0.35,
            ).build(),
          ),
          shade,
          name: 'lamp shade',
        )..setPosition(0.0, 0.9, 0.0),
      );
    // #endregion product
    _refresh();
    return Scene()
      ..ambientIntensity = 0.4 * LightNode.legacyUnit
      ..add(
        LightNode(name: 'sun', intensity: 9000.0)
          ..setPosition(2.0, 3.0, 2.0)
          ..lookAt(Vector3.zero()),
      )
      ..add(
        MeshNode(
          DeviceMesh.upload(
            context.device,
            CylinderShape(
              radiusTop: 1.2,
              radiusBottom: 1.2,
              height: 0.05,
            ).build(),
          ),
          RenderMaterial(
            name: 'turntable',
            baseColor: LinearColor.fromSrgb(0.2, 0.2, 0.22, 1.0),
            roughness: 0.6,
          ),
          name: 'turntable',
        )..setPosition(0.0, -0.05, 0.0),
      )
      ..add(_product);
  }

  // #region route
  /// The address AR opens at [where], or null when it offers none, and the
  /// viewer that address opens.
  (Uri?, ViewerArRoute?) _routeAt(_Where where) => (
    _ar.addressFor(where.platform, web: where.web),
    ViewerAr.routeFor(where.platform),
  );

  /// What a press of the AR button does at [where]: the launcher is handed
  /// the address, the route and the title. In a browser `ViewerAr.open`
  /// skips the launcher and opens the address itself.
  Future<bool> _press(_Where where) async {
    final (Uri? address, ViewerArRoute? route) = _routeAt(where);
    if (address == null || route == null) return false;
    return _launch(
      ViewerArLaunch(uri: address, route: route, title: _ar.title),
    );
  }
  // #endregion route

  void _refresh() {
    final _Where where = _places[placeChoice];
    final (Uri? address, ViewerArRoute? route) = _routeAt(where);
    final String last = launches.isEmpty
        ? ''
        : '\nlast launch: ${launches.last}';
    _readout.value = address == null || route == null
        ? '${where.label}: no AR button$last'
        : '${where.label}: ${route.name}\n$address$last';
  }

  @override
  void update(DemoContext context, double dt) {
    _turn += dt * 0.5;
    _product.setRotation(
      Quaternion.axisAngle(Vector3(0.0, 1.0, 0.0), _turn % (2 * math.pi)),
    );
  }

  @override
  Widget viewportOverlay(BuildContext buildContext, DemoContext context) =>
      Align(
        alignment: Alignment.bottomLeft,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: ValueListenableBuilder<String>(
            valueListenable: _readout,
            builder: (BuildContext context, String text, Widget? child) =>
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: const Color(0xCC101014),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Text(
                      text,
                      style: const TextStyle(
                        color: Color(0xFFE8E8EC),
                        fontSize: 12,
                      ),
                    ),
                  ),
                ),
          ),
        ),
      );

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Opened on',
      options: <String>[for (final _Where p in _places) p.label],
      index: () => placeChoice,
      onChanged: (int i) {
        placeChoice = i;
        _refresh();
      },
    ),
    ToggleControl(
      'Press the AR button',
      value: () => launches.isNotEmpty,
      onChanged: (bool v) {
        if (v) {
          _press(_places[placeChoice]);
        } else {
          launches.clear();
          _refresh();
        }
      },
    ),
  ];

  @override
  void dispose() => _readout.dispose();

  @override
  void verify(Scene scene, FrameResult frame) {
    // #region check
    final (Uri? phone, ViewerArRoute? apple) = _routeAt(_places[0]);
    if (apple != ViewerArRoute.quickLook || phone != _ar.usdz) {
      throw StateError('an iPhone is not handed the USDZ for Quick Look');
    }
    final (Uri? app, ViewerArRoute? android) = _routeAt(_places[1]);
    if (android != ViewerArRoute.sceneViewer ||
        app == null ||
        app.host != 'arvr.google.com' ||
        app.queryParameters['file'] != _ar.glb.toString()) {
      throw StateError('an Android app is not handed Scene Viewer\'s address');
    }
    final (Uri? browser, _) = _routeAt(_places[2]);
    if (browser == null ||
        browser.scheme != 'intent' ||
        !browser.toString().contains('S.browser_fallback_url=')) {
      throw StateError('an Android browser is not handed the intent address');
    }
    final (Uri? desktop, ViewerArRoute? none) = _routeAt(_places[3]);
    if (desktop != null || none != null) {
      throw StateError('a desktop was offered AR it has no viewer for');
    }
    if (frame.drawCalls < 3) throw StateError('the product was not drawn');
    // #endregion check
  }
}
