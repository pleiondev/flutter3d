import 'package:flutter3d_foundation/flutter3d_foundation.dart';

import 'registration.dart';

/// Something that happened, published on the engine's bus.
///
/// **Typed, and subscribed to by type.** A subscriber names the class it
/// wants and is handed instances of it and its subclasses, so the compiler
/// says what a handler receives and a search finds who listens.
///
/// **[name] is its identity in a digest**, not its runtime type: type names
/// are minified on the web, and a digest written on a phone must be checked
/// on a server. Two event classes may not share a name in one engine, which
/// `EventRegistry.declare` holds.
///
/// **[digestInto] is what makes it checkable.** A replay compares the events
/// of each step with the ones the run recorded, so an event writes the
/// fields that make it this event — the body that landed, how hard — and a
/// run that lands somewhere else differs to the event. An event that writes
/// nothing is still counted, by name and position.
///
/// `base`, so this can grow: an `extends` inherits a member added here, an
/// `implements` would stop compiling.
abstract base class BusEvent {
  /// For an event class, which supplies [name].
  const BusEvent();

  /// A stable name: `'runner.landed'`, `'time.lost'`.
  String get name;

  /// Writes the fields that identify this event. Plain values only: numbers,
  /// strings, booleans, null, and lists and maps of those.
  void digestInto(EventDigestSink sink) {}

  @override
  String toString() => name;
}

/// Where an event writes its identifying fields. Made by the engine.
abstract base class EventDigestSink {
  /// For the engine's sink, which extends this.
  const EventDigestSink();

  /// Writes [value] into the digest, after what was added before it. Plain
  /// values only: numbers, strings, booleans, null, and lists and maps of
  /// those.
  void add(Object? value);
}

/// The two ways an event reaches its subscribers.
///
/// An open value class rather than an enum (ARCHITECTURE.md §13.1).
final class BusChannel {
  const BusChannel._(this.name);

  /// Collected during a fixed step and handed to every step subscriber in a
  /// fixed order at the step's end, on the same turn. Part of the
  /// simulation: replayed, digested, run again on a rollback.
  static const BusChannel step = BusChannel._('step');

  /// Handed out once a frame, after the frame's steps: sound, particles,
  /// interface. A step's events reach the frame channel too, once — a step
  /// run again on a rollback is reconciled with what was already shown,
  /// not shown twice.
  static const BusChannel frame = BusChannel._('frame');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<BusChannel> values = <BusChannel>[step, frame];

  /// The value called [name], or null for a name this version does not
  /// know, which is what a file written by a later version can carry.
  static BusChannel? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The channel's name, `step` or `frame`, as a declaration and a tool list
  /// write it.
  final String name;

  @override
  String toString() => name;
}

/// One event as a subscriber receives it.
final class Delivered<T extends BusEvent> {
  /// One delivery of [event] on [channel], as the bus hands it to a
  /// subscriber. Made by the bus.
  const Delivered({
    required this.event,
    required this.channel,
    required this.step,
    required this.sequence,
    required this.resimulated,
  });

  /// The event that was published.
  final T event;

  /// The channel it arrived on: an event published on the step channel is
  /// delivered on [BusChannel.step] and again on [BusChannel.frame].
  final BusChannel channel;

  /// The step that published it. A frame-channel event published outside a
  /// step carries the number of steps run when it was published.
  final int step;

  /// Its place among the events of [step], from 0. With [step], the event's
  /// identity across a rollback: the same step run again publishes its
  /// events at the same sequence numbers if it does the same thing.
  final int sequence;

  /// Whether [step] was run again. On the step channel, the step's systems
  /// are being re-run; on the frame channel, this event was not shown the
  /// first time, or was different — it is a correction.
  final bool resimulated;

  @override
  String toString() =>
      '${event.name} at step $step #$sequence'
      '${resimulated ? ' (resimulated)' : ''}';
}

/// A subscriber to events of type [T], handed each delivery of one.
typedef EventHandler<T extends BusEvent> = void Function(Delivered<T> event);

