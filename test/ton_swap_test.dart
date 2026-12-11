import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BigRational, BytesUtils, Ed25519Verifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ton_dart/ton_dart.dart' hide TonAccount;

import 'package:bnb_wallet_gui/net/native_node_log.dart';
import 'package:bnb_wallet_gui/ton/ton_service.dart';
import 'package:bnb_wallet_gui/ton/ton_swap.dart';
import 'package:bnb_wallet_gui/ton/ton_token.dart';
import 'package:bnb_wallet_gui/ton/ton_wallet.dart';

const _userAddress = 'EQDnHytfNeXNUvfdRx41nlsVqT_DuI_WvFzMrNnVr7n8hWAO';
const _nativeVault = 'EQDa4VOnTYlLvDJ0gZjNYm5PXfSmmtL6Vs6A_CZEtXCNICq_';
const _usdtVault = 'EQAYqo4u7VF0fa4DPAebk4g9lBytj2VFny7pzXR0trjtXQaO';
const _pool = 'EQA-X_yo3fzzbDbJ_0bzFWKqtRuZFIRa1sJsveZJ1YpViO3r';
const _usdtMaster = 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs';
const _userUsdtWallet = 'EQCf5YvcUNUcC46K8XONsrj9O-RAlWwWaq2lDxrOF6c95WoG';

const _nativeBody =
    'te6cckEBAgEAYQABa+oGGF0AAAAAAAAAAEO5rKAIAHy/+VG7+ebYbZP+jeYqxVVqNzIpCLWthNl7zJOrFKsQML1xxAEAS3E/swCAHOPla+a8uape+6jjxrPLYrUn+HcR+teLmZWbOrX3P5Ch4F2VVQ==';
const _nativeBodyHash =
    'df9b6ad61a2e501b4123f6dc9d0e18837c24327b03486f657da1171fec983154';
const _nativeExternal =
    'te6cckECAwEAAQkAAeGIAc4+Vr5ry5ql77qOPGs8titSf4dxH614uZlZs6tfc/kKAtJ/1eNHPLgsv8Kj5rTKyaBEHJPVi0TVbR2pG6hm78kNbkmQGmd11FzRvcjjzsX0ytLD/YYhRtHF5BPnCrNWcDFNTRi7if2YAAAAADgADAEB02IAbXCp06bEpd4ZOkDMZrE3J676U01pfStnQH4TIlq4RpAiVAvkAAAAAAAAAAAAAAAAAADqBhhdAAAAAAAAAABDuaygCAB8v/lRu/nm2G2T/o3mKsVVajcyKQi1rYTZe8yTqxSrEDC9ccQCAEtxP7MAgBzj5WvmvLmqXvuo48azy2K1J/h3EfrXi5mVmzq19z+QoQn56gs=';
const _nativeExternalHash =
    '350399a5fdc77a5490987e6613062cb030fafedbf8639bc440136ed70f88eb55';
const _jettonPayload =
    'te6cckEBAgEAVgABVeOg1IKAB8v/lRu/nm2G2T/o3mKsVVajcyKQi1rYTZe8yTqxSrEESyI/wEABAEtxP7MAgBzj5WvmvLmqXvuo48azy2K1J/h3EfrXi5mVmzq19z+QodUz5ig=';
const _jettonPayloadHash =
    '12ea98ee2f1b7e87b4f7d31844318171c2a5ca60a964e368f1f4ca85043c13d2';
const _jettonBody =
    'te6cckEBAwEAsAABrg+KfqUAAAAAAAAAADD0JAgAMVUcXdqi6PtcBngPNycQeyg5Wx7Kiz5d05ro6W1x2rsAOcfK1815c1S991HHjWeWxWpP8O4j9a8XMys2dWvufyFIHc1lAQEBVeOg1IKAB8v/lRu/nm2G2T/o3mKsVVajcyKQi1rYTZe8yTqxSrEESyI/wEACAEtxP7MAgBzj5WvmvLmqXvuo48azy2K1J/h3EfrXi5mVmzq19z+QocC1Odg=';
const _jettonBodyHash =
    '12f79f8c2930000cac04eea621efc4f4f06db5bf9e2a1ab54af87103bfa4845e';
