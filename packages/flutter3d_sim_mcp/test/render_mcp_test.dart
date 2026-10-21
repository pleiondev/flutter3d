@TestOn('vm')
library;

/// `par-02`'s acceptance, read literally: an agent draws a headless frame,
/// reads a pixel back raw, reads the frame graph's own pass list, and can
/// name which pass is answerable for a wall that a broken normal map turned
/// dark — driven through the real MCP protocol, over a real socket, against
/// a real second process. See `pubspec.yaml` for why a socket and not
/// literal stdio.
///
///     flutter test test/render_mcp_test.dart
///
/// `@TestOn('vm')`: spawns a real process and opens a real socket.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dart_mcp/client.dart';
import 'package:dart_mcp/stdio.dart';
import 'package:flutter3d_cpu/flutter3d_cpu.dart' show encodePng;
import 'package:flutter3d_sim_mcp/flutter3d_sim_mcp.dart';
import 'package:test/test.dart';

Future<_Server> _startServer() async {
  final process = await Process.start('flutter', <String>[
    'test',
    '--reporter=silent',
    'test/fixtures/render_mcp_server.dart',
  ], workingDirectory: Directory.current.path);
  final portFound = Completer<int>();
  final subscription = process.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .listen((line) {
        final match = RegExp(
          r'diagnostic server listening on (\d+)',
        ).firstMatch(line);
        if (match != null && !portFound.isCompleted) {
          portFound.complete(int.parse(match.group(1)!));
        }
      });
  final port = await portFound.future.timeout(
    const Duration(seconds: 60),
    onTimeout: () {
      process.kill();
      throw StateError('the server never printed the port it bound to');
    },
  );
  await subscription.cancel();
  return _Server(process: process, port: port);
}

/// A one-pixel PNG, [rgb] over full alpha.
List<int> _texel(List<int> rgb) =>
    encodePng(Uint8List.fromList(<int>[...rgb, 255]), 1, 1);

/// A tiny level with two facing walls under one light: `good`'s normal map
/// is the engine's own neutral flat encoding, `broken`'s is solid black —
/// which `applyNormalMap`/`ApplyNormalMap` decode to a normal flipped away
/// from the surface (`texel * 2 - 1` over black is `(-1, -1, -1)`), so the
/// wall loses the light it would otherwise catch. Verified empirically
/// before this test was written: the same two materials, rendered once each
/// with nothing else different, read back 235 and 40 on an 8-bit channel —
/// not a NaN, a legitimate but wrong normal, which is the failure this
/// engine's guarded PBR path actually produces from a plausible authoring
/// mistake (a placeholder texture where a tangent-space map belongs).
///
/// Inside this package, under `.dart_tool`: the server runs here, and its
/// file tools read inside the directory it runs in and nowhere else.
Directory _writeWorkspace() {
  final workspace = Directory(
    '${Directory.current.path}/.dart_tool',
  ).createTempSync('flutter3d_diagnostic');
  final textures = Directory('${workspace.path}/assets/textures')
    ..createSync(recursive: true);
  final levels = Directory('${workspace.path}/assets/levels')
    ..createSync(recursive: true);

  File(
    '${textures.path}/good_normal.png',
  ).writeAsBytesSync(_texel(<int>[128, 128, 255]));
  File(
    '${textures.path}/broken_normal.png',
  ).writeAsBytesSync(_texel(<int>[0, 0, 0]));

  final level = <String, Object?>{
    'version': 1,
    'name': 'par-02 probe',
    'materials': <String, Object?>{
      'good': <String, Object?>{
        'baseColor': <double>[0.8, 0.8, 0.8, 1.0],
        'roughness': 0.6,
        'normal': 'assets/textures/good_normal.png',
      },
      'broken': <String, Object?>{
        'baseColor': <double>[0.8, 0.8, 0.8, 1.0],
        'roughness': 0.6,
        'normal': 'assets/textures/broken_normal.png',
      },
    },
    'brushes': <Map<String, Object?>>[
      <String, Object?>{
        'at': <double>[-2.5, 1.0, 0.0],
        'size': <double>[3.0, 3.0, 0.2],
        'material': 'good',
      },
      <String, Object?>{
        'at': <double>[2.5, 1.0, 0.0],
        'size': <double>[3.0, 3.0, 0.2],
        'material': 'broken',
      },
    ],
    'lights': <Map<String, Object?>>[
      <String, Object?>{
        'type': 'point',
        'at': <double>[0.0, 1.0, 5.0],
        'color': <double>[1.0, 1.0, 1.0],
        'intensity': 12.0,
        'range': 20.0,
      },
    ],
    'entities': <Map<String, Object?>>[],
  };
  File('${levels.path}/probe.json').writeAsStringSync(jsonEncode(level));
  return workspace;
}

