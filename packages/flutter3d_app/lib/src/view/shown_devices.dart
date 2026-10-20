/// Which live view shows each device, where a device shows in one widget.
library;

import 'package:flutter3d/flutter3d.dart'
    show DeviceUnavailableException, GraphicsDevice;

/// The devices live views show, and the refusal of a second view on one of
/// them where a device has a single picture to show.
///
/// **On the web a device is one canvas**, and a canvas is one element in the
/// page: a second `HtmlElementView` of it takes the element from the first,
/// which then shows nothing, with no error anywhere. So there a second live
/// view borrowing a device is refused by name; natively a frame is an image
/// any number of widgets show, and the claim never refuses.
final class ShownDevices {
  /// A register that refuses a second view per device when
  /// [oneWidgetPerDevice].
  ShownDevices({required this.oneWidgetPerDevice});

  /// Whether a device shows in one widget only: true on the web.
  final bool oneWidgetPerDevice;

  final Expando<Object> _shownBy = Expando<Object>('the view showing a device');

  /// Records that [view] shows [device], or throws a
  /// [DeviceUnavailableException] saying so where another live view already
  /// does and a device shows in one widget only.
  void claim(GraphicsDevice device, Object view) {
    if (!oneWidgetPerDevice) return;
    final holder = _shownBy[device];
    if (holder != null && !identical(holder, view)) {
      throw DeviceUnavailableException(
        'this ${device.runtimeType} already shows in another live view, and '
        'on the web a device is one canvas, shown in one place: give each '
        'view a device of its own (a renderer each over it), or show one '
        'view at a time',
      );
    }
    _shownBy[device] = view;
  }

  /// Lets [device] go, if [view] was showing it.
  void release(GraphicsDevice device, Object view) {
    if (identical(_shownBy[device], view)) _shownBy[device] = null;
  }
}
