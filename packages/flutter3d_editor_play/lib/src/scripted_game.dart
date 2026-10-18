import 'game_events.dart';
import 'play_state.dart';
import 'watched.dart';

/// A [PlayedGame] a test drives: no `flutter run`, no VM service, a game
/// that starts, prints, posts and stops when the test says so.
///
/// **For the panel, not the game.** What the editor shows of a run — its
/// state, its console, its events, the answer to a hot reload — is tested
/// against this; the run itself is `FlutterRun`'s and `AttachedRun`'s, and
/// their own tests drive a real process.
///
/// It keeps their contract: [start] goes through [PlayStarting] to
/// [PlayRunning], or to `PlayStopped(-1)` with a console line saying why
/// when it is told to refuse; a second [start] while one goes does nothing;
/// [hotSwap] and [hotRestart] answer null when nothing runs; [stop] is a
/// transition [start] may follow, ending at `PlayStopped(0)`, with a reason
/// when the game was only let go of; the console and the events are capped
/// as theirs are, oldest dropped, and events are numbered on across runs.
final class ScriptedPlayedGame with PlayedGame {
  /// A game named [title], that the editor owns ([ownsTheGame]) or only
  /// attached to, running as [appId] at [vmService] once started.
  ScriptedPlayedGame({
    this.title = 'scripted game',
    this.ownsTheGame = true,
    this.appId = 'scripted',
    this.vmService = 'ws://127.0.0.1:0/scripted=/ws',
  });

  @override
  final String title;

  @override
  final bool ownsTheGame;

  /// The `appId` [PlayRunning] carries.
  final String appId;

  /// The VM service [PlayRunning] carries.
  final String vmService;

  /// Why the next [start] fails, as `flutter run` failing to start says;
  /// null starts. Settable.
  String? refusal;

  /// What [hotSwap] answers while the game runs. Settable.
  String swapReply = 'Swapped in the new code';

  /// What [hotRestart] answers while the game runs. Settable.
  String restartReply = 'Restarted';

  /// How many lines [console] keeps, as the real runs keep.
  static const int consoleLimit = 2000;

  @override
  final Watched<PlayState> state = Watched<PlayState>(const PlayIdle());

  @override
  final Watched<List<String>> console = Watched<List<String>>(const <String>[]);

  @override
  final Watched<List<PostedEvent>> events = Watched<List<PostedEvent>>(
    const <PostedEvent>[],
  );

  int _lastEvent = 0;
  int _swaps = 0;
  int _restarts = 0;

  /// How many hot reloads reached a running game.
  int get swaps => _swaps;

  /// How many hot restarts reached a running game.
  int get restarts => _restarts;

  bool get _going => state.value is PlayStarting || state.value is PlayRunning;

  /// The game prints [line].
  void print(String line) =>
      console.value = appendLine(console.value, line, consoleLimit);

  /// The game posts an event of [kind] with [data], numbered after the last
  /// one this game posted.
  void post(String kind, {Map<String, Object?> data = const {}}) =>
      events.value = appendCapped(
        events.value,
        PostedEvent(
          sequence: ++_lastEvent,
          kind: kind,
          time: null,
          data: Map<String, Object?>.unmodifiable(data),
        ),
        GameEventLog.limit,
      );

  /// The game exits on its own with [exitCode], as a crash does.
  void exit(int exitCode) {
    if (_going) state.value = PlayStopped(exitCode);
  }

  @override
  Future<void> start() async {
    if (_going) return;
    state.value = const PlayStarting('Starting…');
    if (refusal case final String why) {
      print(why);
      state.value = const PlayStopped(-1);
      return;
    }
    state.value = PlayRunning(appId: appId, vmService: vmService);
  }

  @override
  Future<String?> hotSwap() async {
    if (state.value is! PlayRunning) return null;
    _swaps++;
    return swapReply;
  }

  @override
  Future<String?> hotRestart() async {
    if (state.value is! PlayRunning) return null;
    _restarts++;
    return restartReply;
  }

  @override
  Future<void> stop() async {
    if (!_going) return;
    state.value = ownsTheGame
        ? const PlayStopped(0)
        : const PlayStopped(0, reason: 'the editor let go of the game');
  }

  @override
  Future<void> close() async {
    await stop();
    await state.close();
    await console.close();
    await events.close();
  }
}