void main() {
  late Process process;
  late Socket socket;
  late MCPClient client;
  late ServerConnection connection;
  late Directory workspace;

  setUp(() async {
    final server = await _startServer();
    process = server.process;
    socket = await Socket.connect(InternetAddress.loopbackIPv4, server.port);

    client = MCPClient(
      Implementation(name: 'the suite', version: renderMcpVersion),
    );
    connection = client.connectServer(
      stdioChannel(input: socket, output: socket),
    );
    final ready = await connection.initialize(
      InitializeRequest(
        protocolVersion: ProtocolVersion.latestSupported,
        capabilities: client.capabilities,
        clientInfo: client.implementation,
      ),
    );
    expect(ready.capabilities.tools, isNotNull);
    connection.notifyInitialized();

    workspace = _writeWorkspace();
  });

  tearDown(() async {
    await client.shutdown();
    await socket.close();
    process.kill();
    workspace.deleteSync(recursive: true);
  });

  Future<_Called> call(
    String name, [
    Map<String, Object?> arguments = const <String, Object?>{},
  ]) async {
    final result = await connection.callTool(
      CallToolRequest(name: name, arguments: arguments),
    );
    String? says;
    List<int>? png;
    for (final content in result.content) {
      if (content.isText) says = (content as TextContent).text;
      if (content.isImage) png = base64Decode((content as ImageContent).data);
    }
    return _Called(did: result.isError != true, says: says ?? '', png: png);
  }

  test('the five tools an agent is offered are the ones it can call', () async {
    final offered = await connection.listTools(ListToolsRequest());
    // Published as `area.verb`, and `flutter3d.schema` after them. The
    // written names answer as aliases until the next major and are not
    // listed, so an agent does not read every tool twice.
    expect(offered.tools.map((t) => t.name).toSet(), <String>{
      'level.open',
      'render.frame',
      'render.pixel',
      'render.passes',
      'render.scanNan',
      'flutter3d.schema',
    });
    final byOldName = await connection.callTool(
      CallToolRequest(name: 'passes'),
    );
    expect(
      (byOldName.content.first as TextContent).text,
      isNot(startsWith('No tool registered')),
      reason: 'an alias left the listing and stopped answering too',
    );
  });

  test('a level outside the project, or one naming a file outside it, is '
      'refused before a byte of it is read', () async {
    final outside = Directory.systemTemp.createTempSync('diagnostic_outside');
    addTearDown(() => outside.deleteSync(recursive: true));
    File('${outside.path}/secret.json').writeAsStringSync('root:x:0:0');
    File('${outside.path}/secret.png').writeAsBytesSync(_texel(<int>[1, 2, 3]));

    // Mutation: open `path` unresolved, as before 1.0. The level parser's
    // error would quote the file back: `root:x:0:0`.
    for (final where in <String>[
      '${outside.path}/secret.json',
      '../../../../../../../../${outside.path}/secret.json',
    ]) {
      final opened = await call('open', <String, Object?>{'path': where});
      expect(opened.did, isFalse, reason: where);
      expect(opened.says, contains('outside the project'));
      expect(opened.says, isNot(contains('root:x')));
    }

    // Mutation: read a level's own references unresolved
    // (`diagnostic_renderer.dart`'s `readAsset`, as before 1.0). A level
    // inside the project would pull in a texture from anywhere.
    final level =
        jsonDecode(
              File(
                '${workspace.path}/assets/levels/probe.json',
              ).readAsStringSync(),
            )
            as Map<String, Object?>;
    ((level['materials']! as Map<String, Object?>)['good']!
            as Map<String, Object?>)['normal'] =
        '${outside.path}/secret.png';
    File(
      '${workspace.path}/assets/levels/reaching.json',
    ).writeAsStringSync(jsonEncode(level));
    // The level opens, as one with a missing texture does, with its wall
    // flat — and says the texture was refused.
    final reaching = await call('open', <String, Object?>{
      'path': '${workspace.path}/assets/levels/reaching.json',
    });
    expect(reaching.did, isTrue, reason: reaching.says);
    expect(reaching.says, contains('secret.png'));
    expect(reaching.says, contains('outside the project'));
  });

  test('pixel before a frame is refused, not crashed', () async {
    final result = await call('pixel', <String, Object?>{'x': 0, 'y': 0});
    expect(result.did, isFalse);
    expect(result.says, contains('no frame drawn'));
  });

  test('a broken normal map reads back darker than a correct one, and the '
      'answer names the pass responsible', () async {
    final opened = await call('open', <String, Object?>{
      'path': '${workspace.path}/assets/levels/probe.json',
    });
    expect(opened.did, isTrue, reason: opened.says);

    final drawn = await call('frame', <String, Object?>{
      'atX': 0.0,
      'atY': 1.0,
      'atZ': 8.0,
      'aimX': 0.0,
      'aimY': 0.0,
      'aimZ': -1.0,
      'view': 'lit',
    });
    expect(drawn.did, isTrue, reason: drawn.says);
    expect(drawn.png, isNotNull);
    expect(
      drawn.says,
      contains('scene'),
      reason: 'the lit view names its own lighting pass unprompted',
    );

    // The PNG signature — proof this is actually a PNG.
    expect(drawn.png!.sublist(0, 8), <int>[
      0x89,
      0x50,
      0x4E,
      0x47,
      0x0D,
      0x0A,
      0x1A,
      0x0A,
    ]);

    // The brightest pixel in each half of the frame is that half's own
    // wall — found by scanning rather than assumed from hand projection,
    // since the exact pixel a world position lands on is the renderer's
    // to decide, not this test's. Read through `pixel` itself, sampling a
    // grid and keeping the brightest cell each side of the frame's own
    // midline.
    const width = 320, height = 200;
    double bestLeft = -1, bestRight = -1;
    var bestRightX = 0, bestRightY = 0;
    for (var y = 20; y < height; y += 20) {
      for (var x = 10; x < width; x += 10) {
        final read = await call('pixel', <String, Object?>{'x': x, 'y': y});
        expect(read.did, isTrue, reason: read.says);
        final words = jsonDecode(read.says) as Map<String, Object?>;
        final rgba = (words['rgba']! as List<Object?>).cast<num>();
        final luma = rgba[0] + rgba[1] + rgba[2];
        if (x < width ~/ 2 && luma > bestLeft) {
          bestLeft = luma.toDouble();
        }
        if (x >= width ~/ 2 && luma > bestRight) {
          bestRight = luma.toDouble();
          bestRightX = x;
          bestRightY = y;
        }
      }
    }
    expect(
      bestLeft,
      greaterThan(0.3),
      reason:
          'the good wall (world x = -2.5, left of screen) should be '
          'clearly lit somewhere in the left half',
    );
    expect(
      bestRight,
      lessThan(bestLeft * 0.6),
      reason:
          'the broken wall (world x = +2.5, right of screen) should '
          'read back markedly darker than the good one, from the same '
          'light, the same material otherwise, and nothing different but '
          'the normal map',
    );

    final passes = await call('passes');
    expect(passes.did, isTrue);
    final passList = (jsonDecode(passes.says) as List<Object?>)
        .cast<Map<String, Object?>>();
    expect(
      passList.any((p) => p['name'] == 'scene' && p['active'] == true),
      isTrue,
      reason:
          'the pass `pixel` already named should actually be in the '
          'graph this frame ran',
    );

    // What an agent reasons from: `pixel` at the dark spot names the same
    // pass `passes` says ran — that is the naming this acceptance asks
    // for, stated as data rather than as a free-text guess.
    final darkPixel = await call('pixel', <String, Object?>{
      'x': bestRightX,
      'y': bestRightY,
    });
    expect(darkPixel.says, contains('"pass"'));
    expect(darkPixel.says, contains('scene'));
  }, timeout: const Timeout(Duration(seconds: 60)));
}

/// The server process and the port it listens on.
final class _Server {
  const _Server({required this.process, required this.port});

  final Process process;
  final int port;
}

/// What a tool call answered: whether it did, its text and any PNG.
final class _Called {
  const _Called({required this.did, required this.says, required this.png});

  final bool did;
  final String says;
  final List<int>? png;
}
