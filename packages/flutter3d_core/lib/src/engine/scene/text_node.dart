import 'dart:typed_data';

import 'package:flutter3d_core/formats.dart' show LightingModel;
import 'package:flutter3d_core/geometry.dart' show MeshData;
import 'package:flutter3d_foundation/flutter3d_foundation.dart'
    show LinearColor;
import 'package:vector_math/vector_math.dart';

import '../geometry/device_mesh.dart';
import '../render/material.dart';
import 'billboard_node.dart';
import 'text_atlas.dart';

/// Where a [TextNode]'s card sits along its line, read in the text's own
/// direction.
final class TextNodeAlign {
  const TextNodeAlign._(this.name);

  /// The stable name.
  final String name;

  /// The edge the text begins at — the left of a Latin label, the right of
  /// a Hebrew one — at the node.
  static const TextNodeAlign start = TextNodeAlign._('start');

  /// The middle of the label at the node.
  static const TextNodeAlign center = TextNodeAlign._('center');

  /// The edge the text ends at.
  static const TextNodeAlign end = TextNodeAlign._('end');

  /// Every alignment, in declaration order.
  static const List<TextNodeAlign> values = <TextNodeAlign>[start, center, end];

  /// The value called [name], or null for a name this version does not
  /// know.
  static TextNodeAlign? byName(String name) {
    for (final value in values) {
      if (value.name == name) return value;
    }
    return null;
  }

  @override
  String toString() => 'TextNodeAlign.$name';
}

/// A label in the scene: text on a card, drawn from a distance field in a
/// shared [TextAtlas], turned to the camera as a [BillboardNode] is.
///
/// **Sized in ems.** [size] is metres to the em, so a label of `size: 0.1`
/// stands about as tall as ten centimetres of print; with [screenHeight] set
/// it is that many pixels to the em instead, whatever the distance — the
/// label that "reads at phone width" from across the room.
///
/// **Right to left where the text is.** [direction] defaults to
/// [TextDirection3D.auto], which reads the first strong letter: an Arabic or
/// Hebrew label is laid out from the right by the atlas's rasteriser, and
/// [align]'s [TextNodeAlign.start] puts its right edge at the node.
///
/// Drawn unlit, cut at the field's middle — with multisample coverage where
/// the device has it — and not fogged; kept whole through section cuts
/// ([clippable] is false), since a label names a part rather than being one.
final class TextNode extends BillboardNode {
  TextNode._(
    this._atlas,
    this._entry,
    DeviceMesh mesh,
    RenderMaterial material,
    this._text,
    this.style,
    this._direction,
    this.size,
    this.align,
    this.verticalAnchor, {
    required super.mode,
    required super.screenHeight,
    super.name,
  }) : super(mesh, material) {
    clippable = false;
  }

  /// [text] drawn from [atlas] in [style], [color], [size] metres to the em
  /// (or [screenHeight] pixels), placed by [align] and [verticalAnchor] (0
  /// the bottom of the card, 1 its top) and turned by [mode].
  factory TextNode({
    required TextAtlas atlas,
    required String text,
    TextNodeStyle style = const TextNodeStyle(),
    TextDirection3D direction = TextDirection3D.auto,
    LinearColor color = LinearColor.white,
    double size = 0.1,
    double? screenHeight,
    TextNodeAlign align = TextNodeAlign.center,
    double verticalAnchor = 0.5,
    BillboardMode mode = BillboardMode.screen,
    String? name,
  }) {
    final entry = atlas.acquire(text, style, direction: direction);
    return TextNode._build(
      atlas,
      entry,
      text: text,
      style: style,
      direction: direction,
      color: color,
      size: size,
      screenHeight: screenHeight,
      align: align,
      verticalAnchor: verticalAnchor,
      mode: mode,
      name: name,
    );
  }

