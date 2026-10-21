/// The decoder of a request that reads its file in ranges, asked before the
/// file is read. Shared by `decodeModel` and the isolate loader, and
/// exported by neither library.
library;

import 'dart:typed_data';

import 'model_loader.dart';

/// The first of [request]'s decoders that is `ModelDecoder.readsRanges` and
/// claims the file by its name, or null when none does.
///
/// Only a request's own decoders: no built-in reader reads in ranges.
ModelDecoder? rangedDecoderFor(ModelLoadRequest request) {
  final probe = ModelProbe(
    fileName: request.source.fileName.toLowerCase(),
    bytes: Uint8List(0),
  );
  for (final decoder in request.decoders) {
    if (decoder.readsRanges && decoder.handles(probe)) return decoder;
  }
  return null;
}
