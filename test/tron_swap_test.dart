import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart'
    show BytesUtils, QuickCrypto, TronVerifier;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:bnb_wallet_gui/tron/tron_service.dart';
import 'package:bnb_wallet_gui/tron/tron_swap.dart';
import 'package:bnb_wallet_gui/tron/tron_token.dart';
import 'package:bnb_wallet_gui/tron/tron_wallet.dart';

const _phrase =
    'abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon abandon about';
const _ownerHex = '41c8599111f29c1e1e061265b4af93ea1f274ad78a';
const _usdtHex = '41a614f803b6fd780986a42c78ec9c7f77e6ded13c';
const _wtrxHex = '41891cdb91d149f23b1a45d9c5ca78a88d0cb44c18';
const _routerHex = '416e0617948fe030a7e4970f8389d4ad295f249b7e';
const _factoryHex = '41689abaeeed3f0bb3585773192e23224cac25dd41';
const _pairHex = '413a10321a4e97a64d9376af42ec07d5fa50294b35';
const _usdt = 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t';
const _wtrx = 'TNUC9Qb1rRpS5CbWLmNMxXBjyFoydXjWFR';
const _router = 'TKzxdSv2FZKQrEqkKVgp5DcwEXBEKMg2Ax';
const _factory = 'TKWJdrQkqHisa1X8HUdHEfREvTzw4pMAaY';
const _pair = 'TFGDbUyP8xez44C76fin3bn3Ss6jugoUwJ';

const _reserveWtrx =
    '00000000000000000000000000000000000000000000000000008e1062a8f6f4';
const _reserveUsdt =
    '0000000000000000000000000000000000000000000000000000268ea415ebe5';
const _reserveTimestamp =
    '000000000000000000000000000000000000000000000000000000006b198e8f';

const _approveRawDataHex =
    '0a02c63922084d9e8e64f1104e9540c8c4f5dea5345aae01081f12a9010a31747970652e'
    '676f6f676c65617069732e636f6d2f70726f746f636f6c2e54726967676572536d617274'
    '436f6e747261637412740a1541c8599111f29c1e1e061265b4af93ea1f274ad78a121541'
    'a614f803b6fd780986a42c78ec9c7f77e6ded13c2244095ea7b300000000000000000000'
    '00006e0617948fe030a7e4970f8389d4ad295f249b7e0000000000000000000000000000'
    '00000000000000000000000000000000000170ee81f2dea534900180c2d72f';
const _approveTxId =
    'ec800e13348e5029c5dd94a89d173b18679c4ddc97ea1d9a103817584eb76f4a';

const _swapRawDataHex =
    '0a02c63f2208ce1f2f70835ca3974098d1f6dea5345ad402081f12cf020a31747970652e'
    '676f6f676c65617069732e636f6d2f70726f746f636f6c2e54726967676572536d617274'
    '436f6e74726163741299020a1541c8599111f29c1e1e061265b4af93ea1f274ad78a1215'
    '416e0617948fe030a7e4970f8389d4ad295f249b7e18c0843d22e4017ff36ab500000000'
    '00000000000000000000000000000000000000000000000000041ac80000000000000000'
    '000000000000000000000000000000000000000000000080000000000000000000000000'
    'c8599111f29c1e1e061265b4af93ea1f274ad78a00000000000000000000000000000000'
    '0000000000000000000000006b1995430000000000000000000000000000000000000000'
    '000000000000000000000002000000000000000000000000891cdb91d149f23b1a45d9c5'
    'ca78a88d0cb44c18000000000000000000000000a614f803b6fd780986a42c78ec9c7f77'
    'e6ded13c70f589f3dea534900180c6868f01';
const _swapTxId =
    'c248da370d57aaf4edcb26c178ef32f39bd91f244c21fefa6b14b144fd585e56';

