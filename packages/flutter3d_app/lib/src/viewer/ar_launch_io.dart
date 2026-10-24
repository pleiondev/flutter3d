/// Outside a browser there is no page to open AR from: an app opens the
/// address through `ViewerAr.launch`. Answers false.
Future<bool> launchArInBrowser(Uri address, {required bool quickLook}) async =>
    false;
