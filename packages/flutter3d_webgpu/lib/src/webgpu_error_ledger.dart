/// What `WebGpuDevice` does with what the browser says about it.
///
/// **WebGPU answers late.** A pipeline, a texture, a submit and a shader module
/// are all handed back at once whether or not the browser accepted them, and
/// the verdict arrives as a promise: an error scope popped, a module's
/// compilation info, an `uncapturederror` event. Before 1.0 the device kept
/// every one of those promises in a list and every complaint in another, and
/// only `debugDrainErrors` — which production never calls — emptied either:
/// several futures a frame for the life of the tab, and every refusal unread.
///
/// The ledger keeps the two apart and empties both:
///
/// - a verdict in flight ([track]) leaves [inFlight] the moment it settles;
/// - a complaint that has settled ([complain], [complainOfShader]) is handed
///   over at the next frame by [takeFrame], as a [DeviceError] the device
///   reports on `GraphicsDevice.errors`, carrying a typed refusal: a
///   [ShaderCompileException] when the browser would not compile some WGSL,
///   since that is the cause the pipelines built from it then report, and a
///   [DeviceResourceException] for anything else it refused. A device that is
///   lost says so on `GraphicsDevice.lost`, and [takeFrame] then answers
///   nothing, because the loss is the news and the refusals are its echo.
///
/// **Reported, never thrown, since 1.0.0-rc.1.** `beginFrame` threw the
/// frame's refusals until then, a term of the contract this one backend had
/// made up; the contract says now that `beginFrame` throws none.
///
/// Pure Dart, so a VM test holds it: the device needs a browser with WebGPU
/// to open, and this does not.
library;

import 'dart:async';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show BackendId, ShaderCompileException, ShaderDiagnostic;
import 'package:flutter3d_hardware/flutter3d_hardware.dart'
    show
        DeviceError,
        DeviceErrorFilter,
        DeviceErrorKind,
        DeviceResourceException;

/// The verdicts one `WebGpuDevice` is waiting for, and the complaints it has
/// not yet handed over.
final class WebGpuErrorLedger {
  /// A ledger for a device that names itself [backend] in what it throws.
  WebGpuErrorLedger({required this.backend});

  /// Who refused, as the thrown exceptions say it.
  final String backend;

  /// How many complaints one frame keeps; the rest are counted.
  ///
  /// A frame whose every draw is refused would otherwise hold a sentence per
  /// draw, and nobody reads past the first few: they are one mistake.
  static const int maxHeld = 32;

  final Set<Future<void>> _inFlight = <Future<void>>{};
  final List<_Complaint> _held = <_Complaint>[];
  int _dropped = 0;

  /// How many verdicts have not settled yet.
  int get inFlight => _inFlight.length;

  /// How many complaints are waiting for [takeFrame], up to [maxHeld].
  int get held => _held.length;

  /// Waits for [verdict] without keeping it once it has settled.
  ///
  /// A verdict that rejects is itself a complaint: a promise the browser
  /// rejected is something it refused, and an uncaught rejection would
  /// otherwise surface in a zone nobody is watching.
  void track(Future<void> verdict) {
    late final Future<void> settled;
    settled = verdict
        .then<void>(
          (_) {},
          onError: (Object error) =>
              complain('a call it answered later', '$error'),
        )
        .whenComplete(() => _inFlight.remove(settled));
    _inFlight.add(settled);
  }

  /// Files what the browser said of [what]; [subject] is the handle the call
  /// made, where it made one, and becomes `DeviceError.subject` when the
  /// frame's error is this complaint alone.
  void complain(String what, String message, {Object? subject}) =>
      _hold(_Complaint(what, message, subject: subject));

  /// Files what the browser's compiler said of the WGSL of [shader]; [log]
  /// is where and what (`line 3, column 7: …`), and [diagnostic] the same as
  /// a tool reads it: the message, the line and column, and the source line.
  void complainOfShader(
    String shader,
    String log, {
    ShaderDiagnostic? diagnostic,
  }) => _hold(
    _Complaint(
      'the WGSL of "$shader"',
      log,
      shader: shader,
      diagnostic: diagnostic,
    ),
  );

  void _hold(_Complaint complaint) {
    if (_held.length < maxHeld) {
      _held.add(complaint);
    } else {
      _dropped++;
    }
  }

  /// Hands over everything that settled since the last frame, as one
  /// [DeviceError] carrying the typed refusal, and forgets it; null when
  /// nothing was said.
  ///
  /// Called by `beginFrame`, which reports what it answers on
  /// `GraphicsDevice.errors` — **and never throws it**, since 1.0.0-rc.1:
  /// a refusal of the frame before thrown from the start of this one failed
  /// a frame for nothing it did. With [deviceLost] the complaints are
  /// dropped instead; the loss is reported on `GraphicsDevice.lost`.
  DeviceError? takeFrame({bool deviceLost = false}) {
    if (_held.isEmpty) return null;
    final taken = List<_Complaint>.of(_held);
    final dropped = _dropped;
    _held.clear();
    _dropped = 0;
    if (deviceLost) return null;

    final said = <String>[
      for (final complaint in taken) complaint.said,
      if (dropped > 0) 'and $dropped more',
    ].join('; ');
    final shaders = <String>{
      for (final complaint in taken)
        if (complaint.shader case final String shader) shader,
    };
    if (shaders.isNotEmpty) {
      return DeviceError(
        kind: DeviceErrorKind.shaderCompile,
        operation: shaders.join(', '),
        message: said,
        exception: ShaderCompileException(
          shader: shaders.join(', '),
          backend: backend,
          log: said,
          target: BackendId.webgpu,
          diagnostics: List<ShaderDiagnostic>.unmodifiable(<ShaderDiagnostic>[
            for (final complaint in taken) ?complaint.diagnostic,
          ]),
        ),
      );
    }
    final alone = taken.length == 1 && dropped == 0;
    final reason = alone ? taken.first.message : said;
    return DeviceError(
      kind: DeviceErrorKind.validation,
      operation: taken.first.what,
      message: reason,
      exception: DeviceResourceException(
        operation: taken.first.what,
        backend: backend,
        reason: reason,
      ),
      subject: alone ? taken.first.subject : null,
    );
  }

