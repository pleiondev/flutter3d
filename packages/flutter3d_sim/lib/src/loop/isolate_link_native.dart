// Not a fixed step: `repeatableStepExempt` in
// tool/structure/repository.dart says why for this file.
// ignore_for_file: flutter3d_lints/step_reads_no_clock

import 'dart:async';
import 'dart:isolate';

import 'package:flutter3d_plugin_api/flutter3d_plugin_api.dart';

import '../input/xr_input.dart' show XrActionSource;
import 'isolate_link.dart';
import 'isolate_simulation.dart';
import 'simulation_handle.dart';

/// Where there are isolates: everywhere but a browser.
const bool isolatesRun = true;

/// Spawns the isolate, builds the simulation there with [factory] and
/// answers the view's end once it has said it is ready.
///
/// Completes with a [StateError] naming what [factory] threw, or that the
/// isolate ended before it was ready.
Future<IsolateLink> openIsolateLink(
  SimulationFactory factory,
  Object? arguments, {
  required bool ownsClock,
  String? debugName,
}) async {
  final inbox = ReceivePort();
  final errors = ReceivePort();
  final exits = ReceivePort();
  final ready = Completer<_Ready>();
  final link = _NativeLink(<ReceivePort>[inbox, errors, exits]);

  inbox.listen((Object? message) {
    if (message is! List<Object?>) return;
    if (!ready.isCompleted) {
      switch (message) {
        case [
          LinkWords.ready,
          final SendPort port,
          final Map<Object?, Object?> version,
          final Object? state,
        ]:
          try {
            ready.complete(
              _Ready(
                port,
                LinkGreeting(
                  SimulationVersion.fromJson(version.cast<String, Object?>()),
                  PublishedState.fromWire(state),
                ),
              ),
            );
          } on Object catch (error, stack) {
            ready.completeError(error, stack);
          }
      }
      return;
    }
    link._hear(message);
  });
  errors.listen((Object? error) {
    final why = switch (error) {
      [final Object? message, ...] => '$message',
      _ => '$error',
    };
    if (!ready.isCompleted) {
      ready.completeError(
        StateError('the simulation was not built: $why'),
        StackTrace.current,
      );
    } else {
      link._hear(<Object?>[LinkWords.exited, why]);
    }
  });
  exits.listen((_) {
    if (!ready.isCompleted) {
      ready.completeError(
        StateError('the simulation\'s isolate ended before it was ready'),
        StackTrace.current,
      );
    } else {
      link._hear(<Object?>[LinkWords.exited, 'its isolate ended']);
    }
    link._ended();
  });

  final Isolate isolate;
  try {
    isolate = await Isolate.spawn<_Start>(
      _work,
      _Start(inbox.sendPort, factory, arguments, ownsClock: ownsClock),
      debugName: debugName,
      onError: errors.sendPort,
      onExit: exits.sendPort,
    );
  } on Object {
    link._closePorts();
    rethrow;
  }
  try {
    final _Ready(:port, :greeting) = await ready.future;
    return link
      .._isolate = isolate
      .._port = port
      ..first = greeting;
  } on Object {
    isolate.kill(priority: Isolate.immediate);
    link._closePorts();
    rethrow;
  }
}

final class _NativeLink extends IsolateLink {
  _NativeLink(this._ports);

  final List<ReceivePort> _ports;
  late final Isolate _isolate;
  late final SendPort _port;
  final Completer<void> _exited = Completer<void>();
  final List<List<Object?>> _early = <List<Object?>>[];
  void Function(List<Object?> message)? _onMessage;

  @override
  late final LinkGreeting first;

  @override
  void listen(void Function(List<Object?> message) onMessage) {
    _onMessage = onMessage;
    final early = List<List<Object?>>.of(_early);
    _early.clear();
    early.forEach(onMessage);
  }

  void _hear(List<Object?> message) {
    final onMessage = _onMessage;
    if (onMessage == null) {
      _early.add(message);
    } else {
      onMessage(message);
    }
  }

  @override
  void send(List<Object?> message) {
    if (_exited.isCompleted) return;
    _port.send(message);
  }

