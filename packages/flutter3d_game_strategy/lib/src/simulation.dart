/// The step a crowd takes, and the things in it.
///
/// Descend a shared field, shove neighbours apart, sit on the ground. All three
/// were measured before any of this was written, on a flat map with ten
/// thousand agents: 256 microseconds to descend, 717 to shove everybody against
/// everybody, 19 to write the transforms — under a millisecond together, six
/// per cent of a frame at sixty. **The measurement is why the shape is this
/// shape**, and two decisions came straight out of it.
///
/// **And it is why the fight looks the way it does.** Shooting arrived long
/// after the numbers above, and the obvious form of it — every armed unit
/// against every unit — is that measurement squared, every step, whether or not
/// a shot is fired. So [_fight] sorts the crowd into cells the width of the
/// longest reach on the map and looks in the nine around a shooter, through the
/// same hash [_separate] was already building; and a crowd with nothing armed
/// in it, which is every match this package could play before, pays one
/// comparison a unit and stops.
///
/// **Everyone is shoved, not just the visible.** Limiting separation to what is
/// on screen was the obvious saving and it costs 717 microseconds not to make;
/// worse, it would have made the simulation depend on where the camera points,
/// which is the end of a run that replays the same way twice.
///
/// **The grid is coarse, and that is what makes an order cheap.** A field
/// rebuilt on a half-metre lattice costs 8.4 milliseconds — half a frame, for
/// one order. The same field on two-metre cells costs 0.52, while descending it
/// gets barely cheaper (375 microseconds against 307 for ten thousand agents).
/// So a strategy bakes its own coarse grid instead of the one a shooter bakes
/// for its corridors, and an order can then be answered in the step that
/// received it — no cache keyed by goal, no isolate, no field built across
/// several frames.
library;

import 'dart:math' as math;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:vector_math/vector_math.dart';

import 'building.dart';
import 'economy.dart';
import 'fog.dart';
import 'formation.dart';
import 'genre_systems.dart';
import 'orders.dart';
import 'step_phases.dart';
import 'unit.dart';

/// How fast [unit] can go over the ground it stands on, heading along
/// ([towardX], [towardZ]) — a unit vector on the ground plane — as a share of
/// its own speed: one where nothing holds it back.
///
/// See [StrategySimulation.pace].
typedef UnitPace = double Function(
  StrategyUnit unit,
  double towardX,
  double towardZ,
);

/// A shot fired in the step just taken: who fired it, and at whom.
///
/// See [StrategySimulation.shots].
final class UnitShot {
  /// A shot by [shooter] at [mark].
  const UnitShot(this.shooter, this.mark);

  /// The unit that fired, where the step left it.
  final StrategyUnit shooter;

  /// The unit it was fired at — hurt by it, and perhaps killed.
  final StrategyUnit mark;
}

/// A crowd on a piece of ground.
final class StrategySimulation {
  /// Builds a simulation over [ground], with a navigation grid baked at
  /// [cellSize] metres.
  ///
  /// [cellSize] defaults to two metres because that is where the measurement
  /// put the knee: fields cost a sixteenth of what they cost at half a metre,
  /// and the units walking them cannot tell.
  StrategySimulation({
    required this.ground,
    required this.random,
    double cellSize = 2.0,
    double maxSlope = 0.698,
    double fogCellSize = 4.0,
    this.fogEvery = 6,
    this.sides = 2,
    EcsWorld? entities,
  }) : assert(sides > 0, 'a match nobody plays'),
       entities = entities ?? EcsWorld(),
       // ignore_for_file: prefer_initializing_formals
       _cellSize = cellSize,
       _maxSlope = maxSlope,
       fog = FogOfWar(ground: ground, cellSize: fogCellSize, sides: sides),
       stock = List<Stockpile>.generate(sides, (_) => Stockpile()),
       delivered = List<double>.filled(sides, 0.0) {
    this.entities.components.add<StrategyUnit>(
      ComponentCodec<StrategyUnit>.of(
        id: 'unit',
        encode: _writeUnit,
        decode: (context) {
          final data = context.data;
          return _readUnit(data);
        },
      ),
    );
    _bake();
  }

  final double _cellSize;
  final double _maxSlope;

  /// The generator every roll in this simulation comes out of.
  ///
  /// **Nothing here rolls it yet, and it is required anyway.** The three other
  /// genres each shipped a game that took a default generator, saved dice
  /// nobody was rolling, and diverged from the run it had saved at the first
  /// roll somebody later added. The cheap moment to close that is before the
  /// first die exists: a fight, a scatter of spawn points, a policy that picks
  /// between two seams that are the same distance away — each of those wants
  /// randomness, and every one of them would otherwise arrive alongside a save
  /// format that had to be bumped to carry it.
  ///
  /// So this is bookkeeping paid in advance, and the assertion it makes is that
  /// there is no way to leave it out.
  final GameRandom random;

