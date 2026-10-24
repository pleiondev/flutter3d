import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show PngStripWriter;

export 'photo_shelf_native.dart'
    if (dart.library.js_interop) 'photo_shelf_web.dart';

/// Where photo mode puts a picture, and how it is passed on — `N8`.
///
/// **Opened, written to, closed, rather than handed a file**, because the file
/// is never whole in memory: `capturePhoto` makes a strip at a time and
/// `PngStripWriter` encodes it at once, so a shelf receives the PNG in pieces.
/// On a desktop the pieces go straight to disk; in a browser they become the
/// parts of a `Blob`, which the browser holds outside the Dart heap.
///
/// **Sharing is the shelf's call, not the game's.** In a phone's browser the
/// shelf offers the system share sheet with the file in it; on a desktop it
/// saves to the Pictures folder and says where. A game that wants the native
/// share sheet on Android or iOS implements this with the plugin it already
/// uses — this package does not pull one in for every game that has no use
/// for it.
///
/// **Implementable outside this package, as a base class**: a member added
/// in a minor release arrives with a default body, so an implementation
/// written against 1.0 keeps compiling — `extends PhotoShelf`, not
/// `implements`.
abstract base class PhotoShelf {
  /// A shelf; a subclass says where [open] puts the picture.
  const PhotoShelf();

  /// A place for a PNG called [name], which includes its extension.
  Future<PhotoSaving> open(String name);
}

/// One picture on its way to a shelf.
///
/// **Implementable outside this package, as a base class**, for the reason
/// [PhotoShelf] is.
abstract base class PhotoSaving {
  /// A saving; a subclass says where [add] writes and what [close] does.
  const PhotoSaving();

  /// The next bytes of the file, in order.
  void add(Uint8List bytes);

  /// Ends the file and passes it on. **Never throws**: a disk that is full
  /// and a share sheet the player cancelled are both answers.
  Future<PhotoSaved> close();

  /// Gives up on the file and leaves nothing half-written behind. Does
  /// nothing by default, for a saving that writes nowhere until [close].
  Future<void> abandon() async {}
}

/// A [PhotoShelf] in memory: each picture closed on it is kept by name, and
/// one given up on leaves nothing behind.
///
/// **What a real shelf promises, without a disk.** The bytes arrive in
/// pieces and are kept only once [PhotoSaving.close] is called; a picture
/// abandoned halfway is not kept at all, as `FilePhotoShelf` deletes its
/// `.part`; and [PhotoSaving.close] never throws — a shelf told to refuse
/// ([refusal]) answers `kept: false` with the reason, as a full disk does.
final class MemoryPhotoShelf extends PhotoShelf {
  /// A shelf keeping every picture, or refusing each saying [refusal].
  MemoryPhotoShelf({this.refusal});

  /// Why a picture is not kept; null keeps every one. Settable.
  String? refusal;

  final Map<String, Uint8List> _photos = <String, Uint8List>{};

  /// Every picture kept, by its name, in the order it was closed.
  Map<String, Uint8List> get photos =>
      Map<String, Uint8List>.unmodifiable(_photos);

  @override
  Future<PhotoSaving> open(String name) async => _MemorySaving(this, name);
}

/// One picture on its way to a [MemoryPhotoShelf].
final class _MemorySaving extends PhotoSaving {
  _MemorySaving(this._shelf, this._name);

  final MemoryPhotoShelf _shelf;
  final String _name;
  final BytesBuilder _bytes = BytesBuilder();
  bool _done = false;

  @override
  void add(Uint8List bytes) {
    if (!_done) _bytes.add(bytes);
  }

  @override
  Future<PhotoSaved> close() async {
    _done = true;
    if (_shelf.refusal case final String why) {
      return PhotoSaved(kept: false, message: why);
    }
    _shelf._photos[_name] = _bytes.takeBytes();
    return PhotoSaved(kept: true, message: 'Kept $_name', where: _name);
  }

