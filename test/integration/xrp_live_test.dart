@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'package:bnb_wallet_gui/xrp/xrp_service.dart';
import 'package:bnb_wallet_gui/xrp/xrp_wallet.dart';

void main() {
  test('live XRPL mainnet account info and fees', () async {
    final service = XrpService(
      network: XrpNetworks.mainnet,
      client: http.Client(),
    );
    try {
      final info = await service.accountInfo(
        'rHb9CJAWyB4rj91VRWn96DkukG4bwdtyTh',
      );
      expect(info.exists, isTrue);
      expect(info.balanceDrops, greaterThan(BigInt.zero));
      final fees = await service.fees();
      expect(fees.openFeeDrops, greaterThan(BigInt.zero));
      expect(fees.baseReserveDrops, greaterThan(BigInt.zero));
    } finally {
      service.dispose();
    }
  });
}
