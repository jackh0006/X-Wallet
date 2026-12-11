import 'dart:convert';

import 'package:blockchain_utils/blockchain_utils.dart' show BytesUtils;

import 'tron_wallet.dart';

class TronTokenException implements Exception {
  const TronTokenException(this.message);
  final String message;
  @override
  String toString() => message;
}

class TronToken {
  const TronToken({
    required this.contract,
    required this.symbol,
    required this.name,
    required this.decimals,
    this.logoAsset,
    this.isDefault = false,
  });

  final String contract;
  final String symbol;
  final String name;
  final int decimals;
  final String? logoAsset;
  final bool isDefault;

  Map<String, dynamic> toJson() => {
    'contract': contract,
    'symbol': symbol,
    'name': name,
    'decimals': decimals,
    if (logoAsset != null) 'logoAsset': logoAsset,
  };

  factory TronToken.fromJson(Map<String, dynamic> json) => TronToken(
    contract: '${json['contract'] ?? ''}',
    symbol: '${json['symbol'] ?? ''}',
    name: '${json['name'] ?? ''}',
    decimals: (json['decimals'] as num?)?.toInt() ?? 0,
    logoAsset: json['logoAsset']?.toString(),
  );
}

/// Verified against TronGrid mainnet on 2026-12-09:
/// `getcontract` -> TetherToken, `triggerconstantcontract` name() -> "Tether
/// USD", symbol() -> "USDT", decimals() -> 6.
///
/// The supplied USDC contract `TEkxiTehnzSmSe2XqrBj4w32RUN966rdz8` is omitted:
/// `triggerconstantcontract` returned CONTRACT_VALIDATE_ERROR ("Smart contract
/// is not exist") and `getaccount` returned an empty object, so no verified
/// active contract/decimals could be established. Do not add a guessed USDC
/// address.
const defaultTronTokens = <TronToken>[
  TronToken(
    contract: 'TR7NHqjeKQxGTCi8q8ZY4pL8otSzgjLj6t',
    symbol: 'USDT',
    name: 'Tether USD',
    decimals: 6,
    logoAsset: 'assets/tokens/usdt.png',
    isDefault: true,
  ),
];

/// Returns a market symbol only for a built-in token with matching identity
/// and decimals. A ticker supplied by another contract is not trusted.
String? knownTronPriceSymbol(TronToken token) {
  for (final known in defaultTronTokens) {
    if (known.contract == token.contract && known.decimals == token.decimals) {
      return known.symbol;
    }
  }
  return null;
}

class TronTokenBalance {
  const TronTokenBalance({required this.token, required this.amount});

  final TronToken token;
  final BigInt amount;
}

/// ABI helpers for the TRC20 calls the wallet makes. Every method is pure and
/// only uses the contract address, the owner/recipient address, and the raw
/// token amount.
class TronTokenAbi {
  TronTokenAbi._();

  static const balanceOfSelector = '70a08231';
  static const transferSelector = 'a9059cbb';
  static const nameSelector = '06fdde03';
  static const symbolSelector = '95d89b41';
  static const decimalsSelector = '313ce567';
  static const transferFunction = 'transfer(address,uint256)';
  static const allowanceSelector = 'dd62ed3e';
  static const approveSelector = '095ea7b3';
  static const allowanceFunction = 'allowance(address,address)';
  static const approveFunction = 'approve(address,uint256)';
  static const getAmountsOutSelector = 'd06ca61f';
  static const getAmountsOutFunction = 'getAmountsOut(uint256,address[])';
  static const getReservesSelector = '0902f1ac';
  static const getReservesFunction = 'getReserves()';
  static const token0Selector = '0dfe1681';
  static const token1Selector = 'd21220a7';
  static const token0Function = 'token0()';
  static const token1Function = 'token1()';
  static const getPairSelector = 'e6a43905';
  static const getPairFunction = 'getPair(address,address)';
  static const swapExactTokensForTokensSelector = '38ed1739';
  static const swapExactTokensForTokensFunction =
      'swapExactTokensForTokens(uint256,uint256,address[],address,uint256)';
  static const swapExactTokensForETHSelector = '18cbafe5';
  static const swapExactTokensForETHFunction =
      'swapExactTokensForETH(uint256,uint256,address[],address,uint256)';
  static const swapExactETHForTokensSelector = '7ff36ab5';
  static const swapExactETHForTokensFunction =
      'swapExactETHForTokens(uint256,address[],address,uint256)';
  static final BigInt maxUint256 = (BigInt.one << 256) - BigInt.one;