  /// Where the crowd lives, entity by entity.
  ///
  /// **The reason is the save, and it is worth stating because a crowd this
  /// simple does not otherwise need an ECS.** [_produce] makes units while the
  /// match runs, so a snapshot taken at minute three describes more of them
  /// than the freshly staged map it is restored into — and a snapshot restores
  /// objects that already exist. Saving unit *n* as the *n*th entry of a list
  /// would therefore restore three units into a map that has four, or four into
  /// a map that has three, and either way the wrong worker is holding the load.
  ///
  /// An entity is a handle rather than a position, and [EcsWorld.restore]
  /// raises the ones a save describes without the map having staged them. That
  /// is the whole of what is bought here; [units] below is still the order the
  /// step walks, and that order is still what makes a run repeat.
  ///
  /// A world of the match's own when none is given, which the strategy's
  /// plugin puts in the loop's snapshots, with the match, and in its
  /// published worlds; a game that wants the crowd in the loop's own world
  /// passes `loop.world`.
  final EcsWorld entities;

  /// Adds [system] to [phase], one of [StrategyPhases], under [name],
  /// returning the registration that removes it again.
  ///
  /// Systems run in the order they were added, moved only by [settings]' `after`
  /// and `before`, which name other systems of the same phase (a name nothing
  /// registered is ignored) — the rule the engine's loop orders its own systems
  /// by. The system is handed the loop's `LoopContext` when a loop steps the
  /// match, with [LoopContext.phase] the genre's phase; stepped by hand, a
  /// context of the simulation's own, which publishes onto the bus of
  /// [publishTo] and has no `world`. The settings' `reads` and `writes` are the
  /// engine loop's to check; a genre's own step keeps no record of them.
  ///
  /// Throws an [ArgumentError] for a [name] already added or a [phase] that
  /// is not one of [StrategyPhases.all].
  Registration addSystem(
    String name,
    LoopPhase phase,
    LoopSystem system, {
    SystemSettings settings = const SystemSettings(),
  }) => _systems.add(
    name,
    phase,
    system,
    after: settings.after,
    before: settings.before,
  );

  /// The names of [phase]'s systems, in the order they run.
  List<String> systemsIn(LoopPhase phase) => _systems.namesIn(phase);

  /// Where an [addSystem] system's `LoopContext.publish` goes when no loop
  /// steps the simulation, until the registration is cancelled.
  /// `StrategyMatch.publishTo` points it at the match's bus.
  Registration publishTo(EventRegistry bus) {
    _bus = bus;
    return Registration(() {
      if (identical(_bus, bus)) _bus = null;
    });
  }

  EventRegistry? _bus;

  late final GenreSystems _systems = GenreSystems(
    StrategyPhases.all,
    publish: (BusEvent event) => _bus?.publish(event),
  );

  /// Steps run by [step], for a system's `LoopContext.step` when no loop
  /// steps the simulation.
  int _steps = 0;

  /// The loop's context for the step being run, or null for one run by hand.
  LoopContext? _context;

  void _run(LoopPhase phase, double dt) {
    if (_systems.isEmpty) return;
    _systems.run(phase, dt, step: _steps, outer: _context);
  }

  /// How many sides are playing.
  ///
  /// **Two is a default, not a law.** Everything a side owns here is a slot in
  /// a list — a purse, a running total, a layer of fog — and the count is the
  /// length of those lists rather than a pair of names written into the code.
  /// A three-cornered match therefore costs a constructor argument instead of a
  /// pass over every place that used to say "ours" and "theirs".
  final int sides;

  /// What each side knows of the map. See [FogOfWar]: visibility is a rule of
  /// the simulation here rather than a coat of paint on the picture, which is
  /// why a policy reads it and why it is part of what a replay compares.
  final FogOfWar fog;

  /// How many steps pass between recomputing what everybody can see.
  ///
  /// Counted in steps rather than seconds, because a fog that refreshed on a
  /// clock would make two runs of one tape disagree the moment one of them ran
  /// on a slower machine. Six is a tenth of a second at sixty: far below what
  /// anybody notices a crowd moving, and a sixth of the work.
  final int fogEvery;

  int _sinceFog = 0;

  /// The ground everything stands on.
  final Heightfield ground;

  /// Where a unit may walk, baked from [ground] and whatever stands on it.
  ///
  /// Re-baked when a building is placed rather than kept current by hand: the
  /// bake costs about a millisecond at this cell size, and a placement is a
  /// thing a player does now and then.
  late NavGrid grid;

  /// What has been built, in the order it was built.
  final List<Building> buildings = <Building>[];

  /// Puts a building on the map, takes its ground out of the grid, and moves
  /// anybody who was standing where it now stands.
  ///
  /// **The eviction is not tidiness.** A flow field refuses to give a direction
  /// out of a cell it could not reach, and taking a cell out of the grid is
  /// exactly what makes it unreachable — so a unit left under a new building
  /// stops walking for the rest of the match, silently, with its orders
  /// intact. Placing a hall on top of one's own crowd is a thing a player does
  /// on the first day, so it is answered here rather than in a note.
  Building build(Building building) {
    building.center.y = ground.heightAt(building.center.x, building.center.z);
    buildings.add(building);
    fog.reveal(
      building.side,
      building.center.x,
      building.center.z,
      building.sight,
    );
    _bake();
    _evict(building);
    return building;
  }