  /// [TextNode.new] for an atlas whose rasteriser answers later — the
  /// platform's text engine in a Flutter app: the label once its run is
  /// drawn into the atlas.
  static Future<TextNode> load({
    required TextAtlas atlas,
    required String text,
    TextNodeStyle style = const TextNodeStyle(),
    TextDirection3D direction = TextDirection3D.auto,
    LinearColor color = LinearColor.white,
    double size = 0.1,
    double? screenHeight,
    TextNodeAlign align = TextNodeAlign.center,
    double verticalAnchor = 0.5,
    BillboardMode mode = BillboardMode.screen,
    String? name,
  }) async {
    final entry = await atlas.load(text, style, direction: direction);
    return TextNode._build(
      atlas,
      entry,
      text: text,
      style: style,
      direction: direction,
      color: color,
      size: size,
      screenHeight: screenHeight,
      align: align,
      verticalAnchor: verticalAnchor,
      mode: mode,
      name: name,
    );
  }

  static TextNode _build(
    TextAtlas atlas,
    TextAtlasEntry entry, {
    required String text,
    required TextNodeStyle style,
    required TextDirection3D direction,
    required LinearColor color,
    required double size,
    required double? screenHeight,
    required TextNodeAlign align,
    required double verticalAnchor,
    required BillboardMode mode,
    required String? name,
  }) {
    final em = screenHeight != null ? 1.0 : size;
    final material = RenderMaterial(
      name: name ?? 'text',
      lighting: LightingModel.unlit,
      albedo: entry.texture,
      baseColor: color,
      alphaMode: MaterialAlphaMode.mask,
      alphaToCoverage: true,
      doubleSided: true,
      fogged: false,
    );
    final mesh = DeviceMesh.upload(
      atlas.device,
      _quad(entry, style, em, align, verticalAnchor),
    );
    return TextNode._(
      atlas,
      entry,
      mesh,
      material,
      text,
      style,
      direction,
      size,
      align,
      verticalAnchor,
      mode: mode,
      screenHeight: screenHeight,
      name: name,
    );
  }

  final TextAtlas _atlas;
  TextAtlasEntry _entry;

  /// How the text is set.
  final TextNodeStyle style;

  /// Metres to the em, while [screenHeight] is null.
  final double size;

  /// Where along its line the card sits.
  final TextNodeAlign align;

  /// Where up the card the node is, a fraction of its height: nought its
  /// bottom, one its top.
  final double verticalAnchor;

  final TextDirection3D _direction;

  /// The direction the label was laid out in, resolved from the one it was
  /// given.
  TextDirection3D get direction => _entry.direction;

  /// What the label says.
  String get text => _text;
  String _text;

  /// Says [value] instead: drawn into the atlas (or found there), the card
  /// rewritten in place, and the old entry let go.
  set text(String value) {
    if (value == _text) return;
    _show(value, _atlas.acquire(value, style, direction: _direction));
  }

  /// [text]'s setter for an atlas whose rasteriser answers later: the card
  /// keeps saying the old text until the new run is drawn.
  Future<void> setText(String value) async {
    if (value == _text) return;
    final next = await _atlas.load(value, style, direction: _direction);
    _show(value, next);
  }

  void _show(String value, TextAtlasEntry next) {
    final previous = _entry;
    _entry = next;
    _text = value;
    material.albedo = next.texture;
    final quad = _quad(
      next,
      style,
      screenHeight != null ? 1.0 : size,
      align,
      verticalAnchor,
    );
    // Four corners whatever it says, so they are rewritten where they are.
    (mesh as DeviceMesh).overwriteVertices(
      _atlas.device,
      0,
      ByteData.sublistView(quad.vertices),
    );
    markBoundsDirty();
    _atlas.release(previous);
  }

  /// The card's size in ems: width and height, padding included.
  Vector2 get emSize =>
      Vector2(_entry.width / style.fontSize, _entry.height / style.fontSize);

  /// Lets go of the label's atlas entry; call once the node is gone for
  /// good. A node detached and kept, to be added again, keeps it.
  void dispose() => _atlas.release(_entry);

  static MeshData _quad(
    TextAtlasEntry entry,
    TextNodeStyle style,
    double em,
    TextNodeAlign align,
    double verticalAnchor,
  ) {
    final rtl = entry.direction == TextDirection3D.rtl;
    final x = switch (align) {
      TextNodeAlign.start => rtl ? 1.0 : 0.0,
      TextNodeAlign.end => rtl ? 0.0 : 1.0,
      _ => 0.5,
    };
    return billboardQuad(
      width: entry.width / style.fontSize * em,
      height: entry.height / style.fontSize * em,
      anchor: Vector2(x, verticalAnchor),
      uv: entry.uv,
    );
  }
}
