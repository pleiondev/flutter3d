/// One GET over the network, as the platform makes it: `dart:io`'s
/// `HttpClient` on a device and the desktop, the browser's `fetch` on the
/// web.
///
/// **Chosen by `if (dart.library.js_interop)`**, as `storage.dart` chooses,
/// so a browser build never reaches `dart:io`.
library;

export 'network_fetch_io.dart'
    if (dart.library.js_interop) 'network_fetch_web.dart'
    show networkFetch;
