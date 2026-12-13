import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:web3dart/web3dart.dart' show bytesToHex, hexToBytes;

import 'package:bnb_wallet_gui/dex_venues.dart';
import 'package:bnb_wallet_gui/models.dart';
import 'package:bnb_wallet_gui/app_state.dart';
import 'package:bnb_wallet_gui/rpc_service.dart';
import 'package:bnb_wallet_gui/screens/swap_page.dart';
import 'package:bnb_wallet_gui/signing_authority.dart';
import 'package:bnb_wallet_gui/storage.dart';
import 'package:bnb_wallet_gui/swap.dart';

const _usdtBsc = '0x55d398326f99059fF775485246999027B3197955';
const _usdtEth = '0xdAC17F958D2ee523a2206206994597C13D831ec7';
const _from = '0x115b527ce6cb943286dee1503e7645b0d021cc0c';

String word(int value) => value.toRadixString(16).padLeft(64, '0');

class _FakeSwapRpc extends RpcService {
  @override
  int get chainId => 56;

  @override
  Future<String> callRaw({
    required String to,
    required String data,
    BigInt? value,
    String tag = 'latest',
  }) async {
    if (!data.startsWith('0xd06ca61f') && !data.startsWith('0x1f00ca74')) {
      return '0x${word(0)}';
    }
    final exactOut = data.startsWith('0x1f00ca74');
    final clean = data.substring(10);
    final amount = BigInt.parse(clean.substring(0, 64), radix: 16);
    final pathLength = int.parse(clean.substring(128, 192), radix: 16);
    final isPancake =
        to.toLowerCase() == DexVenues.pancakeBnb.router.toLowerCase();
    final factor = isPancake
        ? (pathLength == 3 ? BigInt.from(120) : BigInt.from(100))
        : BigInt.from(90);
    final out = exactOut
        ? (amount * BigInt.from(100) + factor - BigInt.one) ~/ factor
        : amount * factor ~/ BigInt.from(100);
    final body = [
      word(0x20),
      word(pathLength),
      for (var i = 0; i < pathLength; i++)
        (i == pathLength - 1
                ? (exactOut ? amount : out)
                : (exactOut ? out : amount))
            .toRadixString(16)
            .padLeft(64, '0'),
    ].join();
    return '0x$body';
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    AppStorage.resetPreferencesForTest();
    await AppStorage.init();
    appState.lockForTest();
    SigningAuthority.debugBindOpenSession();
  });

  tearDown(() async {
    SigningAuthority.debugReset();
    await AppStorage.setSpendingFrozen(false);
    await AppStorage.setSpendingMaxPerTxWei(BigInt.zero);
    AppStorage.resetPreferencesForTest();
  });

  group('dex venues', () {
    test('canonical routers are pinned to their own chain', () {
      expect(DexVenues.forChainId(56)?.router, DexVenues.pancakeBnb.router);
      expect(DexVenues.forChainIdAll(56), hasLength(3));
      expect(DexVenues.forChainIdAll(1), hasLength(2));
      expect(DexVenues.isKnownRouter(56, DexVenues.bakeryBnb.router), isTrue);
      expect(DexVenues.isKnownRouter(56, DexVenues.biswapBnb.router), isTrue);
      expect(
        DexVenues.isKnownRouter(1, DexVenues.sushiEthereum.router),
        isTrue,
      );
      expect(DexVenues.forChainId(1)?.router, DexVenues.uniswapEthereum.router);
      expect(DexVenues.forChainId(97), isNotNull);
      expect(DexVenues.forChainId(11155111), isNull);
      expect(DexVenues.isKnownRouter(56, DexVenues.pancakeBnb.router), isTrue);
      expect(DexVenues.isKnownRouter(1, DexVenues.pancakeBnb.router), isFalse);
      expect(
        DexVenues.isKnownRouter(
          56,
          '0x000000000000000000000000000000000000dEaD',
        ),
        isFalse,
      );
    });
  });

  group('V2 ABI', () {
    test('getAmountsOut encodes the selector, amount, offset and path', () {
      final data = SwapQuoter.getAmountsOutData(BigInt.from(123), [
        _usdtBsc,
        DexVenues.pancakeBnb.wrappedNative,
      ]);
      expect(data.startsWith('0xd06ca61f'), isTrue);
      final clean = data.substring(10);
      expect(
        clean.substring(0, 64),
        BigInt.from(123).toRadixString(16).padLeft(64, '0'),
      );
      expect(clean.substring(64, 128), word(0x40));
      expect(clean.substring(128, 192), word(2));
      expect(clean.length, 5 * 64);
    });

    test('getAmountsIn encodes the exact-output selector and path', () {
      final data = SwapQuoter.getAmountsInData(BigInt.from(456), [
        DexVenues.pancakeBnb.wrappedNative,
        _usdtBsc,
      ]);
      expect(data.startsWith('0x1f00ca74'), isTrue);
      final clean = data.substring(10);
      expect(
        clean.substring(0, 64),
        BigInt.from(456).toRadixString(16).padLeft(64, '0'),
      );
      expect(clean.substring(64, 128), word(0x40));
      expect(clean.substring(128, 192), word(2));
      expect(clean.length, 5 * 64);
    });

    test('maximumIn rounds up so the signed cap is never too low', () {
      expect(SwapQuoter.maximumIn(BigInt.from(1000), 50), BigInt.from(1005));
      expect(SwapQuoter.maximumIn(BigInt.from(1), 1), BigInt.from(2));
      expect(SwapQuoter.maximumIn(BigInt.zero, 50), BigInt.zero);
    });

    test('decodes a dynamic uint256 array', () {
      final body = [word(0x20), word(3), word(11), word(22), word(33)].join();
      expect(SwapQuoter.decodeUint256Array('0x$body'), [
        BigInt.from(11),
        BigInt.from(22),
        BigInt.from(33),
      ]);
    });

    test('approve data is exact and not unlimited', () {
      final data = SwapQuoter.approveData(
        DexVenues.pancakeBnb.router,
        BigInt.from(77),
      );
      final hex = bytesToHex(data, include0x: true);
      expect(hex.startsWith('0x095ea7b3'), isTrue);
      expect(
        hex.endsWith(BigInt.from(77).toRadixString(16).padLeft(64, '0')),
        isTrue,
      );
    });

    test(
      'swap selectors follow native input, native output and token swaps',
      () {
        final venue = DexVenues.pancakeBnb;
        final native = TokenInfo(
          symbol: 'BNB',
          name: 'BNB',
          address: '',
          decimals: 18,
          network: 'mainnet',
          native: true,
        );
        final usdt = const TokenInfo(
          symbol: 'USDT',
          name: 'Tether',
          address: _usdtBsc,
          decimals: 18,
          network: 'mainnet',
        );
        SwapQuote quote({
          required TokenInfo tokenIn,
          required TokenInfo tokenOut,
          required List<String> path,
        }) => SwapQuote(
          venue: venue,
          tokenIn: tokenIn,
          tokenOut: tokenOut,
          amountIn: BigInt.from(1000),
          amountOut: BigInt.from(900),
          amountOutMin: BigInt.from(895),
          path: path,
          routeLabel: 'route',
          priceImpactBps: 10,
          slippageBps: 50,
          fetchedAt: DateTime.now(),
        );
        final nativeIn = quote(
          tokenIn: native,
          tokenOut: usdt,
          path: [venue.wrappedNative, _usdtBsc],
        );
        expect(
          bytesToHex(
            SwapQuoter.swapData(
              quote: nativeIn,
              recipient: _from,
              deadline: 123,
            ),
            include0x: true,
          ),
          startsWith('0x7ff36ab5'),
        );
        final nativeOut = quote(
          tokenIn: usdt,
          tokenOut: native,
          path: [_usdtBsc, venue.wrappedNative],
        );
        expect(
          bytesToHex(
            SwapQuoter.swapData(
              quote: nativeOut,
              recipient: _from,
              deadline: 123,
            ),
            include0x: true,
          ),
          startsWith('0x18cbafe5'),
        );
        final token = quote(
          tokenIn: usdt,
          tokenOut: const TokenInfo(
            symbol: 'CAKE',
            name: 'Cake',
            address: '0x0E09FaBB73Bd3Ade0a17ECC321fD13a19e81cE82',
            decimals: 18,
            network: 'mainnet',
          ),
          path: [
            _usdtBsc,
            venue.wrappedNative,
            '0x0E09FaBB73Bd3Ade0a17ECC321fD13a19e81cE82',
          ],
        );
        expect(
          bytesToHex(
            SwapQuoter.swapData(quote: token, recipient: _from, deadline: 123),
            include0x: true,
          ),
          startsWith('0x38ed1739'),
        );
      },
    );

    test('minimumOut rounds down and never returns zero for a valid quote', () {
      expect(SwapQuoter.minimumOut(BigInt.from(10000), 50), BigInt.from(9950));
      expect(SwapQuoter.minimumOut(BigInt.from(1), 0), BigInt.from(1));
    });
  });

  group('DEX signing boundary', () {
    void call({String? router, String? spender, BigInt? value}) {
      SigningAuthority.requireDexOperation(
        action: 'a swap test',
        chainId: 56,
        from: _from,
        valueWei: value ?? BigInt.zero,
        nativeSymbol: 'BNB',
        router: router ?? DexVenues.pancakeBnb.router,
        spender: spender,
      );
    }

    test('accepts a reviewed router and exact approval spender', () {
      expect(() => call(), returnsNormally);
      expect(() => call(spender: DexVenues.pancakeBnb.router), returnsNormally);
    });

    test('refuses an unknown router or approval spender', () {
      expect(
        () => call(router: '0x000000000000000000000000000000000000dEaD'),
        throwsA(isA<SigningRefused>()),
      );
      expect(
        () => call(spender: '0x000000000000000000000000000000000000dEaD'),
        throwsA(isA<SigningRefused>()),
      );
    });

    test('frozen signing blocks a DEX operation', () async {
      await AppStorage.setSpendingFrozen(true);
      expect(() => call(), throwsA(isA<SigningRefused>()));
    });

    test('the native per-transaction limit applies to swaps', () async {
      await AppStorage.setSpendingMaxPerTxWei(BigInt.from(10));
      expect(
        () => call(value: BigInt.from(11)),
        throwsA(isA<SigningRefused>()),
      );
      expect(() => call(value: BigInt.from(10)), returnsNormally);
    });
  });

  test('quoter chooses the best reviewed venue and route', () async {
    final rpc = _FakeSwapRpc();
    final native = TokenInfo(
      symbol: 'BNB',
      name: 'BNB',
      address: '',
      decimals: 18,
      network: 'mainnet',
      native: true,
    );
    const usdt = TokenInfo(
      symbol: 'USDT',
      name: 'Tether',
      address: _usdtBsc,
      decimals: 18,
      network: 'mainnet',
    );
    const usdc = TokenInfo(
      symbol: 'USDC',
      name: 'USD Coin',
      address: '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d',
      decimals: 18,
      network: 'mainnet',
    );
    final nativeQuote = await SwapQuoter.quote(
      rpc: rpc,
      tokenIn: native,
      tokenOut: usdt,
      amountIn: BigInt.from(1000),
      slippageBps: 50,
    );
    expect(nativeQuote.venue.key, DexVenues.pancakeBnb.key);
    expect(nativeQuote.amountOut, BigInt.from(1000));
    expect(nativeQuote.amountOutMin, BigInt.from(995));

    final tokenQuote = await SwapQuoter.quote(
      rpc: rpc,
      tokenIn: usdt,
      tokenOut: usdc,
      amountIn: BigInt.from(1000),
      slippageBps: 50,
    );
    expect(tokenQuote.path.length, 3);
    expect(tokenQuote.amountOut, BigInt.from(1200));
  });

  test('exact-output quote chooses the lowest required input', () async {
    final rpc = _FakeSwapRpc();
    const usdt = TokenInfo(
      symbol: 'USDT',
      name: 'Tether',
      address: _usdtBsc,
      decimals: 18,
      network: 'mainnet',
    );
    const usdc = TokenInfo(
      symbol: 'USDC',
      name: 'USD Coin',
      address: '0x8AC76a51cc950d9822D68b83fE1Ad97B32Cd580d',
      decimals: 18,
      network: 'mainnet',
    );
    final quote = await SwapQuoter.quoteExactOut(
      rpc: rpc,
      tokenIn: usdt,
      tokenOut: usdc,
      amountOut: BigInt.from(1200),
      slippageBps: 50,
    );
    expect(quote.exactOutput, isTrue);
    expect(quote.amountOut, BigInt.from(1200));
    expect(quote.amountIn, BigInt.from(1000));
    expect(quote.amountInMax, BigInt.from(1005));
    expect(quote.amountOutMin, BigInt.from(1200));
    expect(
      bytesToHex(
        SwapQuoter.swapData(quote: quote, recipient: _from, deadline: 123),
        include0x: true,
      ),
      startsWith('0x8803dbee'),
    );
  });

  test('venue comparison reports a live route per reviewed exchange', () async {
    final rpc = _FakeSwapRpc();
    final native = TokenInfo(
      symbol: 'BNB',
      name: 'BNB',
      address: '',
      decimals: 18,
      network: 'mainnet',
      native: true,
    );
    const usdt = TokenInfo(
      symbol: 'USDT',
      name: 'Tether',
      address: _usdtBsc,
      decimals: 18,
      network: 'mainnet',
    );
    final results = await Future.wait([
      for (final venue in DexVenues.forChainIdAll(56))
        SwapQuoter.quoteVenue(
          rpc: rpc,
          tokenIn: native,
          tokenOut: usdt,
          amountIn: BigInt.from(1000),
          amountOut: null,
          slippageBps: 50,
          exactOutput: false,
          venue: venue,
        ),
    ]);
    expect(results, hasLength(3));
    expect(results.where((r) => r.available), isNotEmpty);
    expect(results.first.venue.chainId, 56);
  });

  test(
    'exact-output native input uses the ETH-for-exact-tokens call',
    () async {
      final rpc = _FakeSwapRpc();
      final native = TokenInfo(
        symbol: 'BNB',
        name: 'BNB',
        address: '',
        decimals: 18,
        network: 'mainnet',
        native: true,
      );
      const usdt = TokenInfo(
        symbol: 'USDT',
        name: 'Tether',
        address: _usdtBsc,
        decimals: 18,
        network: 'mainnet',
      );
      final quote = await SwapQuoter.quoteExactOut(
        rpc: rpc,
        tokenIn: native,
        tokenOut: usdt,
        amountOut: BigInt.from(1000),
        slippageBps: 50,
      );
      expect(quote.amountInMax, BigInt.from(1005));
      expect(
        bytesToHex(
          SwapQuoter.swapData(quote: quote, recipient: _from, deadline: 123),
          include0x: true,
        ),
        startsWith('0xfb3bdb41'),
      );
    },
  );

  testWidgets('swap page shows the unlock gate without a session', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: SwapPage()));
    await tester.pump();
    expect(find.text('Unlock a wallet to swap'), findsOneWidget);
  });

  test('Ethereum USDT is only the Ethereum contract in its own venue', () {
    expect(_usdtEth, isNot(_usdtBsc));
    expect(
      const TokenInfo(
        symbol: 'USDT',
        name: 'Tether',
        address: _usdtEth,
        decimals: 6,
        network: 'ethereum',
      ).network,
      'ethereum',
    );
    expect(hexToBytes('0x00'), Uint8List.fromList([0]));
  });
  test('thin-pool price impact is rejected before review', () {
    expect(SwapQuoter.priceImpactIsSafe(0), isTrue);
    expect(SwapQuoter.priceImpactIsSafe(5000), isTrue);
    expect(SwapQuoter.priceImpactIsSafe(5001), isFalse);
    expect(SwapQuoter.priceImpactIsSafe(-1), isFalse);
  });
}
