/// The ridge drawn and read out: the stakes round it, and the words the
/// readout says about it. Where it is, `theRidge`, is in
/// `level_document.dart`, which needs nothing that draws.
///
/// `RidgeMarker` only reads: the stakes are tinted by the `RuleIndicator`
/// the loop's `RuleBook` put on the ridge's marker, which is the worst of
/// the ridge's rules from the player's side.
library;

import 'dart:math' as math;

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_foundation/flutter3d_foundation.dart' show Portable;
import 'package:flutter3d_game_strategy/flutter3d_game_strategy.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart' show RuleIndicator;

/// What the readout says about a match's first objective for [side]: who
/// holds it and for how long, against its minute. Null for a match without
/// objectives.
String? objectiveText(StrategySimulation simulation, {required int side}) {
  final HoldObjectives? objectives = HoldObjectives.of(simulation);
  if (objectives == null) return null;
  final HoldObjective objective = objectives.objectives.first;
  final int? holder = objectives.holderOf(0);
  final String whole = objective.seconds.round().toString();
  return switch (holder) {
    null => 'nobody · $whole s to hold',
    final int it when it == side =>
      'you · ${objectives.heldSeconds(0, it).floor()} / $whole s',
    final int it =>
      'side $it · ${objectives.heldSeconds(0, it).floor()} / $whole s',
  };
}

/// Sixteen stakes round an objective, standing on the ground at its edge,
/// tinted by its `RuleIndicator`.
final class RidgeMarker {
  RidgeMarker._(this.node, this._material);

  /// Stakes round [objective] on [simulation]'s ground, uploaded through
  /// [device].
  factory RidgeMarker.build(
    GraphicsDevice device,
    StrategySimulation simulation,
    HoldObjective objective,
  ) {
    final material = RenderMaterial(
      lighting: LightingModel.pbr,
      baseColor: LinearColor(0.82, 0.8, 0.74),
      roughness: 0.7,
    );
    final node = InstancedMeshNode(
      DeviceMesh.upload(
        device,
        const CylinderShape(
          radiusTop: 0.12,
          radiusBottom: 0.18,
          height: _height,
          segments: 8,
        ).build(),
      ),
      material,
      capacity: _stakes,
      name: 'ridge',
    );
    for (var i = 0; i < _stakes; i++) {
      final double angle = i / _stakes * 2.0 * math.pi;
      final double x = objective.x + Portable.cos(angle) * objective.radius;
      final double z = objective.z + Portable.sin(angle) * objective.radius;
      final double y = simulation.ground.heightAt(x, z) + _height / 2.0 - 0.2;
      node.addInstance(Matrix4.translationValues(x, y, z));
    }
    return RidgeMarker._(node, material);
  }

  static const int _stakes = 16;
  static const double _height = 2.2;

  /// The stakes, one batch: add it to the scene.
  final InstancedMeshNode node;

  final RenderMaterial _material;

  /// Tints the stakes by [indicator] — dark while nobody's rule is raised,
  /// the severity's colour while one is, pulsing while it waits — at
  /// [seconds] of real time, which only the pulse reads.
  void show(RuleIndicator? indicator, {required double seconds}) {
    final List<double> color = indicator?.color ?? const <double>[0, 0, 0];
    final double flash = indicator?.flash ?? 0.0;
    final double pulse =
        0.55 + 0.45 * flash * Portable.sin(seconds * 5.0).abs();
    _material.emissive = LinearColor(
      color[0] * pulse * 2.0,
      color[1] * pulse * 2.0,
      color[2] * pulse * 2.0,
    );
  }
}
