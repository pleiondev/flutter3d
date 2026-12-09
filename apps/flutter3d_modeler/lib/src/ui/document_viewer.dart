/// The open document in a `ModelViewer3D`: what the view-only build draws,
/// and so what the share page on models.pleion.dev shows.
///
/// **The product viewer's widget, not a second viewport.** A model shared
/// from the modeller is looked at the way a product page looks at one —
/// framed when it arrives, turned by the hand within the viewer's limits,
/// lit by the viewer's light — so the share page and a page somebody builds
/// with `ModelViewer3D` draw the same picture of the same file. The editor's
/// own viewport stays the editor's.
///
/// **The document travels as the file an export would write.** The project
/// is written as a glTF binary, as `ExportFormat.glb` writes it, and handed
/// to the viewer through a scheme of this widget's own
/// ([DocumentViewer.scheme]), registered in the viewer's own
/// `ModelDecoders`: nothing is fetched twice and nothing is registered
/// anywhere else. Another project is another path, so the viewer loads it
/// in place of the last.
library;

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_model_core/flutter3d_model_core.dart'
    show ModelProject, toModelDocument;

/// [project] in a [ModelViewer3D].
class DocumentViewer extends StatefulWidget {
  /// The viewer of [project], called [name], drawn with [settings].
  const DocumentViewer({
    super.key,
    required this.project,
    required this.name,
    this.controller,
    this.settings = const RenderSettings(),
    this.device = const DeviceSettings(),
    this.clearColor = const LinearColor(0.0, 0.0, 0.0, 0.0),
    this.onLoaded,
    this.onError,
  });

  /// The scheme the document is read through, private to each viewer's own
  /// `ModelDecoders`.
  static const String scheme = 'modeler-document';

  /// What is shown.
  final ModelProject project;

  /// The document's name: what a screen reader says, and the file's name.
  final String name;

  /// What the screen turns, frames and photographs the model with.
  final ModelViewer3DController? controller;

  /// How each frame is drawn: the shading mode's settings over the
  /// project's lighting.
  final RenderSettings settings;

  /// The viewer's device: the screen's own, borrowed, so a capture of the
  /// page finds the one canvas.
  final DeviceSettings device;

  /// The colour behind the model, in linear light; transparent by default.
  final LinearColor clearColor;

  /// Told once the document is in the scene.
  final void Function(ModelInstance instance)? onLoaded;

  /// Told once when the document will not load.
  final void Function(Model3DFailure failure)? onError;

  @override
  State<DocumentViewer> createState() => _DocumentViewerState();
}

class _DocumentViewerState extends State<DocumentViewer> {
  /// The project the bytes below were written from.
  ModelProject? _written;

  /// The document as a glTF binary, under the path the viewer is given:
  /// the one file there is.
  final Map<String, Uint8List> _files = <String, Uint8List>{};

  /// Bumped with each project: the path's first segment, so another
  /// project is another source to the viewer.
  int _generation = 0;

  /// The path the document is read from now.
  String _path = '';

  /// The viewer's own table, reading [_files] under [DocumentViewer.scheme].
  late final ModelDecoders _decoders = _decodersOver(_files);

  void _write() {
    if (identical(_written, widget.project)) return;
    _written = widget.project;
    _generation++;
    _path = '$_generation/${_fileName(widget.name)}';
    _files
      ..clear()
      ..[_path] = GltfWriter(toModelDocument(widget.project)).writeGlb();
  }

  @override
  Widget build(BuildContext context) {
    _write();
    return ModelViewer3D(
      source: '${DocumentViewer.scheme}:$_path',
      semanticsLabel: widget.name,
      controller: widget.controller,
      clearColor: widget.clearColor,
      onLoaded: widget.onLoaded,
      onError: widget.onError,
      device: widget.device,
      view: ViewSettings(
        frames: FrameDemand.onRequest,
        settings: widget.settings,
      ),
      plugins: PluginSettings(registries: <ModelDecoders>[_decoders]),
    );
  }
}

/// A table reading [files] under [DocumentViewer.scheme].
///
/// **Top-level, so the source it makes holds the bytes and nothing else.**
/// A source travels to the isolate the model is decoded on; one made by a
/// closure over the state would carry the state, the element tree with it,
/// and fail to send.
ModelDecoders _decodersOver(Map<String, Uint8List> files) =>
    ModelDecoders()..addSource(
      DocumentViewer.scheme,
      (String path) => _DocumentSource(path, files[path] ?? Uint8List(0)),
    );

/// [name] as a file name a path can carry: what a scheme's path may not
/// hold taken out, `.glb` on the end.
String _fileName(String name) {
  final plain = name.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_');
  return '${plain.isEmpty ? 'model' : plain}.glb';
}

/// The document's bytes, read as a file of [path].
final class _DocumentSource extends AssetSource {
  const _DocumentSource(this.path, this._bytes);

  final String path;
  final Uint8List _bytes;

  @override
  String get key => '${DocumentViewer.scheme}:$path';

  @override
  Future<Uint8List> read(AssetRead request) async => _bytes;

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => throw AssetNotFoundException(
        '$key is a glTF binary and names no file beside it',
      );
}
