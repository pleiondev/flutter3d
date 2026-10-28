/// The one graphics device of the app, and the person's choices about it.
///
/// **Opened once and lent to every page.** A browser hands a page a small,
/// fixed number of GL contexts, and a page that opened its own device would use
/// one up on every visit; the software fallback would draw at a size of its own
/// each time. The holder opens the device the first time somebody asks and
/// keeps the answer, and a test hands it a device of its own.
///
/// **Switched only when asked.** Where the platform registers more than one
/// backend, the header offers the others, and [DeviceHolder.switchTo] opens
/// the one picked by its id, keeps the old device until the pages drawing on
/// it have let go, and tells its listeners. The quality preset lives here
/// too, beside the device every page draws on.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_showcase/src/demo/quality.dart';

/// Opens the app's device on first use, lends the same one to every page
/// after, and switches it when the person picks another backend.
final class DeviceHolder extends ChangeNotifier {
  /// A holder that opens a 1280 by 720 device through `openDevice`, or calls
  /// [open] instead, for a test that brings its own device.
  ///
  /// [offered] and [openBackend] are the backends the header offers and how
  /// one is opened by its id: this platform's registry unless a test gives
  /// its own.
  DeviceHolder({
    Future<GraphicsDevice> Function()? open,
    List<BackendId>? offered,
    Future<GraphicsDevice> Function(BackendId id)? openBackend,
  }) : _open = open ?? (() => openDevice(width: 1280, height: 720)),
       offered = List<BackendId>.unmodifiable(
         offered ?? platformDevices().backendIds,
       ),
       _openBackend = openBackend ?? _openFromPlatform;

  final Future<GraphicsDevice> Function() _open;
  final Future<GraphicsDevice> Function(BackendId id) _openBackend;
  Future<GraphicsDevice>? _device;

  /// The backends this platform registers, in the order it tries them. The
  /// header offers a switch only when there is more than one.
  final List<BackendId> offered;

  /// The preset every page's settings pass through, High until the person
  /// picks another.
  final ValueNotifier<QualityPreset> quality = ValueNotifier<QualityPreset>(
    QualityPreset.high,
  );

  /// How many times the device has been switched: a page keys its demo on
  /// it, so a switch starts the demo again on the new device.
  int get generation => _generation;
  int _generation = 0;

  /// Through `openDevice` rather than by naming a backend: Impeller or WebGL
  /// for the build, and the software rasteriser at run time when flutter_gpu
  /// will not start.
  Future<GraphicsDevice> get device => _device ??= _open();

  static Future<GraphicsDevice> _openFromPlatform(BackendId id) =>
      platformDevices().openById(
        id,
        const DeviceRequest(width: 1280, height: 720),
      );

  /// Opens the backend [id] and makes it the device every page draws on.
  ///
  /// The old device is disposed of after the next frame, once the pages that
  /// drew on it have been rebuilt on the new one. A backend that will not
  /// start throws, and the old device stays.
  Future<void> switchTo(BackendId id) async {
    final GraphicsDevice next = await _openBackend(id);
    final Future<GraphicsDevice>? previous = _device;
    _device = Future<GraphicsDevice>.value(next);
    _generation++;
    notifyListeners();
    if (previous == null) return;
    final GraphicsDevice old = await previous;
    if (identical(old, next)) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void dispose() {
    quality.dispose();
    super.dispose();
  }
}

/// Makes the [DeviceHolder] reachable from any page.
final class DeviceScope extends InheritedWidget {
  /// A scope lending [holder] to everything under [child].
  const DeviceScope({super.key, required this.holder, required super.child});

  /// The holder every page under this scope borrows its device from.
  final DeviceHolder holder;

  /// The holder of the nearest [DeviceScope] above [context]. Asserts there is
  /// one; the app puts it above every page.
  static DeviceHolder of(BuildContext context) {
    final DeviceScope? scope = context
        .getInheritedWidgetOfExactType<DeviceScope>();
    assert(scope != null, 'no DeviceScope above this widget');
    return scope!.holder;
  }

  @override
  bool updateShouldNotify(DeviceScope oldWidget) => holder != oldWidget.holder;
}
