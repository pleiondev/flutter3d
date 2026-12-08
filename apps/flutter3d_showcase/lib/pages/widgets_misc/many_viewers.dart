// Not a fixed step: `notARepeatedApp` in tool/structure/repository.dart
// says why for this application.
// ignore_for_file: flutter3d_lints/step_uses_portable_math

/// A page of product cards, each its own live 3D view, all drawn on one
/// device by one renderer on one ticker under a `Flutter3dScope`.
///
/// Quoted by `many_viewers.md` and shown whole in the Source tab.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/demo.dart';

/// The `many-viewers` page: six cards, each a `Flutter3dView` turning a
/// lamp of its own colour, under one scope that shares the visit's device
/// and holds every card to one frame rate. Its check is that every card's
/// lamp is the one mesh the page uploaded; its test, that every card drew
/// on the same device.
final class ManyViewersDemo extends ShowcaseDemo {
  /// How many cards the page shows.
  static const int cards = 6;

  /// The cap every card is held to: an index into [caps].
  int cap = 1;

  /// The frame rates the panel offers, null for every display refresh.
  static const List<double?> caps = <double?>[15.0, 30.0, null];

  /// Frames each card has drawn, by card.
  final List<int> framesDrawn = List<int>.filled(cards, 0);

  /// The devices the cards drew on, as the scope handed them out.
  final Set<GraphicsDevice> devicesSeen = <GraphicsDevice>{};

  late final DeviceMesh _shade;
  late final DeviceMesh _stand;
  late final List<(Scene, CameraNode, MeshNode)> _cards;

  @override
  Scene build(DemoContext context) {
    // #region meshes
    // Uploaded once for the whole page; every card draws these two.
    _shade = DeviceMesh.upload(
      context.device,
      const ConeShape(radius: 0.45, height: 0.5).build(),
    );
    _stand = DeviceMesh.upload(
      context.device,
      CuboidShape(size: Vector3(0.08, 0.7, 0.08)).build(),
    );
    // #endregion meshes
    _cards = <(Scene, CameraNode, MeshNode)>[
      for (var i = 0; i < cards; i++) _card(i),
    ];
    // What the page draws where it has no cards: the first lamp.
    return Scene()
      ..add(_lamp(0))
      ..add(_sun());
  }

  /// A lamp whose shade is the [i]th colour round the wheel.
  MeshNode _lamp(int i) {
    final double hue = i / cards;
    final MeshNode lamp = MeshNode(
      _shade,
      RenderMaterial(
        name: 'shade $i',
        baseColor: LinearColor.fromSrgb(
          0.55 + 0.4 * math.cos(2 * math.pi * hue),
          0.55 + 0.4 * math.cos(2 * math.pi * (hue - 1 / 3)),
          0.55 + 0.4 * math.cos(2 * math.pi * (hue - 2 / 3)),
          1.0,
        ),
        roughness: 0.5,
      ),
      name: 'lamp',
    )..setPosition(0.0, 0.25, 0.0);
    return lamp..add(
      MeshNode(
        _stand,
        RenderMaterial(
          name: 'brass',
          baseColor: LinearColor.fromSrgb(0.8, 0.65, 0.35, 1.0),
          metallic: 1.0,
          roughness: 0.35,
        ),
        name: 'stand',
      )..setPosition(0.0, -0.45, 0.0),
    );
  }

  LightNode _sun() =>
      LightNode(name: 'sun', intensity: 3.0 * LightNode.legacyUnit)
        ..setLocalForward(Vector3(-0.4, -1.0, -0.5));

  // #region card
  /// One card's scene and camera: its own, since each view draws its own
  /// picture, around meshes every card shares.
  (Scene, CameraNode, MeshNode) _card(int i) {
    final MeshNode lamp = _lamp(i);
    final CameraNode eye = CameraNode(name: 'card $i')
      ..setPosition(0.0, 0.5, 2.2)
      ..lookAt(Vector3(0.0, 0.0, 0.0));
    return (
      Scene()
        ..add(lamp)
        ..add(_sun())
        ..add(eye),
      eye,
      lamp,
    );
  }
  // #endregion card

  @override
  Widget? customBody(BuildContext buildContext, DemoContext context) =>
      // #region scope
      Flutter3dScope(
        // The visit's device and renderer, borrowed; a scope that names
        // none opens its own from the platform's backends.
        device: DeviceSettings(
          device: context.device,
          renderer: context.renderer,
        ),
        frameRateCap: caps[cap],
        child: Padding(
          padding: const EdgeInsets.all(4),
          child: Column(
            children: <Widget>[
              for (var row = 0; row < cards ~/ 3; row++)
                Expanded(
                  child: Row(
                    children: <Widget>[
                      for (var i = row * 3; i < row * 3 + 3; i++)
                        Expanded(child: _cardView(i)),
                    ],
                  ),
                ),
            ],
          ),
        ),
      );
  // #endregion scope

  Widget _cardView(int i) {
    final (Scene scene, CameraNode eye, MeshNode lamp) = _cards[i];
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF1E2126),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Builder(
        builder: (BuildContext card) {
          final GraphicsDevice? shared = Flutter3dScope.maybeOf(card)?.device;
          if (shared != null) devicesSeen.add(shared);
          // #region view
          // Default device settings: the view borrows the scope's device,
          // renderer and ticker instead of opening its own.
          return Flutter3dView(
            scene: scene,
            camera: eye,
            view: ViewSettings(
              views: <CameraView>[
                CameraView(
                  camera: eye,
                  clearColor: LinearColor.fromSrgb(0.12, 0.13, 0.15, 1.0),
                ),
              ],
            ),
            onBeforeFrame: (EngineFrame frame) => lamp.setRotation(
              Quaternion.axisAngle(Vector3(0, 1, 0), frame.seconds * 0.8 + i),
            ),
            onFrame: (EngineFrame _) => framesDrawn[i]++,
          );
          // #endregion view
        },
      ),
    );
  }

  @override
  List<DemoControl> controls(DemoContext context) => <DemoControl>[
    ChoiceControl(
      'Every card at most',
      options: const <String>['15 fps', '30 fps', 'every refresh'],
      index: () => cap,
      onChanged: (int index) => cap = index,
    ),
  ];

  @override
  void verify(Scene scene, FrameResult frame) {
    if (frame.drawCalls < 1) {
      throw StateError('the lamp was not drawn');
    }
    // One upload for the page: each card's lamp draws the page's meshes.
    for (final (Scene _, CameraNode _, MeshNode lamp) in _cards) {
      if (!identical(lamp.mesh, _shade)) {
        throw StateError('a card uploaded a lamp of its own');
      }
    }
  }
}
