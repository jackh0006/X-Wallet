import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:bnb_wallet_gui/net/privacy_client.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final random = Random(419);
  final generated = List.generate(6, (index) {
    final bytes = List<int>.generate(
      1 + random.nextInt(40),
      (_) => 97 + random.nextInt(26),
    );
    return ('generated hostname $index', 3, [bytes.length, ...bytes]);
  });
  for (final (scenario, replyType, address) in [
    ('IPv4', 1, List.filled(4, 0)),
    ('IPv6', 4, List.filled(16, 0)),
    ('complete hostname', 3, [9, ...ascii.encode('localhost')]),
    ('hostname type alone', 3, <int>[]),
    ...generated,
  ]) {
    test(
      'wallet SOCKS transport handles $scenario in the bound address reply',
      () async {
        final overrides = HttpOverrides.current;
        HttpOverrides.global = null;
        addTearDown(() => HttpOverrides.global = overrides);
        final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(server.close);
        SharedPreferences.setMockInitialValues({
          'proxy_type': 'socks5h',
          'proxy_host': '127.0.0.1',
          'proxy_port': server.port,
        });
        AppStorage.resetPreferencesForTest();
        await AppStorage.init();

        // A numeric proxy and reserved destination keep the fixture local.
        const name = 'wallet-test.invalid';
        var applicationBytes = 0;
        final served = server.first.then((socket) async {
          var stage = 0;
          final bytes = <int>[];
          try {
            await for (final chunk in socket) {
              bytes.addAll(chunk);
              if (stage == 0 && bytes.length >= 3) {
                expect(bytes, [5, 1, 0]);
                socket.add([5, 0]);
                stage++;
                bytes.clear();
              } else if (stage == 1 && bytes.length >= 7 + name.length) {
                expect(bytes, [
                  5,
                  1,
                  0,
                  3,
                  name.length,
                  ...ascii.encode(name),
                  0,
                  80,
                ]);
                // In the truncated case the proxy waits indefinitely. The
                // client must reject ATYP before it reads a name or port.
                socket.add([
                  5,
                  0,
                  0,
                  replyType,
                  ...address,
                  if (address.isNotEmpty) ...[0, 0],
                ]);
                stage++;
                bytes.clear();
              } else if (stage == 2) {
                applicationBytes += chunk.length;
                if (ascii.decode(bytes).contains('\r\n\r\n')) {
                  socket.write(
                    'HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok',
                  );
                  await socket.flush();
                  break;
                }
              }
            }
            expect(stage, 2);
          } finally {
            socket.destroy();
          }
        });

        final client = createRpcClient();
        addTearDown(client.close);
        final request = client
            .get(Uri.parse('http://$name/'))
            .timeout(const Duration(seconds: 5));
        if (replyType == 3) {
          await expectLater(
            request,
            throwsA(
              predicate(
                (e) => e.toString().contains('SOCKS5 hostname reply refused'),
              ),
            ),
          );
        } else {
          expect((await request).body, 'ok');
        }
        await served.timeout(const Duration(seconds: 5));
        expect(applicationBytes, replyType == 3 ? isZero : greaterThan(0));
      },
    );
  }
}