const _jettonExternal =
    'te6cckECBQEAAVsAAeGIAc4+Vr5ry5ql77qOPGs8titSf4dxH614uZlZs6tfc/kKANOeKtB9NEVNo7GOiLp7omePujlX1uTDg62J3jrOm+NkpU1jFH5ZpBW/JCPNmgqhApTq5GQM98xpZoi26rFC+DFNTRi7if2YAAAAADgADAEBaGIAT/LF7ihqjgXHRXi5xtlcfp3yIEq2CzVW0oeNZwvTnvKgjw0YAAAAAAAAAAAAAAAAAAECAa4Pin6lAAAAAAAAAAAw9CQIADFVHF3aouj7XAZ4DzcnEHsoOVseyos+XdOa6Oltcdq7ADnHytfNeXNUvfdRx41nlsVqT/DuI/WvFzMrNnVr7n8hSB3NZQEDAVXjoNSCgAfL/5Ubv55thtk/6N5irFVWo3MikIta2E2XvMk6sUqxBEsiP8BABABLcT+zAIAc4+Vr5ry5ql77qOPGs8titSf4dxH614uZlZs6tfc/kKE9zgCw';
const _jettonExternalHash =
    '42a19dcf6b9fbead90f5a4a6763e97ece5b66b1547dfa4102d0a5a2368dba27c';

