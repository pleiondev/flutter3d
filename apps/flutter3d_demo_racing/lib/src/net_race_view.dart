/// The race with a friend, drawn: the circuit, every car where the rollback
/// last left it, and over each opponent a name tag and a damage bar that
/// follow the car round the lap.
///
/// **Read only.** The rollback steps the race; this widget reads
/// [RacingSimulation.vehicles] and [RaceState] once a frame to place the
/// cars and to say what the tags say, and writes nothing back, so a race
/// drawn and the same race left undrawn settle to the same steps.
///
/// **The tags are widgets, not textures.** Each is an `ActorHud` — Flutter
/// text over the picture, pinned to the car's node, kept at the edge of the
/// view when the car is behind the camera's frame and hidden behind
/// scenery — so a screen reader reads it and the text is as sharp as the
/// rest of the screen's.
library;

import 'package:flutter/material.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart'
    show
        DeviceSettings,
        EngineFrame,
        Light3D,
        ViewSettings,
        Scene3D,
        Scene3DController;
import 'package:flutter3d_game_racing/flutter3d_game_racing.dart';
import 'package:flutter3d_game_ui/hud.dart' show ActorHealthBar, ActorHud;

import 'looks.dart';

/// What the tag over one opponent says.
@immutable
final class OpponentTag {
  /// The tag of car [car], at [place] in the race, [health] of it left.
  const OpponentTag({
    required this.car,
    required this.place,
    required this.health,
  });

  /// The car, by the index the race addresses it by.
  final int car;

  /// Where it stands, one for the leader.
  final int place;

  /// How much of the car is left, from nought (wrecked) to one.
  final double health;

  /// What the tag reads: the car's name and its place.
  String get label => 'Car ${car + 1} · P$place';

  @override
  bool operator ==(Object other) =>
      other is OpponentTag &&
      other.car == car &&
      other.place == place &&
      other.health == health;

  @override
  int get hashCode => Object.hash(car, place, health);
}

/// The tags over every car of [simulation] but [local]'s, in car order.
List<OpponentTag> opponentTags(RacingSimulation simulation, int local) {
  final race = simulation.race;
  return <OpponentTag>[
    for (var i = 0; i < simulation.vehicles.length; i++)
      if (i != local)
        OpponentTag(
          car: i,
          place: race.positionOf(i),
          health: switch (simulation.vehicles[i]) {
            final SphereVehicle car => 1.0 - car.damage,
            _ => 1.0,
          },
        ),
  ];
}

/// The race of [simulation] drawn from behind car [local], with the
/// opponents tagged.
final class NetRaceView extends StatefulWidget {
  /// The race of [simulation], chased from behind [local]'s car.
  const NetRaceView({
    super.key,
    required this.simulation,
    required this.local,
    this.device = const DeviceSettings(),
    this.view = const ViewSettings(),
  });

  /// The race the rollback steps.
  final RacingSimulation simulation;

  /// The car this machine drives.
  final int local;

  /// Which device draws the race: the platform's own, unless a test hands
  /// in the software one.
  final DeviceSettings device;

  /// How the frames are drawn: the view's defaults.
  final ViewSettings view;

  @override
  State<NetRaceView> createState() => _NetRaceViewState();
}

class _NetRaceViewState extends State<NetRaceView> {
  /// Each car's node, by its index; empty until the scene exists.
  final List<SceneNode> _cars = <SceneNode>[];

  /// What the tags said when last built: rebuilt when they change, not at
  /// sixty frames a second.
  List<OpponentTag> _tags = const <OpponentTag>[];

  ChaseCamera? _chase;
  CameraNode? _camera;

  void _created(Scene3DController scene) {
    final sim = widget.simulation;
    addTrackTo(scene.scene, sim.race.track, device: scene.device);
    for (var i = 0; i < sim.vehicles.length; i++) {
      final node = carBox(scene.device, RaceLooks.rival(i), name: 'car-$i');
      scene.scene.add(node);
      _cars.add(node);
    }
    _camera = scene.camera
      ..projection = const PerspectiveProjection(
        fieldOfView: 1.05,
        near: 0.3,
        far: 1600.0,
      );
    _chase = ChaseCamera(world: sim.collision, track: sim.race.track);
    setState(() => _tags = opponentTags(sim, widget.local));
  }

  void _frame(EngineFrame frame) {
    final sim = widget.simulation;
    for (var i = 0; i < _cars.length && i < sim.vehicles.length; i++) {
      final car = sim.vehicles[i];
      _cars[i]
        ..setPositionFrom(car.position)
        ..setRotation(Quaternion.fromRotation(car.visualBasis));
    }
    final chase = _chase;
    final camera = _camera;
    if (chase != null && camera != null && widget.local < sim.vehicles.length) {
      chase.follow(sim.vehicles[widget.local], frame.seconds);
      camera
        ..setPositionFrom(chase.eye)
        ..lookAt(chase.target);
    }
    final tags = opponentTags(sim, widget.local);
    if (!_same(tags, _tags) && mounted) setState(() => _tags = tags);
  }

  static bool _same(List<OpponentTag> a, List<OpponentTag> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) => Scene3D(
    device: widget.device,
    view: widget.view,
    onCreated: _created,
    onFrame: _frame,
    children: <Widget>[
      Light3D.directional(direction: Vector3(-0.4, -1.0, -0.3)),
      for (final tag in _tags)
        if (tag.car < _cars.length) ...<Widget>[
          ActorHud(
            key: ValueKey<String>('tag-${tag.car}'),
            node: _cars[tag.car],
            lift: 26.0,
            child: _NameTag(label: tag.label, car: tag.car),
          ),
          ActorHealthBar(
            key: ValueKey<String>('health-${tag.car}'),
            node: _cars[tag.car],
            fraction: tag.health,
            semanticsLabel: 'Car ${tag.car + 1} damage',
          ),
        ],
    ],
  );
}

/// A name over a car, in the car's own colour.
class _NameTag extends StatelessWidget {
  const _NameTag({required this.label, required this.car});

  final String label;
  final int car;

  @override
  Widget build(BuildContext context) {
    final paint = RaceLooks.carPaint(car).toSrgb();
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xCC101014),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: Color.from(
            alpha: 1.0,
            red: paint.r,
            green: paint.g,
            blue: paint.b,
          ),
          width: 2,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          label,
          style: const TextStyle(color: Color(0xFFF2EFE6), fontSize: 12),
        ),
      ),
    );
  }
}