  /// Moves whoever is under [building] to the nearest ground they can stand on.
  void _evict(Building building) {
    for (final StrategyUnit unit in units) {
      if (!building.covers(unit.position.x, unit.position.z)) continue;
      final int to = _standableNear(
        grid.cellAtPoint(unit.position.x, unit.position.z),
      );
      if (to < 0) continue;
      final Vector3 center = grid.centerOfCell(to);
      unit.position
        ..x = center.x
        ..z = center.z
        ..y = ground.heightAt(center.x, center.z);
    }
  }

  void _bake() {
    grid = NavGrid.bakeHeightfield(
      ground,
      cellSize: _cellSize,
      maxSlope: _maxSlope,
      blocked: buildings.isEmpty
          ? null
          : (double x, double z) {
              for (final Building building in buildings) {
                if (building.covers(x, z)) return true;
              }
              return false;
            },
    );
  }

  /// What has been asked for and not yet done.
  ///
  /// **The one door an order comes through, and that is the point of it.** A
  /// policy and a mouse used to reach into the crowd and assign `StrategyUnit.order`
  /// and `StrategyUnit.job` directly, which works and leaves no moment at which the
  /// intent is a value — so a match could only be re-run by running the same
  /// policy again, and never played back from a recording. See `orders.dart`.
  ///
  /// Late rather than eager because the queue holds this simulation and a field
  /// cannot name `this` before the constructor has run.
  late final OrderQueue orders = OrderQueue(this);

  /// The crowd, in the order it was added.
  ///
  /// **A list, and the step walks it in order.** A set or a map keyed by
  /// identity would step the same crowd in a different order on a different
  /// run, and two runs of one tape would stop agreeing — which is the whole of
  /// what a strategy's replay is worth.
  final List<StrategyUnit> units = <StrategyUnit>[];

  /// The fields built this step, one per distinct goal.
  final Map<int, FlowField> _fields = <int, FlowField>{};

  /// Scratch, so that a step of ten thousand allocates nothing.
  final Vector3 _step = Vector3.zero();
  final Map<int, List<int>> _buckets = <int, List<int>>{};
  final Map<int, List<int>> _marks = <int, List<int>>{};

  /// Whom each restored unit was told to attack, by entity index, until the
  /// crowd it names has been stood up. See [_restoreCrowd].
  final Map<StrategyUnit, int> _pendingMarks = <StrategyUnit, int>{};

  /// What holds a walker back besides its own legs, or null for nothing.
  ///
  /// **A door into the walk, not a second pass over it.** The map's water
  /// slowed a wader by cutting the step back after it was taken, which also
  /// cut back the shove and anything else that moved the unit that step, and
  /// sat outside the step where only the screen's loop ran it. Asked here, in
  /// [_walk], a unit covers `speed × pace × dt` — the step a replay, a test
  /// and the screen all take. The map's world sets it
  /// (`package:flutter3d_demo_content/map_world.dart`); it reads what the
  /// world had at the start of the step and must answer the same for the
  /// same state, or a replay parts from its run.
  UnitPace? pace;

  /// The shots fired in the step just taken, in the order they were fired.
  ///
  /// **For what answers a shot besides the unit it hit**: a hall of the other
  /// side catching from a fire arrow, a ram's stone thrown. That used to be
  /// inferred by watching every unit's cooldown grow, which named nobody it
  /// was fired at. Emptied at the top of [step]; not saved, because a step
  /// that has not run has fired nothing.
  List<UnitShot> get shots => List<UnitShot>.unmodifiable(_shots);
  final List<UnitShot> _shots = <UnitShot>[];

  /// What steps after the crowd, every step, in the order it was added: the
  /// map's world of water and fire
  /// (`package:flutter3d_demo_content/map_world.dart`), which reads what the
  /// step did — [shots] among it — and answers with its own.
  ///
  /// **In the step rather than round it**, so that whatever steps this
  /// simulation — a match, a replay of a tape, a playthrough — steps what
  /// hangs here too, without a loop of its own to remember.
  final List<void Function(double dt)> afterStep = <void Function(double dt)>[];

  /// Adds a unit and returns it, so a caller can keep the handle.
  ///
  /// It sees where it stands the moment it exists, rather than at the next fog
  /// refresh. Without that, everything staged before the first step is blind
  /// for a tenth of a second — long enough for a policy asked for its opening
  /// orders to find a map it has never seen and send its whole crowd out to
  /// explore the ground it is standing on.
  StrategyUnit add(StrategyUnit unit) {
    unit.position.y = ground.heightAt(unit.position.x, unit.position.z);
    unit.entity = entities.spawn();
    entities.set<StrategyUnit>(unit.entity, unit);
    units.add(unit);
    fog.reveal(unit.side, unit.position.x, unit.position.z, unit.sight);
    return unit;
  }

  /// What each side has taken and not yet spent, by side. One entry per side.
  final List<Stockpile> stock;

  /// What each side has ever brought home, by side, spent or not.
  ///
  /// Held apart from [stock] because they answer different questions and only
  /// one of them can settle a match: a stockpile is what a side has *left*, and
  /// a side that turns everything it digs into units would show nought in it
  /// while out-earning an opponent sitting on a pile. What a side achieved is
  /// the running total, and it only ever goes up — which is also what makes it
  /// a usable finishing line.
  final List<double> delivered;

  /// What is left on the map to take.
  final List<ResourceNode> resources = <ResourceNode>[];

  /// The buildings that make units.
  final List<Producer> producers = <Producer>[];