void main() {
  final account = TonWallet.fromPrivateKeyBytes(
    privateKey: List<int>.generate(32, (i) => i + 1),
    network: TonNetworks.mainnet,
  );
  final usdt = TonSwapAsset.fromToken(defaultTonTokens.single);

  test('DeDust native body and external BOC match @ton/ton fixture', () {
    expect(account.bounceableAddress, _userAddress);
    final body = TonDedust.nativeSwapBody(
      amount: BigInt.from(1000000000),
      pool: _pool,
      limit: BigInt.from(775964),
      deadline: 1900000000,
      recipient: account.address,
    );
    expect(body.toBase64(), _nativeBody);
    expect(BytesUtils.toHexString(body.hash()), _nativeBodyHash);
    final plan = TonWallet.buildInternalMessage(
      from: account,
      destination: _nativeVault,
      amountNano: BigInt.from(1250000000),
      body: body,
      seqno: 7,
      active: true,
      validUntil: 1900000000,
      sendMode: 1,
      bounce: true,
    );
    expect(plan.internalBodyBase64, _nativeBody);
    expect(plan.internalBodyHashHex, _nativeBodyHash);
    expect(plan.bocBase64, _nativeExternal);
    expect(plan.externalHashHex, _nativeExternalHash);
    expect(
      Ed25519Verifier.fromKeyBytes(
        account.publicKey,
      ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
      isTrue,
    );

    final tamperedBody = TonDedust.nativeSwapBody(
      amount: BigInt.from(1000000000),
      pool: _pool,
      limit: BigInt.from(700000),
      deadline: 1900000000,
      recipient: account.address,
    );
    final tampered = TonWallet.buildInternalMessage(
      from: account,
      destination: _nativeVault,
      amountNano: BigInt.from(1250000000),
      body: tamperedBody,
      seqno: 7,
      active: true,
      validUntil: 1900000000,
      sendMode: 1,
      bounce: true,
    );
    expect(tampered.externalHashHex, isNot(plan.externalHashHex));
    expect(
      Ed25519Verifier.fromKeyBytes(account.publicKey).verify(
        BytesUtils.fromHexString(tampered.signingHashHex),
        plan.signature,
      ),
      isFalse,
    );
  });

  test(
    'DeDust jetton payload, transfer body and BOC match @ton/ton fixture',
    () {
      final payload = TonDedust.jettonSwapPayload(
        pool: _pool,
        limit: BigInt.from(1260535744),
        deadline: 1900000000,
        recipient: account.address,
      );
      expect(payload.toBase64(), _jettonPayload);
      expect(BytesUtils.toHexString(payload.hash()), _jettonPayloadHash);
      final plan = TonWallet.buildJettonTransfer(
        from: account,
        jettonMaster: _usdtMaster,
        senderJettonWallet: _userUsdtWallet,
        destinationOwner: _usdtVault,
        amount: BigInt.from(1000000),
        attachedTon: BigInt.from(300000000),
        forwardTonAmount: BigInt.from(250000000),
        seqno: 7,
        active: true,
        validUntil: 1900000000,
        sendMode: 1,
        forwardPayload: payload,
      );
      expect(plan.message.internalBodyBase64, _jettonBody);
      expect(plan.message.internalBodyHashHex, _jettonBodyHash);
      expect(plan.message.bocBase64, _jettonExternal);
      expect(plan.message.externalHashHex, _jettonExternalHash);
      expect(
        Ed25519Verifier.fromKeyBytes(account.publicKey).verify(
          BytesUtils.fromHexString(plan.message.signingHashHex),
          plan.message.signature,
        ),
        isTrue,
      );
    },
  );

  test(
    'DeDust quote parses get-methods, min received and price impact',
    () async {
      NativeNodeLog.instance.clear();
      final service = TonService(
        network: TonNetworks.mainnet,
        client: _dedustClient(),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final quote = await service.quoteDedust(
        owner: account.address,
        input: TonSwapAsset.native,
        output: usdt,
        amountIn: BigInt.from(1000000000),
        slippageBps: 50,
      );
      expect(quote.amountOut, BigInt.from(783803));
      expect(quote.amountOutMin, BigInt.from(779883));
      expect(quote.pool, _pool);
      expect(quote.inputVault, _nativeVault);
      expect(quote.userJettonWallet, isNull);
      expect(quote.reserveIn, BigInt.parse('255640313452230'));
      expect(quote.reserveOut, BigInt.parse('200573104020'));
      expect(quote.feeNumerator, 1);
      expect(quote.feeDenominator, 1000);
      expect(quote.priceImpact, isNotNull);
      expect(quote.priceImpact!.toDouble(), closeTo(0.0000044233, 1e-9));
      expect(quote.attachedTon, BigInt.from(1250000000));
      expect(quote.messageCount, 1);
      expect(quote.rate.toDouble(), closeTo(0.783803, 1e-9));
      final log = NativeNodeLog.instance.forChain(TonNetworks.mainnet.key);
      expect(log.any((entry) => entry.method == 'estimate_swap_out'), isTrue);
      expect(log.every((entry) => entry.ok), isTrue);

      final reverse = await service.quoteDedust(
        owner: account.address,
        input: usdt,
        output: TonSwapAsset.native,
        amountIn: BigInt.from(1000000),
        slippageBps: 50,
      );
      expect(reverse.amountOut, BigInt.from(1273268429));
      expect(reverse.amountOutMin, BigInt.from(1266902086));
      expect(reverse.inputVault, _usdtVault);
      expect(
        BytesUtils.toHexString(
          TonWallet.parseAddress(
            reverse.userJettonWallet!,
            TonNetworks.mainnet,
          ).hash,
        ),
        BytesUtils.toHexString(
          TonWallet.parseAddress(_userUsdtWallet, TonNetworks.mainnet).hash,
        ),
      );
      expect(reverse.attachedTon, BigInt.from(300000000));
      expect(reverse.forwardTon, BigInt.from(250000000));
      expect(reverse.messageCount, 1);
      expect(reverse.rate.toDouble(), closeTo(1.273268429, 1e-9));
    },
  );

  test(
    'quote guards null minimum and prepare rejects a tampered pool',
    () async {
      final service = TonService(
        network: TonNetworks.mainnet,
        client: _dedustClient(),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      await expectLater(
        service.quoteDedust(
          owner: account.address,
          input: TonSwapAsset.native,
          output: usdt,
          amountIn: BigInt.from(1),
          slippageBps: 10000,
        ),
        throwsA(isA<TonServiceException>()),
      );
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final quote = TonDedustQuote(
        input: TonSwapAsset.native,
        output: usdt,
        amountIn: BigInt.from(1000000000),
        amountOut: BigInt.from(783803),
        amountOutMin: BigInt.from(779883),
        slippageBps: 50,
        deadline: now + 1200,
        pool: _usdtVault,
        inputVault: _nativeVault,
        userJettonWallet: null,
        reserveIn: BigInt.parse('255640313452230'),
        reserveOut: BigInt.parse('200573104020'),
        feeNumerator: 1,
        feeDenominator: 1000,
        priceImpact: BigRational.zero,
      );
      await expectLater(
        service.prepareDedustSwap(from: account, quote: quote),
        throwsA(isA<TonServiceException>()),
      );
    },
  );

  test('prepareDedustSwap builds a signed native vault message', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: _prepareClient(account),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final quote = TonDedustQuote(
      input: TonSwapAsset.native,
      output: usdt,
      amountIn: BigInt.from(1000000000),
      amountOut: BigInt.from(783803),
      amountOutMin: BigInt.from(779883),
      slippageBps: 50,
      deadline: now + 1200,
      pool: _pool,
      inputVault: _nativeVault,
      userJettonWallet: null,
      reserveIn: BigInt.parse('255640313452230'),
      reserveOut: BigInt.parse('200573104020'),
      feeNumerator: 1,
      feeDenominator: 1000,
      priceImpact: BigRational.zero,
    );
    final plan = await service.prepareDedustSwap(from: account, quote: quote);
    final expectedBody = TonDedust.nativeSwapBody(
      amount: quote.amountIn,
      pool: quote.pool,
      limit: quote.amountOutMin,
      deadline: quote.deadline,
      recipient: account.address,
    );
    expect(plan.internalBodyBase64, expectedBody.toBase64());
    expect(plan.destination, startsWith('EQ'));
    expect(plan.amountNano, BigInt.from(1250000000));
    expect(plan.signature.length, 64);
    expect(
      Ed25519Verifier.fromKeyBytes(
        account.publicKey,
      ).verify(BytesUtils.fromHexString(plan.signingHashHex), plan.signature),
      isTrue,
    );
  });

  test(
    'native swap body pins exact input, minimum, deadline and owner',
    () async {
      final service = TonService(
        network: TonNetworks.mainnet,
        client: _prepareClient(account),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final quote = _nativeQuote(
        usdt,
        deadline: DateTime.now().millisecondsSinceEpoch ~/ 1000 + 600,
      );
      final plan = await service.prepareDedustSwap(from: account, quote: quote);
      expect(plan.destination, _nativeVault);
      expect(
        plan.amountNano,
        quote.amountIn + TonDedustContracts.nativeSwapGas,
      );
      final slice = Cell.fromBase64(plan.internalBodyBase64!).beginParse();
      expect(slice.loadUint(32), TonDedustContracts.nativeSwapOp);
      expect(slice.loadUint(64), 0);
      expect(slice.loadCoins(), quote.amountIn);
      final poolAddress = slice.loadAddress();
      expect(
        BytesUtils.toHexString(poolAddress.hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(_pool, TonNetworks.mainnet).hash,
        ),
      );
      expect(slice.loadBit(), isFalse);
      expect(slice.loadCoins(), quote.amountOutMin);
      expect(slice.loadMaybeRef(), isNull);
      final params = slice.loadRef().beginParse();
      expect(params.loadUint(32), quote.deadline);
      final recipient = params.loadAddress();
      expect(
        BytesUtils.toHexString(recipient.hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(account.address, TonNetworks.mainnet).hash,
        ),
      );
      expect(params.loadMaybeAddress(), isNull);
      expect(params.loadMaybeRef(), isNull);
      expect(params.loadMaybeRef(), isNull);
    },
  );

  test(
    'prepareDedustSwap wraps the swap in one TEP-74 jetton transfer',
    () async {
      final service = TonService(
        network: TonNetworks.mainnet,
        client: _prepareClient(account),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final quote = TonDedustQuote(
        input: usdt,
        output: TonSwapAsset.native,
        amountIn: BigInt.from(1000000),
        amountOut: BigInt.from(1273268429),
        amountOutMin: BigInt.from(1260535744),
        slippageBps: 50,
        deadline: now + 600,
        pool: _pool,
        inputVault: _usdtVault,
        userJettonWallet: _userUsdtWallet,
        reserveIn: BigInt.parse('200573104020'),
        reserveOut: BigInt.parse('255640313452230'),
        feeNumerator: 1,
        feeDenominator: 1000,
        priceImpact: BigRational.zero,
      );
      final plan = await service.prepareDedustSwap(from: account, quote: quote);
      expect(
        BytesUtils.toHexString(
          TonWallet.parseAddress(plan.destination, TonNetworks.mainnet).hash,
        ),
        BytesUtils.toHexString(
          TonWallet.parseAddress(_userUsdtWallet, TonNetworks.mainnet).hash,
        ),
      );
      expect(plan.amountNano, TonDedustContracts.jettonMessageValue);
      final slice = Cell.fromBase64(plan.internalBodyBase64!).beginParse();
      expect(slice.loadUint(32), TonDedustContracts.jettonTransferOp);
      expect(slice.loadUint(64), 0);
      expect(slice.loadCoins(), quote.amountIn);
      expect(
        BytesUtils.toHexString(slice.loadAddress().hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(_usdtVault, TonNetworks.mainnet).hash,
        ),
      );
      expect(
        BytesUtils.toHexString(slice.loadAddress().hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(account.address, TonNetworks.mainnet).hash,
        ),
      );
      expect(slice.loadMaybeRef(), isNull);
      expect(slice.loadCoins(), TonDedustContracts.jettonForwardGas);
      final payload = slice.loadMaybeRef()!;
      final payloadSlice = payload.beginParse();
      expect(payloadSlice.loadUint(32), TonDedustContracts.jettonSwapOp);
      expect(
        BytesUtils.toHexString(payloadSlice.loadAddress().hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(_pool, TonNetworks.mainnet).hash,
        ),
      );
      expect(payloadSlice.loadBit(), isFalse);
      expect(payloadSlice.loadCoins(), quote.amountOutMin);
      expect(payloadSlice.loadMaybeRef(), isNull);
      final params = payloadSlice.loadRef().beginParse();
      expect(params.loadUint(32), quote.deadline);
      expect(
        BytesUtils.toHexString(params.loadAddress().hash),
        BytesUtils.toHexString(
          TonWallet.parseAddress(account.address, TonNetworks.mainnet).hash,
        ),
      );
    },
  );

  test(
    'prepareDedustSwap rejects expired, zero and inflated minimums',
    () async {
      final service = TonService(
        network: TonNetworks.mainnet,
        client: MockClient((request) async => fail('no request allowed')),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      await expectLater(
        service.prepareDedustSwap(
          from: account,
          quote: _nativeQuote(usdt, deadline: now + 10),
        ),
        throwsA(isA<TonServiceException>()),
      );
      await expectLater(
        service.prepareDedustSwap(
          from: account,
          quote: _nativeQuote(
            usdt,
            deadline: now + 600,
            amountOutMin: BigInt.zero,
          ),
        ),
        throwsA(isA<TonServiceException>()),
      );
      await expectLater(
        service.prepareDedustSwap(
          from: account,
          quote: _nativeQuote(
            usdt,
            deadline: now + 600,
            amountOutMin: BigInt.from(783804),
          ),
        ),
        throwsA(isA<TonServiceException>()),
      );
    },
  );

  test('DeDust calls honour the kill switch', () async {
    final service = TonService(
      network: TonNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.quoteDedust(
        owner: account.address,
        input: TonSwapAsset.native,
        output: usdt,
        amountIn: BigInt.from(1000000000),
        slippageBps: 50,
      ),
      throwsA(isA<TonServiceException>()),
    );
  });
}

http.Client _dedustClient() => MockClient((request) async {
  expect(request.url.path, contains('jsonRPC'));
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  if (body['method'] == 'getWalletInformation') {
    return _walletInfo();
  }
  if (body['method'] == 'getTransactions') {
    return _json({'ok': true, 'result': <dynamic>[]});
  }
  expect(body['method'], 'runGetMethod');
  final params = body['params'] as Map<String, dynamic>;
  final address = '${params['address']}';
  final method = '${params['method']}';
  final stack = params['stack'] as List? ?? const [];
  if (address == TonDedustContracts.factory) {
    if (method == 'get_vault_address') {
      final slice = (stack.first as List)[1] as String;
      return _runResult([
        _cell(
          slice == _nativeAssetCell().toBase64()
              ? _addressCell(_nativeVault)
              : _addressCell(_usdtVault),
        ),
      ]);
    }
    if (method == 'get_pool_address') {
      return _runResult([_cell(_addressCell(_pool))]);
    }
  }
  if (address == _nativeVault && method == 'get_asset') {
    return _runResult([_cell(_nativeAssetCell())]);
  }
  if (address == _usdtVault && method == 'get_asset') {
    return _runResult([_cell(_jettonAssetCell(_usdtMaster))]);
  }
  if (address == _pool) {
    switch (method) {
      case 'get_assets':
        return _runResult([
          _cell(_nativeAssetCell()),
          _cell(_jettonAssetCell(_usdtMaster)),
        ]);
      case 'get_reserves':
        return _runResult([
          _num(BigInt.parse('255640313452230')),
          _num(BigInt.parse('200573104020')),
        ]);
      case 'get_trade_fee':
        return _runResult([_num(1), _num(1000)]);
      case 'estimate_swap_out':
        final asset = (stack.first as List)[1] as String;
        final native = asset == _nativeAssetCell().toBase64();
        return _runResult([
          _cell(native ? _jettonAssetCell(_usdtMaster) : _nativeAssetCell()),
          _num(native ? 783803 : 1273268429),
          _num(native ? 1000000 : 1000),
        ]);
    }
  }
  if (address == _usdtMaster && method == 'get_wallet_address') {
    return _runResult([_cell(_addressCell(_userUsdtWallet))]);
  }
  fail('unexpected get-method $method on $address');
});

http.Client _prepareClient(TonAccount account) => MockClient((request) async {
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  final method = '${body['method']}';
  if (method == 'getWalletInformation') {
    return _walletInfo();
  }
  expect(method, 'runGetMethod');
  final params = body['params'] as Map<String, dynamic>;
  final address = '${params['address']}';
  final function = '${params['method']}';
  if (address == TonDedustContracts.factory && function == 'get_pool_address') {
    return _runResult([_cell(_addressCell(_pool))]);
  }
  if (address == TonDedustContracts.factory &&
      function == 'get_vault_address') {
    final stack = params['stack'] as List;
    final slice = (stack.first as List)[1] as String;
    final vault = slice == _nativeAssetCell().toBase64()
        ? _nativeVault
        : _usdtVault;
    return _runResult([_cell(_addressCell(vault))]);
  }
  if (address == _usdtMaster && function == 'get_wallet_address') {
    return _runResult([_cell(_addressCell(_userUsdtWallet))]);
  }
  final usdtWalletHash = BytesUtils.toHexString(
    TonWallet.parseAddress(_userUsdtWallet, TonNetworks.mainnet).hash,
  );
  if (function == 'get_wallet_data' && address.endsWith(usdtWalletHash)) {
    return _runResult([
      _num(BigInt.from(1000000000)),
      _cell(_addressCell(account.address)),
      _cell(_addressCell(_usdtMaster)),
    ]);
  }
  if (address == account.address && function == 'get_public_key') {
    return _runResult([
      _num(BigInt.parse(BytesUtils.toHexString(account.publicKey), radix: 16)),
    ]);
  }
  fail('unexpected prepare call $function on $address');
});

http.Response _walletInfo() => _json({
  'ok': true,
  'result': {
    'balance': '10000000000',
    'seqno': 7,
    'account_state': 'active',
    'wallet': true,
    'wallet_type': 'wallet v4 r2',
    'wallet_id': 698983191,
    'last_transaction_id': {'lt': '1', 'hash': '0' * 64},
  },
});

http.Response _runResult(List<List<dynamic>> stack) => _json({
  'ok': true,
  'result': {'exit_code': 0, 'stack': stack},
});

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);

List<dynamic> _cell(Cell cell) => [
  'cell',
  {'bytes': cell.toBase64()},
];

List<dynamic> _num(Object value) {
  final big = value is BigInt ? value : BigInt.from(value as int);
  return ['num', '0x${big.toRadixString(16)}'];
}

Cell _addressCell(String address) =>
    beginCell().storeAddress(TonAddress(address)).endCell();

Cell _nativeAssetCell() => beginCell().storeUint(0, 4).endCell();

Cell _jettonAssetCell(String master) {
  final address = TonAddress(master);
  return beginCell()
      .storeUint(1, 4)
      .storeInt(address.workchain.id, 8)
      .storeBuffer(address.hash)
      .endCell();
}

TonDedustQuote _nativeQuote(
  TonSwapAsset usdt, {
  required int deadline,
  BigInt? amountOutMin,
}) => TonDedustQuote(
  input: TonSwapAsset.native,
  output: usdt,
  amountIn: BigInt.from(1000000000),
  amountOut: BigInt.from(783803),
  amountOutMin: amountOutMin ?? BigInt.from(779883),
  slippageBps: 50,
  deadline: deadline,
  pool: _pool,
  inputVault: _nativeVault,
  userJettonWallet: null,
  reserveIn: BigInt.parse('255640313452230'),
  reserveOut: BigInt.parse('200573104020'),
  feeNumerator: 1,
  feeDenominator: 1000,
  priceImpact: BigRational.zero,
);
