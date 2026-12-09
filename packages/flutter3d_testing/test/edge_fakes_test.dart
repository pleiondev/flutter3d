/// The edges' fakes keep their seams' contracts.
///
/// A fake that answers what no real implementation would answer is a test
/// that passes against a world that does not exist. So where the seam has a
/// real implementation a test can run without a network — `LocalSimulation`,
/// `HttpTelemetrySink` over a handed-in post — the same expectations run
/// against both, and where it has none the fake is held to what the seam's
/// documentation promises and to the client the engine runs over it.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_hub/flutter3d_hub.dart';
import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';
import 'package:flutter3d_sim/flutter3d_sim.dart';
import 'package:flutter3d_testing/flutter3d_testing.dart';
import 'package:flutter_test/flutter_test.dart';

/// A handle under test, and how to make its simulation publish one state.
typedef _Driven = ({SimulationHandle handle, void Function() publishOne});

/// What every [SimulationHandle] promises, whoever made it.
void _handleContract(String name, _Driven Function() make) {
  group('$name keeps the handle contract:', () {
    test('a listener hears each state until it cancels', () {
      // Mutation: deliver to listeners removed by `cancel` — the second
      // state reaches a listener that let go.
      final (:handle, :publishOne) = make();
      final heard = <int>[];
      final registration = handle.onPublished(
        (PublishedState state) => heard.add(state.step),
      );
      publishOne();
      registration.cancel();
      publishOne();
      expect(heard, hasLength(1));
      expect(handle.published.step, greaterThan(heard.single));
    });

    test('nothing is delivered after close', () async {
      // Mutation: let `ScriptedSimulation.publish` deliver once closed (drop
      // its check and the listener clear in `close`) — a closed handle keeps
      // calling a view that is gone.
      final (:handle, :publishOne) = make();
      final heard = <PublishedState>[];
      handle.onPublished(heard.add);
      await handle.close();
      publishOne();
      expect(heard, isEmpty);
    });

    test('an unknown question is a capability refusal', () {
      final (:handle, publishOne: _) = make();
      expect(
        handle.ask('test.nobody-registered-this'),
        throwsA(
          isA<SimulationCapabilityException>().having(
            (SimulationCapabilityException e) => e.message,
            'message',
            contains('test.nobody-registered-this'),
          ),
        ),
      );
    });

    test('a rewind to a step not kept is a capability refusal', () {
      final (:handle, publishOne: _) = make();
      expect(
        handle.rewindTo(12345),
        throwsA(isA<SimulationCapabilityException>()),
      );
    });

    test('a closed handle answers no question', () async {
      final (:handle, publishOne: _) = make();
      await handle.close();
      expect(
        handle.query<int>((SimWorld world) => 1),
        throwsA(isA<SimulationCapabilityException>()),
      );
    });
  });
}

Map<String, Object?> _level() => Level(name: 'yard').toJson();

Demo _run() => Demo(
  level: 'yard.json',
  levelHash: contentDigestHex(_level()),
  start: const Snapshot(<String, Object?>{'x': 0}),
  tape: InputTape(seed: 3, frames: <InputFrame>[const InputFrame()]),
  buildStamp: 'test',
  checkpoints: DigestTrace(every: 1)..observe(1, 0),
  recordedBy: 'somebody',
);

TelemetryConsent _granted() =>
    TelemetryConsent.granted(policy: 'v1', at: DateTime.utc(2026, 10, 1));

/// What every [TelemetrySink] promises: it answers rather than throws, a run
/// taken comes back with a receipt, and a run refused with a sentence.
void _sinkContract(
  String name, {
  required TelemetrySink Function() taking,
  required TelemetrySink Function() refusing,
}) {
  group('$name keeps the sink contract:', () {
    test('a run taken comes back with a receipt', () async {
      final sent = await taking().deliver(_upload());
      expect(sent.did, isTrue);
      expect(sent.receipt, isNotNull);
      expect(sent.receipt!.eraseKey, isNotEmpty);
    });

    test('a refusal is an answer with a reason and no receipt', () async {
      final sent = await refusing().deliver(_upload());
      expect(sent.did, isFalse);
      expect(sent.says, isNotEmpty);
      expect(sent.receipt, isNull);
    });
  });
}

