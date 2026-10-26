/// The simulation's inspector: `state.entities` and `state.entity` read the
/// entities and components of the run as it stands, through the layout the
/// host or the call gives.
///
///     flutter test test/entity_inspector_test.dart
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter3d_mcp/kit.dart' show ProjectRoot;
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart'
    show WorldPosition;
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_sim_mcp/flutter3d_sim_mcp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart';

/// A run whose save is an entity world under `world`: three entities, one
/// of them losing health every step.
final class _WorldRun extends HeadlessRun {
  int _steps = 0;

  @override
  void step(double dt) => _steps++;

  @override
  Snapshot save() => Snapshot(<String, Object?>{
    'world': <String, Object?>{
      'components': <String, Object?>{
        'health': <String, Object?>{'2': 100 - _steps, '10': 50},
        'name': <String, Object?>{'2': 'ghoul', '9': 'door', '10': 'bat'},
      },
    },
  });

  @override
  RunOutcome get outcome => RunOutcome.playing;

  @override
  WorldPosition get position => WorldPosition.origin;

  @override
  void aim(Vector3 out) => out.setValues(0, 0, -1);

  @override
  String get summary => 'three entities';
}

final class _WorldGame extends HeadlessGame {
  @override
  String get name => 'world';

  @override
  Map<String, GameAction> get buttons => const <String, GameAction>{};

  @override
  EntityRegistry registry() => EntityRegistry(const <EntityKind>[]);

  @override
  HeadlessRun start(HeadlessStart start) => _WorldRun();
}

const Map<String, Object?> _level = <String, Object?>{
  'version': 1,
  'name': 'a floor',
  'materials': <String, Object?>{},
  'brushes': <Map<String, Object?>>[],
  'lights': <Map<String, Object?>>[],
  'entities': <Map<String, Object?>>[],
};

Map<String, Object?> _json(String says) =>
    (jsonDecode(says) as Map).cast<String, Object?>();

void main() {
  late Directory project;

  setUp(() {
    project = Directory.systemTemp.createTempSync('sim_inspector');
    File('${project.path}/level.json').writeAsStringSync(jsonEncode(_level));
  });

  tearDown(() => project.deleteSync(recursive: true));

  SimSession open({EntityLayout? entities}) {
    final session = SimSession(
      game: _WorldGame(),
      entities: entities,
      root: ProjectRoot(project.path),
    );
    expect(session.open('level.json').did, isTrue);
    return session;
  }

  test('lists every entity with its components, numbers in order', () {
    final session = open(entities: EntityLayout.ecs(<String>['world']));
    final answer = session.listEntities();
    expect(answer.did, isTrue);
    expect(_json(answer.says), <String, Object?>{
      'step': 0,
      'total': 3,
      'offset': 0,
      'entities': <Object?>[
        <String, Object?>{
          'entity': '2',
          'components': <Object?>['health', 'name'],
        },
        <String, Object?>{
          'entity': '9',
          'components': <Object?>['name'],
        },
        <String, Object?>{
          'entity': '10',
          'components': <Object?>['health', 'name'],
        },
      ],
    });
    final healthy = _json(
      session.listEntities(component: 'health', offset: 1, limit: 5).says,
    );
    expect(healthy['total'], 2);
    expect((healthy['entities']! as List).single, containsPair('entity', '10'));
  });

  test('reads one entity as the run stands now', () {
    final session = open(entities: EntityLayout.ecs(<String>['world']));
    session.step(steps: 3);
    expect(_json(session.readEntity('2').says), <String, Object?>{
      'step': 3,
      'entity': '2',
      'components': <String, Object?>{'health': 97, 'name': 'ghoul'},
    });
    expect(
      _json(session.readEntity('2', component: 'name').says)['components'],
      <String, Object?>{'name': 'ghoul'},
    );
    final missing = session.readEntity('7');
    expect(missing.did, isFalse);
    expect(missing.says, contains('2, 9, 10'));
    final noComponent = session.readEntity('9', component: 'health');
    expect(noComponent.did, isFalse);
    expect(noComponent.says, contains('has name'));
  });

  test('without a layout from the host it asks for one, and the tool takes '
      'it from the call', () async {
    final session = open();
    expect(session.listEntities().did, isFalse);
    expect(session.listEntities().says, contains('entities'));

    final tools = <String, SimTool>{
      for (final tool in simToolsFor(_WorldGame())) tool.spec.name: tool,
    };
    expect(simToolNames['state.entities']!.name, 'state.entities');
    expect(simToolNames['state.entity']!.name, 'state.entity');
    final answer = await tools['state.entity']!.runOn(
      session,
      <String, Object?>{
        'entity': '10',
        'entities': <String, Object?>{
          'ecs': <Object?>['world'],
        },
      },
    );
    expect(answer.did, isTrue);
    expect(_json(answer.says)['components'], <String, Object?>{
      'health': 50,
      'name': 'bat',
    });
  });

  test('refused before a level is open', () {
    final session = SimSession(
      game: _WorldGame(),
      entities: EntityLayout.ecs(<String>['world']),
      root: ProjectRoot(project.path),
    );
    expect(session.listEntities().did, isFalse);
    expect(session.readEntity('2').says, contains('no level open'));
  });
}
