/// The game layer's fakes keep their seams' contracts.
///
/// `MemoryCloudSaves` runs the same expectations as `HttpCloudSaves` over an
/// in-memory HTTP server that honours `If-Match` and `If-None-Match`, which is
/// all a conditional store is; `ScriptedMouseCapture` is held to what
/// `PointerLock`, the platform's capture, does with motion and focus.
library;

import 'package:flutter3d_game/flutter3d_game.dart';
import 'package:flutter3d_game/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// A server keeping one document per path, versioned by ETag.
MockClient _conditionalServer() {
  final kept = <String, _Copy>{};
  var versions = 0;
  return MockClient((http.Request request) async {
    final path = request.url.path;
    final copy = kept[path];
    if (request.method == 'GET') {
      return copy == null
          ? http.Response('', 404)
          : http.Response(copy.body, 200, headers: {'etag': copy.etag});
    }
    final ifMatch = request.headers['If-Match'];
    final fresh = request.headers['If-None-Match'] == '*'
        ? copy == null
        : copy != null && copy.etag == ifMatch;
    if (!fresh) return http.Response('', 412);
    final etag = '"${++versions}"';
    kept[path] = _Copy(request.body, etag);
    return http.Response('', 204, headers: {'etag': etag});
  });
}

void _storeContract(String name, CloudSaveStore Function() make) {
  group('$name keeps the cloud store contract:', () {
    test('nothing kept is empty; a first write is kept', () async {
      final store = make();
      expect(
        await store.fetch(const CloudFetchRequest(slot: 'slot')),
        isA<CloudEmpty>(),
      );
      final put = await store.put(
        const CloudPutRequest(slot: 'slot', document: '{"a":1}'),
      );
      final fetched = await store.fetch(const CloudFetchRequest(slot: 'slot'));
      expect(fetched, isA<CloudDocument>());
      expect((fetched as CloudDocument).document, '{"a":1}');
      expect(fetched.version, (put as CloudStored).version);
    });

    test('a write over a version that moved is refused', () async {
      // Mutation: let `MemoryCloudSaves.put` ignore `replacing` — two
      // devices both win, and one run is lost unseen.
      final store = make();
      final first =
          await store.put(const CloudPutRequest(slot: 's', document: '1'))
              as CloudStored;
      await store.put(
        CloudPutRequest(slot: 's', document: '2', replacing: first.version),
      );
      expect(
        await store.put(
          CloudPutRequest(slot: 's', document: '3', replacing: first.version),
        ),
        isA<CloudMoved>(),
      );
      expect(
        await store.put(const CloudPutRequest(slot: 's', document: '4')),
        isA<CloudMoved>(),
      );
      expect(
        ((await store.fetch(const CloudFetchRequest(slot: 's')))
                as CloudDocument)
            .document,
        '2',
      );
    });
  });
}

void main() {
  _storeContract(
    'HttpCloudSaves',
    () => HttpCloudSaves(
      base: Uri.parse('https://example.test/'),
      game: 'g',
      client: _conditionalServer(),
    ),
  );
  _storeContract('MemoryCloudSaves', MemoryCloudSaves.new);

  group('MemoryCloudSaves', () {
    test('another device moves the copy on', () async {
      final store = MemoryCloudSaves();
      final mine =
          await store.put(const CloudPutRequest(slot: 's', document: 'a'))
              as CloudStored;
      store.writeElsewhere('s', 'b');
      expect(
        await store.put(
          CloudPutRequest(slot: 's', document: 'c', replacing: mine.version),
        ),
        isA<CloudMoved>(),
      );
      expect(store.copyOf('s')!.document, 'b');
      expect(store.puts, hasLength(2));
    });

    test('a store out of reach answers, and throws nothing', () async {
      final store = MemoryCloudSaves()..unavailable = 'offline';
      expect(
        await store.fetch(const CloudFetchRequest(slot: 's')),
        isA<CloudUnavailable>(),
      );
      expect(
        await store.put(const CloudPutRequest(slot: 's', document: 'a')),
        isA<CloudUnavailable>(),
      );
    });
  });

  group('ScriptedMouseCapture', () {
    test('gathers motion only while it holds the pointer', () async {
      // Mutation: gather in `move` whether captured or not — a cursor's
      // motion before the capture snaps the camera on its first frame.
      final mouse = ScriptedMouseCapture()..move(const Offset(5, 5));
      await mouse.capture();
      mouse.move(const Offset(1, 2));
      expect(mouse.drainDelta(), const Offset(1, 2));
      expect(mouse.drainDelta(), Offset.zero);
    });

    test(
      'keeps the last fragment over a release, as the platform does',
      () async {
        final mouse = ScriptedMouseCapture();
        await mouse.capture();
        mouse.move(const Offset(3, 0));
        await mouse.release();
        expect(mouse.drainDelta(), const Offset(3, 0));
      },
    );

    test('announces each change, a lost focus included', () async {
      final mouse = ScriptedMouseCapture();
      final heard = <bool>[];
      final listening = mouse.changes.listen(heard.add);
      await mouse.capture();
      await mouse.capture();
      mouse.loseFocus();
      await listening.cancel();
      expect(heard, <bool>[true, false]);
      expect(mouse.isCaptured, isFalse);
    });

    test('a refused capture changes nothing and says nothing', () async {
      final mouse = ScriptedMouseCapture()..refuses = true;
      final heard = <bool>[];
      final listening = mouse.changes.listen(heard.add);
      await mouse.capture();
      await ScriptedMouseCapture(isSupported: false).capture();
      await listening.cancel();
      expect(mouse.isCaptured, isFalse);
      expect(heard, isEmpty);
    });
  });
}

/// A document the fake server keeps, and the ETag of its version.
final class _Copy {
  const _Copy(this.body, this.etag);

  final String body;
  final String etag;
}