TelemetryUpload _upload() => TelemetryUpload.prepare(
  game: 'walk',
  demo: _run(),
  consent: _granted(),
  policy: 'v1',
).upload!;

void main() {
  _handleContract('LocalSimulation', () {
    final loop = EngineLoop(input: InputState());
    return (
      handle: LocalSimulation(loop, applyInput: (_) {}),
      publishOne: () => loop.runSteps(1),
    );
  });

  _handleContract('ScriptedSimulation', () {
    final handle = ScriptedSimulation();
    var step = 0;
    return (
      handle: handle,
      publishOne: () =>
          handle.publish(PublishedState(step: ++step, seconds: step / 60)),
    );
  });

  group('ScriptedSimulation', () {
    test('keeps what it was handed, and drops it once closed', () async {
      // Mutation: record a submission after close — a test would see input
      // the real handle drops.
      final sim = ScriptedSimulation()
        ..submit('jump')
        ..submit('fire', seat: 1);
      await sim.close();
      sim.submit('late');
      expect(
        sim.submitted.map((SeatInput s) => (s.seat, s.input)),
        <(int, Object?)>[(0, 'jump'), (1, 'fire')],
      );
    });

    test('answers what was registered, and rewinds to what it keeps', () async {
      final sim = ScriptedSimulation(
        answers: <String, SimulationAnswer>{
          'game.double': (SimulationQuestion q) => (q.arguments! as int) * 2,
        },
        keptSteps: <int>[30],
      );
      expect(await sim.ask('game.double', arguments: 21), 42);
      await sim.rewindTo(30);
      expect(sim.rewinds, <int>[30]);
      expect(
        () => sim.answer('game.double', (SimulationQuestion q) => 0),
        throwsArgumentError,
      );
    });

    test('asks and queries the world it was given', () async {
      // Mutation: hand `ask` an empty world in place of `world` — an answer
      // the plugin registers reads nothing.
      final world = EcsWorld()..spawn();
      final sim = ScriptedSimulation(
        world: world,
        answers: <String, SimulationAnswer>{
          'game.count': (SimulationQuestion q) => q.world.length,
        },
      );
      expect(await sim.query<int>((SimWorld w) => w.length), 1);
      expect(await sim.ask('game.count'), 1);
      expect(
        await ScriptedSimulation().query<int>((SimWorld w) => w.length),
        0,
      );
    });
  });

  _sinkContract(
    'HttpTelemetrySink',
    taking: () => HttpTelemetrySink(
      endpoint: Uri.parse('https://telemetry.example/api/telemetry/runs'),
      post: (Uri url, String json) async =>
          JsonAnswer(status: 201, body: '{"run":1,"eraseKey":"k","says":"ok"}'),
    ),
    refusing: () => HttpTelemetrySink(
      endpoint: Uri.parse('https://telemetry.example/api/telemetry/runs'),
      post: (Uri url, String json) async =>
          JsonAnswer(status: 422, body: '{"says":"no such game"}'),
    ),
  );

  _sinkContract(
    'RecordingTelemetrySink',
    taking: RecordingTelemetrySink.new,
    refusing: () => RecordingTelemetrySink(refusal: 'the server is down'),
  );

  group('RecordingTelemetrySink', () {
    test('sees no run the player did not agree to', () async {
      // Mutation: make `TelemetryUploader.send` skip the consent check —
      // the sink records an upload nobody agreed to.
      final sink = RecordingTelemetrySink();
      var consent = const TelemetryConsent.notAsked();
      final uploader = TelemetryUploader(
        game: 'walk',
        policy: 'v1',
        consent: () => consent,
        sink: sink,
      );
      expect((await uploader.send(_run())).did, isFalse);
      expect(sink.delivered, isEmpty);
      consent = _granted();
      final sent = await uploader.send(_run());
      expect(sent.did, isTrue);
      expect(sink.delivered.single.demo.recordedBy, isNull);
      expect(sent.receipt!.run, 1);
    });

    test('keeps a refused upload apart from a taken one', () async {
      final sink = RecordingTelemetrySink(refusal: 'down');
      await sink.deliver(_upload());
      sink.refusal = null;
      await sink.deliver(_upload());
      expect(sink.refused, hasLength(1));
      expect(sink.delivered, hasLength(1));
    });
  });

  group('ScriptedDataSource', () {
    test('holds its last reading between scripted steps', () {
      // Mutation: answer `before` for a step between two scripted ones — a
      // sensor would read as switched off between its messages.
      final source = ScriptedDataSource(
        readings: <int, Object?>{
          10: <String, Object?>{'rpm': 600},
          50: <String, Object?>{'rpm': 1200},
        },
        before: <String, Object?>{'rpm': 0},
      );
      final sources = DataSourceRegistry(<String, EduDataSource>{
        'spindle': source,
      });
      final step = EntityDef(
        type: 'edu_step',
        properties: const <String, Object?>{
          'bindings': <Object?>[
            <String, Object?>{
              'source': 'spindle',
              'path': 'rpm',
              'target': 'lathe.speed',
            },
          ],
        },
      );
      expect(resolveBindings(step, 5, sources), <String, Object?>{
        'lathe.speed': 0,
      });
      expect(resolveBindings(step, 30, sources)['lathe.speed'], 600);
      expect(resolveBindings(step, 50, sources)['lathe.speed'], 1200);
      expect(source.sampled, <int>[5, 30, 50]);
    });

    test('answers the same step the same way, in any order', () {
      final source = ScriptedDataSource(readings: <int, Object?>{0: 1, 4: 2});
      final forward = <Object?>[for (var s = 0; s < 8; s++) source.sample(s)];
      final backward = <Object?>[for (var s = 7; s >= 0; s--) source.sample(s)]
          .reversed
          .toList();
      expect(backward, forward);
    });
  });

  group('RecordingRunTransport', () {
    final base = Uri.parse('https://runs.example/');
    final bundle = ShareBundle(game: 'walk', level: _level(), run: _run());

    test(
      'carries a queued reply to RunService and keeps the request',
      () async {
        final wire = RecordingRunTransport()
          ..reply(201, <String, Object?>{
            'code': 'K3',
            'address': 'ab',
            'status': 'published',
          });
        final answer = await RunService(
          base: base,
          transport: wire.call,
        ).share(bundle);
        expect(answer, isA<ServiceDone<SharedBundle>>());
        expect((answer as ServiceDone<SharedBundle>).value.code, 'K3');
        expect(wire.requests.single.method, 'POST');
        expect(wire.requests.single.uri, base.resolve('v1/shares'));
        expect(wire.bodies.single, containsPair('game', 'walk'));
        expect(wire.pending, 0);
      },
    );

    test('a reply never queued is a refusal naming the route', () async {
      // Mutation: answer 200 with `{}` when nothing is queued — a forgotten
      // reply would pass as a share filed under nothing.
      final answer = await RunService(
        base: base,
        transport: RecordingRunTransport().call,
      ).open('K3');
      expect(
        answer,
        isA<ServiceRefused<ShareBundle>>().having(
          (ServiceRefused<ShareBundle> r) => r.reason,
          'reason',
          contains('/v1/shares/K3'),
        ),
      );
    });

    test('a reply that is not JSON is a refusal saying so', () async {
      final wire = RecordingRunTransport()
        ..replyRaw(const RunResponse(502, '<html>bad gateway</html>'));
      final answer = await RunService(
        base: base,
        transport: wire.call,
      ).open('K3');
      expect(
        answer,
        isA<ServiceRefused<ShareBundle>>().having(
          (ServiceRefused<ShareBundle> r) => r.reason,
          'reason',
          contains('not JSON'),
        ),
      );
    });

    test(
      'an unreachable server is a refusal, and the request is kept',
      () async {
        final wire = RecordingRunTransport()
          ..unreachable = const FormatException('connection refused');
        final answer = await RunService(
          base: base,
          transport: wire.call,
        ).report('K3', 'spam');
        expect(
          answer,
          isA<ServiceRefused<String>>().having(
            (ServiceRefused<String> r) => r.reason,
            'reason',
            contains('could not reach'),
          ),
        );
        expect(wire.requests, hasLength(1));
      },
    );
  });

  group('MemoryAssetSource', () {
    final model = Uint8List.fromList(utf8.encode('{"asset":{}}'));
    final bin = Uint8List.fromList(<int>[1, 2, 3]);

    test('reads its file the way a loader reads one', () async {
      final source = MemoryAssetSource('crate.gltf', model);
      final progress = <AssetProgress>[];
      final read = AssetRead(onProgress: progress.add);
      expect(await read.readFrom(source), model);
      expect(source.reads.single, same(read));
      expect(progress.last.fraction, 1.0);

      // Mutation: drop `throwIfCanceled` from `read` — a source handed a
      // read already called off still answers.
      final cancel = AssetCancel()..cancel();
      expect(
        source.read(AssetRead(cancel: cancel)),
        throwsA(isA<ResourceLoadCanceledException>()),
      );
    });

    test(
      'resolves a file beside it, a data URI, and refuses the rest',
      () async {
        final source = MemoryAssetSource(
          'crate.gltf',
          model,
          files: <String, Uint8List>{'crate.bin': bin},
        );
        final resolve = source.resolveUri;
        expect(await resolve(const AssetRequest('crate.bin')), bin);
        expect(
          await resolve(
            const AssetRequest('data:application/octet-stream;base64,AQID'),
          ),
          bin,
        );
        // Mutation: drop `safeRelativeAssetPath` — a model reaches outside
        // its directory, which every real source refuses.
        expect(
          resolve(const AssetRequest('../secret.bin')),
          throwsArgumentError,
        );
        expect(resolve(const AssetRequest('missing.bin')), throwsStateError);
      },
    );

    test('puts its version in its key, as the cache needs', () {
      // Mutation: leave the version out of `key` — two versions of one
      // model share a cache entry.
      expect(
        MemoryAssetSource('a.glb', model, version: 3).key,
        isNot(MemoryAssetSource('a.glb', model, version: 4).key),
      );
    });
  });

  group('FakeHubServer', () {
    const uuid = '0f8b5c2e-7a41-4d3b-9c6e-2a1f8e4d7b90';
    const hash =
        'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
    final reference = HubReference(uuid: uuid, version: 3);
    final chair = HubModel(
      protocol: HubProtocol.version,
      reference: reference,
      sha256: hash,
      bytes: 4096,
      format: 'glb',
      url: Uri.parse('https://models.example/files/$hash'),
      license: 'CC-BY-4.0',
    );

    test('greets and resolves through the client the engine runs', () async {
      final hub = FakeHubServer(models: <HubModel>[chair]);
      expect((await HubProtocol.greet(hub)).server, 'fake-hub');
      final model = await HubProtocol.resolve(
        hub,
        HubReference(uuid: uuid, version: 3, sha256: hash),
      );
      expect(model.sha256, hash);
      expect(hub.requests, hasLength(2));
    });

    test('refuses as the hub refuses', () async {
      // Mutation: answer a missing model with the first one held — the
      // client's own reference check is the only thing left to catch it.
      final hub = FakeHubServer(models: <HubModel>[chair]);
      Matcher refusedFor(HubRefusal reason) => throwsA(
        isA<HubRefusedException>().having(
          (HubRefusedException e) => e.reason,
          'reason',
          reason,
        ),
      );
      expect(
        HubProtocol.resolve(hub, HubReference(uuid: uuid, version: 4)),
        refusedFor(HubRefusal.notFound),
      );
      hub.withdraw(reference);
      expect(
        HubProtocol.resolve(hub, reference),
        refusedFor(HubRefusal.withdrawn),
      );
      hub.offline = true;
      expect(HubProtocol.greet(hub), refusedFor(HubRefusal.offline));
    });

    test('a server of another major is refused by the client', () {
      final hub = FakeHubServer(protocol: const HubProtocolVersion(2, 0));
      expect(HubProtocol.greet(hub), throwsA(isA<HubRefusedException>()));
    });
  });
}