const _getAmountsOutData =
    'd06ca61f00000000000000000000000000000000000000000000000000000000000f4240'
    '000000000000000000000000000000000000000000000000000000000000004000000000'
    '000000000000000000000000000000000000000000000000000000020000000000000000'
    '00000000891cdb91d149f23b1a45d9c5ca78a88d0cb44c18000000000000000000000000'
    'a614f803b6fd780986a42c78ec9c7f77e6ded13c';
const _approveData =
    '095ea7b30000000000000000000000006e0617948fe030a7e4970f8389d4ad295f249b7e'
    '00000000000000000000000000000000000000000000000000000000000f4240';
const _tokensForTokensData =
    '38ed173900000000000000000000000000000000000000000000000000000000000f4240'
    '00000000000000000000000000000000000000000000000000000000000dbba000000000'
    '000000000000000000000000000000000000000000000000000000a00000000000000000'
    '00000000c8599111f29c1e1e061265b4af93ea1f274ad78a000000000000000000000000'
    '000000000000000000000000000000006553f10000000000000000000000000000000000'
    '00000000000000000000000000000002000000000000000000000000a614f803b6fd7809'
    '86a42c78ec9c7f77e6ded13c000000000000000000000000891cdb91d149f23b1a45d9c5'
    'ca78a88d0cb44c18';
const _tokensForEthData =
    '18cbafe500000000000000000000000000000000000000000000000000000000000f4240'
    '00000000000000000000000000000000000000000000000000000000000dbba000000000'
    '000000000000000000000000000000000000000000000000000000a00000000000000000'
    '00000000c8599111f29c1e1e061265b4af93ea1f274ad78a000000000000000000000000'
    '000000000000000000000000000000006553f10000000000000000000000000000000000'
    '00000000000000000000000000000002000000000000000000000000a614f803b6fd7809'
    '86a42c78ec9c7f77e6ded13c000000000000000000000000891cdb91d149f23b1a45d9c5'
    'ca78a88d0cb44c18';
const _ethForTokensData =
    '7ff36ab50000000000000000000000000000000000000000000000000000000000041ac8'
    '000000000000000000000000000000000000000000000000000000000000008000000000'
    '0000000000000000c8599111f29c1e1e061265b4af93ea1f274ad78a0000000000000000'
    '00000000000000000000000000000000000000006553f100000000000000000000000000'
    '0000000000000000000000000000000000000002000000000000000000000000891cdb91'
    'd149f23b1a45d9c5ca78a88d0cb44c18000000000000000000000000a614f803b6fd7809'
    '86a42c78ec9c7f77e6ded13c';

