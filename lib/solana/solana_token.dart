class SolanaToken {
  const SolanaToken({
    required this.mint,
    required this.symbol,
    required this.name,
    required this.decimals,
    this.logoAsset,
    this.isDefault = false,
  });

  final String mint;
  final String symbol;
  final String name;
  final int decimals;
  final String? logoAsset;
  final bool isDefault;

  Map<String, dynamic> toJson() => {
    'mint': mint,
    'symbol': symbol,
    'name': name,
    'decimals': decimals,
    if (logoAsset != null) 'logoAsset': logoAsset,
  };

  factory SolanaToken.fromJson(Map<String, dynamic> json) => SolanaToken(
    mint: '${json['mint'] ?? ''}',
    symbol: '${json['symbol'] ?? ''}',
    name: '${json['name'] ?? ''}',
    decimals: (json['decimals'] as num?)?.toInt() ?? 0,
    logoAsset: json['logoAsset']?.toString(),
  );
}

const defaultSolanaTokens = <SolanaToken>[
  SolanaToken(
    mint: 'Es9vMFrzaCERmJfrF4H2FYD4KCoNkY11McCe8BenwNYB',
    symbol: 'USDT',
    name: 'Tether USD',
    decimals: 6,
    logoAsset: 'assets/tokens/usdt.png',
    isDefault: true,
  ),
  SolanaToken(
    mint: 'EPjFWdd5AufqSSqeM2qN1xzybapC8G4wEGGkZwyTDt1v',
    symbol: 'USDC',
    name: 'USD Coin',
    decimals: 6,
    logoAsset: 'assets/tokens/usdc.png',
    isDefault: true,
  ),
];

/// The canonical wrapped-SOL mint used by Jupiter for SOL swaps. This token is
/// not part of the SPL token list because SOL is the native balance.
const solanaSolMint = 'So11111111111111111111111111111111111111112';

const solanaSolToken = SolanaToken(
  mint: solanaSolMint,
  symbol: 'SOL',
  name: 'Solana',
  decimals: 9,
  logoAsset: 'assets/tokens/sol.png',
);

/// Returns a market symbol only for a built-in token with matching identity
/// and decimals. A ticker supplied by another contract is not trusted.
String? knownSolanaPriceSymbol(SolanaToken token) {
  for (final known in defaultSolanaTokens) {
    if (known.mint == token.mint && known.decimals == token.decimals) {
      return known.symbol;
    }
  }
  return null;
}

class SolanaTokenBalance {
  const SolanaTokenBalance({
    required this.token,
    required this.amount,
    required this.tokenAccount,
  });

  final SolanaToken token;
  final BigInt amount;
  final String tokenAccount;

  bool get hasAccount => tokenAccount.isNotEmpty;
}