/// How one event type is written down and read back: for a digest, a run
/// file's event trace, a network message, a tool that reads events without
/// playing.
///
/// **Versioned like a component's codec.** [decode] is handed the version the
/// data was written at. [encode] answers plain values only.
///
/// **A declared codec is what a digest folds in.** When an event's name was
/// declared with a codec, the bus digests `[name, version, encode(event)]`
/// rather than what [BusEvent.digestInto] writes, so the bytes a run file
/// carries and the bytes a digest is taken of are the same bytes.
///
/// `base`, so a member added later arrives with a default: extend this, or
/// use [EventCodec.of].
abstract base class EventCodec<T extends BusEvent> {
  /// For a codec class, which supplies [encode] and [decode], and [version]
  /// once its shape has changed.
  const EventCodec();

  /// A codec made of two functions.
  const factory EventCodec.of({
    required Object? Function(T event) encode,
    required T? Function(EventDecodeContext context) decode,
    int version,
  }) = _FunctionEventCodec<T>;

  /// The shape [encode] writes now.
  int get version => 1;

  /// [event] as plain values.
  Object? encode(T event);

  /// The event the context's `data` describes, written at its `version`;
  /// null when it cannot be read.
  T? decode(EventDecodeContext context);

  /// [event] encoded, when it is a [T]: for a registry that holds codecs of
  /// many types under one name each.
  Object? encodeAny(BusEvent event) => encode(event as T);
}

final class _FunctionEventCodec<T extends BusEvent> extends EventCodec<T> {
  const _FunctionEventCodec({
    required this._encode,
    required this._decode,
    this.version = 1,
  });

  @override
  final int version;

  final Object? Function(T event) _encode;
  final T? Function(EventDecodeContext context) _decode;

  @override
  Object? encode(T event) => _encode(event);

  @override
  T? decode(EventDecodeContext context) => _decode(context);
}

/// What [EventCodec.decode] is handed: an event's data and the version it
/// was written at.
///
/// **One object, so a minor can hand a codec more** — the step the event
/// was published at, the plugin that declared it — without breaking a codec
/// written against 1.0.
final class EventDecodeContext {
  /// What the bus hands [EventCodec.decode]: the event's [data] written at
  /// [version].
  const EventDecodeContext(this.data, {required this.version});

  /// The event as [EventCodec.encode] wrote it: plain values.
  final Object? data;

  /// The [EventCodec.version] it was written at.
  final int version;
}

/// What a [PluginFaulted] says failed: a render node, a loop system, a
/// listener, or a pass contributor.
///
/// An open value class rather than an enum (ARCHITECTURE.md §13.1): a later
/// minor may report another kind — a subscriber, an assimilation — and a
/// `switch` written against the values it knows would break on it.
final class PluginFaultKind {
  const PluginFaultKind._(this.name);

  /// A node placed in the renderer's frame (`RendererSteps.addNode`).
  static const PluginFaultKind node = PluginFaultKind._('node');

  /// A system added to the loop (`LoopRegistry.addSystem`).
  static const PluginFaultKind system = PluginFaultKind._('system');

  /// A listener on a registry that says events to plugins, such as the
  /// editor's `EditorEventRegistry`: it costs only its own hearing of the
  /// event it threw on, and is not left out.
  static const PluginFaultKind listener = PluginFaultKind._('listener');

  /// A contributor drawing inside the engine's own passes
  /// (`RendererSteps.addContributor`), named by its
  /// `PassContributor.contributorName`: left out of the frames after it, as
  /// a node is.
  static const PluginFaultKind contributor = PluginFaultKind._('contributor');

  /// Every value this version names, in declaration order. A later
  /// version appends; nothing is removed or renamed within a major.
  static const List<PluginFaultKind> values = <PluginFaultKind>[
    node,
    system,
    listener,
    contributor,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static PluginFaultKind? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The kind's name, `node`, `system`, `listener` or `contributor`.
  final String name;

  @override
  String toString() => name;
}

/// Something a plugin, or the application, added threw: published on the
/// frame channel, once for each failure.
///
/// **What a crash reporter, a debug overlay and a plugin manager listen
/// to.** The engine goes on without what failed rather than losing the
/// frame: a render node or a pass contributor that throws is left out of
/// the frames after it, a frame-phase system that throws is left out of the
/// frames after it ([quarantined] true). A step-phase system that throws fails the step,
/// and the error goes on to whoever ran it ([quarantined] false): the
/// simulation cannot go on without a system that decides it.
///
/// **On the frame channel, never the step channel.** A failure is a fact
/// about this run on this machine, and a replay must not differ by it.
final class PluginFaulted extends BusEvent {
  /// A failure of [subject], a [kind], added by [plugin], which threw
  /// [error].
  const PluginFaulted({
    required this.plugin,
    required this.subject,
    required this.kind,
    required this.error,
    this.stackTrace,
    this.quarantined = true,
  });

  /// The name it is published under.
  static const String eventName = 'plugin.faulted';

  /// The id of the plugin that added what failed, or null for the
  /// application's own.
  final String? plugin;

  /// The name of what failed: the node's, the system's or the
  /// contributor's, or for a listener the name of the event it was hearing.
  final String subject;

  /// Whether [subject] is a node, a system, a contributor or a listener's
  /// event.
  final PluginFaultKind kind;

