import 'package:flutter/material.dart';
import 'package:bnb_wallet_gui/networks.dart';
import 'package:bnb_wallet_gui/screens/native_home_card.dart';
import 'package:bnb_wallet_gui/screens/native_swap_page.dart';
import 'package:bnb_wallet_gui/models.dart';
import 'package:bnb_wallet_gui/net/native_node_log.dart';
import 'package:bnb_wallet_gui/solana/solana_service.dart';
import 'package:bnb_wallet_gui/solana/solana_wallet.dart';
import 'package:bnb_wallet_gui/ton/ton_service.dart';
import 'package:bnb_wallet_gui/ton/ton_wallet.dart';
import 'package:bnb_wallet_gui/tron/tron_service.dart';
import 'package:bnb_wallet_gui/tron/tron_wallet.dart';
import 'package:bnb_wallet_gui/utxo/utxo_network.dart';
import 'package:bnb_wallet_gui/utxo/utxo_service.dart';
import 'package:bnb_wallet_gui/xrp/xrp_service.dart';
import 'package:bnb_wallet_gui/xrp/xrp_wallet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  testWidgets('native Home log updates for the selected chain', (tester) async {
    NativeNodeLog.instance.clear();
    final network = WalletNetworks.all.firstWhere((item) => item.isUtxo);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NativeHomeNodeLog(network: network)),
      ),
    );
    expect(find.text('No node requests yet.'), findsOneWidget);
    NativeNodeLog.instance.add(
      chain: network.utxo!.key,
      method: 'tip height',
      latencyMs: 42,
      ok: true,
    );
    await tester.pump();
    expect(find.text('tip height'), findsOneWidget);
    expect(find.text('42 ms'), findsOneWidget);
    NativeNodeLog.instance.clear();
  });

  testWidgets('unsupported native swap is clearly identified', (tester) async {
    final network = WalletNetworks.all.firstWhere((item) => item.isUtxo);
    await tester.pumpWidget(
      MaterialApp(home: NativeSwapPage(network: network)),
    );
    expect(
      find.text('Swaps are not available for this network yet.'),
      findsOneWidget,
    );
  });

  test('native probe URL validation only permits secure or loopback hosts', () {
    expect(nativeProbeUrlAllowed('https://example.com'), isTrue);
    expect(nativeProbeUrlAllowed('http://localhost:1234'), isTrue);
    expect(nativeProbeUrlAllowed('http://127.0.0.1:1234'), isTrue);
    expect(nativeProbeUrlAllowed('http://localhost.example.com'), isFalse);
    expect(nativeProbeUrlAllowed('http://127.0.0.1.example.com'), isFalse);
    expect(nativeProbeUrlAllowed('https://user:pass@example.com'), isFalse);
    expect(nativeProbeUrlAllowed('https://169.254.169.254'), isFalse);
  });

  test('Esplora node probe reads the tip height', () async {
    NativeNodeLog.instance.clear();
    final client = MockClient((request) async {
      expect(request.url.path, '/api/blocks/tip/height');
      return http.Response('800000', 200);
    });
    final probe = await UtxoService(
      client: client,
      killSwitch: () => false,
    ).testNode(UtxoNetworks.btcMainnet);
    expect(probe.height, 800000);
    expect(probe.endpoint, UtxoNetworks.btcMainnet.indexerBase);
    expect(probe.latencyMs, greaterThanOrEqualTo(0));
    final entry = NativeNodeLog.instance
        .forChain(UtxoNetworks.btcMainnet.key)
        .single;
    expect(entry.method, 'tip height');
    expect(entry.ok, isTrue);
    expect(entry.latencyMs, greaterThanOrEqualTo(0));
  });

  test('BlockCypher node probe reads the chain height', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), UtxoNetworks.dogeMainnet.indexerBase);
      return http.Response('{"height": 5000000, "name": "DOGE.main"}', 200);
    });
    final probe = await UtxoService(
      client: client,
      killSwitch: () => false,
    ).testNode(UtxoNetworks.dogeMainnet);
    expect(probe.height, 5000000);
  });

  test('native node probe respects the kill switch', () async {
    final client = MockClient((request) async {
      fail('the kill switch must prevent the request');
    });
    await expectLater(
      UtxoService(
        client: client,
        killSwitch: () => true,
      ).testNode(UtxoNetworks.btcMainnet),
      throwsA(isA<UtxoServiceException>()),
    );
  });

  test('XRP node probe uses server_info', () async {
    NativeNodeLog.instance.clear();
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.body, contains('server_info'));
      return http.Response('{"result":{"info":{"server_state":"full"}}}', 200);
    });
    final service = XrpService(network: XrpNetworks.mainnet, client: client);
    addTearDown(service.dispose);
    final probe = await service.testNode();
    expect(probe.serverState, 'full');
    expect(probe.endpoint, XrpNetworks.mainnet.rpcUrl);
    final entry = NativeNodeLog.instance
        .forChain(XrpNetworks.mainnet.key)
        .single;
    expect(entry.method, 'server_info');
    expect(entry.ok, isTrue);
  });

  test('Tron node probe reads getnowblock', () async {
    NativeNodeLog.instance.clear();
    final client = MockClient((request) async {
      expect(request.url.path, '/wallet/getnowblock');
      return http.Response(
        '{"blockID":"0000000005497713fad23bbe02a564d2c45d8a45e5c94ddbc94e6602ad55e22d",'
        '"block_header":{"raw_data":{"number":88700691,'
        '"timestamp":1796776653000}}}',
        200,
      );
    });
    final service = TronService(
      network: TronNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final probe = await service.testNode();
    expect(probe.blockNumber, 88700691);
    expect(probe.endpoint, TronNetworks.mainnet.rpcUrl);
    expect(probe.latencyMs, greaterThanOrEqualTo(0));
    final entry = NativeNodeLog.instance
        .forChain(TronNetworks.mainnet.key)
        .single;
    expect(entry.method, 'getnowblock');
    expect(entry.ok, isTrue);
  });

  test('TON node probe reads getMasterchainInfo', () async {
    NativeNodeLog.instance.clear();
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.body, contains('getMasterchainInfo'));
      return http.Response(
        '{"ok":true,"result":{"last":{"seqno":110621167}}}',
        200,
      );
    });
    final service = TonService(
      network: TonNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final probe = await service.testNode();
    expect(probe.blockSeqno, 110621167);
    expect(probe.endpoint, TonNetworks.mainnet.rpcUrl);
    expect(probe.latencyMs, greaterThanOrEqualTo(0));
    final entry = NativeNodeLog.instance
        .forChain(TonNetworks.mainnet.key)
        .single;
    expect(entry.method, 'getMasterchainInfo');
    expect(entry.ok, isTrue);
  });

  test('Solana node probe records getHealth', () async {
    NativeNodeLog.instance.clear();
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.body, contains('getHealth'));
      return http.Response('{"jsonrpc":"2.0","result":"ok"}', 200);
    });
    final service = SolanaService(
      network: SolanaNetworks.mainnet,
      client: client,
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final probe = await service.testNode();
    expect(probe.latencyMs, greaterThanOrEqualTo(0));
    final entry = NativeNodeLog.instance
        .forChain(SolanaNetworks.mainnet.key)
        .single;
    expect(entry.method, 'getHealth');
    expect(entry.ok, isTrue);
  });

  test('failed native request is recorded as a failure', () async {
    NativeNodeLog.instance.clear();
    final service = UtxoService(
      client: MockClient((_) async => http.Response('down', 503)),
      killSwitch: () => false,
    );
    await expectLater(
      service.testNode(UtxoNetworks.btcMainnet),
      throwsA(isA<UtxoServiceException>()),
    );
    final entry = NativeNodeLog.instance
        .forChain(UtxoNetworks.btcMainnet.key)
        .single;
    expect(entry.method, 'tip height');
    expect(entry.ok, isFalse);
  });

  test('native node log is a 100-entry chain-scoped ring buffer', () {
    final log = NativeNodeLog.instance;
    log.clear();
    var notifications = 0;
    void listener() => notifications++;
    log.addListener(listener);
    addTearDown(() => log.removeListener(listener));
    for (var i = 0; i < 105; i++) {
      log.add(
        chain: 'btc-mainnet',
        method: 'm$i',
        latencyMs: i,
        ok: i.isEven,
        timestamp: DateTime.fromMillisecondsSinceEpoch(i * 1000),
      );
    }
    expect(log.entries.length, NativeNodeLog.maxEntries);
    expect(log.entries.first.method, 'm5');
    expect(log.entries.last.method, 'm104');
    final recent = log.forChain('btc-mainnet', limit: 10);
    expect(recent, hasLength(10));
    expect(recent.first.method, 'm104');
    expect(recent.last.method, 'm95');
    expect(notifications, 105);
    log.add(
      chain: 'xrp-mainnet',
      method: 'server_info',
      latencyMs: 4,
      ok: true,
    );
    expect(log.forChain('xrp-mainnet'), hasLength(1));
    log.clearChain('btc-mainnet');
    expect(log.forChain('btc-mainnet'), isEmpty);
    expect(log.forChain('xrp-mainnet'), hasLength(1));
    log.clear();
    expect(log.entries, isEmpty);
  });

  test('speed-test summary uses only successful samples', () {
    final full = NativeSpeedTestSummary.fromLatencies([
      120,
      80,
      200,
    ], attempts: 3);
    expect(full.successes, 3);
    expect(full.minMs, 80);
    expect(full.avgMs, 133);
    expect(full.maxMs, 200);
    expect(full.allSucceeded, isTrue);

    final partial = NativeSpeedTestSummary.fromLatencies([90], attempts: 3);
    expect(partial.successes, 1);
    expect(partial.minMs, 90);
    expect(partial.avgMs, 90);
    expect(partial.maxMs, 90);
    expect(partial.allSucceeded, isFalse);

    final none = NativeSpeedTestSummary.fromLatencies(const [], attempts: 3);
    expect(none.successes, 0);
    expect(none.minMs, isNull);
    expect(none.avgMs, isNull);
    expect(none.maxMs, isNull);
  });
}
