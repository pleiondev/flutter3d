/// `GraphicsDevice.readback` on flutter_gpu: a queued copy into a staging
/// texture, and the bytes taken off it once the queue says the copy ran.
///
/// **`copyTextureToBuffer` is a dead end here, and that is worth stating
/// because it is the obvious tool.** flutter_gpu 3.47 has the copy — a
/// `TextureRegion` into a `DeviceBuffer` — and no way for Dart to read a
/// `DeviceBuffer` afterwards: `DeviceBuffer` has `overwrite` and `flush` and
/// nothing that goes the other way. The bytes land in GPU memory and stay
/// there. So the copy goes texture to texture instead, into a staging texture
/// this file owns, and the only route from a texture to Dart memory — the one
/// `readPixels` already takes — is taken from the staging copy rather than from
/// the live target.
///
/// That still buys both halves of the contract. The copy is a command on a
/// command buffer submitted in order, so it reads the target as the passes
/// before it left it, whatever draws into the target afterwards; and nothing
/// blocks — `submit` hands the buffer to the queue and comes back, and the
/// completion callback is where the bytes are asked for. By the time
/// `toByteData` runs, the staging texture has been written and nothing else
/// will ever write it until it is handed out again, which happens only after
/// the bytes are out.
///
/// Staging textures are pooled by size and format rather than made per call:
/// a meter reads a 64×64 target frame after frame, and flutter_gpu has no
/// dispose, so one allocation per frame would be one 16 KB texture per frame
/// for the collector. The pool grows to however many readbacks are in flight at
/// once — one for the exposure meter, which waits for its answer before it asks
/// again, and one per question for a pick. A staging texture is given back on
/// every path out, the refused ones included: one the pool lost would be GPU
/// memory nothing can free.
///
/// **The idle ones are held to a number**, [GpuReadback.idleCapacity], across
/// every size: past it the one given back longest ago is dropped for the
/// collector. Before the bound the pool kept one texture for every size it
/// had ever been asked for, which a resized window with a meter reading each
/// frame turned into one per size the window passed through.
library;

import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter3d_hardware/flutter3d_hardware.dart';
import 'package:flutter_gpu/gpu.dart' as gpu;

import 'gpu_texture.dart';
import 'staging_pool.dart';

/// Whether a texture's bytes are read through a raster-thread picture
/// rather than straight from its image, on a context whose
/// `doesSupportFramebufferRenderMipmap` is [renderToMip]: flutter_gpu
/// documents that false on its OpenGL ES path alone and names no backend
/// otherwise — the same inference `impellerLimits` makes, and said so.
///
/// **On OpenGL ES the obvious route reads another context's texture.**
/// flutter_gpu runs every command of its GLES path on the raster thread, in
/// that thread's context, and `asImage().toByteData()` converts the image on
/// the IO thread, in the resource context, with no flush and no fence between
/// the two: the image `asImage` makes is owned by the IO context. OpenGL ES
/// makes one context's writes visible to another only after a fence or a
/// finish, so the read may see the texture as it was before the copy, or half
/// way through it. On the Android emulator's GLES (ANGLE over SwiftShader)
/// it does, every time a staging texture is reused: a target cleared green
/// read back black, or a few rows green, and the checks of every drawn
/// picture failed with it while the passes had drawn correctly.
///
/// The picture keeps the whole read on the raster thread: the texture is
/// drawn, one texel a pixel with `BlendMode.src`, into a picture the raster
/// thread renders (`toImageSync`), and an image the raster context owns is
/// converted on the raster thread too. Raster tasks run in the order they
/// were posted, so the read comes after the copy it reads. Metal and Vulkan
/// have one queue for both threads and read the image itself, which costs
/// no draw.
bool readsThroughRasterPicture({required bool renderToMip}) => !renderToMip;

/// [texture]'s pixels as premultiplied RGBA bytes, four a pixel, row-major
/// from the top — through a raster-thread picture when [throughPicture], see
/// [readsThroughRasterPicture]; null where the engine converted nothing.
Future<ByteData?> readTextureBytes(
  gpu.Texture texture, {
  required bool throughPicture,
}) async {
  final image = texture.asImage();
  try {
    if (!throughPicture) {
      return await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    }
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImage(
      image,
      ui.Offset.zero,
      ui.Paint()
        ..blendMode = ui.BlendMode.src
        ..filterQuality = ui.FilterQuality.none,
    );
    final picture = recorder.endRecording();
    final drawn = picture.toImageSync(texture.width, texture.height);
    picture.dispose();
    try {
      return await drawn.toByteData(format: ui.ImageByteFormat.rawRgba);
    } finally {
      drawn.dispose();
    }
  } finally {
    image.dispose();
  }
}