  /// What it threw.
  final Object error;

  /// Where, when it is known.
  final StackTrace? stackTrace;

  /// Whether what failed is left out from now on while the rest goes on,
  /// rather than the failure stopping what ran it. Adding it again — the
  /// plugin switched off and on — lets it run again.
  final bool quarantined;

  @override
  String get name => eventName;

  @override
  String toString() =>
      '$eventName: ${kind.name} "$subject" of '
      '${plugin == null ? 'the application' : 'plugin "$plugin"'} threw '
      '$error';
}

/// A registry that reports what was added to it and failed: the renderer's
/// render steps, whose nodes are quarantined when they throw.
///
/// **How a failure outside the loop reaches the bus.** The engine's loop
/// listens to every registry it is handed that is one of these, and
/// publishes each [PluginFaulted] it hears on the frame channel, so a
/// subscriber hears a node's failure as it hears a system's.
///
/// `base`, so a member added later arrives with a default.
base mixin PluginFaultSource on PluginRegistry {
  /// Calls [listener] with every failure from now on, until the result is
  /// cancelled.
  Registration onFault(void Function(PluginFaulted fault) listener);
}

/// An event type, declared so tools can list what a game says.
final class EventDeclaration {
  /// One declared event type; made by [EventRegistry.declare], not by a
  /// plugin.
  const EventDeclaration({
    required this.name,
    required this.type,
    required this.channel,
    required this.declaredBy,
    this.description,
    this.codec,
  });

  /// The name the event is published under, its identity in a digest:
  /// `runner.landed`.
  final String name;

  /// The event's Dart class, for this process only: a runtime type is
  /// minified on the web, so nothing written down names it.
  final Type type;

  /// The channel the event is published on.
  final BusChannel channel;

  /// The plugin id that declared it, or `'app'`.
  final String declaredBy;

  /// What the event means, for a tool's list; null when the declaration gave
  /// none.
  final String? description;

  /// How it is written down; null for an event declared without one, which
  /// is digested through [BusEvent.digestInto] and cannot be read back.
  final EventCodec<BusEvent>? codec;
}

/// The event bus as plugins see it.
///
/// ## Order
///
/// Subscribers are called in registration order — the application's first,
/// then each plugin's in install order — and each event goes to every
/// matching subscriber before the next event is handed out. Nothing is
/// ordered by a hash map.
abstract base class EventRegistry extends PluginRegistry {
  /// For the engine's bus, which extends this; a plugin is handed one
  /// through its host.
  const EventRegistry();

  /// Says that events of type [T] are published under [name], so a tool can
  /// list them and two plugins cannot claim one name.
  ///
  /// [codec], when given, is how the event is written for a run file, the
  /// network, a tool and the view's `PublishedState`, and what its digest is
  /// taken of (see [EventCodec]).
  ///
  /// **A step-channel event has one.** The view reads a step's events
  /// encoded, and a replay digests what the codec writes, so an event
  /// published on the step channel without a declared codec is a bug: the
  /// engine's bus asserts it in a debug build, naming the event. Only a
  /// frame-channel event, which no replay sees, may go without.
  ///
  /// Throws a [NameTakenException] naming both claimants when [name] is
  /// taken.
  Registration declare<T extends BusEvent>(
    String name, {
    BusChannel channel = BusChannel.step,
    String? description,
    EventCodec<T>? codec,
  });

  /// The codec declared for events named [name]; null when the name was
  /// declared without one, or not declared (absent).
  EventCodec<BusEvent>? codecFor(String name) {
    for (final declaration in declared) {
      if (declaration.name == name) return declaration.codec;
    }
    return null;
  }

  /// Calls [handler] at the end of each step for every [T] the step
  /// published. Inside the step: a handler may change the world, and is run
  /// again on a rollback.
  Registration onStep<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  );

  /// Calls [handler] once a frame for every [T] published since the last,
  /// steps' events first in step order, then the frame's own.
  Registration onFrame<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  );

  /// Calls [handler] on the frame channel for every [T] that was shown for
  /// a step and not produced when the step was run again — a rollback took
  /// it back. A frame subscriber that started something for it (a sound, a
  /// burst of particles) may stop it here.
  ///
  /// A registry that never runs a step again retracts nothing; the default
  /// registers nothing to call.
  Registration onRetracted<T extends BusEvent>(
    String label,
    EventHandler<T> handler,
  ) => Registration(() {});

  /// Publishes [event]: onto the step channel while a step is running,
  /// onto the frame channel otherwise.
  void publish(BusEvent event);

  /// Every declared event type, in declaration order.
  List<EventDeclaration> get declared;

  @override
  EventRegistry forPlugin(PluginScope scope);
}