void main() {
  final account = TronWallet.derive(
    phrase: _phrase,
    network: TronNetworks.mainnet,
  );
  final usdtToken = defaultTronTokens.single;
  final usdt = TronSwapAsset.fromToken(usdtToken);
  const wtrx = TronSwapAsset(
    symbol: 'WTRX',
    name: 'Wrapped TRX',
    contract: _wtrx,
    decimals: 6,
  );

  test(
    'SunSwap V2 router, factory and WTRX constants are the verified ones',
    () {
      expect(TronSwapContracts.router, _router);
      expect(TronSwapContracts.factory, _factory);
      expect(TronSwapContracts.wtrx, _wtrx);
      expect(TronSwapContracts.usdt, usdtToken.contract);
      expect(TronWallet.addressToHex41(_pair), _pairHex);
      expect(TronWallet.isValidAddress(TronSwapContracts.router), isTrue);
      expect(TronWallet.isValidAddress(TronSwapContracts.factory), isTrue);
      expect(TronWallet.isValidAddress(TronSwapContracts.wtrx), isTrue);
      expect(
        TronSwapFunction.forAssets(TronSwapAsset.trx, usdt).selector,
        TronTokenAbi.swapExactETHForTokensSelector,
      );
      expect(
        TronSwapFunction.forAssets(usdt, TronSwapAsset.trx).selector,
        TronTokenAbi.swapExactTokensForETHSelector,
      );
      expect(
        TronSwapFunction.forAssets(usdt, wtrx).selector,
        TronTokenAbi.swapExactTokensForTokensSelector,
      );
    },
  );

  test('SunSwap ABI calldata is exact', () {
    expect(
      '${TronTokenAbi.getAmountsOutSelector}'
      '${TronTokenAbi.getAmountsOutParameter(BigInt.from(1000000), [_wtrx, _usdt])}',
      _getAmountsOutData,
    );
    expect(
      '${TronTokenAbi.approveSelector}'
      '${TronTokenAbi.approveParameter(TronSwapContracts.router, BigInt.from(1000000))}',
      _approveData,
    );
    expect(
      '${TronTokenAbi.swapExactTokensForTokensSelector}'
      '${TronTokenAbi.swapExactTokensForTokensParameter(amountIn: BigInt.from(1000000), amountOutMin: BigInt.from(900000), path: [_usdt, _wtrx], to: account.address, deadline: 1700000000)}',
      _tokensForTokensData,
    );
    expect(
      '${TronTokenAbi.swapExactTokensForETHSelector}'
      '${TronTokenAbi.swapExactTokensForETHParameter(amountIn: BigInt.from(1000000), amountOutMin: BigInt.from(900000), path: [_usdt, _wtrx], to: account.address, deadline: 1700000000)}',
      _tokensForEthData,
    );
    expect(
      '${TronTokenAbi.swapExactETHForTokensSelector}'
      '${TronTokenAbi.swapExactETHForTokensParameter(amountOutMin: BigInt.from(269000), path: [_wtrx, _usdt], to: account.address, deadline: 1700000000)}',
      _ethForTokensData,
    );
    expect(
      TronTokenAbi.swapExactETHForTokensParameter(
        amountOutMin: BigInt.from(269000),
        path: [_wtrx, _usdt],
        to: account.address,
        deadline: int.parse('6b199543', radix: 16),
      ),
      _valueOf(_swapResponse())['data'].substring(8),
    );
  });

  test(
    'quote verifies the router and returns live-verified TRX->USDT amounts',
    () async {
      final service = TronService(
        network: TronNetworks.mainnet,
        client: _quoteClient(),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final quote = await service.quoteSunSwap(
        input: TronSwapAsset.trx,
        output: usdt,
        amountIn: BigInt.from(1000000),
        slippageBps: 50,
      );
      expect(quote.amountOut, BigInt.from(270592));
      expect(quote.amountOutMin, BigInt.from(269239));
      expect(quote.path, [_wtrx, _usdt]);
      expect(quote.functionName, TronTokenAbi.swapExactETHForTokensFunction);
      expect(quote.selector, TronTokenAbi.swapExactETHForTokensSelector);
      expect(quote.callValueSun, BigInt.from(1000000));
      expect(quote.reserveIn, BigInt.parse(_reserveWtrx, radix: 16));
      expect(quote.reserveOut, BigInt.parse(_reserveUsdt, radix: 16));
      expect(quote.priceImpact, isNotNull);
      expect(quote.priceImpact!.toDouble(), closeTo(0.000003546, 1e-9));
      expect(quote.rate.toDouble(), closeTo(0.270592, 1e-12));
      expect(
        quote.deadline,
        greaterThan(DateTime.now().millisecondsSinceEpoch ~/ 1000),
      );
    },
  );

  test('quote supports USDT->TRX and TRC20->TRC20 directions', () async {
    final service = TronService(
      network: TronNetworks.mainnet,
      client: _quoteClient(),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    final toTrx = await service.quoteSunSwap(
      input: usdt,
      output: TronSwapAsset.trx,
      amountIn: BigInt.from(1000000),
      slippageBps: 50,
    );
    expect(toTrx.amountOut, BigInt.from(3673456));
    expect(toTrx.amountOutMin, BigInt.from(3655088));
    expect(toTrx.path, [_usdt, _wtrx]);
    expect(toTrx.functionName, TronTokenAbi.swapExactTokensForETHFunction);
    expect(toTrx.selector, TronTokenAbi.swapExactTokensForETHSelector);
    expect(toTrx.callValueSun, BigInt.zero);

    final toWtrx = await service.quoteSunSwap(
      input: usdt,
      output: wtrx,
      amountIn: BigInt.from(1000000),
      slippageBps: 50,
    );
    expect(toWtrx.amountOut, BigInt.from(3673456));
    expect(toWtrx.path, [_usdt, _wtrx]);
    expect(toWtrx.functionName, TronTokenAbi.swapExactTokensForTokensFunction);
    expect(toWtrx.selector, TronTokenAbi.swapExactTokensForTokensSelector);
    expect(toWtrx.callValueSun, BigInt.zero);
  });

  test('quote rejects when no verified path returns amounts', () async {
    final fake = TronSwapAsset(
      symbol: 'FAKE',
      name: 'Fake',
      contract: account.address,
      decimals: 6,
    );
    final service = TronService(
      network: TronNetworks.mainnet,
      client: _quoteClient(failUnknownPath: true),
      killSwitch: () => false,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.quoteSunSwap(
        input: fake,
        output: usdt,
        amountIn: BigInt.from(1000000),
        slippageBps: 50,
      ),
      throwsA(isA<TronServiceException>()),
    );
  });

  test(
    'allowance is read and approve is exact and skipped when sufficient',
    () async {
      var approvalPosts = 0;
      final client = MockClient((request) async {
        final path = request.url.path;
        if (path == '/wallet/triggerconstantcontract') {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['function_selector'], 'allowance(address,address)');
          expect(body['contract_address'], _usdtHex);
          expect(
            body['parameter'],
            '${_addressWord(_ownerHex)}${_addressWord(_routerHex)}',
          );
          return _constant(_uintWord(0));
        }
        if (path == '/wallet/triggersmartcontract') {
          approvalPosts++;
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['function_selector'], 'approve(address,uint256)');
          expect(body['contract_address'], _usdtHex);
          expect(body['call_value'], 0);
          expect(body['fee_limit'], 100000000);
          expect(
            body['parameter'],
            TronTokenAbi.approveParameter(TronSwapContracts.router, BigInt.one),
          );
          return _json(_approveResponse());
        }
        fail('unexpected request $path');
      });
      final service = TronService(
        network: TronNetworks.mainnet,
        client: client,
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      expect(
        await service.trc20Allowance(
          owner: account.address,
          token: usdtToken.contract,
          spender: TronSwapContracts.router,
        ),
        BigInt.zero,
      );
      final plan = await service.buildApprove(
        from: account,
        token: usdtToken,
        amount: BigInt.one,
      );
      expect(plan.txId, _approveTxId);
      expect(plan.functionSelector, TronTokenAbi.approveSelector);
      expect(plan.callValueSun, BigInt.zero);
      expect(plan.feeLimitSun, 100000000);
      expect(plan.signature.length, 65);
      final digest = QuickCrypto.sha256Hash(
        BytesUtils.fromHexString(_approveRawDataHex),
      );
      expect(
        TronVerifier.fromKeyBytes(account.publicKey)
            .verify(digest, plan.signature.sublist(0, 64)),
        isTrue,
      );
      expect(approvalPosts, 1);

      final enoughClient = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['function_selector'], 'allowance(address,address)');
        return _constant(_uintWord(1));
      });
      final enoughService = TronService(
        network: TronNetworks.mainnet,
        client: enoughClient,
        killSwitch: () => false,
      );
      addTearDown(enoughService.dispose);
      await expectLater(
        enoughService.buildApprove(
          from: account,
          token: usdtToken,
          amount: BigInt.one,
        ),
        throwsA(isA<TronServiceException>()),
      );
    },
  );

  test(
    'node-built swap transaction verifies and tampering is rejected',
    () async {
      final parameter = _valueOf(_swapResponse())['data'].substring(8);
      final service = TronService(
        network: TronNetworks.mainnet,
        client: MockClient((request) async {
          expect(request.url.path, '/wallet/triggersmartcontract');
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          expect(body['contract_address'], _routerHex);
          expect(
            body['function_selector'],
            TronTokenAbi.swapExactETHForTokensFunction,
          );
          expect(body['parameter'], parameter);
          expect(body['call_value'], 1000000);
          expect(body['fee_limit'], 300000000);
          return _json(_swapResponse());
        }),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final plan = await service.buildContractCall(
        from: account,
        contract: TronSwapContracts.router,
        functionName: TronTokenAbi.swapExactETHForTokensFunction,
        functionSelector: TronTokenAbi.swapExactETHForTokensSelector,
        parameter: parameter,
        callValueSun: BigInt.from(1000000),
        feeLimitSun: 300000000,
      );
      expect(plan.txId, _swapTxId);
      expect(plan.rawDataHex, _swapRawDataHex);
      expect(plan.callValueSun, BigInt.from(1000000));
      final digest = QuickCrypto.sha256Hash(
        BytesUtils.fromHexString(_swapRawDataHex),
      );
      expect(
        TronVerifier.fromKeyBytes(account.publicKey)
            .verify(digest, plan.signature.sublist(0, 64)),
        isTrue,
      );

      Future<void> expectRejected(Map<String, dynamic> response) async {
        final badService = TronService(
          network: TronNetworks.mainnet,
          client: MockClient((request) async => _json(response)),
          killSwitch: () => false,
        );
        addTearDown(badService.dispose);
        await expectLater(
          badService.buildContractCall(
            from: account,
            contract: TronSwapContracts.router,
            functionName: TronTokenAbi.swapExactETHForTokensFunction,
            functionSelector: TronTokenAbi.swapExactETHForTokensSelector,
            parameter: parameter,
            callValueSun: BigInt.from(1000000),
            feeLimitSun: 300000000,
          ),
          throwsA(isA<TronServiceException>()),
        );
      }

      final badData = _swapResponse();
      final data = '${_valueOf(badData)['data']}';
      _valueOf(badData)['data'] = '${data.substring(0, data.length - 1)}2';
      await expectRejected(badData);

      final badCallValue = _swapResponse();
      _valueOf(badCallValue)['call_value'] = 999999;
      await expectRejected(badCallValue);

      final badContract = _swapResponse();
      _valueOf(badContract)['contract_address'] = _usdtHex;
      await expectRejected(badContract);

      final badTxId = _swapResponse();
      _transactionOf(badTxId)['txID'] = '0' * 64;
      await expectRejected(badTxId);

      final badRawHex = _swapResponse();
      final replaced = _swapRawDataHex.replaceFirst(
        _routerHex.substring(2),
        _usdtHex.substring(2),
      );
      _transactionOf(badRawHex)['raw_data_hex'] = replaced;
      _transactionOf(badRawHex)['txID'] = BytesUtils.toHexString(
        QuickCrypto.sha256Hash(BytesUtils.fromHexString(replaced)),
      );
      await expectRejected(badRawHex);
    },
  );

  test(
    'buildSunSwap enforces path, call-value, function and deadline guards',
    () async {
      final service = TronService(
        network: TronNetworks.mainnet,
        client: MockClient((request) async => fail('no request allowed')),
        killSwitch: () => false,
      );
      addTearDown(service.dispose);
      final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      TronSwapQuote quote({
        List<String>? path,
        BigInt? callValue,
        int? deadline,
        String? functionName,
        String? selector,
        BigInt? amountOutMin,
      }) => TronSwapQuote(
        input: TronSwapAsset.trx,
        output: usdt,
        path: path ?? [_wtrx, _usdt],
        amountIn: BigInt.from(1000000),
        amountOut: BigInt.from(270592),
        amountOutMin: amountOutMin ?? BigInt.from(269239),
        slippageBps: 50,
        deadline: deadline ?? now + 1200,
        callValueSun: callValue ?? BigInt.from(1000000),
        functionName:
            functionName ?? TronTokenAbi.swapExactETHForTokensFunction,
        selector: selector ?? TronTokenAbi.swapExactETHForTokensSelector,
        reserveIn: null,
        reserveOut: null,
        priceImpact: null,
      );

      await expectLater(
        service.buildSunSwap(
          from: account,
          quote: quote(path: [_usdt, _wtrx]),
        ),
        throwsA(isA<TronServiceException>()),
      );
      await expectLater(
        service.buildSunSwap(
          from: account,
          quote: quote(callValue: BigInt.zero),
        ),
        throwsA(isA<TronServiceException>()),
      );
      await expectLater(
        service.buildSunSwap(
          from: account,
          quote: quote(deadline: now - 1),
        ),
        throwsA(isA<TronServiceException>()),
      );
      await expectLater(
        service.buildSunSwap(
          from: account,
          quote: quote(
            functionName: TronTokenAbi.swapExactTokensForTokensFunction,
            selector: TronTokenAbi.swapExactTokensForTokensSelector,
          ),
        ),
        throwsA(isA<TronServiceException>()),
      );
      await expectLater(
        service.buildSunSwap(
          from: account,
          quote: quote(amountOutMin: BigInt.from(300000)),
        ),
        throwsA(isA<TronServiceException>()),
      );
    },
  );

  test('SunSwap calls honour the kill switch', () async {
    final service = TronService(
      network: TronNetworks.mainnet,
      client: MockClient((request) async => fail('no request allowed')),
      killSwitch: () => true,
    );
    addTearDown(service.dispose);
    await expectLater(
      service.trc20Allowance(
        owner: account.address,
        token: usdtToken.contract,
        spender: TronSwapContracts.router,
      ),
      throwsA(isA<TronServiceException>()),
    );
    await expectLater(
      service.tokenAmountsOut(
        amountIn: BigInt.from(1000000),
        path: [_wtrx, _usdt],
      ),
      throwsA(isA<TronServiceException>()),
    );
    await expectLater(
      service.quoteSunSwap(
        input: TronSwapAsset.trx,
        output: usdt,
        amountIn: BigInt.from(1000000),
        slippageBps: 50,
      ),
      throwsA(isA<TronServiceException>()),
    );
  });
}

