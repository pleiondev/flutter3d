/// Images the platform already holds on the GPU, handed to a device as
/// textures without a trip through host memory.
///
/// **The platform's image is a type parameter, because this layer may not
/// name it.** On Flutter it is `dart:ui`'s `Image` — what a `RepaintBoundary`
/// rasterises a widget into — and a backend that can wrap one says so with
/// `with PlatformTextures<ui.Image>`; the caller asks with
/// `device is PlatformTextures<ui.Image>`, the `EncodedImageUpload` pattern.
/// The HAL stays free of Flutter and the question stays typed.
///
/// **On the web the type is `JSObject`, and the kind is asked at run time.**
/// Every DOM type (`HTMLVideoElement`, `HTMLCanvasElement`, `ImageBitmap`,
/// `VideoFrame`) is an extension type over `JSObject` and erases to it, so a
/// type parameter cannot tell a video from a bitmap, and a class cannot be
/// `PlatformTextures` of two of them. A browser device is
/// `PlatformTextures<JSObject>`, names the kinds it takes as
/// [PlatformImageKind]s, and answers [PlatformTextures.takesPlatformImage]
/// for one image; any other object is refused with a
/// `DeviceResourceException`, never a `TypeError` from a member the object
/// does not have.
///
/// **Every member has a refusing body**, so a backend that mixes this in
/// overrides what it can and refuses the rest, and a member a minor adds
/// (a video frame, a camera image) breaks no backend written against this
/// one: an old backend inherits the refusal.
library;

import 'package:meta/meta.dart';

import 'graphics_device.dart';
import 'texture.dart';

/// A kind of platform image a [PlatformTextures] device tells apart at run
/// time, named the way the platform names it: on the web, the DOM
/// interface (`HTMLVideoElement`), which a device checks with
/// `instanceOfString(kind.name)`.
///
/// **An open set.** The engine's browser devices take [htmlVideoElement]
/// today; a minor adds `HTMLCanvasElement`, `ImageBitmap` and `VideoFrame`
/// as constants here when a device copies them, and a backend outside the
/// engine may name a kind of its own with the public constructor. Two
/// kinds are equal when their names are.
@immutable
final class PlatformImageKind {
  /// The kind the platform calls [name].
  const PlatformImageKind(this.name);

  /// The platform's own name for the kind: a DOM interface on the web.
  final String name;

  /// A `<video>` element (`HTMLVideoElement`): its current frame.
  static const PlatformImageKind htmlVideoElement = PlatformImageKind(
    'HTMLVideoElement',
  );

  /// Every kind the engine names, in the order they were added.
  static const List<PlatformImageKind> values = <PlatformImageKind>[
    htmlVideoElement,
  ];

  /// The engine's kind called [name], or null for one it does not name.
  static PlatformImageKind? byName(String name) {
    for (final kind in values) {
      if (kind.name == name) return kind;
    }
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is PlatformImageKind && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => 'PlatformImageKind($name)';
}

/// Where and how [PlatformTextures.overwriteFromPlatformImage] writes an
/// image's picture into its target: the options of the copy, as a value, so
/// a minor adds one as a field with a default rather than as a second
/// member every backend overrides.
@immutable
final class PlatformImageCopy {
  /// A copy of the whole picture to the top-left of the base level, alpha
  /// as the image has it, unless told otherwise.
  const PlatformImageCopy({
    this.mipLevel = 0,
    this.x = 0,
    this.y = 0,
    this.premultipliedAlpha = false,
  }) : assert(mipLevel >= 0, 'a mip level counts from zero'),
       assert(x >= 0 && y >= 0, 'the origin is inside the target');

  /// The level of the target written, counting the base as zero.
  final int mipLevel;

  /// The column of that level, in texels from its left edge, where the
  /// picture's left edge lands.
  final int x;

  /// The row of that level, in texels from its top edge (in the picture's
  /// terms, whatever way up the backend stores a drawn texture), where the
  /// picture's top edge lands.
  final int y;

  /// Whether the colour is written multiplied by alpha. False writes it
  /// straight, as an uploaded picture is.
  final bool premultipliedAlpha;

  /// This copy with the fields given replaced.
  PlatformImageCopy copyWith({
    int? mipLevel,
    int? x,
    int? y,
    bool? premultipliedAlpha,
  }) => PlatformImageCopy(
    mipLevel: mipLevel ?? this.mipLevel,
    x: x ?? this.x,
    y: y ?? this.y,
    premultipliedAlpha: premultipliedAlpha ?? this.premultipliedAlpha,
  );

