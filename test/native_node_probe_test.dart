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
  test('Esplora node probe reads the tip height', () async {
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
  });

  test('Tron node probe reads getnowblock', () async {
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
  });

  test('TON node probe reads getMasterchainInfo', () async {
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
  });
}