Map<String, dynamic> _approveResponse() => {
  'transaction': {
    'raw_data': _approveRawDataValue(),
    'raw_data_hex': _approveRawDataHex,
    'txID': _approveTxId,
    'visible': false,
  },
  'result': {'result': true},
};

Map<String, dynamic> _swapResponse() => {
  'transaction': {
    'raw_data': _swapRawDataValue(),
    'raw_data_hex': _swapRawDataHex,
    'txID': _swapTxId,
    'visible': false,
  },
  'result': {'result': true},
};

Map<String, dynamic> _approveRawDataValue() => {
  'ref_block_bytes': 'c639',
  'ref_block_hash': '4d9e8e64f1104e95',
  'expiration': 1796837565000,
  'contract': [
    {
      'parameter': {
        'value': {
          'owner_address': _ownerHex,
          'contract_address': _usdtHex,
          'data': '095ea7b30000000000000000000000006e0617948fe030a7e4970f8389d4ad295f249b7e0000000000000000000000000000000000000000000000000000000000000001',
        },
        'type_url': 'type.googleapis.com/protocol.TriggerSmartContract',
      },
      'type': 'TriggerSmartContract',
    },
  ],
  'timestamp': 1796837507310,
  'fee_limit': 100000000,
};

Map<String, dynamic> _swapRawDataValue() => {
  'ref_block_bytes': 'c63f',
  'ref_block_hash': 'ce1f2f70835ca397',
  'expiration': 1796837583000,
  'contract': [
    {
      'parameter': {
        'value': {
          'owner_address': _ownerHex,
          'contract_address': _routerHex,
          'call_value': 1000000,
          'data': '7ff36ab50000000000000000000000000000000000000000000000000000000000041ac80000000000000000000000000000000000000000000000000000000000000080000000000000000000000000c8599111f29c1e1e061265b4af93ea1f274ad78a000000000000000000000000000000000000000000000000000000006b1995430000000000000000000000000000000000000000000000000000000000000002000000000000000000000000891cdb91d149f23b1a45d9c5ca78a88d0cb44c18000000000000000000000000a614f803b6fd780986a42c78ec9c7f77e6ded13c',
        },
        'type_url': 'type.googleapis.com/protocol.TriggerSmartContract',
      },
      'type': 'TriggerSmartContract',
    },
  ],
  'timestamp': 1796837524725,
  'fee_limit': 300000000,
};

