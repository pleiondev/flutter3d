/// Pixel regression tests for a game, on a machine with no GPU.
///
///     import 'package:flutter3d_testing/flutter3d_testing.dart';
///
///     test('the crypt still looks like the crypt', () async {
///       final frame = await renderFrame(width: 320, height: 180, build: (
///         device,
///       ) {
///         final scene = Scene();
///         // ... put the level in it
///         return (scene: scene, camera: camera);
///       });
///       await expectMatchesGolden(frame, 'test/goldens/crypt.png');
///     });
///
/// **The thing this package exists to hand over.** The software rasteriser has
/// always been in this repository, and the engine's own thirty reference images
/// are drawn with it — but it was internal machinery. A game built on flutter3d
/// could not use it without writing the same forty lines of device, renderer,
/// read-back and comparison that every frame test here had written before
/// `cpuTestDevice` took the first fifteen of them away.
///
/// What it buys is a test that fails when the picture changes, on a continuous
/// integration runner with no display and no graphics driver. Every other engine
/// on this platform needs a real device for that, which means either a machine
/// nobody wants to pay for or a check nobody runs.
///
/// ## On another device
///
/// `renderFrame`, `testReplay` and `expectReplayMatches` take `device:`, the
/// `BackendOpener` of any backend — a GPU one, or one written outside this
/// repository — and draw the same frame there; `drawOnce` is the layer under
/// them for a test that holds its own device and renderer.
///
/// ## What it does not do
///
/// It does not compare one backend against another. The two golden sets in this
/// repository are deliberately separate — the same scene differs by a fraction
/// of a percent between a rasteriser and a driver, and one shared set would need
/// a tolerance, which is a threshold that stops watching. A game's reference
/// images made here are the software backend's, and they say what the software
/// backend draws.
///
/// That is still the right thing to regress against: a change that alters the
/// picture alters it on both.
///
/// ## The edges' fakes
///
/// The simulation is tested for real, on a tape; what it talks to outside
/// itself is not, and for each of those seams this package ships a fake
/// that keeps the seam's contract: [ScriptedSimulation] for a view's
/// `SimulationHandle`, [RecordingTelemetrySink] for a `TelemetrySink`,
/// [ScriptedDataSource] for an `EduDataSource`, [RecordingRunTransport]
/// for `RunService`'s transport, [MemoryAssetSource] for an `AssetSource`
/// and [FakeHubServer] for the model hub. Each is an `extends` of the seam,
/// which is the one way a seam outside its package can be stood in for.
///
/// ## A plugin's host
///
/// [PluginTestHost] installs a plugin over a [TestLoop], a [TestEvents], a
/// [TestComponents] and a [TestSnapshots] that write down what it
/// registers, beside a
/// renderer's registries or any other a test hands it. The plugin API's
/// registries are the engine's to implement, and their calls grow by
/// optional named parameters in a minor, which breaks a class outside the
/// engine that extends one; these are kept compiling by the engine.
library;

export 'package:flutter3d_plugin_api/testing.dart'
    show
        PluginTestHost,
        TestComponents,
        TestEvents,
        TestLoop,
        TestPhase,
        TestSnapshots,
        TestSubscription,
        TestSystem,
        TestSystemSet;

export 'src/draw.dart';
export 'src/fakes/fake_hub_server.dart';
export 'src/fakes/memory_asset_source.dart';
export 'src/fakes/recording_run_transport.dart';
export 'src/fakes/recording_telemetry_sink.dart';
export 'src/fakes/scripted_data_source.dart';
export 'src/fakes/scripted_simulation.dart';
export 'src/flip.dart';
export 'src/golden.dart';
export 'src/quality_table_builder.dart';
export 'src/render_frame.dart';
export 'src/replay_golden.dart';
export 'src/replay_pacing.dart';
export 'src/test_replay.dart';