  /// Adds a deposit and returns it.
  ResourceNode addResource(ResourceNode node) {
    node.at.y = ground.heightAt(node.at.x, node.at.z);
    resources.add(node);
    return node;
  }

  /// Adds a producer and returns it.
  Producer addProducer(Producer producer) {
    producers.add(producer);
    return producer;
  }

  /// Moves the crowd on by [dt] seconds.
  ///
  /// **Orders first, then jobs, then the walk.** What was asked for between
  /// this step and the last is carried out before anything reads it, so an
  /// order lands on a step number rather than somewhere inside one — which is
  /// what lets a tape index its entries by step and get the same match back.
  /// A harvester then decides where it is going before anything moves it, so an
  /// order issued by a job takes effect in the same step it was issued rather
  /// than the next one — the difference between a stream of workers and a
  /// stutter of them.
  ///
  /// **The fight goes between the walk and the shove, and the position is the
  /// argument.** Shots are taken from where a unit has just arrived rather than
  /// from where it stood last step, so an order to close and a shot at the end
  /// of the closing are one step apart rather than two; and they are taken
  /// before separation, so a pair that has walked into each other is measured
  /// at the range they actually reached instead of at the range the shove left
  /// them at.
  ///
  /// **Then the dead are collected, once.** [_separate] and [_fight] both hold
  /// places in [units] while they run, so nothing may be taken out of that list
  /// while either is walking it; [_bury] runs after both and before anything
  /// counts the crowd, which is what keeps production and the fog from
  /// answering for bodies.
  ///
  /// [context] is the loop's, when a loop steps the match, and what
  /// [addSystem]'s systems are handed.
  void step(double dt, {LoopContext? context}) {
    _context = context;
    _steps++;
    _run(StrategyPhases.begin, dt);
    _shots.clear();
    orders.obey();
    _run(StrategyPhases.afterOrders, dt);
    _work(dt);
    _walk(dt);
    _run(StrategyPhases.afterMoves, dt);
    _fight(dt);
    _separate();
    _sit();
    _bury();
    _run(StrategyPhases.afterFight, dt);
    _produce(dt);
    _run(StrategyPhases.afterProduction, dt);
    _look();
    for (final void Function(double dt) after in afterStep) {
      after(dt);
    }
    _run(StrategyPhases.end, dt);
  }

  /// Recomputes what every side can see, now and then.
  ///
  /// **Last in the step, so that what a side knows agrees with where its crowd
  /// is.** A policy runs between steps and reads this; refreshed first, it
  /// would be answering about the step before, and a scout would be told to go
  /// and look at the cell it is standing in.
  void _look() {
    if (_sinceFog++ < fogEvery) return;
    _sinceFog = 0;

    fog.forgetVisible();
    for (final Building building in buildings) {
      fog.reveal(
        building.side,
        building.center.x,
        building.center.z,
        building.sight,
      );
    }
    for (final StrategyUnit unit in units) {
      fog.reveal(unit.side, unit.position.x, unit.position.z, unit.sight);
    }
  }

  /// Runs each unit's job: out to the deposit, back to the drop-off.
  void _work(double dt) {
    for (final StrategyUnit unit in units) {
      final HarvestJob? job = unit.job;
      if (job == null) continue;

      if (job.isFull || job.node.isEmpty) {
        final Vector3 home = job.dropOff.center;
        if (job.dropOff.distanceTo(unit.position.x, unit.position.z) <=
            _reach) {
          stock[unit.side].amount += job.carried;
          delivered[unit.side] += job.carried;
          job.carried = 0.0;
          // A worker whose seam ran dry while it was walking home delivers what
          // it has and then stands: finding it another seam is a decision about
          // the game rather than about carrying, and it belongs to whoever gave
          // the job.
          unit.order = job.node.isEmpty
              ? const UnitOrder.hold()
              : UnitOrder.moveTo(job.node.at);
        } else {
          unit.order = UnitOrder.moveTo(home);
        }
        continue;
      }

      if (_within(unit.position, job.node.at, _reach)) {
        job.carried += job.node.harvest(
          _least(job.rate * dt, job.capacity - job.carried),
        );
        unit.order = const UnitOrder.hold();
      } else {
        unit.order = UnitOrder.moveTo(job.node.at);
      }
    }
  }

  /// Turns stockpiles into the units somebody asked for.
  ///
  /// **Nothing is made that was not ordered**, which is the whole of what gives
  /// a side something to do with a pile besides spend it. See [Producer]: a
  /// producer with an empty book is not idle by accident, it is a side saving
  /// up, and that third answer is what makes "worker or soldier" a decision
  /// rather than a label on the only thing available.
  void _produce(double dt) {
    for (final Producer producer in producers) {
      final UnitType? wanted = producer.wanted;
      if (wanted == null || !producer.isWanted) continue;
      final Stockpile purse = stock[producer.building.side];
      if (!producer.isBusy && !purse.spend(producer.cost)) continue;

      producer.progressSeconds += dt;
      if (producer.progressSeconds < producer.seconds) continue;
      producer.progressSeconds = 0.0;
      producer.ordered -= 1;

      // Out of the near face rather than the middle, so a unit is not born
      // inside the building that made it and shoved out by the separation pass
      // in whichever direction it happened to be leaning.
      final Building at = producer.building;
      add(
        StrategyUnit(
          position: Vector3(
            at.center.x,
            0.0,
            at.center.z + at.depth / 2.0 + 1.0,
          ),
          side: at.side,
          type: wanted,
        ),
      );
    }
  }

