/// Many views under one `Flutter3dScope`: one device, one renderer, one
/// cache of models, one ticker.
///
///     flutter test test/view_scope_test.dart
///
/// A page of product cards opened a device and a renderer a card; on the
/// web each was a context, and a page of them met the browser's cap. Under
/// a scope the cards borrow the scope's, a model shown on all of them is
/// read once, and they draw in the same refreshes under one cap. A view
/// outside a scope, or one that names its own device, is as it was.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter3d/flutter3d.dart';
import 'package:flutter3d_app/flutter3d_app.dart';
import 'package:flutter3d_hardware/testing.dart' show FakeBackend;
import 'package:flutter_test/flutter_test.dart';

Widget _noPresenter(
  GraphicsDevice device,
  TextureHandle frame, {
  BoxFit fit = BoxFit.fill,
  FilterQuality quality = FilterQuality.none,
}) => const SizedBox.expand();

/// A registry opening a new fake each time, kept in [opened].
DeviceRegistry _counting(List<FakeBackend> opened) =>
    DeviceRegistry()
      ..addBackend(const BackendId('fake'), (DeviceRequest _) async {
        final device = FakeBackend();
        opened.add(device);
        return device;
      });

/// [count] cards in a column, each a view telling [onCreated] its engine
/// and [onFrame] its frames.
Widget _cards(
  int count, {
  required void Function(int card, Flutter3dEngine engine) onCreated,
  void Function(int card)? onFrame,
  FrameDemand frames = FrameDemand.onRequest,
  DeviceSettings device = const DeviceSettings(presenter: _noPresenter),
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Column(
    children: <Widget>[
      for (var card = 0; card < count; card++)
        SizedBox(
          width: 32,
          height: 8,
          child: Flutter3dView(
            device: device,
            view: ViewSettings(frames: frames, warmUp: false),
            onCreated: (Flutter3dEngine engine) => onCreated(card, engine),
            onFrame: onFrame == null ? null : (_) => onFrame(card),
          ),
        ),
    ],
  ),
);

Future<void> _refreshes(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(microseconds: 16667));
  }
}

