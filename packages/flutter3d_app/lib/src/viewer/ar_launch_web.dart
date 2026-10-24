import 'package:web/web.dart' as web;

/// Opens [address] from the page: Quick Look ([quickLook]) through an
/// anchor with `rel="ar"` around an image, clicked — what Safari on iOS opens
/// Quick Look for rather than downloading the file — and Scene Viewer's
/// `intent:` address by navigating to it, which Chrome on Android hands to
/// the app. Answers true once asked; the browser says no more.
Future<bool> launchArInBrowser(Uri address, {required bool quickLook}) async {
  if (!quickLook) {
    web.window.location.href = address.toString();
    return true;
  }
  final anchor = web.HTMLAnchorElement()
    ..rel = 'ar'
    ..href = address.toString()
    ..style.display = 'none'
    // Safari opens Quick Look only for an anchor whose first child is an
    // image.
    ..append(web.HTMLImageElement());
  web.document.body?.append(anchor);
  anchor.click();
  anchor.remove();
  return true;
}