  /// Everything said since the last drain, or null when nothing was, after
  /// waiting for every verdict in flight — what `debugDrainErrors` answers.
  Future<String?> debugDrain([String where = '']) async {
    await Future.wait(List<Future<void>>.of(_inFlight));
    if (_held.isEmpty) return null;
    final said = <String>[
      for (final complaint in _held) complaint.said,
      if (_dropped > 0) 'and $_dropped more',
    ].join('; ');
    _held.clear();
    _dropped = 0;
    return where.isEmpty ? said : '$where: $said';
  }
}

/// One thing the browser said: of [what], [message]; [shader] when it was
/// the compiler, about that stage.
final class _Complaint {
  const _Complaint(
    this.what,
    this.message, {
    this.shader,
    this.diagnostic,
    this.subject,
  });

  final String what;
  final String message;
  final String? shader;
  final ShaderDiagnostic? diagnostic;
  final Object? subject;

  String get said => '$what: $message';
}

/// The error scopes an application pushed on one `WebGpuDevice`, beside the
/// browser's own — since 1.0.0-rc.3.
///
/// **Two kinds of call, one answer.** A call the device does not guard (a
/// draw, a write) is caught by the browser's own scope, which the device
/// pushes and pops with this; [pop] waits for that verdict. A call the
/// device guards pushes a validation scope of its own inside the
/// application's, and the browser hands the verdict to the innermost scope,
/// the guard's: so a guarded call asks [catching] for the application's
/// scope that was open when it was made, and files its verdict there rather
/// than in the ledger. [pop] waits for those too, so a scope answers for
/// every call made inside it, guarded or not.
///
/// Pure Dart, as the ledger is: the browser's half is a future the device
/// hands in.
final class WebGpuErrorScopes {
  /// No scope open.
  WebGpuErrorScopes({required this.backend});

  /// Who refused, as the errors' exceptions say it.
  final String backend;

  final List<WebGpuErrorScope> _open = <WebGpuErrorScope>[];

  /// How many scopes are open.
  int get depth => _open.length;

  /// Opens a scope for [filter]; the device pushes the browser's in the
  /// same turn.
  void push(DeviceErrorFilter filter) => _open.add(WebGpuErrorScope._(filter));

  /// The innermost open scope that catches [kind], or null when none does —
  /// where a guarded call made now files its verdict.
  WebGpuErrorScope? catching(DeviceErrorKind kind) {
    for (final scope in _open.reversed) {
      if (scope.filter.admits(kind)) return scope;
    }
    return null;
  }

  /// Closes the innermost scope and answers what it caught: what the
  /// guarded calls inside it filed, then the browser's own verdict, the
  /// message of [browser] (null for none). Throws a [StateError] when no
  /// scope is open, before the device pops the browser's.
  Future<List<DeviceError>> pop(Future<String?> Function() browser) async {
    if (_open.isEmpty) {
      throw StateError('popErrorScope without an open pushErrorScope');
    }
    final scope = _open.removeLast();
    final said = await browser();
    await Future.wait(List<Future<void>>.of(scope._pending));
    return List<DeviceError>.unmodifiable(<DeviceError>[
      ...scope._caught,
      if (said != null)
        _errorOf(scope.filter, 'a call inside an error scope', said),
    ]);
  }

  DeviceError _errorOf(
    DeviceErrorFilter filter,
    String what,
    String message, {
    Object? subject,
  }) => DeviceError(
    kind: switch (filter) {
      DeviceErrorFilter.outOfMemory => DeviceErrorKind.outOfMemory,
      DeviceErrorFilter.internal => DeviceErrorKind.internal,
      _ => DeviceErrorKind.validation,
    },
    operation: what,
    message: message,
    exception: DeviceResourceException(
      operation: what,
      backend: backend,
      reason: message,
    ),
    subject: subject,
  );
}

/// One application scope: what guarded calls filed into it, and the
/// verdicts still on their way.
final class WebGpuErrorScope {
  WebGpuErrorScope._(this.filter);

  /// What the scope catches.
  final DeviceErrorFilter filter;

  final List<DeviceError> _caught = <DeviceError>[];
  final Set<Future<void>> _pending = <Future<void>>{};

  /// Waits for [verdict] before the scope answers: a guarded call's, which
  /// may [file] into it.
  void track(Future<void> verdict) {
    late final Future<void> settled;
    settled = verdict
        .then<void>((_) {}, onError: (Object _) {})
        .whenComplete(() => _pending.remove(settled));
    _pending.add(settled);
  }

  /// What the browser said of [what], a guarded call made inside the scope.
  void file(
    WebGpuErrorScopes scopes,
    String what,
    String message, {
    Object? subject,
  }) => _caught.add(scopes._errorOf(filter, what, message, subject: subject));
}
