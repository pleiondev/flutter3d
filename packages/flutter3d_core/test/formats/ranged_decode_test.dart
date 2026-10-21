/// A decoder that reads its file in ranges: it is handed the context before
/// the file is read, reads what it wants through `ModelDecodeContext.read`,
/// and says how far it has come through `progress`.
///
///     dart test test/formats/ranged_decode_test.dart
library;

import 'dart:typed_data';

import 'package:flutter3d_core/flutter3d_core.dart' show decodeModelInIsolate;
import 'package:flutter3d_core/formats.dart';
import 'package:test/test.dart';

/// A file of 4096 bytes, each its own offset's low byte, that keeps every
/// read it is asked for.
final class _Counting extends AssetSource {
  _Counting();

  final List<AssetByteRange?> reads = <AssetByteRange?>[];
  final Uint8List file = Uint8List.fromList(<int>[
    for (var i = 0; i < 4096; i++) i & 0xFF,
  ]);

  @override
  String get key => 'memory:points.pages';

  @override
  Future<Uint8List> read(AssetRead request) async {
    reads.add(request.range);
    return request.range?.of(file) ?? file;
  }

  @override
  AssetUriResolver get resolveUri =>
      (AssetRequest request) async => throw StateError('no siblings here');
}

/// Reads the 16-byte header and nothing else, halfway through by its own
/// count.
final class _Pager extends ModelDecoder {
  const _Pager({this.pages = true});

  final bool pages;

  @override
  bool get readsRanges => pages;

  @override
  bool handles(ModelProbe probe) => probe.fileName.endsWith('.pages');

  @override
  Future<ModelDocument> decode(ModelDecodeContext context) async {
    final header = await context.read(const AssetByteRange(0, end: 16));
    context.progress(0.5);
    return PlainModelDocument(
      warnings: <String>[
        'header ${header.length} bytes, last ${header.last}',
        'whole ${context.bytes.length} bytes',
      ],
    );
  }
}

void main() {
  test('a ranged decoder reads its header through the context alone', () async {
    final source = _Counting();
    final fractions = <double?>[];
    final document = await decodeModel(
      ModelLoadRequest(
        source: source,
        decoders: const <ModelDecoder>[_Pager()],
      ),
      read: AssetRead(onProgress: (p) => fractions.add(p.fraction)),
    );
    expect(source.reads, <AssetByteRange?>[const AssetByteRange(0, end: 16)]);
    expect(document.warnings, <String>[
      'header 16 bytes, last 15',
      'whole 0 bytes',
    ]);
    expect(fractions.first, closeTo(0.5, 1e-6));
    expect(fractions.last, 1.0);
  });

  test('so does one loaded the way an app loads a model', () async {
    final source = _Counting();
    final fractions = <double?>[];
    await decodeModelInIsolate(
      ModelLoadRequest(
        source: source,
        decoders: const <ModelDecoder>[_Pager()],
      ),
      read: AssetRead(onProgress: (p) => fractions.add(p.fraction)),
    );
    expect(source.reads, <AssetByteRange?>[const AssetByteRange(0, end: 16)]);
    expect(fractions, contains(closeTo(0.5, 1e-6)));
  });

  test('a registered ranged decoder travels with the request', () async {
    final registry = ModelDecoders()..addModelDecoder(const _Pager());
    final source = _Counting();
    await decodeModel(registry.withDecoders(ModelLoadRequest(source: source)));
    expect(source.reads, <AssetByteRange?>[const AssetByteRange(0, end: 16)]);
  });

  test('an unranged decoder is handed the whole file, and may still ask '
      'for a range of it', () async {
    final source = _Counting();
    final document = await decodeModel(
      ModelLoadRequest(
        source: source,
        decoders: const <ModelDecoder>[_Pager(pages: false)],
      ),
    );
    expect(source.reads, <AssetByteRange?>[null]);
    expect(document.warnings, <String>[
      'header 16 bytes, last 15',
      'whole 4096 bytes',
    ]);
  });
}
