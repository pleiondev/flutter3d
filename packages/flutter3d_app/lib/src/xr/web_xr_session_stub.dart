/// WebXR where there is no browser: the same class, refusing everything by
/// name, so an application that names `WebXrSession` compiles for every
/// platform and asks [WebXrSession.isAvailable] before it offers the button.
library;

import 'dart:async';

import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show UnsupportedCapabilityException;

import 'xr_session.dart';

/// A browser's XR runtime (WebXR) as an [XrSession]: immersive VR in a
/// headset's browser, immersive AR on a phone's, an inline view in a page.
///
/// **Off the web there is none.** [isAvailable] is false, [query] answers
/// nothing, and [begin] and [start] refuse the mode by name; the browser's
/// half of this class is `web_xr_session_web.dart`.
final class WebXrSession extends XrSession {
  /// A session over the browser's `navigator.xr`, or over [system] when a
  /// test hands a stand-in for it.
  WebXrSession({Object? system});

  /// Whether this page can ask for a WebXR session at all: a browser with
  /// `navigator.xr`, in a secure context. False off the web.
  static bool get isAvailable => false;

  /// What the browser says it can do: the modes it supports and the
  /// features a session in them may be granted. Empty off the web.
  static Future<Set<XrCapability>> query({Object? system}) async =>
      const <XrCapability>{};

  @override
  String get runtimeName => 'WebXR';

  @override
  Set<XrCapability> get capabilities => const <XrCapability>{};

  @override
  XrSessionState get state => XrSessionState.idle;

  /// How many of the browser's frames have had a picture blitted into the
  /// layer. None off the web.
  int get framesShown => 0;

  @override
  Stream<XrSessionState> get states => const Stream<XrSessionState>.empty();

  /// Asks the browser for the session [request] describes, now. Off the
  /// web, refuses its mode.
  Future<void> begin(XrSessionRequest request) =>
      Future<void>.error(_refusal(request.mode));

  @override
  Future<void> start(XrSessionRequest request) =>
      Future<void>.error(_refusal(request.mode));

  @override
  Future<XrFrame> waitFrame() =>
      Future<XrFrame>.error(StateError('the session is idle'));

  @override
  void endFrame(XrFrameEnd end) {}

  @override
  Future<void> end() async {}

  UnsupportedCapabilityException _refusal(XrCapability mode) =>
      UnsupportedCapabilityException(
        mode,
        backend: runtimeName,
        reason: 'WebXR runs in a browser, and this is not one',
      );
}
