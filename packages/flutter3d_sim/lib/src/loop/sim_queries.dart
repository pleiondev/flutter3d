/// The engine's [SimulationQueryRegistry]: the questions a view asks by name.
library;

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import 'simulation_handle.dart';

/// The questions a simulation answers by name, for `SimulationHandle.ask`.
///
/// Owned by `EngineLoop` (`loop.queries`) and handed to plugins as
/// `host.registry<SimulationQueryRegistry>()`. Answered by `LocalSimulation`
/// between two steps; a handle for a simulation in another isolate sends the
/// name and the arguments across and runs the same answer there, which is
/// why an answer is registered where the world is and never sent with the
/// question.
final class SimQueries extends SimulationQueryRegistry {
  /// An empty registry.
  SimQueries() : _scope = null, _answers = <_Answer>[];

  SimQueries._scoped(SimQueries of, PluginScope scope)
    : _scope = scope,
      _answers = of._answers;

  final PluginScope? _scope;
  final List<_Answer> _answers;

  @override
  Registration add(String name, SimulationAnswer answer) {
    if (_scope?.manifest.nameProblem(name, what: 'the question')
        case final problem?) {
      throw PluginException(problem);
    }
    if (answerFor(name) != null) {
      throw NameTakenException(
        name,
        what: 'the question',
        detail:
            'a name is unique in one engine, so prefix it with the plugin id',
      );
    }
    final entry = _Answer(name, answer);
    _answers.add(entry);
    final registration = Registration(() => _answers.remove(entry));
    _scope?.track(registration);
    return registration;
  }

  @override
  SimulationAnswer? answerFor(String name) {
    for (final entry in _answers) {
      if (entry.name == name) return entry.answer;
    }
    return null;
  }

  @override
  List<String> get names => <String>[for (final entry in _answers) entry.name];

  @override
  SimulationQueryRegistry forPlugin(PluginScope scope) =>
      SimQueries._scoped(this, scope);
}

/// A question's [name] and its [answer], as registered. Removed by identity,
/// so a registration takes away the entry it added and no other.
final class _Answer {
  _Answer(this.name, this.answer);

  final String name;
  final SimulationAnswer answer;
}
