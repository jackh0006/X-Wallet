@Tags(['integration'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:bnb_wallet_gui/xrp/xrp_service.dart';
import 'package:bnb_wallet_gui/xrp/xrp_wallet.dart';

const _fundedPhrase =
    'spawn have inflict celery market settle expand foil scrub august valid cactus';
const _destinationPhrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';

void main() {
  test('live XRPL testnet send signs, broadcasts and validates', () async {
    final network = XrpNetworks.testnet;
    final from = XrpWallet.derive(phrase: _fundedPhrase, network: network);
    final to = XrpWallet.derive(phrase: _destinationPhrase, network: network);
    final client = http.Client();
    final service = XrpService(network: network, client: client);
    try {
      final faucet = await client.post(
        Uri.parse('https://faucet.altnet.rippletest.net/accounts'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode({'destination': from.address}),
      );
      expect(
        faucet.statusCode,
        inInclusiveRange(200, 299),
        reason: faucet.body,
      );
      var info = XrpAccountInfo.empty(from.address);
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        info = await service.accountInfo(from.address);
        if (info.exists) break;
      }
      expect(info.exists, isTrue, reason: 'faucet did not fund the account');
      final prepared = await service.preparePayment(
        account: from,
        destinationInput: to.address,
        amountDrops: XrpWallet.parseXrp('1'),
      );
      final (hash, result) = await service.signAndSubmit(
        prepared: prepared,
        account: from,
      );
      expect(result.isSuccess, isTrue, reason: result.engineResultMessage);
      final validated = await service.waitValidated(hash);
      expect(validated, isNotNull, reason: 'no validated ledger result');
      expect(validated!.meta?.transactionResult, 'tesSUCCESS');
    } finally {
      service.dispose();
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