  /// The nearest cell that can actually be stood in, starting from [cell].
  ///
  /// **A goal is not always somewhere to stand, and the commonest case is the
  /// one a player makes on purpose: clicking a building.** Its cells are out of
  /// the grid — that is what placing it did — so a field built for its centre
  /// reaches nothing and the crowd stands still, which reads as an order that
  /// was ignored rather than as one that was impossible. A worker taking a load
  /// home hit this first: the drop-off it was walking to was the very thing
  /// that had removed the ground under itself.
  ///
  /// Rings outward, so the answer is the nearest edge of whatever was clicked.
  /// Bounded, because a click in the middle of a lake should give up rather
  /// than search the map.
  int _standableNear(int cell) {
    if (cell < 0 || grid.isWalkable(cell)) return cell;

    final int cx = grid.cellX(cell);
    final int cz = grid.cellZ(cell);
    for (var ring = 1; ring <= 8; ring++) {
      for (var dz = -ring; dz <= ring; dz++) {
        for (var dx = -ring; dx <= ring; dx++) {
          // Only the ring itself: the inside was searched by the ring before.
          if (dx.abs() != ring && dz.abs() != ring) continue;
          final int x = cx + dx;
          final int z = cz + dz;
          if (x < 0 || z < 0 || x >= grid.columns || z >= grid.rows) continue;
          final int at = grid.cellIndex(x, z);
          if (grid.isWalkable(at)) return at;
        }
      }
    }
    return -1;
  }

  /// How near a thing a unit has to be to work at it, in metres.
  ///
  /// Measured from the edge of a building and from the middle of a deposit,
  /// because a deposit has no footprint to be outside of. Wide enough to cover
  /// the ring of cells a building takes out of the grid, which is most of a
  /// cell on every side.
  static const double _reach = 3.5;

  static bool _within(Vector3 a, Vector3 b, double reach) {
    final double dx = a.x - b.x;
    final double dz = a.z - b.z;
    return dx * dx + dz * dz <= reach * reach;
  }

  static double _least(double a, double b) => a < b ? a : b;

  /// Every unit under a move order descends the field for its goal.
  void _walk(double dt) {
    _fields.clear();
    for (final StrategyUnit unit in units) {
      final Vector3? goal = unit.order.goal;
      if (goal == null) continue;

      // Goals are shared by the cell they fall in rather than by their
      // coordinates: a hundred units told to go to a hundred points inside one
      // two-metre cell walk the same field, and telling them apart would cost a
      // field each for a difference nothing can see.
      final int cell = _standableNear(grid.cellAt(goal));
      if (cell < 0) continue;
      final FlowField field = _fields.putIfAbsent(cell, () {
        final made = FlowField(grid)..rebuild(grid.centerOfCell(cell));
        return made;
      });

      // Near the goal a unit steers at its own place in the arrangement; far
      // from it everybody shares one field. See `Formation`: slots are an
      // arrangement at the destination rather than a destination each, which
      // is what keeps an order costing one field instead of one per unit.
      final Vector3? slot = unit.order.slot;
      if (slot != null) {
        final double dx = goal.x + slot.x - unit.position.x;
        final double dz = goal.z + slot.z - unit.position.z;
        final double toGoal =
            (goal.x - unit.position.x) * (goal.x - unit.position.x) +
            (goal.z - unit.position.z) * (goal.z - unit.position.z);
        if (toGoal < Formation.arriveWithin * Formation.arriveWithin) {
          final double distance = math.sqrt(dx * dx + dz * dz);
          if (distance < 1e-4) continue;
          final double travel = math.min(
            unit.speed * _paceOf(unit, dx / distance, dz / distance) * dt,
            distance,
          );
          final double toX = unit.position.x + dx / distance * travel;
          final double toZ = unit.position.z + dz / distance * travel;

          // **Steering still asks the grid.** The first version of this branch
          // moved the unit outright, on the grounds that a slot is a few metres
          // from a goal the field had already found. It is not: a squad sent to
          // the far side of a ridge walked *up the ridge*, because nothing in
          // the direct step consulted walkability and `_sit` obligingly put
          // each unit on top of the wall it was crossing. Cheap to ask, and the
          // answer is the difference between a formation and a climb.
          final int to = grid.cellAtPoint(toX, toZ);
          if (to < 0 || !grid.isWalkable(to)) continue;
          unit.position.x = toX;
          unit.position.z = toZ;
          continue;
        }
      }

      if (!field.descend(unit.position, _step)) continue;
      final double speed = unit.speed * _paceOf(unit, _step.x, _step.z);
      unit.position.x += _step.x * speed * dt;
      unit.position.z += _step.z * speed * dt;
    }
  }

  /// [pace]'s answer for [unit] heading along ([x], [z]), or one.
  double _paceOf(StrategyUnit unit, double x, double z) =>
      pace?.call(unit, x, z) ?? 1.0;

