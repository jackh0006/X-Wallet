import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:bnb_wallet_gui/net/privacy_client.dart';
import 'package:bnb_wallet_gui/models.dart';
import 'package:bnb_wallet_gui/net/network_gate.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Round-6: proves the RPC/explorer transport no longer announces
/// `Dart/<version> (dart:io)` — a software fingerprint DPI and node
/// operators could read and correlate.
class _MockPathProvider extends PathProviderPlatform {
  _MockPathProvider(this.dir);
  final String dir;

  @override
  Future<String?> getApplicationSupportPath() async => dir;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tmp = await Directory.systemTemp.createTemp('bnb-ua-test');
    PathProviderPlatform.instance = _MockPathProvider(tmp.path);
    await AppStorage.init();
  });
  tearDown(() async {
    if (await tmp.exists()) await tmp.delete(recursive: true);
  });

  test('direct RPC client sends NO User-Agent header at all', () async {
    // The widget-test binding replaces HttpOverrides with a mock that blocks
    // real sockets (all requests 400). Lift it for this test only — we talk to
    // a loopback server we control, and restore the binding's override after.
    final savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? seenUserAgent;
    var gotRequest = false;
    server.listen((request) {
      gotRequest = true;
      seenUserAgent = request.headers.value('user-agent');
      request.response
        ..statusCode = 200
        ..write('{"jsonrpc":"2.0","id":1,"result":"0x1"}');
      request.response.close();
    });

    final client = createRpcClient();
    try {
      final response = await client.get(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      expect(response.statusCode, 200);
      expect(gotRequest, isTrue);
      expect(
        seenUserAgent,
        isNull,
        reason: 'the dart:io default "Dart/x.y (dart:io)" fingerprint must not be sent',
      );
    } finally {
      client.close();
      await server.close(force: true);
      HttpOverrides.global = savedOverrides;
    }
  });

  test('uninitialized network settings fail closed', () async {
    AppStorage.resetPreferencesForTest();
    final client = createRpcClient();
    try {
      await expectLater(
        client.get(Uri.parse('https://example.invalid/')),
        throwsStateError,
      );
    } finally {
      client.close();
    }
  });

  test('cold mode blocks existing global and per-node clients before a socket opens', () async {
    final savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    var count = 0;
    server.listen((request) {
      count++;
      request.response.write('ok');
      request.response.close();
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}/');
    final global = createRpcClient();
    final node = createClientForNode(
      RpcNode(label: 'local', url: url.toString()),
    );
    try {
      expect((await global.get(url)).statusCode, 200);
      expect(count, 1);
      await AppStorage.setWalletMode(1);
      await expectLater(global.get(url), throwsStateError);
      await expectLater(node.get(url), throwsStateError);
      expect(count, 1);
      await AppStorage.setWalletMode(0);
      NetworkGate.enterCold();
      await expectLater(global.get(url), throwsStateError);
      await expectLater(
        probePublicIp(const GlobalProxyConfig.disabled()),
        throwsStateError,
      );
      await expectLater(
        probeProxyRoute(const GlobalProxyConfig.disabled(), url.toString()),
        throwsStateError,
      );
      expect(count, 1);
    } finally {
      NetworkGate.coldOrTransitioning = false;
      global.close();
      node.close();
      await server.close(force: true);
      HttpOverrides.global = savedOverrides;
    }
  });

  test('cold transition closes an in-flight wallet HTTP request', () async {
    final savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = Completer<void>();
    var count = 0;
    server.listen((request) {
      count++;
      if (count == 1) {
        received.complete();
        // Hold the response open until the wallet client is closed.
      } else {
        request.response.write('ok');
        request.response.close();
      }
    });
    final client = createRpcClient();
    try {
      final response = client.get(
        Uri.parse('http://127.0.0.1:${server.port}/'),
      );
      final rejected = expectLater(response, throwsA(anything));
      await received.future.timeout(const Duration(seconds: 5));
      NetworkGate.enterCold();
      await rejected.timeout(const Duration(seconds: 5));
      NetworkGate.coldOrTransitioning = false;
      final fresh = createRpcClient();
      try {
        expect(
          (await fresh.get(Uri.parse('http://127.0.0.1:${server.port}/')))
              .statusCode,
          200,
        );
      } finally {
        fresh.close();
      }
    } finally {
      NetworkGate.coldOrTransitioning = false;
      client.close();
      await server.close(force: true);
      HttpOverrides.global = savedOverrides;
    }
  });

  test('cold transition closes an in-flight per-node request', () async {
    final savedOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = Completer<void>();
    server.listen((request) {
      if (!received.isCompleted) received.complete();
    });
    final url = Uri.parse('http://127.0.0.1:${server.port}/');
    final client = createClientForNode(
      RpcNode(label: 'local', url: url.toString()),
    );
    try {
      final rejected = expectLater(client.get(url), throwsA(anything));
      await received.future.timeout(const Duration(seconds: 5));
      NetworkGate.enterCold();
      await rejected.timeout(const Duration(seconds: 5));
    } finally {
      NetworkGate.coldOrTransitioning = false;
      client.close();
      await server.close(force: true);
      HttpOverrides.global = savedOverrides;
    }
  });
}