void main() {
  testWidgets('twelve cards under a scope share one device and one renderer', (
    tester,
  ) async {
    // Mutation: leave the view's device to its own registry under a scope —
    // twelve devices open, one a card, and twelve renderers.
    final opened = <FakeBackend>[];
    final engines = <int, Flutter3dEngine>{};
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: _counting(opened)),
        child: _cards(12, onCreated: (card, e) => engines[card] = e),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(opened, hasLength(1));
    expect(engines, hasLength(12));
    for (final engine in engines.values) {
      expect(engine.device, same(opened.single));
      expect(engine.renderer, same(engines[0]!.renderer));
      expect(engine.ownsDevice, isFalse);
      expect(engine.ownsRenderer, isFalse);
    }
    // The cards go first and leave the device alone; the scope disposes it.
    await tester.pumpWidget(const SizedBox());
    expect(opened.single.isDisposed, isTrue);
  });

  testWidgets('the scope says why its device is the one it is, as values', (
    tester,
  ) async {
    // Mutation: leave `backendChoice` off the scope, and a diagnostics panel
    // under it is left parsing `backendRefusals`' lines.
    final opened = <FakeBackend>[];
    // The last added is tried first: the broken one, then the fake.
    final registry = DeviceRegistry()
      ..addBackend(const BackendId('fake'), (DeviceRequest _) async {
        final device = FakeBackend();
        opened.add(device);
        return device;
      })
      ..addBackend(
        const BackendId('broken'),
        (DeviceRequest _) async =>
            throw const DeviceUnavailableException('no adapter here'),
      );
    Flutter3dScopeData? data;
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: registry),
        child: Builder(
          builder: (BuildContext context) {
            data = Flutter3dScope.maybeOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    final choice = data!.backendChoice!;
    expect(choice.device, same(opened.single));
    expect(choice.passedOver.single.id, const BackendId('broken'));
    expect(choice.passedOver.single.reason, contains('no adapter here'));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a view naming its own device under a scope keeps it, and a '
      'view outside a scope opens its own', (tester) async {
    // Mutation: read the scope whatever the settings say — the view handed
    // a device draws on the scope's instead.
    final opened = <FakeBackend>[];
    final own = FakeBackend();
    final engines = <int, Flutter3dEngine>{};
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: _counting(opened)),
        child: _cards(
          1,
          device: DeviceSettings(device: own, presenter: _noPresenter),
          onCreated: (card, e) => engines[card] = e,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(engines[0]!.device, same(own));

    final outside = <FakeBackend>[];
    engines.clear();
    await tester.pumpWidget(
      _cards(
        2,
        device: DeviceSettings(
          devices: _counting(outside),
          presenter: _noPresenter,
        ),
        onCreated: (card, e) => engines[card] = e,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(outside, hasLength(2));
    expect(engines[0]!.device, isNot(same(engines[1]!.device)));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the scope\'s cap holds every card to the same refreshes', (
    tester,
  ) async {
    // Mutation: give each view its own ticker under a scope — the cap is
    // not applied and each card draws on all sixty refreshes.
    final opened = <FakeBackend>[];
    final drawn = <int, int>{0: 0, 1: 0, 2: 0};
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: _counting(opened)),
        frameRateCap: 20.0,
        child: _cards(
          3,
          frames: FrameDemand.continuous,
          onCreated: (_, _) {},
          onFrame: (card) => drawn[card] = drawn[card]! + 1,
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    await _refreshes(tester, 60);
    // Twenty a second of sixty refreshes, give or take the first.
    expect(drawn[0], inInclusiveRange(18, 22));
    expect(drawn[1], drawn[0]);
    expect(drawn[2], drawn[0]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scope whose device is lost for good opens another, and the '
      'cards start again on it', (tester) async {
    // Mutation: leave the cards on the engine they had — they show the
    // borrowed device's failure for ever.
    final opened = <FakeBackend>[];
    final engines = <int, Flutter3dEngine>{};
    var created = 0;
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: _counting(opened)),
        child: _cards(
          2,
          onCreated: (card, e) {
            created++;
            engines[card] = e;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(created, 2);
    opened.single.lose(const DeviceLoss(reason: DeviceLossReason.unknown));
    for (var i = 0; i < 4; i++) {
      await tester.pump();
    }
    expect(opened, hasLength(2));
    expect(created, 4);
    expect(engines[0]!.device, same(opened.last));
    expect(engines[1]!.device, same(opened.last));
    expect(find.textContaining('could not start'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a scope whose device will not open is every card\'s failure', (
    tester,
  ) async {
    final registry = DeviceRegistry()
      ..addBackend(
        const BackendId('fake'),
        (DeviceRequest _) async => throw StateError('no adapter'),
      );
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: registry),
        child: _cards(2, onCreated: (_, _) {}),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('could not start'), findsNWidgets(2));
  });

  group('ModelAssetCache', () {
    test('two asks for one model read it once and share the asset', () async {
      // Mutation: load per ask — two reads, two assets.
      var reads = 0;
      final device = FakeBackend();
      final cache = ModelAssetCache(
        device: device,
        load: (String source) async {
          reads++;
          return _emptyAsset();
        },
      );
      final a = await cache.acquire('chair.glb');
      final b = await cache.acquire('chair.glb');
      expect(reads, 1);
      expect(b.value, same(a.value));
      expect(cache.referenceCount('chair.glb'), 2);
      a.release();
      b.release();
      // Nobody holds it, and it stays for the card scrolled back.
      expect(cache.isLoaded('chair.glb'), isTrue);
      expect(cache.evictUnused(), 1);
      expect(cache.contains('chair.glb'), isFalse);
    });

    test('a disposed cache refuses asks and drops what nobody holds', () async {
      final cache = ModelAssetCache(
        device: FakeBackend(),
        load: (String source) async => _emptyAsset(),
      );
      (await cache.acquire('lamp.glb')).release();
      cache.dispose();
      expect(cache.contains('lamp.glb'), isFalse);
      expect(() => cache.acquire('lamp.glb'), throwsStateError);
    });
  });

  testWidgets('the scope shares one cache over its device', (tester) async {
    final opened = <FakeBackend>[];
    Flutter3dScopeData? shared;
    await tester.pumpWidget(
      Flutter3dScope(
        device: DeviceSettings(devices: _counting(opened)),
        child: Builder(
          builder: (BuildContext context) {
            shared = Flutter3dScope.maybeOf(context);
            return const SizedBox();
          },
        ),
      ),
    );
    expect(shared, isNull, reason: 'not open yet');
    await tester.pump();
    await tester.pump();
    expect(shared!.assets.device, same(opened.single));
    expect(shared!.device, same(opened.single));
    expect(shared!.generation, 0);
  });
}

ModelAsset _emptyAsset() =>
    ModelAsset(parts: const <ModelPart>[], localBounds: Aabb3());
