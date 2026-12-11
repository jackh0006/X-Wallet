class TonToken {
  const TonToken({
    required this.master,
    required this.symbol,
    required this.name,
    required this.decimals,
    this.logoAsset,
    this.isDefault = false,
  });

  final String master;
  final String symbol;
  final String name;
  final int decimals;
  final String? logoAsset;
  final bool isDefault;

  Map<String, dynamic> toJson() => {
    'master': master,
    'symbol': symbol,
    'name': name,
    'decimals': decimals,
    if (logoAsset != null) 'logoAsset': logoAsset,
  };

  factory TonToken.fromJson(Map<String, dynamic> json) => TonToken(
    master: '${json['master'] ?? ''}',
    symbol: '${json['symbol'] ?? ''}',
    name: '${json['name'] ?? ''}',
    decimals: (json['decimals'] as num?)?.toInt() ?? 0,
    logoAsset: json['logoAsset']?.toString(),
  );
}

/// Mainnet USDT jetton. Verified on 2026-12-09 against TON mainnet:
/// - master `EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs`
/// - `get_jetton_data` semi-chain metadata: decimals 6, uri
///   `https://tether.to/usdt-ton.json`
/// - uri JSON: name "Tether USD", symbol "USD₮"
///
/// Tether's metadata symbol is the tether sign; the wallet shows the common
/// display ticker "USDT". Decimals are the on-chain value 6, not a guess.
const defaultTonTokens = <TonToken>[
  TonToken(
    master: 'EQCxE6mUtQJKFnGfaROTKOt1lZbDiiX1kCixRv7Nw2Id_sDs',
    symbol: 'USDT',
    name: 'Tether USD',
    decimals: 6,
    logoAsset: 'assets/tokens/usdt.png',
    isDefault: true,
  ),
];

/// Returns a market symbol only for a built-in token with matching identity
/// and decimals. A ticker supplied by another contract is not trusted.
String? knownTonPriceSymbol(TonToken token) {
  for (final known in defaultTonTokens) {
    if (known.master == token.master && known.decimals == token.decimals) {
      return known.symbol;
    }
  }
  return null;
}

class TonTokenBalance {
  const TonTokenBalance({
    required this.token,
    required this.jettonWallet,
    required this.amount,
    required this.active,
  });

  final TonToken token;
  final String jettonWallet;
  final BigInt amount;
  final bool active;
}