  @override
  Future<void> close() async {
    if (!_exited.isCompleted) {
      _port.send(const <Object?>[LinkWords.close]);
      // A loop stuck in a long step is not waited on for ever: the isolate
      // is killed when it has not ended within the wait.
      await _exited.future.timeout(
        const Duration(seconds: 2),
        onTimeout: () => _isolate.kill(priority: Isolate.immediate),
      );
    }
    _closePorts();
  }

  void _ended() {
    if (!_exited.isCompleted) _exited.complete();
    _closePorts();
  }

  void _closePorts() {
    for (final port in _ports) {
      port.close();
    }
  }
}

/// What the spawned isolate is handed: where to answer, how to build the
/// simulation and from what, and whether it keeps its own clock.
final class _Start {
  const _Start(
    this.reply,
    this.factory,
    this.arguments, {
    required this.ownsClock,
  });

  final SendPort reply;
  final SimulationFactory factory;
  final Object? arguments;
  final bool ownsClock;
}

/// The simulation's ready message: the [port] to talk to it on, and what it
/// said first.
final class _Ready {
  const _Ready(this.port, this.greeting);

  final SendPort port;
  final LinkGreeting greeting;
}

/// The simulation's side: builds it, then answers the view's messages until
/// it is told to close.
void _work(_Start start) {
  final _Start(:reply, :factory, :arguments, :ownsClock) = start;
  final setup = factory(arguments);
  final loop = setup.loop;
  final handle = setup.local();
  final inbox = ReceivePort();
  // A headset's controls, written into the loop's input as the view's own
  // loop writes them, where the setup binds any.
  final xr = setup.xrActions.isEmpty
      ? null
      : XrActionSource(input: loop.input, bindings: setup.xrActions);

  final publishing = handle.onPublished(
    (PublishedState state) =>
        reply.send(<Object?>[LinkWords.published, state.toWire()]),
  );

  // The step rate's own period, measured against a stopwatch rather than
  // trusted: a timer that fires late hands the loop the time it really took,
  // and the loop runs as many steps as that owes.
  final Timer? clock;
  if (ownsClock) {
    final watch = Stopwatch()..start();
    var last = 0;
    clock = Timer.periodic(
      Duration(microseconds: (loop.stepSeconds * 1e6).round()),
      (_) {
        final now = watch.elapsedMicroseconds;
        loop.frame((now - last) / 1e6);
        last = now;
      },
    );
  } else {
    clock = null;
  }

  void answer(int id, Future<Object?> asked) {
    asked.then(
      (Object? value) {
        try {
          reply.send(<Object?>[LinkWords.answer, id, value]);
        } on Object catch (error) {
          final why =
              'its answer does not cross an isolate ($error); answer plain '
              'values';
          reply.send(<Object?>[LinkWords.failed, id, why]);
        }
      },
      onError: (Object error) => reply.send(switch (error) {
        SimulationCapabilityException(:final message) => <Object?>[
          LinkWords.refused,
          id,
          message,
        ],
        _ => <Object?>[LinkWords.failed, id, '$error'],
      }),
    );
  }

  inbox.listen((Object? message) {
    switch (message) {
      case [LinkWords.submit, final int seat, final Object? input]:
        handle.submit(input, seat: seat);
      case [LinkWords.external, final Object? reading]:
        loop.input.feedExternal(ExternalStateInput.fromJson(reading));
      case [LinkWords.controls, final Map<Object?, Object?> readings]:
        xr?.apply(decodeXrControls(readings));
      case [LinkWords.controls, null]:
        xr?.letGo();
      case [LinkWords.advance, final num seconds]:
        loop.frame(seconds.toDouble());
      case [
        LinkWords.ask,
        final int id,
        final String name,
        final Object? arguments,
      ]:
        answer(id, handle.ask(name, arguments: arguments));
      case [LinkWords.rewind, final int id, final int step]:
        answer(id, handle.rewindTo(step).then((_) => null));
      case [LinkWords.close]:
        clock?.cancel();
        publishing.cancel();
        unawaited(handle.close());
        inbox.close();
        Isolate.exit();
    }
  });

  reply.send(<Object?>[
    LinkWords.ready,
    inbox.sendPort,
    loop.simulationVersion.toJson(),
    handle.published.toWire(),
  ]);
}