  /// Everybody who can shoot and has somebody to shoot at, does.
  ///
  /// **Through the same hash the shove uses, and that is the point.** The
  /// obvious answer — every armed unit against every unit — is the one this
  /// package cannot afford: the whole budget was set by measuring ten thousand
  /// agents stepping in under a millisecond, and an unconditional pass of
  /// everybody against everybody is that measurement squared, every step,
  /// whether or not a shot is fired. Sorting the crowd into cells the width of
  /// the longest reach on the map and looking in the nine cells around a
  /// shooter answers exactly the same question against a handful of neighbours.
  ///
  /// **A crowd with nothing armed in it pays one comparison a unit.** The reach
  /// is worked out in the pass that ticks the reloads, and a nought means there
  /// is nobody who could shoot anybody — so an economy with no soldiers in it
  /// never builds a second hash and never looks in a bucket. That is what keeps
  /// this affordable for the game the package already had.
  void _fight(double dt) {
    var reach = 0.0;
    for (final StrategyUnit unit in units) {
      if (unit.cooldownSeconds > 0.0) unit.cooldownSeconds -= dt;
      if (unit.type.isArmed && unit.type.range > reach) reach = unit.type.range;
    }
    if (reach <= 0.0) return;

    _hash(_marks, reach);

    for (final StrategyUnit unit in units) {
      if (!unit.isAlive || !unit.type.isArmed || unit.cooldownSeconds > 0.0) {
        continue;
      }
      final StrategyUnit? mark = _markFor(unit, reach);
      if (mark == null) continue;
      mark.hurt(unit.type.damage);
      unit.cooldownSeconds = unit.type.reload;
      _shots.add(UnitShot(unit, mark));
    }
  }

  /// What [unit] shoots this step, or null for nothing in reach.
  ///
  /// **An order beats an answer of its own.** A unit told to go for something
  /// shoots that and waits for it rather than picking off whatever wandered
  /// past, because the alternative is a squad sent across the map that stops at
  /// the first worker it meets and never arrives.
  ///
  /// **Everything else shoots back on its own**, which is not a convenience:
  /// units that only ever fired when told would make an unattended side an
  /// unattended target, and a policy that had to issue an order per exchange
  /// would be a policy deciding sixty times a second.
  ///
  /// [cell] is the width the buckets were sorted at, which is the longest reach
  /// on the map — so everything within *this* unit's range is in one of the
  /// nine cells around it, and no shot is missed by the shortcut.
  StrategyUnit? _markFor(StrategyUnit unit, double cell) {
    final double range = unit.type.range;
    if (unit.order.target case final StrategyUnit told when told.isAlive) {
      return _within(unit.position, told.position, range) ? told : null;
    }

    final double reach = range * range;
    StrategyUnit? best;
    var bestAt = double.infinity;
    final int cx = (unit.position.x / cell).floor();
    final int cz = (unit.position.z / cell).floor();
    for (var dz = -1; dz <= 1; dz++) {
      for (var dx = -1; dx <= 1; dx++) {
        final List<int>? bucket = _marks[_bucketAt(cx + dx, cz + dz)];
        if (bucket == null) continue;
        // In the order the crowd is walked, so that two units the same distance
        // off are settled by the list order that makes a run repeat rather than
        // by whichever the hash happened to hold first.
        for (final int index in bucket) {
          final StrategyUnit other = units[index];
          if (other.side == unit.side || !other.isAlive) continue;
          final double ddx = other.position.x - unit.position.x;
          final double ddz = other.position.z - unit.position.z;
          final double at = ddx * ddx + ddz * ddz;
          if (at > reach || at >= bestAt) continue;
          best = other;
          bestAt = at;
        }
      }
    }
    return best;
  }

  /// Takes the fallen out of the crowd, in one pass, and cuts what was holding
  /// them.
  ///
  /// **One pass at the end rather than a removal where the damage was done.**
  /// The order [units] is walked in is this simulation's whole claim to
  /// replaying, and both [_fight] and [_separate] hold places in that list
  /// while they run — take one out in the middle and every index after it names
  /// the wrong unit, which is a shove applied to a stranger and a shot fired at
  /// nobody. Filtering in place keeps the survivors in the order they were in,
  /// so the crowd after a battle is the crowd before it with gaps closed.
  ///
  /// **And the references that outlived them are cut here.** A body that is out
  /// of the list is still reachable from whatever was pointing at it: an
  /// attacker keeps its quarry in its order, and would go on walking to where a
  /// corpse's position vector says it is for the rest of the match. The entity
  /// goes back to the world for the same reason — a handle nobody can reach is
  /// a row a save still writes.
  void _bury() {
    var fallen = false;
    for (final StrategyUnit unit in units) {
      if (unit.isAlive) continue;
      fallen = true;
      break;
    }
    if (!fallen) return;

    for (final StrategyUnit unit in units) {
      if (unit.isAlive) continue;
      entities.despawn(unit.entity);
    }
    units.retainWhere((StrategyUnit unit) => unit.isAlive);
    for (final StrategyUnit unit in units) {
      if (unit.order.target case final StrategyUnit mark when !mark.isAlive) {
        unit.order = const UnitOrder.hold();
      }
    }
  }