  @override
  bool operator ==(Object other) =>
      other is PlatformImageCopy &&
      other.mipLevel == mipLevel &&
      other.x == x &&
      other.y == y &&
      other.premultipliedAlpha == premultipliedAlpha;

  @override
  int get hashCode => Object.hash(mipLevel, x, y, premultipliedAlpha);

  @override
  String toString() =>
      'PlatformImageCopy(mipLevel: $mipLevel, x: $x, y: $y, '
      'premultipliedAlpha: $premultipliedAlpha)';
}

/// A device that can take a platform image of type [I] as a texture it
/// samples, with no copy through the host.
///
/// Optional, and asked with `is`: a device that is not one is still a whole
/// [GraphicsDevice], and its caller reads the image's pixels back and calls
/// [GraphicsDevice.createTextureFromPixels], as it always did. The Impeller
/// backend is one, for `dart:ui`'s `Image`; the WebGL2 and WebGPU devices
/// are one for `JSObject`, taking the [platformImageKinds] they list.
base mixin PlatformTextures<I extends Object> on GraphicsDevice {
  /// The kinds of [I] this device tells apart at run time and takes, since
  /// 1.0.0-rc.3. Empty, by default, where the type parameter alone says
  /// what the device takes (`dart:ui`'s `Image`); on the web, where every
  /// image is a `JSObject`, the list [takesPlatformImage] checks.
  Set<PlatformImageKind> get platformImageKinds => const <PlatformImageKind>{};

  /// Whether [image] is one this device takes, since 1.0.0-rc.3: of a kind
  /// in [platformImageKinds] on a device that lists any. True by default,
  /// where passing the type test is the whole question.
  ///
  /// It asks what the image is, not whether it has a picture yet: a video
  /// before its first frame is taken here and refused by the copy.
  bool takesPlatformImage(I image) => true;

  /// [image] as a sampled `TextureHandle` of this device, sharing the
  /// image's own GPU storage rather than copying it.
  ///
  /// The texture stays valid while either it or [image] is alive, so the
  /// caller may dispose [image] once this returns; it is released with
  /// [GraphicsDevice.releaseTexture] like any other. It is for sampling: it
  /// is not promised to be usable as an attachment or a copy destination.
  ///
  /// **Throws a `DeviceResourceException` when this image cannot be
  /// wrapped** — by default always, and on a backend that overrides this
  /// for an image that has no GPU texture of its own yet (an image from
  /// `toImageSync`), one in a format the device does not sample, or one
  /// [takesPlatformImage] says no to. The caller catches it and takes the
  /// copy through the host instead.
  TextureHandle textureFromPlatformImage(I image, {String? label}) =>
      throw refuseResource(
        'textureFromPlatformImage',
        'this device wraps no platform image; read its pixels back and call '
            'createTextureFromPixels',
      );

  /// [image]'s current picture copied into [target] on the GPU, with no
  /// trip through host memory: a video element's newest frame, each frame,
  /// into the one texture a material keeps.
  ///
  /// [target] is a 2D `r8g8b8a8UNormInt` texture with
  /// `TextureUsage.copyDestination` and `TextureUsage.renderTarget` (one
  /// [textureFromPlatformImage] made, or one `createTexture` made with
  /// `TextureUsage.standard`), and [copy] says where in it: the picture
  /// lands with its top-left at ([PlatformImageCopy.x],
  /// [PlatformImageCopy.y]) of level [PlatformImageCopy.mipLevel] and must
  /// fit inside that level. It is written top row first, as an uploaded
  /// picture is, on every backend: a backend that stores a drawn texture
  /// bottom row first turns the picture over for one, so the same sampling
  /// shows the same picture. Visible from the next pass, as
  /// [GraphicsDevice.overwriteTexture] is.
  ///
  /// **Throws a `DeviceResourceException` when this image cannot be
  /// copied** — by default always, since 1.0.0-rc.3 when the member was
  /// added; on a backend that overrides it for an image
  /// [takesPlatformImage] says no to, one with no picture yet (a video
  /// before its first frame), one that does not fit where [copy] puts it,
  /// or a target that is not the texture above.
  void overwriteFromPlatformImage(
    TextureHandle target,
    I image, {
    PlatformImageCopy copy = const PlatformImageCopy(),
  }) => throw refuseResource(
    'overwriteFromPlatformImage',
    'this device copies no platform image; read its pixels back and call '
        'overwriteTexture',
  );
}
