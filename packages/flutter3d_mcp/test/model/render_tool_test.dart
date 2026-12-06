/// `render`: `mcp-06n`'s own acceptance, driven over the real protocol the
/// same way `agent_builds_a_table_test.dart` drives every other tool —
/// a pair of in-memory streams, the real client and the real server.
library;

import 'dart:convert';
import 'dart:io';

import 'package:dart_mcp/client.dart';
import 'package:flutter3d_core/formats.dart';
import 'package:flutter3d_mcp/model.dart';
import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

void main() {
  late Directory workspace;
  late MCPClient client;
  late ServerConnection connection;

  setUp(() async {
    workspace = Directory.systemTemp.createTempSync('flutter3d_model_mcp');

    final pipe = StreamChannelController<String>(sync: true);
    ModelMcpServer(
      pipe.local,
      session: ModelSession.open('${workspace.path}/table.f3dproj'),
    );

    client = MCPClient(
      Implementation(name: 'the suite', version: modelMcpVersion),
    );
    connection = client.connectServer(pipe.foreign);
    await connection.initialize(
      InitializeRequest(
        protocolVersion: ProtocolVersion.latestSupported,
        capabilities: client.capabilities,
        clientInfo: client.implementation,
      ),
    );
    connection.notifyInitialized();
  });

  tearDown(() async {
    await client.shutdown();
    workspace.deleteSync(recursive: true);
  });

  Future<CallToolResult> call(
    String name, [
    Map<String, Object?> arguments = const <String, Object?>{},
  ]) => connection.callTool(CallToolRequest(name: name, arguments: arguments));

  test(
    'an empty project refuses rather than handing back a blank picture',
    () async {
      final result = await call('render');
      expect(result.isError, isTrue);
      expect(result.content.single.isText, isTrue);
      expect(
        (result.content.single as TextContent).text,
        contains('no objects'),
      );
    },
  );

  test('render on a real project gives a non-empty image', () async {
    await call('addPrimitive', <String, Object?>{'kind': 'box'});

    final result = await call('render');
    expect(result.isError, isNot(true));
    expect(result.content, hasLength(2));
    expect(result.content.first.isText, isTrue);

    final image = result.content.last;
    expect(image.isImage, isTrue);
    final imageContent = image as ImageContent;
    expect(imageContent.mimeType, 'image/png');

    final png = base64Decode(imageContent.data);
    final decoded = await decodeImagePure(png);
    expect(decoded.width, greaterThan(0));
    expect(decoded.height, greaterThan(0));
  });

  test('the viewer view draws what a ModelViewer3D opens on', () async {
    // Mutation: leave `viewer` out of `RenderProjectView.values` — the
    // schema refuses the name, as it refuses 'nope' below.
    await call('addPrimitive', <String, Object?>{'kind': 'box'});
    final result = await call('render', <String, Object?>{'view': 'viewer'});
    expect(result.isError, isNot(true));
    expect(
      (result.content.first as TextContent).text,
      contains('viewer view'),
    );
    expect(result.content.last.isImage, isTrue);
  });

  test(
    'a view name outside the schema is refused, not silently drawn',
    () async {
      await call('addPrimitive', <String, Object?>{'kind': 'box'});
      final result = await call('render', <String, Object?>{'view': 'nope'});
      expect(
        result.isError,
        isTrue,
        reason: 'the schema names eight views; this is not one of them',
      );
    },
  );

  test(
    'mode: normals draws a visibly different picture than the default',
    () async {
      await call('addPrimitive', <String, Object?>{'kind': 'box'});
      final material = await call('render');
      final normals = await call('render', <String, Object?>{
        'mode': 'normals',
      });
      final materialPng = base64Decode(
        (material.content.last as ImageContent).data,
      );
      final normalsPng = base64Decode(
        (normals.content.last as ImageContent).data,
      );
      expect(materialPng, isNot(equals(normalsPng)));
    },
  );

  test(
    'mode: selection reads what select last picked, not an argument',
    () async {
      final added = await call('addPrimitive', <String, Object?>{
        'kind': 'box',
      });
      expect(added.isError, isNot(true));
      await call('select', <String, Object?>{
        'objects': <int>[1],
      });

      final plain = await call('render');
      final highlighted = await call('render', <String, Object?>{
        'mode': 'selection',
      });
      final plainPng = base64Decode((plain.content.last as ImageContent).data);
      final highlightedPng = base64Decode(
        (highlighted.content.last as ImageContent).data,
      );
      expect(plainPng, isNot(equals(highlightedPng)));
    },
  );

  test('mode: wireframe reaches the tool boundary and draws', () async {
    // `mcp-08n`'s fourth mode, checked where an agent actually touches it:
    // the string in the schema has to reach `RenderShading.wireframe`.
    // `render_modes_test.dart` is where the picture itself is measured — a
    // cube's twelve polygon edges and not the triangulation's eighteen; this
    // is the wiring, which is the half a typo in one string would break
    // while every measurement of the mode stayed green.
    await call('addPrimitive', <String, Object?>{'kind': 'box'});
    final material = await call('render');
    final wireframe = await call('render', <String, Object?>{
      'mode': 'wireframe',
    });
    expect(wireframe.isError, isNot(true));
    expect(
      base64Decode((wireframe.content.last as ImageContent).data),
      isNot(equals(base64Decode((material.content.last as ImageContent).data))),
    );
  });
}