  /// Shoves overlapping neighbours apart.
  ///
  /// A hash of the cell a unit is in, rebuilt every step. Rebuilding it is
  /// cheaper than keeping it current: units move every step, so a kept index
  /// would be rewritten every step anyway, and a fresh one cannot go stale.
  void _separate() {
    _hash(_buckets, _shoveCell);

    for (final List<int> bucket in _buckets.values) {
      for (var a = 0; a < bucket.length; a++) {
        for (var b = a + 1; b < bucket.length; b++) {
          final StrategyUnit one = units[bucket[a]];
          final StrategyUnit other = units[bucket[b]];
          final double dx = other.position.x - one.position.x;
          final double dz = other.position.z - one.position.z;
          final double gap = one.radius + other.radius;
          final double squared = dx * dx + dz * dz;
          if (squared >= gap * gap || squared < 1e-9) continue;

          final double distance = math.sqrt(squared);
          final double push = (gap - distance) * 0.5;
          final double nx = dx / distance * push;
          final double nz = dz / distance * push;
          one.position.x -= nx;
          one.position.z -= nz;
          other.position.x += nx;
          other.position.z += nz;
        }
      }
    }
  }

  /// Puts everybody back on the ground they are standing over.
  void _sit() {
    for (final StrategyUnit unit in units) {
      unit.position.y = ground.heightAt(unit.position.x, unit.position.z);
    }
  }

  /// A unit and the job it is running, as one row of the entity world.
  ///
  /// The job's half is written here rather than in [StrategyUnit.save] because it is
  /// two places in the lists this object holds — see [HarvestJob.save].
  Object? _writeUnit(StrategyUnit unit) {
    final HarvestJob? job = unit.job;
    return <String, Object?>{
      ...unit.save(),
      if (job != null)
        'job': job.save(
          node: resources.indexOf(job.node),
          dropOff: buildings.indexOf(job.dropOff),
        ),
    };
  }

  /// The other direction, and the reason [entities] is here at all: this builds
  /// a unit the map it is restoring into never staged.
  ///
  /// **Whom it was fighting is noted rather than resolved.** A quarry is
  /// another unit, and the crowd is only half built while this runs — the
  /// attacker may well be read before its target exists. So the index is put
  /// aside and [_restoreCrowd] hands the object over once everybody is
  /// standing, which is the same two-pass shape a harvest job would need if
  /// deposits were made here rather than staged by the map.
  StrategyUnit? _readUnit(Object? data) {
    if (data is! Map) return null;
    final Map<String, Object?> from = data.cast<String, Object?>();
    final Map<String, Object?>? job = from.object('job');
    final StrategyUnit unit = StrategyUnit.fromSnapshot(from)
      ..job = job == null
          ? null
          : HarvestJob.fromSnapshot(
              job,
              nodes: resources,
              buildings: buildings,
            );
    final int mark = from.integer('target', orElse: -1);
    if (mark >= 0) _pendingMarks[unit] = mark;
    return unit;
  }

  /// Everything needed to carry on digging, and nothing needed only to draw.
  ///
  /// **What is deliberately absent, and why each one is safe to leave out:**
  ///
  /// * [ground] and the buildings standing on it are the level. A save restores
  ///   into the map it was taken in — see [Snapshot] — so the hillside, and
  ///   where each hall sits on it, come back from whatever staged them. That is
  ///   what lets a map be re-generated under a save rather than frozen by one.
  /// * [grid] is derived. It is baked from the ground and the footprints, both
  ///   of which the level brings back, so carrying it would be carrying a
  ///   lattice to say what the level already says. [restore] re-bakes instead.
  /// * The scratch of one step — the flow fields, the separation buckets, the
  ///   step vector — describes a step that has already happened and is cleared
  ///   at the top of the next one.
  ///
  /// **[_sinceFog] is here and is not a number, it is a phase.** Fog refreshes
  /// every [fogEvery] steps and is left alone in between; restore that counter
  /// at nought and a run agrees with the one it was saved from for as many
  /// steps as were left in the cycle and then refreshes on a beat of its own,
  /// for ever. Two runs of one tape then disagree about what each side can see
  /// on most steps, which is the whole of what a replay compares — and the day
  /// something decides on what a side can see *now* rather than on what it has
  /// ever seen, it becomes a disagreement about orders too.
  Snapshot save() => Snapshot(<String, Object?>{
    'random': random.state,
    'entities': entities.save(),
    // The order the step walks the crowd in, which is the whole of this
    // simulation's determinism. An entity world is a map keyed by index and a
    // map has no order, so the order is written down rather than inferred from
    // one.
    'order': <int>[for (final StrategyUnit unit in units) unit.entity.index],
    'stock': <Object?>[for (final Stockpile purse in stock) purse.save()],
    'delivered': List<double>.of(delivered),
    'resources': <Object?>[
      for (final ResourceNode node in resources) node.save(),
    ],
    'producers': <Object?>[
      for (final Producer maker in producers) maker.save(),
    ],
    'fog': fog.save(),
    'sinceFog': _sinceFog,
    // What has been asked for and not yet done. The window is small and it is
    // real: an application takes a click in a pointer callback and the step
    // that obeys it runs a frame later, so a save taken between the two
    // describes a world in which an order has already been given. See
    // [OrderQueue.save].
    'orders': orders.save(),
  });