  /// 32-byte left-padded 20-byte address word (the 0x41 Tron prefix is
  /// removed).
  static String addressWord(String address) {
    final decoded = TronWallet.decodeAddress(address);
    final body = decoded.sublist(1);
    return BytesUtils.toHexString(body).padLeft(64, '0');
  }

  static String amountWord(BigInt amount) {
    if (amount < BigInt.zero || amount > maxUint256) {
      throw const TronTokenException('Token amount is outside uint256.');
    }
    return amount.toRadixString(16).padLeft(64, '0');
  }

  static String balanceOfParameter(String owner) => addressWord(owner);

  static String transferParameter(String recipient, BigInt amount) =>
      '${addressWord(recipient)}${amountWord(amount)}';

  static String balanceOfData(String owner) =>
      '$balanceOfSelector${balanceOfParameter(owner)}';

  static String transferData(String recipient, BigInt amount) =>
      '$transferSelector${transferParameter(recipient, amount)}';

  static String allowanceParameter(String owner, String spender) =>
      '${addressWord(owner)}${addressWord(spender)}';

  static String approveParameter(String spender, BigInt amount) =>
      '${addressWord(spender)}${amountWord(amount)}';

  static String getAmountsOutParameter(BigInt amountIn, List<String> path) {
    _validatePath(path);
    return '${amountWord(amountIn)}${_word(BigInt.from(64))}'
        '${_word(BigInt.from(path.length))}'
        '${path.map(addressWord).join()}';
  }

  /// ABI `uint256[]` return: offset, length, then that many uint256 words.
  static List<BigInt> decodeUintArray(String input) {
    var text = _stripHex(input);
    if (text.length < 128 || text.length.isOdd) {
      throw const TronTokenException('Token uint array return is malformed.');
    }
    final offset = BigInt.parse(text.substring(0, 64), radix: 16);
    if (offset > BigInt.from(text.length ~/ 2 - 32) ||
        offset % BigInt.from(32) != BigInt.zero) {
      throw const TronTokenException('Token uint array offset is invalid.');
    }
    final start = offset.toInt() * 2;
    if (start + 64 > text.length) {
      throw const TronTokenException('Token uint array length is missing.');
    }
    final length = BigInt.parse(text.substring(start, start + 64), radix: 16);
    if (length > BigInt.from(64)) {
      throw const TronTokenException('Token uint array is unreasonably long.');
    }
    final count = length.toInt();
    final dataStart = start + 64;
    if (dataStart + count * 64 > text.length) {
      throw const TronTokenException('Token uint array return is truncated.');
    }
    return [
      for (var i = 0; i < count; i++)
        BigInt.parse(
          text.substring(dataStart + i * 64, dataStart + (i + 1) * 64),
          radix: 16,
        ),
    ];
  }

  /// Decodes a 32-byte ABI address word into a base58check Tron address.
  static String decodeAddressWord(String input) {
    final text = _stripHex(input);
    if (text.length > 64) {
      throw const TronTokenException('Token address return is malformed.');
    }
    final word = text.padLeft(64, '0');
    final address = TronWallet.addressFromHex41('41${word.substring(24)}');
    if (address == null) {
      throw const TronTokenException('Token address return is invalid.');
    }
    return address;
  }

  static String swapExactTokensForTokensParameter({
    required BigInt amountIn,
    required BigInt amountOutMin,
    required List<String> path,
    required String to,
    required int deadline,
  }) {
    _validatePath(path);
    return '${amountWord(amountIn)}${amountWord(amountOutMin)}'
        '${_word(BigInt.from(160))}${addressWord(to)}'
        '${_word(BigInt.from(deadline))}'
        '${_word(BigInt.from(path.length))}${path.map(addressWord).join()}';
  }

