/// Opening the system's AR viewer from a web page: the browser's half is
/// `ar_launch_web.dart`, and anywhere else there is nothing to open with.
library;

export 'ar_launch_io.dart'
    if (dart.library.js_interop) 'ar_launch_web.dart'
    show launchArInBrowser;