  /// Puts [snapshot] back into this map.
  ///
  /// **Every unit handle taken before this call is stale afterwards.** The
  /// crowd a save describes is not the crowd that was staged, so the units are
  /// built rather than filled in, and the objects that were here are gone —
  /// [units] is where the new ones are, in the order the step will walk them.
  /// Buildings, deposits and producers are the other way round and for the
  /// opposite reason: the map staged those, so they keep their identity and
  /// take their numbers back.
  void restore(Snapshot snapshot) {
    final Map<String, Object?> from = snapshot.data;
    random.state = from.integer('random', orElse: random.state);
    _shots.clear();

    final Map<String, Object?>? saved = from.object('entities');
    if (saved != null) entities.restore(saved);
    _restoreCrowd(from['order']);

    final List<Map<String, Object?>> purses = from.rows('stock');
    for (var side = 0; side < stock.length && side < purses.length; side++) {
      stock[side].restore(purses[side]);
    }
    final Object? totals = from['delivered'];
    if (totals is List) {
      for (
        var side = 0;
        side < delivered.length && side < totals.length;
        side++
      ) {
        final Object? total = totals[side];
        if (total is num) delivered[side] = total.toDouble();
      }
    }
    final List<Map<String, Object?>> seams = from.rows('resources');
    for (var i = 0; i < resources.length && i < seams.length; i++) {
      resources[i].restore(seams[i]);
    }
    final List<Map<String, Object?>> makers = from.rows('producers');
    for (var i = 0; i < producers.length && i < makers.length; i++) {
      producers[i].restore(makers[i]);
    }
    final Map<String, Object?>? known = from.object('fog');
    if (known != null) fog.restore(known);
    _sinceFog = from.integer('sinceFog', orElse: _sinceFog);
    orders.restore(from.rows('orders'));

    _settle();
  }

  /// Puts the map and the crowd back into agreement, after something has moved
  /// the crowd without asking the map.
  ///
  /// **The counterpart of the racer's `afterRestore`, and it exists for the
  /// reason [_evict] already gives.** A restore is the second door a unit's
  /// position can be set through; the first is [build], which has always
  /// evicted whoever it buried, because a unit standing on ground that is out
  /// of the grid gets no direction out of a flow field and stops walking for
  /// the rest of the match, silently, holding its orders. A save is a document
  /// and a document can say anything — a hand edit, a crowd written down before
  /// a hall was raised over it — so the same guarantee is made at both doors
  /// rather than at one.
  ///
  /// The re-bake ahead of it costs about a millisecond, which is what buys the
  /// eviction an up-to-date grid to look for open ground in without this having
  /// to know what the caller staged, or in what order.
  void _settle() {
    _bake();
    for (final Building building in buildings) {
      _evict(building);
    }
  }

  /// Rebuilds [units] in the order the save wrote down.
  ///
  /// Two things happen here that nothing else can do: each restored unit is
  /// told which entity it came back on, and the crowd is put back in the order
  /// the step walks it. Anything the save named that this world does not have
  /// is skipped rather than filled with a hole.
  void _restoreCrowd(Object? order) {
    final Map<int, StrategyUnit> found = <int, StrategyUnit>{};
    for (final Entity entity in entities.queryOf<StrategyUnit>()) {
      final StrategyUnit? unit = entities.get<StrategyUnit>(entity);
      if (unit == null) continue;
      unit.entity = entity;
      found[entity.index] = unit;
    }
    units
      ..clear()
      ..addAll(<StrategyUnit>[
        if (order is List)
          for (final Object? index in order)
            if (index is num)
              if (found[index.toInt()] case final StrategyUnit unit) unit,
      ]);

    // The second pass the note on [_readUnit] promises. A quarry the document
    // named and this world does not have leaves its hunter holding — the
    // leniency every other reader here shows, and the right answer besides: the
    // thing it was told to kill is not on the map.
    for (final MapEntry<StrategyUnit, int> waiting in _pendingMarks.entries) {
      if (found[waiting.value] case final StrategyUnit mark) {
        waiting.key.order = UnitOrder.attack(mark);
      }
    }
    _pendingMarks.clear();
  }

  /// How wide the shove's buckets are, in metres. Two, so that a pair close
  /// enough to touch is a pair in one bucket for any radius a unit has.
  static const double _shoveCell = 2.0;

  /// Sorts the whole crowd into [into] by the [cell]-metre square it stands in.
  ///
  /// **One mechanism, two widths.** The shove wants cells the width of a couple
  /// of units and the fight wants cells the width of the longest reach, and
  /// those are different numbers on the same idea — so the hashing is written
  /// once and asked twice rather than copied with a constant changed. What each
  /// bucket holds is places in [units], in the order the step walks them, which
  /// is what lets either caller break a tie the way a replay needs it broken.
  void _hash(Map<int, List<int>> into, double cell) {
    into.clear();
    for (var i = 0; i < units.length; i++) {
      final Vector3 at = units[i].position;
      into
          .putIfAbsent(
            _bucketAt((at.x / cell).floor(), (at.z / cell).floor()),
            () => <int>[],
          )
          .add(i);
    }
  }

  /// Which bucket a pair of cell coordinates falls in.
  static int _bucketAt(int x, int z) => x * 73856093 ^ z * 19349663;
}