Map<String, dynamic> _transactionOf(Map<String, dynamic> response) =>
    response['transaction'] as Map<String, dynamic>;

Map<String, dynamic> _valueOf(Map<String, dynamic> response) {
  final transaction = _transactionOf(response);
  final rawData = transaction['raw_data'] as Map<String, dynamic>;
  final contract = (rawData['contract'] as List).first as Map<String, dynamic>;
  final parameter = contract['parameter'] as Map<String, dynamic>;
  return parameter['value'] as Map<String, dynamic>;
}

http.Client _quoteClient({bool failUnknownPath = false}) => MockClient((
  request,
) async {
  final path = request.url.path;
  if (path != '/wallet/triggerconstantcontract') {
    fail('unexpected Tron request $path');
  }
  final body = jsonDecode(request.body) as Map<String, dynamic>;
  final selector = '${body['function_selector']}';
  final contract = '${body['contract_address']}';
  if (contract == _routerHex) {
    switch (selector) {
      case 'factory()':
        return _constant(_addressWord(_factoryHex));
      case 'WETH()':
        return _constant(_addressWord(_wtrxHex));
      case 'getAmountsOut(uint256,address[])':
        final parameter = '${body['parameter']}';
        final amountIn = BigInt.parse(parameter.substring(0, 64), radix: 16);
        final addresses = _parameterPath(parameter);
        if (failUnknownPath &&
            addresses.first != _wtrxHex &&
            addresses.first != _usdtHex) {
          return _json({
            'result': {
              'result': false,
              'code': 'CONTRACT_VALIDATE_ERROR',
              'message': 'no pair',
            },
          });
        }
        final output = addresses.first == _wtrxHex
            ? amountIn * BigInt.from(270592) ~/ BigInt.from(1000000)
            : amountIn * BigInt.from(3673456) ~/ BigInt.from(1000000);
        return _constant(_uintArray([amountIn, output]));
    }
  }
  if (contract == _factoryHex && selector == 'getPair(address,address)') {
    return _constant(_addressWord(_pairHex));
  }
  if (contract == _pairHex) {
    switch (selector) {
      case 'getReserves()':
        return _constant('$_reserveWtrx$_reserveUsdt$_reserveTimestamp');
      case 'token0()':
        return _constant(_addressWord(_wtrxHex));
      case 'token1()':
        return _constant(_addressWord(_usdtHex));
    }
  }
  if (contract == _usdtHex && selector == 'allowance(address,address)') {
    return _constant(_uintWord(0));
  }
  fail('unexpected constant call $selector on $contract');
});

List<String> _parameterPath(String parameter) {
  final offset = int.parse(parameter.substring(64, 128), radix: 16) * 2;
  final count = int.parse(parameter.substring(offset, offset + 64), radix: 16);
  final start = offset + 64;
  return [
    for (var i = 0; i < count; i++)
      '41${parameter.substring(start + i * 64 + 24, start + (i + 1) * 64)}',
  ];
}

String _addressWord(String hex41) => hex41.substring(2).padLeft(64, '0');

String _uintWord(int value) => value.toRadixString(16).padLeft(64, '0');

String _uintArray(List<BigInt> values) =>
    '${_uintWord(32)}${_uintWord(values.length)}'
    '${values.map((value) => value.toRadixString(16).padLeft(64, '0')).join()}';

http.Response _constant(String value) => _json({
  'result': {'result': true},
  'constant_result': [value],
});

http.Response _json(Map<String, dynamic> body) => http.Response(
  jsonEncode(body),
  200,
  headers: const {'content-type': 'application/json'},
);
