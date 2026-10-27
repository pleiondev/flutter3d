/// What a `Flutter3dView`'s fallback banner says: which backend draws, and
/// how to get the preferred one back where the app runs.
///
/// **The backend is named by `backendName`, not `runtimeType`.** A release
/// web build minifies type names, so the banner over a WebGL2 page read
/// "Drawing with minified:mz". `backendName` is a string the device states,
/// and wrappers such as `ValidatingDevice` hand on the inner device's.
///
/// **A browser gets a browser's advice.** Impeller's switches in Info.plist,
/// the manifest and the command line mean nothing to a page whose browser
/// did not give it WebGPU.
library;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter3d/flutter3d.dart' show GraphicsDevice;

import '../l10n/app_localizations.dart';

/// The banner's text for [device] in [words]; [inBrowser] says whether the
/// page runs in a browser, and is [kIsWeb] unless a test says otherwise.
String fallbackNotice(
  Flutter3dAppLocalizations words,
  GraphicsDevice device, {
  bool inBrowser = kIsWeb,
}) => inBrowser
    ? words.drawingWithFallbackInBrowser(device.backendName)
    : words.drawingWithFallback(device.backendName);
