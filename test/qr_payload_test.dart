import 'package:flutter_test/flutter_test.dart';

import 'package:bnb_wallet_gui/qr_payload.dart';
import 'package:bnb_wallet_gui/wallet_core.dart';

const _address = '0x115b527ce6cb943286dee1503e7645b0d021cc0c';

void main() {
  test('a plain EVM address is accepted', () {
    final parsed = parseQrRecipient(_address);
    expect(parsed?.address, WalletCore.checksumAddress(_address));
    expect(parsed?.chainId, isNull);
    expect(parsed?.amountRaw, isNull);
  });

  test('an EIP-681 payment URI carries chain and native value', () {
    final parsed = parseQrRecipient(
      'ethereum:$_address@56?value=1000000000000000000',
    );
    expect(parsed?.address.toLowerCase(), _address);
    expect(parsed?.chainId, 56);
    expect(parsed?.amountRaw, BigInt.parse('1000000000000000000'));
  });

  test('a pay- URI and hex value are accepted', () {
    final parsed = parseQrRecipient('ethereum:pay-$_address@1?value=0x10');
    expect(parsed?.chainId, 1);
    expect(parsed?.amountRaw, BigInt.from(16));
  });

  test(
    'a link with an address query is accepted, but arbitrary text is not',
    () {
      expect(
        parseQrRecipient('https://example.test/pay?address=$_address')?.address
            .toLowerCase(),
        _address,
      );
      expect(parseQrRecipient('hello wallet'), isNull);
      expect(parseQrRecipient('ethereum:not-an-address'), isNull);
    },
  );
}
