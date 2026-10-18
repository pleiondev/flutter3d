import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';

/// A [SimulationHandle] a test drives by hand: it publishes the states the
/// test hands it, answers the questions the test registered, and keeps every
/// input it was handed.
///
/// **For the view, not the simulation.** A test of a game's rules runs the
/// real `EngineLoop` on a tape; this is for what sits on the far side of the
/// handle — a HUD, a minimap, a panel — when the test wants to say exactly
/// which state arrives and when, without stepping a world to get there.
///
/// It keeps the handle's contract as `LocalSimulation` keeps it:
///
///  * a listener hears every state [publish]ed after it registered, until
///    its registration is cancelled or the handle is closed;
///  * [ask] refuses a name nobody registered with a
///    [SimulationCapabilityException] naming the ones that are;
///  * [rewindTo] refuses a step that is not in [keptSteps];
///  * after [close], nothing is delivered, a submission is dropped and every
///    question is refused.
///
/// ```dart
/// final sim = ScriptedSimulation(
///   answers: {'game.score': (_) => 12},
/// );
/// final hud = Hud(sim);
/// sim.publish(PublishedState(step: 1, seconds: 1 / 60));
/// expect(await sim.ask('game.score'), 12);
/// expect(sim.submitted.single.input, 'jump');
/// ```
final class ScriptedSimulation extends SimulationHandle {
  /// A handle that runs [simulation], answers [answers] by name, runs
  /// [SimulationHandle.query] against [world] when one is given, and can
  /// rewind to the steps in [keptSteps].
  ScriptedSimulation({
    this.simulation = SimulationVersion.engineOnly,
    this.world,
    Map<String, Object? Function(Object? arguments)> answers =
        const <String, Object? Function(Object? arguments)>{},
    Iterable<int> keptSteps = const <int>[],
  }) : _answers = Map<String, Object? Function(Object? arguments)>.of(answers),
       _kept = Set<int>.of(keptSteps);

  @override
  final SimulationVersion simulation;

  /// The world [query] runs against; null for a handle with none, which
  /// refuses every closure.
  final SimWorld? world;

  final Map<String, Object? Function(Object? arguments)> _answers;
  final Set<int> _kept;
  final List<void Function(PublishedState state)> _listeners =
      <void Function(PublishedState state)>[];
  final List<SeatInput> _submitted = <SeatInput>[];
  final List<int> _rewinds = <int>[];
  PublishedState _published = PublishedState.empty;
  bool _closed = false;

  @override
  PublishedState get published => _published;

  /// Every input [submit] was handed, with its seat, oldest first.
  List<SeatInput> get submitted => List<SeatInput>.unmodifiable(_submitted);

  /// Every step [rewindTo] went back to, oldest first.
  List<int> get rewinds => List<int>.unmodifiable(_rewinds);

  /// The steps [rewindTo] can go back to.
  Set<int> get keptSteps => Set<int>.unmodifiable(_kept);

  /// Whether [close] has run.
  bool get isClosed => _closed;

  /// Publishes [state], as a simulation does at the end of a step: it
  /// becomes [published] and every listener hears it. Does nothing once the
  /// handle is closed.
  void publish(PublishedState state) {
    if (_closed) return;
    _published = state;
    for (final listener in List<void Function(PublishedState state)>.of(
      _listeners,
    )) {
      listener(state);
    }
  }

  /// Registers [answer] as the question [name], as a plugin does in the
  /// simulation's `SimulationQueryRegistry`. Throws an [ArgumentError] when
  /// [name] is taken, as the registry does.
  void answer(String name, Object? Function(Object? arguments) answer) {
    if (_answers.containsKey(name)) {
      throw ArgumentError.value(name, 'name', 'is already answered');
    }
    _answers[name] = answer;
  }

  /// Lets [rewindTo] go back to [step] from now on, as a simulation that
  /// captured it does.
  void keep(int step) => _kept.add(step);

  @override
  Registration onPublished(void Function(PublishedState state) listener) {
    _listeners.add(listener);
    return Registration(() => _listeners.remove(listener));
  }

  @override
  void submit(Object? input, {int seat = 0}) {
    if (_closed) return;
    _submitted.add(SeatInput(seat: seat, input: input));
  }

  @override
  Future<Object?> ask(String name, {Object? arguments}) {
    if (_closed) return Future<Object?>.error(_disposed);
    final answer = _answers[name];
    if (answer == null) {
      final known = _answers.keys;
      return Future<Object?>.error(
        SimulationCapabilityException(
          'no question named "$name" is answered here '
          '(${known.isEmpty ? 'none are' : 'these are: ${known.join(', ')}'})',
        ),
      );
    }
    return Future<Object?>.sync(() => answer(arguments));
  }

  @override
  Future<R> query<R>(R Function(SimWorld world) question) {
    if (_closed) return Future<R>.error(_disposed);
    final world = this.world;
    if (world == null) {
      return Future<R>.error(
        const SimulationCapabilityException(
          'this scripted simulation was given no world to ask',
        ),
      );
    }
    return Future<R>.sync(() => question(world));
  }

  @override
  Future<void> rewindTo(int step) {
    if (_closed) return Future<void>.error(_disposed);
    if (!_kept.contains(step)) {
      final kept = _kept.toList()..sort();
      return Future<void>.error(
        SimulationCapabilityException(
          'no capture of step $step is kept '
          '(${kept.isEmpty ? 'none are' : 'kept: ${kept.join(', ')}'})',
        ),
      );
    }
    _rewinds.add(step);
    return Future<void>.value();
  }

  @override
  Future<void> close() async {
    _closed = true;
    _listeners.clear();
  }

  static const SimulationCapabilityException _disposed =
      SimulationCapabilityException(
        'the simulation was disposed, so there is no world to ask',
      );
}