/// The staging pool and the copy. One per device.
final class GpuReadback {
  /// A readback with an empty pool, calling [onRejectedSubmission] for each
  /// copy the queue refuses, and reading each staging texture through a
  /// raster-thread picture when [throughPicture].
  GpuReadback({
    required this.onRejectedSubmission,
    required this.throughPicture,
  });

  /// Told when the queue refuses the copy, so the device's own counter of
  /// refused buffers stays the one place that number lives.
  final void Function() onRejectedSubmission;

  /// Whether the staging texture is read through a raster-thread picture —
  /// see [readsThroughRasterPicture].
  final bool throughPicture;

  /// How many idle staging textures the pool keeps, across every size.
  static const int idleCapacity = 8;

  /// Staging textures nothing is copying into or reading from, by size and
  /// format.
  final StagingPool<String, TextureHandle> _idle =
      StagingPool<String, TextureHandle>(capacity: idleCapacity);

  /// How many staging textures have been made, in the pool, in flight or
  /// dropped. Diagnostic: a number that climbs is a caller asking faster than
  /// the queue answers, or in more sizes than the pool keeps.
  int get debugStagingCount => _made;
  int _made = 0;

  /// How many staging textures the pool keeps idle now.
  int get idleStaging => _idle.idle;

  /// What the idle staging textures take, in bytes.
  int get idleStagingBytes => _idle.idleValues.fold(
    0,
    (int sum, TextureHandle t) => sum + t.estimatedBytes,
  );

  /// Reads [region] of [texture], or all of it when [region] is null, as RGBA
  /// bytes, four a pixel, row-major from the top. Fails with a [StateError]
  /// when the queue refuses the copy or the staging texture reads back as
  /// nothing.
  Future<ByteData> read(TextureHandle texture, ScreenRect? region) {
    final rect = readbackRegionOf(texture, region);
    final staging = _take(rect.width, rect.height, texture.format);
    final completer = Completer<ByteData>();

    // Given back on the way out of a throw, because flutter_gpu throws rather
    // than returns false when the copy or the submit is refused outright — an
    // error string from the context is an exception here — and a staging
    // texture taken and never returned is one the pool has lost: flutter_gpu
    // has no dispose, so it is GPU memory for the collector, and
    // [debugStagingCount] climbing by one per refusal is the only sign.
    try {
      final buffer = gpu.gpuContext.createCommandBuffer();
      buffer.copyTextureToTexture(
        gpu.TextureRegion(
          texture.gpuTexture,
          x: rect.x,
          y: rect.y,
          width: rect.width,
          height: rect.height,
        ),
        gpu.TextureDestinationRegion(staging.gpuTexture),
      );
      buffer.submit(
        completionCallback: (bool ok) {
          if (!ok) {
            onRejectedSubmission();
            _give(staging);
            completer.completeError(
              StateError(
                'the GPU refused the command buffer carrying a readback',
              ),
              StackTrace.current,
            );
            return;
          }
          // Off a texture nothing is drawing into, by the route this
          // backend's threads allow; the images it makes are closed once the
          // bytes are out.
          readTextureBytes(staging.gpuTexture, throughPicture: throughPicture)
              .then(
                (ByteData? bytes) {
                  if (bytes == null) {
                    completer.completeError(
                      StateError('the staging texture read back as nothing'),
                      StackTrace.current,
                    );
                  } else {
                    completer.complete(bytes);
                  }
                },
                onError: (Object error, StackTrace stack) =>
                    completer.completeError(error, stack),
              )
              .whenComplete(() => _give(staging));
        },
      );
    } catch (_) {
      _give(staging);
      rethrow;
    }
    return completer.future;
  }

  String _keyFor(int width, int height, TextureFormat format) =>
      '${width}x$height/${format.name}';

  TextureHandle _take(int width, int height, TextureFormat format) {
    final idle = _idle.take(_keyFor(width, height, format));
    if (idle != null) return idle;
    _made++;
    return createGpuTexture(
      StorageMode.devicePrivate,
      width,
      height,
      format: format,
      // Nothing renders into it, and `asImage` insists on shader read.
      enableRenderTargetUsage: false,
    );
  }

  void _give(TextureHandle staging) => _idle.give(
    _keyFor(staging.width, staging.height, staging.format),
    staging,
  );
}