  static String swapExactTokensForETHParameter({
    required BigInt amountIn,
    required BigInt amountOutMin,
    required List<String> path,
    required String to,
    required int deadline,
  }) {
    _validatePath(path);
    return '${amountWord(amountIn)}${amountWord(amountOutMin)}'
        '${_word(BigInt.from(160))}${addressWord(to)}'
        '${_word(BigInt.from(deadline))}'
        '${_word(BigInt.from(path.length))}${path.map(addressWord).join()}';
  }

  static String swapExactETHForTokensParameter({
    required BigInt amountOutMin,
    required List<String> path,
    required String to,
    required int deadline,
  }) {
    _validatePath(path);
    return '${amountWord(amountOutMin)}${_word(BigInt.from(128))}'
        '${addressWord(to)}${_word(BigInt.from(deadline))}'
        '${_word(BigInt.from(path.length))}${path.map(addressWord).join()}';
  }

  static String getPairParameter(String tokenA, String tokenB) =>
      '${addressWord(tokenA)}${addressWord(tokenB)}';

  static String _stripHex(String input) {
    var text = input.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (text.isEmpty || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
      throw const TronTokenException('Token ABI return is not hex.');
    }
    return text.toLowerCase();
  }

  static String _word(BigInt value) {
    if (value < BigInt.zero || value > maxUint256) {
      throw const TronTokenException('Token ABI word is outside uint256.');
    }
    return value.toRadixString(16).padLeft(64, '0');
  }

  static void _validatePath(List<String> path) {
    if (path.length < 2 || path.length > 4) {
      throw const TronTokenException('Swap path must have 2 to 4 addresses.');
    }
    for (final address in path) {
      TronWallet.decodeAddress(address);
    }
  }

  /// Decodes a standard ABI `string` return value. Also accepts the legacy
  /// bytes32 form used by a few older tokens.
  static String decodeString(String input) {
    var text = input.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (text.isEmpty || !RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
      throw const TronTokenException('Token string return is not hex.');
    }
    final bytes = BytesUtils.fromHexString(text);
    if (bytes.length >= 32) {
      final offset = _readWord(bytes, 0);
      if (offset <= BigInt.from(bytes.length - 32)) {
        final start = offset.toInt();
        final length = _readWord(bytes, start);
        final dataStart = start + 32;
        if (length <= BigInt.from(bytes.length - dataStart)) {
          final lengthInt = length.toInt();
          try {
            return utf8.decode(bytes.sublist(dataStart, dataStart + lengthInt));
          } on FormatException {
            throw const TronTokenException('Token string is not UTF-8.');
          }
        }
      }
      // bytes32 fallback: trim at the first zero byte.
      var end = 32;
      for (var i = 0; i < 32 && i < bytes.length; i++) {
        if (bytes[i] == 0) {
          end = i;
          break;
        }
      }
      if (end > 0) {
        try {
          return utf8.decode(bytes.sublist(0, end));
        } on FormatException {
          throw const TronTokenException('Token string is not UTF-8.');
        }
      }
    }
    throw const TronTokenException('Token string return is malformed.');
  }

  /// Decodes a uint256 word.
  static BigInt decodeUint(String input) {
    var text = input.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (text.isEmpty || text.length > 64) {
      throw const TronTokenException('Token uint return is malformed.');
    }
    if (!RegExp(r'^[0-9a-fA-F]+$').hasMatch(text)) {
      throw const TronTokenException('Token uint return is not hex.');
    }
    return BigInt.parse(text, radix: 16);
  }

  /// Decodes a uint8 (`decimals()`). Values above 255 are rejected.
  static int decodeUint8(String input) {
    final value = decodeUint(input);
    if (value > BigInt.from(255)) {
      throw const TronTokenException('Token decimals value is not a uint8.');
    }
    return value.toInt();
  }

  static BigInt _readWord(List<int> bytes, int offset) {
    if (offset < 0 || offset + 32 > bytes.length) {
      throw const TronTokenException('Token ABI word is out of range.');
    }
    return BigInt.parse(
      BytesUtils.toHexString(bytes.sublist(offset, offset + 32)),
      radix: 16,
    );
  }
}
