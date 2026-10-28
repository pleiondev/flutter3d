import 'package:flutter/foundation.dart'
    show TargetPlatform, VoidCallback, defaultTargetPlatform, immutable, kIsWeb;

import 'ar_launch.dart';

/// Which way a [ViewerAr] takes the model into AR.
///
/// An open set: a route a later version adds does not break a `switch`
/// written today.
final class ViewerArRoute {
  const ViewerArRoute._(this.name);

  /// Apple's Quick Look, with a USDZ, on an iPhone or an iPad.
  static const ViewerArRoute quickLook = ViewerArRoute._('quickLook');

  /// Google's Scene Viewer, with a GLB, on Android.
  static const ViewerArRoute sceneViewer = ViewerArRoute._('sceneViewer');

  /// AR inside the page through WebXR. Named so a launcher or a button can
  /// tell it apart once a viewer offers it; no viewer takes it yet.
  static const ViewerArRoute webXr = ViewerArRoute._('webXr');

  /// Every route this version knows, in declaration order; a later version
  /// appends.
  static const List<ViewerArRoute> values = <ViewerArRoute>[
    quickLook,
    sceneViewer,
    webXr,
  ];

  /// The value called [name], or null for a name this version does not
  /// know.
  static ViewerArRoute? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  /// The route's name, as it is declared.
  final String name;

  @override
  String toString() => 'ViewerArRoute.$name';
}

/// What [ViewerAr.launch] is asked to open: the address, the route it
/// takes, and the title.
///
/// A final class, so what a later minor tells a launcher arrives as a
/// member and no launcher written today breaks.
final class ViewerArLaunch {
  /// [uri] opened by [route], titled [title].
  const ViewerArLaunch({required this.uri, required this.route, this.title});

  /// The address to open.
  final Uri uri;

  /// The viewer that address opens.
  final ViewerArRoute route;

  /// The name the viewer shows, from [ViewerAr.title].
  final String? title;

  @override
  String toString() => 'ViewerArLaunch($route, $uri)';
}

/// What a `ModelViewer3D`'s `arButtonBuilder` builds the AR button from:
/// how to open AR, and the route it takes.
///
/// A final class, so what a later minor tells a button (the title, a
/// fallback) arrives as a member and no builder written today breaks.
final class ViewerArButton {
  /// A button for [route] that opens AR when [press]ed.
  const ViewerArButton({required this.route, required this._press});

  final VoidCallback _press;

  /// The viewer the button opens: label it, or pick its icon, by this.
  final ViewerArRoute route;

  /// Opens AR, as the default button does when pressed: what the built
  /// button calls when it is tapped.
  void press() => _press();
}

/// How a `ModelViewer3D` hands its model to the phone's own AR viewer:
/// Quick Look with a USDZ on an iPhone or an iPad, Scene Viewer with a GLB
/// on Android, from an app and from a web page alike.
///
///     ModelViewer3D(
///       source: 'https://example.com/chair.glb',
///       ar: ViewerAr(
///         usdz: Uri.parse('https://example.com/chair.usdz'),
///         launch: (ViewerArLaunch ar) => launchUrl(ar.uri), // url_launcher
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

  /// Opens the [ViewerArLaunch]'s address in an app; answers whether it
  /// did. Null in an app offers no AR; a browser launches without it.
  final Future<bool> Function(ViewerArLaunch launch)? launch;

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

  /// The route AR takes on [platform]: Quick Look on Apple's phones and
  /// tablets, Scene Viewer on Android, null where there is no system AR.
  /// Whether there is a file to open is [addressFor]'s question.
  static ViewerArRoute? routeFor(TargetPlatform platform) => switch (platform) {
    TargetPlatform.iOS => ViewerArRoute.quickLook,
    TargetPlatform.android => ViewerArRoute.sceneViewer,
    TargetPlatform.fuchsia ||
    TargetPlatform.linux ||
    TargetPlatform.macOS ||
    TargetPlatform.windows => null,
  };

  /// Whether a viewer of [source] offers AR here.
  bool isAvailable({String? source}) =>
      addressFor(defaultTargetPlatform, web: kIsWeb, source: source) != null;

  /// Opens AR for a viewer of [source] here; answers whether it opened.
  Future<bool> open({String? source}) async {
    final platform = defaultTargetPlatform;
    final address = addressFor(platform, web: kIsWeb, source: source);
    final route = routeFor(platform);
    if (address == null || route == null) return false;
    final opener = launch;
    if (opener != null) {
      return opener(ViewerArLaunch(uri: address, route: route, title: title));
    }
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
