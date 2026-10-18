/// The in-memory stores keep the contracts of the stores they stand in for.
///
/// `MemoryBinaryStorage` runs the same expectations as `FileBinaryStorage`
/// over a temporary directory, so a fake that drifted from the disk fails
/// here rather than in a game's test that trusted it.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter_test/flutter_test.dart';

void _binaryContract(String name, BinaryStorage Function() make) {
  group('$name keeps the binary store contract:', () {
    test(
      'a missing document reads as null, a written one as written',
      () async {
        final store = make();
        expect(await store.read('none'), isNull);
        await store.write('save', Uint8List.fromList(<int>[1, 2, 3]));
        expect(await store.read('save'), <int>[1, 2, 3]);
        await store.remove('save');
        expect(await store.read('save'), isNull);
        await store.remove('save');
      },
    );

    test('keeps what was written, not the buffer it came in', () async {
      // Mutation: keep the caller's list in `MemoryBinaryStorage.write` — a
      // buffer reused after the write changes the save.
      final store = make();
      final buffer = Uint8List.fromList(<int>[1, 2, 3]);
      await store.write('save', buffer);
      buffer[0] = 9;
      (await store.read('save'))![1] = 9;
      expect(await store.read('save'), <int>[1, 2, 3]);
    });
  });
}

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('binary_store'));
  tearDown(() => temp.deleteSync(recursive: true));

  _binaryContract(
    'FileBinaryStorage',
    () => FileBinaryStorage(appName: 'test', directory: temp),
  );
  _binaryContract('MemoryBinaryStorage', MemoryBinaryStorage.new);

  test('a refused write throws what a full disk throws', () async {
    final store = MemoryBinaryStorage()..refusal = 'the disk is full';
    expect(store.write('save', Uint8List(1)), throwsA(isA<StorageException>()));
  });

  group('MemoryPhotoShelf', () {
    test('keeps a picture once it is closed, in its pieces', () async {
      final shelf = MemoryPhotoShelf();
      final saving = await shelf.open('shot.png')
        ..add(Uint8List.fromList(<int>[1, 2]))
        ..add(Uint8List.fromList(<int>[3]));
      expect(shelf.photos, isEmpty);
      final saved = await saving.close();
      expect(saved.kept, isTrue);
      expect(shelf.photos['shot.png'], <int>[1, 2, 3]);
    });

    test('leaves nothing of a picture given up on', () async {
      // Mutation: keep the bytes on `abandon` — a cancelled photo appears.
      final shelf = MemoryPhotoShelf();
      final saving = await shelf.open('shot.png')
        ..add(Uint8List.fromList(<int>[1]));
      await saving.abandon();
      expect(shelf.photos, isEmpty);
    });

    test('answers a refusal rather than throwing', () async {
      final shelf = MemoryPhotoShelf(refusal: 'no space');
      final saved = await (await shelf.open('shot.png')).close();
      expect(saved.kept, isFalse);
      expect(saved.message, 'no space');
    });
  });
}