  @override
  Future<void> abandon() async {
    _done = true;
    _bytes.clear();
  }
}

/// What happened to a picture.
final class PhotoSaved {
  /// An outcome saying [message]; no place to show and not shared unless
  /// said otherwise.
  const PhotoSaved({
    required this.kept,
    required this.message,
    this.where,
    this.shared = false,
  });

  /// Whether the picture exists somewhere the player can find it.
  final bool kept;

  /// One sentence for the screen: where it went, or why it did not.
  final String message;

  /// A path or a file name, when there is one to show.
  final String? where;

  /// Whether it went to a share sheet rather than only to a folder.
  final bool shared;
}

/// A picture taken: what the capture did, and where the file went.
final class PhotoTaken {
  /// A picture whose capture went as [report] says and whose file went as
  /// [saved] says.
  const PhotoTaken({required this.report, required this.saved});

  /// Null when the capture itself failed; [saved] says how.
  final PhotoCaptureReport? report;

  /// Where the file went, or why it went nowhere; a failed capture is
  /// reported here, not thrown.
  final PhotoSaved saved;
}

/// Draws [scene] through [camera] at [width] × [height] and puts it on
/// [shelf] as [name].
///
/// The whole of photo mode's last step in one call: `capturePhoto` for the
/// tiles, `PngStripWriter` for the file, [shelf] for where it goes. A capture
/// that fails part way abandons the file rather than leaving the first half
/// of a picture in the player's Pictures folder, and the failure comes back
/// as a [PhotoSaved] that says so.
///
/// **[alpha] [PhotoAlpha.keep] saves a cut-out**: the frame's alpha kept,
/// the background transparent where nothing was drawn (with no
/// [clearColor], the capture clears to transparent black). The PNG holds
/// the colour unpremultiplied, as the format says a PNG does; the rows
/// `capturePhoto` hands over are premultiplied and are divided here.
/// [PhotoAlpha.glow] saves the same cut-out with its bloom and flares kept
/// over the transparent background.
Future<PhotoTaken> savePhoto({
  required Renderer renderer,
  required Scene scene,
  required CameraNode camera,
  required int width,
  required int height,
  required PhotoShelf shelf,
  required String name,
  RenderSettings settings = const RenderSettings(),
  PhotoFilter filter = PhotoFilter.none,
  LinearColor? clearColor,
  int tileWidth = 1024,
  int tileHeight = 1024,
  void Function(double progress)? onProgress,
  PhotoAlpha alpha = PhotoAlpha.opaque,
}) async {
  final saving = await shelf.open(name);
  try {
    final png = PngStripWriter(width: width, height: height, sink: saving.add);
    final report = await capturePhoto(
      renderer: renderer,
      scene: scene,
      camera: camera,
      width: width,
      height: height,
      settings: settings,
      filter: filter,
      clearColor: clearColor,
      tileWidth: tileWidth,
      tileHeight: tileHeight,
      onProgress: onProgress,
      alpha: alpha,
      onRows: (rows) {
        if (!identical(rows.alpha, PhotoAlpha.opaque)) {
          _unpremultiply(rows.bytes);
        }
        png.addRows(rows.bytes, rows.count);
      },
    );
    png.close();
    return PhotoTaken(report: report, saved: await saving.close());
  } catch (error) {
    await saving.abandon();
    return PhotoTaken(
      report: null,
      saved: PhotoSaved(
        kept: false,
        message: 'The picture was not taken: $error',
      ),
    );
  }
}

/// [rgba]'s colour divided by its alpha in place, as a PNG keeps it; a
/// pixel with no alpha keeps no colour.
void _unpremultiply(Uint8List rgba) {
  for (var i = 0; i < rgba.length; i += 4) {
    final a = rgba[i + 3];
    if (a == 255) continue;
    for (var c = i; c < i + 3; c++) {
      rgba[c] = a == 0 ? 0 : math.min(255, (rgba[c] * 255 / a).round());
    }
  }
}
