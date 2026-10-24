import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, immutable, kIsWeb;

import 'ar_launch.dart';

/// How a `ModelViewer3D` hands its model to the phone's own AR viewer:
/// Quick Look with a USDZ on an iPhone or an iPad, Scene Viewer with a GLB
/// on Android, from an app and from a web page alike.
///
///     ModelViewer3D(
///       src: 'https://example.com/chair.glb',
///       ar: ViewerAr(
///         usdz: Uri.parse('https://example.com/chair.usdz'),
///         launch: (Uri uri) => launchUrl(uri), // url_launcher
///       ),
///     )
///
/// **The platform's viewer, not the engine's.** The model leaves the app
/// for the system's AR: Apple's Quick Look reads USDZ, Google's Scene Viewer
/// reads GLB, and each places it on the floor with its own lighting and
/// gestures. What this decides is which file and which address.
///
/// **In a browser it launches itself**: on iOS Safari through an anchor
/// with `rel="ar"` wrapping an image, which is what Safari opens Quick Look
/// for; on Android through Scene Viewer's `intent:` address, with the page
/// as the fallback. **In an app it needs [launch]**, a function that opens
/// an address (url_launcher's `launchUrl` is one); with none the AR button
/// is not shown, since this package carries no platform code to open
/// another app with.
@immutable
final class ViewerAr {
  /// AR with [usdz] on Apple's platforms and [glb] on Android, titled
  /// [title], opened by [launch] in an app.
  const ViewerAr({this.usdz, this.glb, this.title, this.launch, this.fallback});

  /// The model as USDZ, for Quick Look; null offers no AR on iOS.
  final Uri? usdz;

  /// The model as GLB, for Scene Viewer; null uses the viewer's own source
  /// when it is an `https:` URL, and offers no AR on Android otherwise.
  /// Scene Viewer fetches it itself, so it must be reachable from the phone.
  final Uri? glb;

  /// The name Scene Viewer shows above the model.
  final String? title;

  /// Opens an address in an app; answers whether it did. Null in an app
  /// offers no AR; a browser launches without it.
  final Future<bool> Function(Uri uri)? launch;

  /// Where a browser on Android without Scene Viewer goes instead; null
  /// stays on the page.
  final Uri? fallback;

  /// Scene Viewer's `intent:` address for [glb], what a browser on Android
  /// opens: AR where the phone has ARCore, the 3D viewer where not, and
  /// [fallback] where Scene Viewer is missing.
  static Uri sceneViewerIntent(Uri glb, {String? title, Uri? fallback}) {
    final query = _sceneViewerQuery(glb, title);
    final extras = <String>[
      'scheme=https',
      'package=com.google.android.googlequicksearchbox',
      'action=android.intent.action.VIEW',
      if (fallback != null)
        'S.browser_fallback_url=${Uri.encodeComponent(fallback.toString())}',
    ];
    return Uri.parse(
      'intent://arvr.google.com/scene-viewer/1.0?$query'
      '#Intent;${extras.join(';')};end;',
    );
  }

  /// Scene Viewer's `https:` address for [glb], what an app opens: Android
  /// hands it to Scene Viewer where the Google app is installed.
  static Uri sceneViewerUrl(Uri glb, {String? title}) => Uri.parse(
    'https://arvr.google.com/scene-viewer/1.0?${_sceneViewerQuery(glb, title)}',
  );

  /// [usdz] as Quick Look is handed it.
  static Uri quickLookUrl(Uri usdz) => usdz;

  static String _sceneViewerQuery(Uri glb, String? title) => <String>[
    'file=${Uri.encodeComponent(glb.toString())}',
    'mode=ar_preferred',
    if (title != null) 'title=${Uri.encodeComponent(title)}',
  ].join('&');

  /// The address AR opens on [platform] for a viewer of [source] — in a
  /// browser when [web] — or null when there is none to open: no file for
  /// that platform, a platform with no system AR, or an app with no
  /// [launch].
  Uri? addressFor(
    TargetPlatform platform, {
    required bool web,
    String? source,
  }) {
    if (!web && launch == null) return null;
    switch (platform) {
      case TargetPlatform.iOS:
        final file = usdz;
        return file == null ? null : quickLookUrl(file);
      case TargetPlatform.android:
        final file = glb ?? _https(source);
        if (file == null) return null;
        return web
            ? sceneViewerIntent(file, title: title, fallback: fallback)
            : sceneViewerUrl(file, title: title);
      // No system AR viewer on the desktop.
      case TargetPlatform.fuchsia:
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return null;
    }
  }

  /// Whether a viewer of [source] offers AR here.
  bool isAvailable({String? source}) =>
      addressFor(defaultTargetPlatform, web: kIsWeb, source: source) != null;

  /// Opens AR for a viewer of [source] here; answers whether it opened.
  Future<bool> open({String? source}) async {
    final address = addressFor(
      defaultTargetPlatform,
      web: kIsWeb,
      source: source,
    );
    if (address == null) return false;
    final opener = launch;
    if (opener != null) return opener(address);
    return launchArInBrowser(
      address,
      quickLook: defaultTargetPlatform == TargetPlatform.iOS,
    );
  }

  static Uri? _https(String? source) {
    final uri = source == null ? null : Uri.tryParse(source);
    return uri != null && uri.scheme == 'https' ? uri : null;
  }

  @override
  bool operator ==(Object other) =>
      other is ViewerAr &&
      other.usdz == usdz &&
      other.glb == glb &&
      other.title == title &&
      other.launch == launch &&
      other.fallback == fallback;

  @override
  int get hashCode => Object.hash(usdz, glb, title, launch, fallback);
}
