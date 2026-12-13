import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:synchronized/synchronized.dart';
import 'package:web3dart/web3dart.dart';

import 'chains.dart';
import 'chain_policy.dart';
import 'cold_wallet.dart' hide WalletMode, WalletModeLabel;
import 'cold_wallet_service.dart';
import 'default_tokens.dart';
import 'encrypted_log_store.dart';
import 'models.dart';
import 'networks.dart';
import 'net/network_gate.dart';
import 'portable_backup.dart';
import 'price_service.dart';
import 'receipt_store.dart';
import 'rpc_service.dart';
import 'signing_authority.dart';
import 'solana/solana_token.dart';
import 'solana/solana_wallet.dart';
import 'spending_policy.dart';
import 'rpc_story.dart';
import 'security.dart';
import 'storage.dart';
import 'tor_manager.dart';
import 'ton/ton_token.dart';
import 'ton/ton_wallet.dart';
import 'tron/tron_token.dart';
import 'tron/tron_wallet.dart';
import 'utxo/utxo_network.dart';
import 'vault.dart';
import 'wallet_core.dart';
import 'xrp/xrp_issued_asset.dart';
import 'xrp/xrp_wallet.dart';
import 'workers.dart';

/// Central application state. Secrets live only in memory and are cleared by
/// [lock]. Public preferences are persisted through [AppStorage].
class AppState extends ChangeNotifier {
  AppState() {
    rpc.addListener(_onRpcChanged);
    // The signing boundary asks this object, not the screen, whether a live
    // session exists. Locking, app-lock or a mode change makes it false
    // without any additional call site.
    SigningAuthority.bindSession(
      isValid: () => _initialised && _unlocked && !_appLocked,
      address: () => address,
    );
  }

  /// Validates that [base64Blob] is a valid vault envelope by checking
  /// the base64-decoded magic bytes. Returns the version string ('BNBVL004' or 'BNBVL003')
  /// on success, throws [StateError] on failure.
  static String _validateVaultMagic(String base64Blob) {
    Uint8List bytes;
    try {
      bytes = base64Decode(base64Blob);
    } on FormatException {
      throw StateError('Not a valid vault file (invalid base64).');
    }
    if (bytes.length < 8) {
      throw StateError('Not a valid vault file (too short).');
    }
    // Portable disaster-recovery backup (password-only, restorable on a new
    // device). It is not a vault envelope, but the same import path accepts it.
    const portableMagic = 'BNBBKP01';
    final portableBytes = utf8.encode(portableMagic);
    var portable = true;
    for (var i = 0; i < portableBytes.length; i++) {
      if (bytes[i] != portableBytes[i]) {
        portable = false;
        break;
      }
    }
    if (portable) return portableMagic;
    const magicPrefix = 'BNBVL';
    final prefixBytes = utf8.encode(magicPrefix);
    // Check that the blob starts with BNBVL prefix (any version)
    var valid = true;
    for (var i = 0; i < prefixBytes.length; i++) {
      if (bytes[i] != prefixBytes[i]) {
        valid = false;
        break;
      }
    }
    if (!valid) {
      throw StateError('Not a valid vault file (missing magic marker BNBVL).');
    }
    // Check for supported versions
    const magicV2 = 'BNBVL004';
    const magicV1 = 'BNBVL003';
    final magicBytesV2 = utf8.encode(magicV2);
    var validV2 = true;
    for (var i = 0; i < magicBytesV2.length; i++) {
      if (bytes[i] != magicBytesV2[i]) {
        validV2 = false;
        break;
      }
    }
    if (validV2) return magicV2;
    final magicBytesV1 = utf8.encode(magicV1);
    var validV1 = true;
    for (var i = 0; i < magicBytesV1.length; i++) {
      if (bytes[i] != magicBytesV1[i]) {
        validV1 = false;
        break;
      }
    }
    if (validV1) return magicV1;
    // Recognized BNBVL prefix but unsupported version - let decryption handle it
    // so the error message is "Unsupported vault version."
    return utf8.decode(bytes.sublist(0, 8));
  }

  final RpcService rpc = RpcService();
  String? _activeWalletNetworkKey;
  int _nativeEndpointRevision = 0;
  List<SolanaToken> _solanaTokens = const [];
  List<TronToken> _tronTokens = const [];
  List<TonToken> _tonTokens = const [];
  List<XrpIssuedAsset> _xrpIssuedAssets = const [];

  /// The one workspace the whole app is looking at. EVM networks use the
  /// existing EVM engine; Bitcoin/Litecoin/Dogecoin and XRP keep their own
  /// keys and transaction formats but are selected from the same place.
  WalletNetwork get activeNetwork =>
      WalletNetworks.byKey('evm:${rpc.network}')!;

  /// Native families are present as locked demos and cannot be selected until
  /// their next-version unlock. Only EVM mainnets are live in this build.
  bool get nativeFamiliesLocked => true;

  bool isWalletNetworkAllowed(WalletNetwork network) {
    if (!network.isEvm) return false;
    return ChainPolicy.isAllowedNetwork(network.evmChain!.key);
  }

  String nativeEndpointFor(WalletNetwork network) {
    final fallback = network.isUtxo
        ? network.utxo!.indexerBase
        : network.isXrp
        ? network.xrp!.rpcUrl
        : network.isTron
        ? network.tron!.rpcUrl
        : network.isTon
        ? network.ton!.rpcUrl
        : network.solana!.rpcUrl;
    return AppStorage.nativeEndpoint(network.key, fallback);
  }

  String nativeExplorerFor(WalletNetwork network) {
    final fallback = network.isUtxo
        ? network.utxo!.explorerBase
        : network.isXrp
        ? network.xrp!.explorerBase
        : network.isTron
        ? network.tron!.explorerBase
        : network.isTon
        ? network.ton!.explorerBase
        : network.solana!.explorerBase;
    return AppStorage.nativeExplorer(network.key, fallback);
  }

  String? rawUtxoKindFor(String networkKey, String walletAddress) =>
      AppStorage.rawUtxoKind(walletAddress, networkKey);

  Future<void> rememberRawUtxoKind(
    String networkKey,
    String walletAddress,
    String kind,
  ) async {
    await AppStorage.setRawUtxoKind(walletAddress, networkKey, kind);
    _bumpDataRevision();
    notifyListeners();
  }

  int get nativeEndpointRevision => _nativeEndpointRevision;

  UtxoNetworkSpec effectiveUtxoNetwork(UtxoNetworkSpec network) {
    final wallet = WalletNetworks.byKey('utxo:${network.key}');
    if (wallet == null) return network;
    return network.copyWith(
      indexerBase: nativeEndpointFor(wallet),
      explorerBase: nativeExplorerFor(wallet),
    );
  }

  List<SolanaToken> get solanaTokens => List.unmodifiable(_solanaTokens);

  Future<void> addSolanaToken(SolanaToken token) async {
    if (_solanaTokens.any((t) => t.mint == token.mint)) {
      throw StateError('This Solana mint is already in the list.');
    }
    _solanaTokens = [..._solanaTokens, token];
    await AppStorage.setSolanaTokens([
      for (final t in _solanaTokens)
        if (!t.isDefault) t.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  /// All configured XRP issued assets. There are no built-in issuers: every
  /// entry was explicitly entered by the user or imported from an on-ledger
  /// trust line after the wallet read it.
  List<XrpIssuedAsset> get xrpIssuedAssets =>
      List.unmodifiable(_xrpIssuedAssets);

  Future<void> addXrpIssuedAsset(XrpIssuedAsset asset) async {
    if (_xrpIssuedAssets.any((item) => item == asset)) {
      throw StateError('This issuer and currency are already in the list.');
    }
    _xrpIssuedAssets = [..._xrpIssuedAssets, asset];
    await AppStorage.setXrpIssuedAssets([
      for (final item in _xrpIssuedAssets) item.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  Future<void> updateXrpIssuedAsset(XrpIssuedAsset asset) async {
    final index = _xrpIssuedAssets.indexWhere((item) => item == asset);
    if (index < 0) {
      throw StateError('This issued asset is not in the list.');
    }
    final next = [..._xrpIssuedAssets];
    next[index] = asset;
    _xrpIssuedAssets = next;
    await AppStorage.setXrpIssuedAssets([
      for (final item in _xrpIssuedAssets) item.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  Future<void> removeXrpIssuedAsset(String issuer, String currency) async {
    final next = [
      for (final item in _xrpIssuedAssets)
        if (!(item.issuer == issuer && item.currency == currency)) item,
    ];
    if (next.length == _xrpIssuedAssets.length) return;
    _xrpIssuedAssets = next;
    await AppStorage.setXrpIssuedAssets([
      for (final item in _xrpIssuedAssets) item.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  /// All configured TRC20 tokens. UI code should use [tronTokensFor] so the
  /// mainnet-only built-in tokens never appear on Nile testnet.
  List<TronToken> get tronTokens => List.unmodifiable(_tronTokens);

  /// Defaults are mainnet-only. On Nile testnet only custom contracts that the
  /// user added after on-chain metadata verification are shown.
  List<TronToken> tronTokensFor(TronNetworkSpec network) {
    if (network.isTestnet) {
      return List.unmodifiable(_tronTokens.where((token) => !token.isDefault));
    }
    return List.unmodifiable(_tronTokens);
  }

  Future<void> addTronToken(TronToken token) async {
    if (_tronTokens.any((t) => t.contract == token.contract)) {
      throw StateError('This TRC20 contract is already in the list.');
    }
    _tronTokens = [..._tronTokens, token];
    await AppStorage.setTronTokens([
      for (final t in _tronTokens)
        if (!t.isDefault) t.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  /// All configured TON jettons. UI code should use [tonTokensFor] so the
  /// mainnet-only USDT default never appears on testnet.
  List<TonToken> get tonTokens => List.unmodifiable(_tonTokens);

  List<TonToken> tonTokensFor(TonNetworkSpec network) {
    if (network.isTestnet) {
      return List.unmodifiable(_tonTokens.where((token) => !token.isDefault));
    }
    return List.unmodifiable(_tonTokens);
  }

  Future<void> addTonToken(TonToken token) async {
    if (_tonTokens.any((t) => t.master == token.master)) {
      throw StateError('This jetton master is already in the list.');
    }
    _tonTokens = [..._tonTokens, token];
    await AppStorage.setTonTokens([
      for (final t in _tonTokens)
        if (!t.isDefault) t.toJson(),
    ]);
    _bumpDataRevision();
    notifyListeners();
  }

  SolanaNetworkSpec effectiveSolanaNetwork(SolanaNetworkSpec network) {
    final wallet = WalletNetworks.byKey('solana:${network.key}');
    if (wallet == null) return network;
    return network.copyWith(
      rpcUrl: nativeEndpointFor(wallet),
      explorerBase: nativeExplorerFor(wallet),
    );
  }

  XrpNetworkSpec effectiveXrpNetwork(XrpNetworkSpec network) {
    final wallet = WalletNetworks.byKey('xrp:${network.key}');
    if (wallet == null) return network;
    return network.copyWith(
      rpcUrl: nativeEndpointFor(wallet),
      explorerBase: nativeExplorerFor(wallet),
    );
  }

  TronNetworkSpec effectiveTronNetwork(TronNetworkSpec network) {
    final wallet = WalletNetworks.byKey('tron:${network.key}');
    if (wallet == null) return network;
    return network.copyWith(
      rpcUrl: nativeEndpointFor(wallet),
      explorerBase: nativeExplorerFor(wallet),
    );
  }

  TonNetworkSpec effectiveTonNetwork(TonNetworkSpec network) {
    final wallet = WalletNetworks.byKey('ton:${network.key}');
    if (wallet == null) return network;
    return network.copyWith(
      rpcUrl: nativeEndpointFor(wallet),
      explorerBase: nativeExplorerFor(wallet),
    );
  }

  Future<void> setNativeEndpoint(WalletNetwork network, String url) async {
    final trimmed = url.trim();
    if (!nodeUrlAllowed(
      trimmed,
      allowPublicHttp: AppStorage.allowInsecureHttp,
    )) {
      throw StateError(
        'Unsupported endpoint. Use HTTPS, or enable public HTTP RPC in '
        'Settings if this is a deliberate cleartext node.',
      );
    }
    await AppStorage.setNativeEndpoint(network.key, trimmed);
    _nativeEndpointRevision++;
    _bumpDataRevision();
    notifyListeners();
  }

  Future<void> setNativeExplorer(WalletNetwork network, String url) async {
    final trimmed = url.trim();
    if (!trimmed.startsWith('https://')) {
      throw StateError('Explorer URLs must use HTTPS.');
    }
    await AppStorage.setNativeExplorer(network.key, trimmed);
    _nativeEndpointRevision++;
    _bumpDataRevision();
    notifyListeners();
  }

  Future<void> resetNativeEndpoint(WalletNetwork network) async {
    await AppStorage.clearNativeEndpoint(network.key);
    await AppStorage.clearNativeExplorer(network.key);
    _nativeEndpointRevision++;
    _bumpDataRevision();
    notifyListeners();
  }

  /// Selects a network for the whole app. EVM networks keep using the reviewed
  /// EVM switch; native families update the same workspace selection without
  /// opening a separate screen.
  Future<void> selectWalletNetwork(WalletNetwork network) async {
    if (!isWalletNetworkAllowed(network)) {
      throw StateError(
        '${network.name} is locked in this version and will be unlocked in a '
        'later update. Only BNB Smart Chain and Ethereum are live now.',
      );
    }
    if (network.isEvm) {
      await setNetwork(network.evmChain!.key);
      return;
    }
    _activeWalletNetworkKey = network.key;
    _bumpDataRevision();
    await AppStorage.setActiveWalletNetwork(network.key);
    notifyListeners();
  }

  EthPrivateKey? _key;
  String? _mnemonic;
  List<WalletProfile> _profiles = [];
  List<RpcNode> _nodes = [];
  List<TokenInfo> _customTokens = [];
  Set<String> _hiddenTokens = {};
  bool _liteMode = false;
  String? _bscscanKey;
  String? _etherscanKey;
  String? _watchAddress;
  bool _unlocked = false;
  int _signingSessionGeneration = 0;

  /// Changes whenever the active signing session is replaced or locked.
  int get signingSessionGeneration => _signingSessionGeneration;
  bool _initialised = false;
  bool _usePin = false;
  bool _usePattern = false;
  bool _appLocked = false;

  // Theme and locale (R6)
  int _themeModeIndex = 0; // 0=system, 1=light, 2=dark, 3=amoled
  String _locale = 'en';

  // §10f Wallet mode: 0=hot, 1=cold, 2=online
  int _walletModeIndex = 0;
  ColdPairingData? _coldPairing;

  WalletMode get walletMode {
    switch (_walletModeIndex) {
      case 1:
        return WalletMode.cold;
      case 2:
        return WalletMode.online;
      default:
        return WalletMode.hot;
    }
  }

  bool get coldMode => _walletModeIndex == 1;
  bool get onlineMode => _walletModeIndex == 2;
  bool get hotMode => _walletModeIndex == 0;
  int get walletModeIndex => _walletModeIndex;
  ColdPairingData? get coldPairing => _coldPairing;

  EthPrivateKey? get privateKey => _key;
  String? get mnemonic => _mnemonic;
  bool get unlocked => _unlocked;
  bool get initialised => _initialised;
  bool get usePin => _usePin;
  bool get usePattern => _usePattern;
  bool get appLocked => _appLocked;
  bool get liteMode => _liteMode;

  // Theme and locale (R6)
  int get themeModeIndex => _themeModeIndex;
  ThemeMode get themeMode {
    switch (_themeModeIndex) {
      case 1:
        return ThemeMode.light;
      case 2:
        return ThemeMode.dark;
      case 3:
        return ThemeMode.dark; // AMOLED uses dark with custom colors
      default:
        return ThemeMode.system;
    }
  }

  bool get isAmoled => _themeModeIndex == 3;

  String get locale => _locale;
  Locale get localeObj => Locale(_locale);

  String? get address => _watchAddress ?? _key?.address.eip55With0x;
  bool get watchOnly => _watchAddress != null;
  List<WalletProfile> get profiles => List.unmodifiable(_profiles);
  List<RpcNode> get nodes => List.unmodifiable(_nodes);
  List<TokenInfo> get customTokens => List.unmodifiable(_customTokens);

  /// Tokens that belong to the network the RPC is currently on.
  List<TokenInfo> get tokensForNetwork => [
    for (final token in _customTokens)
      if (token.network == rpc.network) token,
  ];
  Set<String> get hiddenTokens => Set.unmodifiable(_hiddenTokens);
  String _tokenKey(TokenInfo token) =>
      '${token.network}:${token.address.toLowerCase()}';
  bool isTokenHidden(TokenInfo token) =>
      !token.native && _hiddenTokens.contains(_tokenKey(token));

  /// Hides/unhides a token in every list (wallet + send asset picker). BNB
  /// itself is never hideable: it pays fees.
  Future<void> setTokenHidden(TokenInfo token, bool hidden) async {
    if (token.native) return;
    final key = _tokenKey(token);
    final next = {..._hiddenTokens};
    if (hidden) {
      next.add(key);
    } else {
      next.remove(key);
    }
    _hiddenTokens = next;
    await AppStorage.setHiddenTokens(_hiddenTokens);
    notifyListeners();
  }

  Future<void> setLiteMode(bool value) async {
    _liteMode = value;
    await AppStorage.setLiteMode(value);
    notifyListeners();
  }

  /// Theme mode (R6): 0=system, 1=light, 2=dark, 3=amoled
  Future<void> setThemeMode(int value) async {
    _themeModeIndex = value.clamp(0, 3);
    await AppStorage.setThemeMode(_themeModeIndex);
    notifyListeners();
  }

  /// The app is English-only. Any stored legacy locale is ignored.
  Future<void> setLocale(String value) async {
    _locale = 'en';
    await AppStorage.setLocale('en');
    notifyListeners();
  }

  /// §10f Wallet mode: 0=hot, 1=cold, 2=online.
  ///
  /// Switching into the cold signer blocks new wallet HTTP requests, closes
  /// the active RPC client and requests that managed Tor stop. This does not
  /// guarantee cancellation of in-flight traffic or isolate other processes.
  /// Switching into the online
  /// companion wipes keys from memory and opens the paired watch-only address,
  /// so no signing path can ever see a private key there.
  final Lock _walletModeLock = Lock();
  int _walletModeRequest = 0;

  Future<void> setWalletMode(int value) {
    if (highValueMode && value == 0) {
      throw StateError(
        'Turn off high-value mode before switching to a hot software wallet.',
      );
    }
    _signingSessionGeneration++;
    final next = value.clamp(0, 2);
    final request = ++_walletModeRequest;
    if (next == 1) {
      // Close clients immediately, even if an earlier mode change is queued.
      NetworkGate.enterCold();
      rpc.setOffline(true);
    }
    return _walletModeLock.synchronized(() => _applyWalletMode(next, request));
  }

  Future<void> _applyWalletMode(int next, int request) async {
    if (request != _walletModeRequest) return;
    final previous = _walletModeIndex;

    // A mode change is a security boundary. The vault cache contains account
    // private-key material, so it must never cross hot/cold/online modes.
    _vaultSessionPassword = null;
    _vaultAccountsCache = null;
    _vaultKnownAddresses = {};
    _forgetOwnedPending();

    if (next == 1) {
      NetworkGate.enterCold();
      rpc.setOffline(true);
      await rpc.disconnect();
      if (request != _walletModeRequest) return;
      await TorManager.instance.stop();
      if (request != _walletModeRequest) return;
      _watchAddress = null;
      await AppStorage.setWatchAddress(null);
      if (request != _walletModeRequest) return;
      // A cold signer may keep its unlocked seed for offline signing. If no
      // seed/key is in memory the user must unlock the vault again.
      _unlocked = _key != null || _mnemonic != null;
    } else {
      rpc.setOffline(false);
      if (next == 2) {
        // Online companion: never retain a private key or seed.
        _key = null;
        _mnemonic = null;
        final pairing = _coldPairing;
        if (pairing != null && pairing.addresses.isNotEmpty) {
          _watchAddress = pairing.addresses.first;
          _unlocked = true;
          await AppStorage.setWatchAddress(_watchAddress);
        } else {
          _watchAddress = null;
          _unlocked = false;
          await AppStorage.setWatchAddress(null);
        }
        if (request != _walletModeRequest) return;
      } else if (previous == 1) {
        // Leaving the cold signer locks it: a hot wallet must be explicitly
        // unlocked again before it can sign or broadcast.
        _key = null;
        _mnemonic = null;
        _unlocked = false;
      }
      if (next == 0 && _watchAddress != null) {
        // Do not carry the companion's watch-only address into hot mode.
        _watchAddress = null;
        _unlocked = false;
        await AppStorage.setWatchAddress(null);
        if (request != _walletModeRequest) return;
      }
    }

    _walletModeIndex = next;
    await AppStorage.setWalletMode(_walletModeIndex);
    if (request != _walletModeRequest) return;
    NetworkGate.coldOrTransitioning = next == 1;
    if (next != 1) rpc.rebuildTransport();
    rpc.note(
      'Wallet mode switched to ${walletMode.label}.',
      kind: RpcStoryKind.info,
    );
    notifyListeners();
    if (next == 1) {
      // Clear any stale provider error/cache from hot mode immediately.
      unawaited(PriceService.instance.refresh());
    } else {
      unawaited(PriceService.instance.loadCache());
      unawaited(rpc.connect().catchError((_) => null));
    }
  }

  /// Persist a pairing exported by the cold device and make its first address
  /// the online companion's watch-only account. Never imports a secret.
  Future<void> adoptColdPairing(ColdPairingData pairing) async {
    // Import is a boundary too: a pairing exported for a chain this build
    // refuses is not adopted at all.
    ChainPolicy.requireChain(pairing.chainId, action: 'importing a pairing');
    await ColdWalletService.instance.savePairing(pairing);
    _coldPairing = pairing;
    if (onlineMode && pairing.addresses.isNotEmpty) {
      await openWatchOnly(pairing.addresses.first);
    }
    notifyListeners();
  }

  Future<void> forgetColdPairing() async {
    await ColdWalletService.instance.clearPairing();
    _coldPairing = null;
    notifyListeners();
  }

  /// Node selection mode (§10d/R7).
  NodeSelectionMode get selectionMode => rpc.selectionMode;

  /// Set node selection mode (§10d/R7).
  Future<void> setSelectionMode(NodeSelectionMode mode) async {
    await rpc.setSelectionMode(mode);
    notifyListeners();
  }

  String? get bscscanKey => _bscscanKey;
  String? get etherscanKey => _etherscanKey;

  /// Explorer key for the currently selected chain. Never reused across chains.
  String? get explorerKey => rpc.chain.isEthereum ? _etherscanKey : _bscscanKey;

  String? explorerKeyFor(String network) => rpc.explorerKeyFor(network);
  bool get hasVault => _vaultExists;
  bool _vaultExists = false;

  // Session-only vault state. Cleared by lock(), lockForTest(), and erase.
  // The password is never written to disk and never logged.
  String? _vaultSessionPassword;
  List<VaultAccount>? _vaultAccountsCache;
  Set<String> _vaultKnownAddresses = {};

  bool get vaultUnlocked => _vaultAccountsCache != null;

  /// True when [address] is known to be saved in the vault, even if the
  /// vault list is currently locked for this session.
  bool isSavedInVault(String address) =>
      _vaultKnownAddresses.contains(address.toLowerCase());
  List<VaultAccount>? get vaultAccountsCache => _vaultAccountsCache == null
      ? null
      : List.unmodifiable(_vaultAccountsCache!);

  void lockVaultSession() {
    _vaultSessionPassword = null;
    _forgetOwnedPending();
    _vaultAccountsCache = null;
    notifyListeners();
  }

  void _onRpcChanged() => notifyListeners();

  /// Test-only crypto substitution. [kDebugMode] is false in release builds,
  /// so these branches are compiled out of shipped binaries — production
  /// always runs the real Argon2id + XChaCha20-Poly1305 cipher on the worker
  /// isolates. Widget tests use this to exercise the full unlock wiring
  /// without paying for (or destabilizing on) the 64 MB KDF.
  @visibleForTesting
  static Future<String> Function(
    String password,
    String plaintext,
    String device,
  )?
  vaultEncryptOverride;
  @visibleForTesting
  static Future<String> Function(String password, String blob, String device)?
  vaultDecryptOverride;

  Future<void> init() async {
    await AppStorage.init();
    // 2.19.0 migrations: old installs could retain USD off and a testnet
    // selection even though this release hides testnets. Both produced the
    // "USD is not working" experience. Run these once, before the RPC object
    // reads the network.
    await AppStorage.migrateUsdDefaultV2();
    await AppStorage.migrateMainnetDefaultV2();
    await AppStorage.migrateWipeDefaultV2();
    await PriceService.instance.loadCache();
    _walletModeIndex = AppStorage.walletModeIndex;
    if (_walletModeIndex == 1) {
      NetworkGate.enterCold();
    } else {
      NetworkGate.coldOrTransitioning = false;
    }
    // The global AppState (and its RpcService) is constructed before this
    // method runs, so the transport was built while preferences were still
    // unavailable. Rebuild it now so a configured Tor/proxy route applies to
    // the very first request instead of silently sending it direct.
    rpc.rebuildTransport();
    rpc.setKillSwitch(AppStorage.networkKillSwitch);
    rpc.setNetwork(AppStorage.network);
    rpc.setConfiguredRpc(AppStorage.getRpcFor(AppStorage.network));
    _solanaTokens = [
      ...defaultSolanaTokens,
      for (final item in AppStorage.solanaTokens)
        if (!defaultSolanaTokens.any((t) => t.mint == '${item['mint'] ?? ''}'))
          SolanaToken.fromJson(item),
    ];
    _tronTokens = [
      ...defaultTronTokens,
      for (final item in AppStorage.tronTokens)
        if (!defaultTronTokens.any(
          (t) => t.contract == '${item['contract'] ?? ''}',
        ))
          TronToken.fromJson(item),
    ];
    _tonTokens = [
      ...defaultTonTokens,
      for (final item in AppStorage.tonTokens)
        if (!defaultTonTokens.any((t) => t.master == '${item['master'] ?? ''}'))
          TonToken.fromJson(item),
    ];
    _xrpIssuedAssets = [
      for (final item in AppStorage.xrpIssuedAssets)
        ?XrpIssuedAsset.tryFromJson(item),
    ];
    _activeWalletNetworkKey = 'evm:${rpc.network}';
    rpc.setCustomTokens(AppStorage.customTokens);
    _bscscanKey = await AppStorage.getBscscanKey();
    _etherscanKey = await AppStorage.getExplorerKey('ethereum');
    rpc.setBscscanKey(_bscscanKey);
    rpc.setExplorerKey('ethereum', _etherscanKey);
    _profiles = AppStorage.profiles;
    await AppStorage.loadNodeSecrets();
    _nodes = AppStorage.nodes;
    _customTokens = withDefaultTokens(AppStorage.customTokens);
    await AppStorage.setCustomTokens(_customTokens);
    rpc.setCustomTokens(_customTokens);
    _hiddenTokens = AppStorage.hiddenTokens;
    _liteMode = AppStorage.liteMode;
    _themeModeIndex = AppStorage.themeModeIndex;
    _locale = AppStorage.locale;
    _coldPairing = await ColdWalletService.instance.loadPairing();
    if (_coldPairing != null &&
        !ChainPolicy.isAllowedChainId(_coldPairing!.chainId)) {
      // A restored pairing for a refused chain is dropped instead of being
      // adopted as a watch-only account.
      await ColdWalletService.instance.clearPairing();
      _coldPairing = null;
    }
    if (_walletModeIndex == 1) {
      rpc.setOffline(true);
    }
    _strictNode = AppStorage.strictNode;
    rpc.setStrictFlag(_strictNode);
    _syncNodePool();
    _pending = _decodePending(AppStorage.getPendingTxsJson());
    _vaults = AppStorage.getVaultEntries();
    _activeVaultId = AppStorage.activeVaultEntry?.id;
    final lastVault = AppStorage.lastVaultAccount;
    _lastVaultAccountVaultId = lastVault?.vaultId;
    _lastVaultAccountAddress = lastVault?.address;
    // Legacy rows without an owner remain in the device metadata vault.
    _vaultExists = await AppStorage.vaultExists();
    _usePattern = await AppSecurity.hasPattern();
    _usePin = _usePattern || await AppSecurity.hasPin();
    // The metadata password was just entered on this cold start. Do not demand
    // a second lock immediately; the pattern/PIN protects the next resume or
    // idle transition instead.
    _appLocked = false;
    final savedWatch = AppStorage.watchAddress;
    if (savedWatch != null && WalletCore.isValidAddress(savedWatch)) {
      _watchAddress = WalletCore.checksumAddress(savedWatch);
      _unlocked = true;
    } else if (_walletModeIndex == 2 &&
        _coldPairing != null &&
        _coldPairing!.addresses.isNotEmpty) {
      _watchAddress = _coldPairing!.addresses.first;
      _unlocked = true;
      await AppStorage.setWatchAddress(_watchAddress);
    }
    _initialised = true;
    notifyListeners();
    // Do not open a socket merely because the app started. The first visible
    // page connects when it needs a balance; hidden tabs and the lock screen
    // remain offline.
  }

  /// Increments when wallet-visible data changes (pending transactions,
  /// receipts, address, network). Pages use it to avoid refetching on every
  /// connection-story notification.
  int _dataRevision = 0;
  int get dataRevision => _dataRevision;
  void _bumpDataRevision() => _dataRevision++;

  Future<void> unlock(EthPrivateKey key, {String? mnemonic}) async {
    _signingSessionGeneration++;
    _bumpDataRevision();
    // Opening a hot/imported wallet replaces the remembered vault selection;
    // activateVaultAccount() writes it back immediately when appropriate.
    _lastVaultAccountVaultId = null;
    _lastVaultAccountAddress = null;
    await AppStorage.clearLastVaultAccount();
    _key = key;
    _mnemonic = mnemonic;
    _watchAddress = null;
    _unlocked = true;
    await AppStorage.setWatchAddress(null);
    unawaited(
      logEvent(
        category: LogCategory.security,
        level: LogLevel.info,
        message: 'Wallet unlocked on this device.',
        extra: {'simple': 'Wallet unlocked'},
      ).catchError((_) {}),
    );
    notifyListeners();
  }

  /// Which shell tab is showing: 0 Home · 1 Wallet · 2 Send · 3 Inspect ·
  /// 4 Settings. Kept here so a finished flow can hand the user to its
  /// visible result — a completed import must land on a screen that plainly
  /// shows the wallet, not only flash a message.
  int tab = 0;

  void focusTab(int index) {
    if (tab == index) return;
    tab = index;
    notifyListeners();
  }

  /// §2: watch-only account — a public address with NO key material. Balances
  /// and history are readable; signing, vault export and secret reveal are not
  /// available while this profile is open.
  Future<void> openWatchOnly(String address) async {
    if (!WalletCore.isValidAddress(address.trim())) {
      throw ArgumentError('That is not a valid 0x address.');
    }
    final normalized = WalletCore.checksumAddress(address.trim());
    _signingSessionGeneration++;
    _bumpDataRevision();
    _key = null;
    _mnemonic = null;
    _watchAddress = normalized;
    _unlocked = true;
    await AppStorage.setWatchAddress(normalized);
    unawaited(
      logEvent(
        category: LogCategory.security,
        level: LogLevel.info,
        message: 'Watch-only profile opened; this device holds no key for it.',
        extra: {'simple': 'Watch-only'},
      ).catchError((_) {}),
    );
    notifyListeners();
  }

  Future<void> closeWatchOnly() async {
    if (_watchAddress == null) return;
    _watchAddress = null;
    _unlocked = false;
    await AppStorage.setWatchAddress(null);
    notifyListeners();
  }

  /// Clears signing material. When [keepVaultSession] is true the encrypted
  /// vault's session password and account cache stay in memory, so an app-lock
  /// pattern/PIN can restore the same open vault without asking for the vault
  /// password again. A full [lock] always drops it.
  void lockSigningKeys({bool keepVaultSession = false}) {
    _signingSessionGeneration++;
    _bumpDataRevision();
    if (_key != null) {
      // The append captures the key synchronously before the first await, so
      // this line is readable even though the key is dropped right after.
      unawaited(
        logEvent(
          category: LogCategory.security,
          level: LogLevel.info,
          message: 'Wallet locked; keys cleared from memory.',
          extra: {'simple': 'Wallet locked'},
        ).catchError((_) {}),
      );
    }
    _key = null;
    _mnemonic = null;
    _watchAddress = null;
    _unlocked = false;
    if (!keepVaultSession) {
      _vaultSessionPassword = null;
      _forgetOwnedPending();
      _vaultAccountsCache = null;
      _vaultKnownAddresses = {};
    }
    notifyListeners();
  }

  void lock() => lockSigningKeys();

  /// Test-fixture reset only.  It clears in-memory secrets without launching
  /// an asynchronous audit write into a temporary directory being removed.
  @visibleForTesting
  void lockForTest() {
    _signingSessionGeneration++;
    _key = null;
    _mnemonic = null;
    _watchAddress = null;
    _unlocked = false;
    _vaultSessionPassword = null;
    _loadedPendingVault = null;
    _loadedPendingJson = '[]';
    _pending = [];
    _vaultAccountsCache = null;
    _vaultKnownAddresses = {};
    notifyListeners();
  }

  bool get networkKillSwitch => AppStorage.networkKillSwitch;

  /// Turns every outbound wallet request off (RPC, explorer, prices) until the
  /// user deliberately turns it back on.
  Future<void> setNetworkKillSwitch(bool value) async {
    await AppStorage.setNetworkKillSwitch(value);
    rpc.setKillSwitch(value);
    if (value) {
      await PriceService.instance.clearForKillSwitch();
    }
    notifyListeners();
  }

  Future<void> setNetwork(String network) async {
    // Refused before any state changes when the build does not allow the
    // chain. rpc.setNetwork runs the same check as a second guard.
    ChainPolicy.requireNetwork(network, action: 'switching networks');
    _bumpDataRevision();
    _activeWalletNetworkKey = 'evm:$network';
    await AppStorage.setActiveWalletNetwork(_activeWalletNetworkKey!);
    rpc.setNetwork(network); // notifies right away: UI flips immediately
    // Restore this chain's own saved node. A BNB node must never become the
    // Ethereum node merely because it was the last one used.
    rpc.setConfiguredRpc(AppStorage.getRpcFor(network));
    await AppStorage.setNetwork(network);
    notifyListeners();
    try {
      await rpc.connect();
    } catch (_) {
      // connect narrates the exact failure into the story log; do not
      // surface an unhandled crash on top of it.
    }
  }

  Future<void> setRpc(String url) async {
    _bumpDataRevision();
    rpc.setConfiguredRpc(url);
    await AppStorage.setRpc(url, rpc.network);
    notifyListeners();
    try {
      await rpc.connect(allowFallback: false);
    } catch (_) {
      // Narrated in the story log by connect itself.
    }
  }

  /// Nodes that belong to the side of the network we are on right now,
  /// preserving insertion order.
  List<RpcNode> get currentNetworkNodes => [
    for (final node in _nodes)
      if (node.network == rpc.network) node,
  ];

  bool isNodeActive(RpcNode node) => node.url == rpc.configuredRpc;

  // ---------------------------------------------------- strict node mode ---
  bool _strictNode = false;

  /// §10d: "Use only my node". When on, no built-in candidate, no fallback,
  /// no other door is ever contacted — if the chosen node is down, nothing
  /// is sent and the story says so.
  bool get strictNodeMode => _strictNode;

  Future<void> setStrictNodeMode(bool value) async {
    _strictNode = value;
    rpc.setStrictFlag(value);
    await AppStorage.setStrictNode(value);
    rpc.note(
      value
          ? 'Strict node mode enabled. Only the selected node will be '
                'contacted. If it is unavailable, nothing is sent.'
          : 'Strict node mode disabled. Other public nodes may be asked to '
                'check fees and receipts.',
      kind: RpcStoryKind.info,
    );
    notifyListeners();
  }

  bool get allowInsecureHttp => AppStorage.allowInsecureHttp;

  /// Explicit owner opt-in for cleartext public HTTP RPC. HTTPS remains the
  /// default; localhost/LAN/.onion HTTP is always allowed.
  Future<void> setAllowInsecureHttp(bool value) async {
    await AppStorage.setAllowInsecureHttp(value);
    if (!value) {
      final current = rpc.configuredRpc.toLowerCase();
      if (current.startsWith('http://')) {
        await rpc.disconnect();
      }
    }
    _syncNodePool();
    notifyListeners();
  }

  /// The fee and receipt-crosscheck pools must ALWAYS come from the phone
  /// book (§10d "everything uses the node manager"). Enabled doors of the
  /// current side, in book order, ahead of the built-in doors.
  void _syncNodePool() {
    rpc.setNodePool([
      for (final node in _nodes)
        if (node.enabled &&
            node.network == rpc.network &&
            nodeUrlAllowed(
              node.url,
              allowPublicHttp: AppStorage.allowInsecureHttp,
            ))
          node,
    ]);
  }

  /// Switches one door off or on. A disabled door is never asked anything;
  /// switching the ACTIVE door off falls back to the official door, out loud.
  Future<void> setNodeEnabled(int index, bool enabled) async {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (node.enabled == enabled) return;
    _nodes = [..._nodes]
      ..[index] = RpcNode(
        label: node.label,
        url: node.url,
        network: node.network,
        enabled: enabled,
      );
    rpc.note(
      enabled
          ? 'Node "${node.label}" enabled.'
          : 'Node "${node.label}" disabled. It will not be contacted.',
    );
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    if (!enabled && node.url.toLowerCase() == rpc.configuredRpc.toLowerCase()) {
      await setRpc(BnbNetworks.defaultRpcs[rpc.network]!);
      rpc.note(
        'The active node was disabled; switched back to the default node.',
        kind: RpcStoryKind.info,
      );
    }
    notifyListeners();
  }

  /// Moves one door up/down within ITS side — book order is priority order.
  Future<void> moveNode(int index, int delta) async {
    final target = moveNodeIndex(_nodes, index, delta);
    if (target == index) return;
    final copy = [..._nodes];
    final moved = copy.removeAt(index);
    copy.insert(target, moved);
    _nodes = copy;
    rpc.note(
      'Door "${moved.label}" moved to position ${target + 1} of ${copy.length}.',
    );
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    notifyListeners();
  }

  /// Sets the per-node transport override (§10d, R2). If custom proxy,
  /// also stores proxy host/port/user/pass.
  Future<void> setNodeTransport(
    int index,
    NodeTransport transport, {
    String? proxyHost,
    int? proxyPort,
    String? proxyUser,
    String? proxyPass,
  }) async {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (node.transport == transport &&
        node.proxyHost == proxyHost &&
        node.proxyPort == proxyPort &&
        node.proxyUser == proxyUser &&
        node.proxyPass == proxyPass) {
      return;
    }
    _nodes = [..._nodes]
      ..[index] = RpcNode(
        label: node.label,
        url: node.url,
        network: node.network,
        enabled: node.enabled,
        transport: transport,
        proxyHost: proxyHost,
        proxyPort: proxyPort,
        proxyUser: proxyUser,
        proxyPass: proxyPass,
        // Changing the route must never wipe HTTP auth, custom headers,
        // certificate pins, selection flags or measured latency.
        authType: node.authType,
        authToken: node.authToken,
        authUsername: node.authUsername,
        authPassword: node.authPassword,
        customHeaders: node.customHeaders,
        pinnedSpkiHashes: node.pinnedSpkiHashes,
        useForReads: node.useForReads,
        useForBroadcast: node.useForBroadcast,
        selectionMode: node.selectionMode,
        latencyMs: node.latencyMs,
      );
    rpc.note(
      'Transport for "${node.label}" changed to ${_transportLabelFromEnum(transport)}.',
    );
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    notifyListeners();
  }

  /// Sets node authentication (Bearer/Basic) — R4.
  Future<void> setNodeAuth(
    int index,
    NodeAuthType authType, {
    String? authToken,
    String? authUsername,
    String? authPassword,
  }) async {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (node.authType == authType &&
        node.authToken == authToken &&
        node.authUsername == authUsername &&
        node.authPassword == authPassword) {
      return;
    }
    _nodes = [..._nodes]
      ..[index] = RpcNode(
        label: node.label,
        url: node.url,
        network: node.network,
        enabled: node.enabled,
        transport: node.transport,
        proxyHost: node.proxyHost,
        proxyPort: node.proxyPort,
        proxyUser: node.proxyUser,
        proxyPass: node.proxyPass,
        authType: authType,
        authToken: authToken,
        authUsername: authUsername,
        authPassword: authPassword,
        customHeaders: node.customHeaders,
        pinnedSpkiHashes: node.pinnedSpkiHashes,
        useForReads: node.useForReads,
        useForBroadcast: node.useForBroadcast,
      );
    rpc.note('Auth for "${node.label}" changed to ${authType.name}.');
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    notifyListeners();
  }

  /// Sets certificate pinning (SPKI hashes) — R4.
  Future<void> setNodePinning(int index, List<String> spkiHashes) async {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (listEquals(node.pinnedSpkiHashes, spkiHashes)) return;
    _nodes = [..._nodes]
      ..[index] = RpcNode(
        label: node.label,
        url: node.url,
        network: node.network,
        enabled: node.enabled,
        transport: node.transport,
        proxyHost: node.proxyHost,
        proxyPort: node.proxyPort,
        proxyUser: node.proxyUser,
        proxyPass: node.proxyPass,
        authType: node.authType,
        authToken: node.authToken,
        authUsername: node.authUsername,
        authPassword: node.authPassword,
        customHeaders: node.customHeaders,
        pinnedSpkiHashes: spkiHashes,
        useForReads: node.useForReads,
        useForBroadcast: node.useForBroadcast,
      );
    rpc.note('Certificate pinning updated for "${node.label}".');
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    notifyListeners();
  }

  /// Sets node selection mode and use-for flags — R4/R10d.
  Future<void> setNodeSelection(
    int index, {
    required bool useForReads,
    required bool useForBroadcast,
    required int
    selectionMode, // 0=manual, 1=auto-fastest, 2=round-robin, 3=quorum
  }) async {
    if (index < 0 || index >= _nodes.length) return;
    final node = _nodes[index];
    if (node.useForReads == useForReads &&
        node.useForBroadcast == useForBroadcast) {
      return;
    }
    _nodes = [..._nodes]
      ..[index] = RpcNode(
        label: node.label,
        url: node.url,
        network: node.network,
        enabled: node.enabled,
        transport: node.transport,
        proxyHost: node.proxyHost,
        proxyPort: node.proxyPort,
        proxyUser: node.proxyUser,
        proxyPass: node.proxyPass,
        authType: node.authType,
        authToken: node.authToken,
        authUsername: node.authUsername,
        authPassword: node.authPassword,
        customHeaders: node.customHeaders,
        pinnedSpkiHashes: node.pinnedSpkiHashes,
        useForReads: useForReads,
        useForBroadcast: useForBroadcast,
      );
    rpc.note(
      'Selection flags for "${node.label}" updated (reads: $useForReads, broadcast: $useForBroadcast).',
    );
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    notifyListeners();
  }

  String _transportLabelFromEnum(NodeTransport t) {
    switch (t) {
      case NodeTransport.inherit:
        return 'Inherit (global)';
      case NodeTransport.direct:
        return 'Direct HTTPS';
      case NodeTransport.tor:
        return 'Tor (SOCKS5)';
      case NodeTransport.customProxy:
        return 'Custom SOCKS5 proxy';
      case NodeTransport.httpConnect:
        return 'HTTP CONNECT proxy';
    }
  }

  /// Exports the book as JSON. Nothing in the book is secret — names and
  /// public addresses only — so the default export is safe to share.
  String exportNodesJson() =>
      jsonEncode([for (final n in _nodes) n.toPublicJson()]);

  /// Imports a node list (JSON array of {label,url,network,enabled}). Any
  /// unusable address refuses the WHOLE import (fail closed), duplicates are
  /// skipped, and the import is narrated. Returns how many doors were added.
  Future<int> importNodes(String rawJson) async {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawJson);
    } catch (_) {
      throw StateError('That text is not a JSON node list.');
    }
    if (decoded is! List) {
      throw StateError('That text is not a JSON node list.');
    }
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final node = RpcNode.fromJson(entry);
      if (node.label.isEmpty) {
        throw StateError(
          'One imported door has no name — fix the file and try again.',
        );
      }
      if (!nodeUrlAllowed(
        node.url,
        allowPublicHttp: AppStorage.allowInsecureHttp,
      )) {
        throw StateError(
          'Door "${node.label}" has an unusable address. Use HTTPS, '
          'localhost/LAN HTTP, or enable public HTTP in Settings.',
        );
      }
    }
    var added = 0;
    for (final entry in decoded) {
      if (entry is! Map<String, dynamic>) continue;
      final node = RpcNode.fromJson(entry);
      if (_nodes.any((n) => n.url.toLowerCase() == node.url.toLowerCase())) {
        continue;
      }
      _nodes = [..._nodes, node];
      added++;
    }
    if (added > 0) {
      rpc.note('$added imported door(s) joined the phone book.');
      await AppStorage.setNodes(_nodes);
      _syncNodePool();
      notifyListeners();
    }
    return added;
  }

  /// The one-time "what a node can see" warning is remembered per URL.
  bool isNodeWarned(String url) => AppStorage.nodeWarnedUrls.any(
    (u) => u.toLowerCase() == url.toLowerCase(),
  );

  Future<void> markNodeWarned(String url) async {
    final kept = AppStorage.nodeWarnedUrls;
    await AppStorage.setNodeWarnedUrls([
      for (final u in kept)
        if (u.toLowerCase() != url.toLowerCase()) u,
      url,
    ]);
  }

  Future<void> addNode(String label, String url, {String? network}) async {
    final node = RpcNode(
      label: label,
      url: url,
      network: network ?? rpc.network,
    );
    if (_nodes.any((n) => n.url.toLowerCase() == node.url.toLowerCase())) {
      throw StateError('That node address is already saved.');
    }
    _nodes = [..._nodes, node];
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    rpc.note('Node "${node.label}" saved (${node.network}).');
    notifyListeners();
  }

  Future<void> editNode(
    int index,
    String label,
    String url, {
    String? network,
  }) async {
    if (index < 0 || index >= _nodes.length) return;
    final old = _nodes[index];
    final edited = RpcNode(
      label: label.trim(),
      url: url.trim(),
      network: network ?? old.network,
    );
    if (_nodes.any(
      (n) => n != old && n.url.toLowerCase() == edited.url.toLowerCase(),
    )) {
      throw StateError('That node address is already saved.');
    }
    _nodes = [..._nodes]..[index] = edited;
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    rpc.note('Node "${old.label}" updated to "${edited.label}".');
    notifyListeners();
  }

  /// Points the whole wallet at this saved node (terminal-style "select").
  /// The switch is narrated and verified by chain id like any other target.
  Future<void> activateNode(RpcNode node) async {
    if (!nodeUrlAllowed(
      node.url,
      allowPublicHttp: AppStorage.allowInsecureHttp,
    )) {
      throw StateError(
        'Unsupported node address. Use HTTPS, localhost/LAN HTTP, or enable '
        'public HTTP in Settings first.',
      );
    }
    rpc.note(
      'Active node set to "${node.label}" (${node.network}).',
      kind: RpcStoryKind.wait,
    );
    await setRpc(node.url);
  }

  Future<void> deleteNode(int index) async {
    if (index < 0 || index >= _nodes.length) return;
    final gone = _nodes[index];
    _nodes = [..._nodes]..removeAt(index);
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    rpc.note('Node "${gone.label}" removed.');
    final wasActive = gone.url == rpc.configuredRpc;
    if (wasActive) {
      await setRpc(BnbNetworks.defaultRpcs[rpc.network]!);
      rpc.note(
        'The active node was removed; switched back to the default node.',
        kind: RpcStoryKind.info,
      );
    }
    notifyListeners();
  }

  /// Wipes the saved phone book back to the official public nodes,
  /// labelled the way the terminal version labels them.
  Future<void> resetNodesToDefaults() async {
    const official = <String, List<String>>{
      'mainnet': [
        'BNB Chain official',
        'BNB Chain public backup',
        'Nariox public',
        'PublicNode mainnet',
        '1RPC public',
        'Blast public',
        '48.club public',
      ],
      'testnet': ['BNB Chain official testnet', 'PublicNode testnet'],
      'ethereum': [
        'PublicNode Ethereum',
        'LlamaRPC',
        'Cloudflare Ethereum',
        '1RPC Ethereum',
      ],
      'sepolia': ['PublicNode Sepolia', 'rpc.sepolia.org', 'dRPC Sepolia'],
    };
    _nodes = [
      for (final chain in Chains.all)
        for (var i = 0; i < chain.fallbacks.length; i++)
          RpcNode(
            label: (official[chain.key]?.length ?? 0) > i
                ? official[chain.key]![i]
                : '${chain.shortName} public ${i + 1}',
            url: chain.fallbacks[i],
            network: chain.key,
          ),
    ];
    await AppStorage.setNodes(_nodes);
    _syncNodePool();
    rpc.note('Node list reset to the official public list.');
    notifyListeners();
  }

  Future<void> addToken(TokenInfo token) async {
    if (_customTokens.any(
      (t) =>
          t.address.toLowerCase() == token.address.toLowerCase() &&
          t.network == token.network,
    )) {
      return;
    }
    _customTokens = [..._customTokens, token];
    await AppStorage.setCustomTokens(_customTokens);
    rpc.setCustomTokens(_customTokens);
    notifyListeners();
  }

  Future<void> removeToken(int index) async {
    if (index < 0 || index >= _customTokens.length) return;
    _customTokens = [..._customTokens]..removeAt(index);
    await AppStorage.setCustomTokens(_customTokens);
    rpc.setCustomTokens(_customTokens);
    notifyListeners();
  }

  Future<void> addProfile(WalletProfile profile) async {
    if (_profiles.any(
      (p) => p.address.toLowerCase() == profile.address.toLowerCase(),
    )) {
      return;
    }
    _profiles = [..._profiles, profile];
    await AppStorage.setProfiles(_profiles);
    notifyListeners();
  }

  Future<void> renameProfile(int index, String label) async {
    if (index < 0 || index >= _profiles.length) return;
    final old = _profiles[index];
    _profiles = [..._profiles]
      ..[index] = WalletProfile(
        label: label,
        address: old.address,
        source: old.source,
        createdAt: old.createdAt,
      );
    await AppStorage.setProfiles(_profiles);
    notifyListeners();
  }

  Future<void> deleteProfile(int index) async {
    if (index < 0 || index >= _profiles.length) return;
    _profiles = [..._profiles]..removeAt(index);
    await AppStorage.setProfiles(_profiles);
    notifyListeners();
  }

  Future<void> setBscscanKey(String? key) => setExplorerKey('mainnet', key);

  /// Persists an explorer key for one chain only. A key entered for Ethereum
  /// is never sent to BscScan and vice versa.
  Future<void> setExplorerKey(String network, String? key) async {
    final target = Chains.byKey(network);
    final trimmed = key?.trim();
    final empty = trimmed == null || trimmed.isEmpty;
    if (empty) {
      await AppStorage.clearExplorerKey(target.key);
      if (target.isEthereum) {
        _etherscanKey = null;
      } else {
        _bscscanKey = null;
      }
    } else {
      await AppStorage.setExplorerKey(target.key, trimmed);
      if (target.isEthereum) {
        _etherscanKey = trimmed;
      } else {
        _bscscanKey = trimmed;
      }
    }
    rpc.setExplorerKey(target.key, empty ? null : trimmed);
    notifyListeners();
  }

  Future<void> setUsePin(bool value) async {
    if (!value) {
      await AppSecurity.clearPin();
      await AppSecurity.clearPattern();
      _usePattern = false;
      _usePin = false;
      _appLocked = false;
    } else {
      // Choosing PIN replaces a pattern method; the PIN itself is set by the
      // caller before this method. Only touch secure storage when a pattern
      // actually exists so a test or keyring-less environment cannot hang.
      if (_usePattern) {
        await AppSecurity.clearPattern();
      }
      _usePattern = false;
      _usePin = true;
      _appLocked = true;
    }
    unawaited(
      logEvent(
        category: LogCategory.security,
        level: LogLevel.info,
        message: value ? 'App lock enabled.' : 'App lock disabled.',
        extra: {'simple': value ? 'Lock turned on' : 'Lock turned off'},
      ).catchError((_) {}),
    );
    notifyListeners();
  }

  /// Sets the pattern and, when the vault session is open, wraps both the
  /// settings and vault passwords for cold-start pattern unlock.
  Future<void> setPatternLock(String pattern) async {
    await AppSecurity.setPattern(pattern, vaultPassword: _vaultSessionPassword);
    await setUsePattern(true);
  }

  /// Selects pattern as the app-lock method. The pattern hash is written by
  /// the caller through AppSecurity.setPattern before this method.
  Future<void> setUsePattern(bool value) async {
    if (!value) {
      await AppSecurity.clearPattern();
      _usePattern = false;
      _usePin = await AppSecurity.hasPin();
      if (!_usePin) _appLocked = false;
    } else {
      _usePattern = true;
      _usePin = true;
      _appLocked = true;
    }
    unawaited(
      logEvent(
        category: LogCategory.security,
        level: LogLevel.info,
        message: value
            ? 'Pattern app lock enabled.'
            : 'Pattern app lock disabled.',
        extra: {'simple': value ? 'Pattern lock on' : 'Pattern lock off'},
      ).catchError((_) {}),
    );
    notifyListeners();
  }

  void lockApp() {
    if (!_usePin || !AppStorage.autoLockEnabled) return;
    _signingSessionGeneration++;
    _appLocked = true;
    notifyListeners();
  }

  void unlockApp() {
    _appLocked = false;
    notifyListeners();
  }

  // ---- encrypted local vault ----

  Future<List<VaultAccount>> loadVaultAccounts(String password) async {
    final list = await _readVaultJson(password);
    return _accountsFromJson(list);
  }

  /// Unlocks the vault for this session and caches the account list so the
  /// wallet manager can show, switch, rename, and remove accounts without
  /// asking for the same password on every rebuild.
  Future<List<VaultAccount>> unlockVaultAccounts(String password) async {
    final accounts = await loadVaultAccounts(password);
    _vaultSessionPassword = password;
    if (AppStorage.metadataUnlocked && _activeVaultId != null) {
      try {
        await _pendingLock.synchronized(() => _loadOwnedPending(password));
      } catch (_) {
        lockVaultSession();
        rethrow;
      }
    }
    _vaultAccountsCache = accounts;
    _vaultKnownAddresses = {
      for (final account in accounts) account.address.toLowerCase(),
    };
    if (!AppStorage.autoLockEnabled) {
      final settings = AppStorage.metadataSessionPassword;
      if (settings != null && settings.isNotEmpty) {
        unawaited(
          AppSecurity.storeNoLockSecrets(
            settingsPassword: settings,
            vaultPassword: password,
          ).catchError((_) {}),
        );
      }
    }
    notifyListeners();
    return accounts;
  }

  /// Tries the session-only app password against the active vault. Returns
  /// true when the vault opened, false when it has a different password or no
  /// vault exists. Never displays a dialog and never logs the password.
  Future<bool> tryUnlockVaultWithSessionPassword() async {
    final password = AppStorage.metadataSessionPassword;
    if (password == null || password.isEmpty) return false;
    try {
      await unlockVaultAccounts(password);
      return true;
    } catch (_) {
      return false;
    }
  }

  List<VaultAccount> _accountsFromJson(List<Map<String, dynamic>>? list) {
    if (list == null) return [];
    final addresses = <String>{};
    return [
      for (final item in list)
        () {
          final label = '${item['label'] ?? ''}'.trim();
          final storedAddress = '${item['address'] ?? ''}';
          final key = WalletCore.privateKeyFromVaultHex(
            '${item['privateKeyHex'] ?? ''}',
          );
          final address = key.address.eip55With0x;
          if (label.isEmpty || !WalletCore.isValidAddress(storedAddress)) {
            throw const FormatException(
              'Vault contains an invalid account record.',
            );
          }
          if (address.toLowerCase() != storedAddress.toLowerCase()) {
            throw const FormatException(
              'Vault account address does not match its private key.',
            );
          }
          if (!addresses.add(address.toLowerCase())) {
            throw const FormatException('Vault contains duplicate accounts.');
          }
          return VaultAccount(
            label: label,
            address: address,
            keystoreJson: WalletCore.privateKeyHex(key),
            mnemonic: item['mnemonic']?.toString(),
            savedAt: item['savedAt']?.toString(),
          );
        }(),
    ];
  }

  /// Returns [tokens] plus any missing built-in BSC defaults.
  List<TokenInfo> withDefaultTokens(List<TokenInfo> tokens) {
    final result = [...tokens];
    for (final token in DefaultTokens.all) {
      final exists = result.any(
        (item) =>
            item.address.toLowerCase() == token.address.toLowerCase() &&
            item.network == token.network,
      );
      if (!exists) result.add(token);
    }
    return result;
  }

  Future<void> saveVaultAccount(
    String password, {
    required String label,
    required EthPrivateKey key,
    String? mnemonic,
  }) async {
    await withVaultOperationLock(() async {
      final originalBlob = await AppStorage.readVault();
      final existing = await _readVaultJson(password);
      final list = existing == null
          ? <Map<String, dynamic>>[]
          : List<Map<String, dynamic>>.from(existing);
      final normalizedLabel = label.trim();
      if (normalizedLabel.isEmpty || normalizedLabel.length > 100) {
        throw ArgumentError(
          'Vault account label must contain 1 to 100 characters.',
        );
      }
      final address = key.address.eip55With0x;
      final oldPending = [
        for (final account in list)
          if ('${account['address']}'.toLowerCase() == address.toLowerCase())
            ...((account['pendingTransactions'] as List?) ?? const []),
      ];
      list.removeWhere(
        (item) => '${item['address']}'.toLowerCase() == address.toLowerCase(),
      );
      list.add({
        'label': normalizedLabel,
        'address': address,
        'privateKeyHex': WalletCore.normalizePrivateKeyHex(
          bytesToHex(key.privateKey, include0x: true),
        ),
        if (oldPending.isNotEmpty) 'pendingTransactions': oldPending,
        'mnemonic': ?mnemonic,
        'savedAt': DateTime.now().toIso8601String(),
      });
      final blob = await _runVaultEncrypt(
        password,
        jsonEncode(list),
        await AppStorage.getOrGenerateDeviceSecret(),
      );
      await AppStorage.writeVaultAtomic(blob);
      // Never report "saved" until the written envelope decrypts and contains
      // the account we just added. This catches a device-key or encoding
      // mismatch at save time instead of at the next unlock.
      try {
        final verify = await _readVaultJson(password);
        final present = verify?.any(
          (item) => '${item['address']}'.toLowerCase() == address.toLowerCase(),
        );
        if (present != true) {
          throw StateError('Vault save could not be verified.');
        }
      } catch (error) {
        try {
          if (originalBlob != null) {
            await AppStorage.writeVaultAtomic(originalBlob);
          } else {
            await AppStorage.deleteVault();
          }
        } catch (_) {
          // Keep the original verification error; the caller must not report
          // success either way.
        }
        rethrow;
      }
      _vaultExists = true;
      _vaultSessionPassword = password;
      _vaultAccountsCache = _accountsFromJson(
        List<Map<String, dynamic>>.from(list),
      );
      _vaultKnownAddresses = {..._vaultKnownAddresses, address.toLowerCase()};
      notifyListeners();
    });
    if (AppStorage.metadataUnlocked) {
      await refreshVaults();
      if (_activeVaultId != null && _vaultSessionPassword == password) {
        await _pendingLock.synchronized(() => _loadOwnedPending(password));
      }
    }
  }

  Future<void> deleteVaultAccount(String password, String address) async {
    await withVaultOperationLock(() async {
      final existing = await _readVaultJson(password);
      if (existing == null) return;
      if (existing.any(
        (record) =>
            '${record['address']}'.toLowerCase() == address.toLowerCase() &&
            ((record['pendingTransactions'] as List?)?.isNotEmpty ?? false),
      )) {
        throw StateError(
          'Resolve pending transactions before removing this account.',
        );
      }
      final list = List<Map<String, dynamic>>.from(existing)
        ..removeWhere(
          (item) => '${item['address']}'.toLowerCase() == address.toLowerCase(),
        );
      final blob = await _runVaultEncrypt(
        password,
        jsonEncode(list),
        await AppStorage.getOrGenerateDeviceSecret(),
      );
      await AppStorage.writeVaultAtomic(blob);
      _vaultAccountsCache = _accountsFromJson(
        List<Map<String, dynamic>>.from(list),
      );
      _vaultKnownAddresses.remove(address.toLowerCase());
      notifyListeners();
    });
  }

  /// Renames a vault account at [index] to [newLabel]. Requires the vault password.
  Future<void> renameVaultAccount(
    String password,
    int index,
    String newLabel,
  ) async {
    await withVaultOperationLock(() async {
      final existing = await _readVaultJson(password);
      if (existing == null || index < 0 || index >= existing.length) {
        throw StateError('Vault account not found.');
      }
      final normalizedLabel = newLabel.trim();
      if (normalizedLabel.isEmpty || normalizedLabel.length > 100) {
        throw ArgumentError(
          'Vault account label must contain 1 to 100 characters.',
        );
      }
      // Mutate the decrypted record itself rather than rebuilding it from the
      // display model. This preserves mnemonic and future schema fields.
      final updated = List<Map<String, dynamic>>.from(existing);
      updated[index] = Map<String, dynamic>.from(updated[index])
        ..['label'] = normalizedLabel;
      final blob = await _runVaultEncrypt(
        password,
        jsonEncode(updated),
        await AppStorage.getOrGenerateDeviceSecret(),
      );
      await AppStorage.writeVaultAtomic(blob);
      _vaultAccountsCache = _accountsFromJson(updated);
      notifyListeners();
    });
  }

  VaultAccount vaultAccountAt(int index) {
    final cached = _vaultAccountsCache;
    if (cached == null) {
      throw StateError('Unlock the vault first.');
    }
    if (index < 0 || index >= cached.length) {
      throw StateError('Vault account not found.');
    }
    return cached[index];
  }

  Future<void> renameVaultAccountWithSession(int index, String newLabel) {
    final password = _vaultSessionPassword;
    if (password == null) {
      throw StateError('Unlock the vault first.');
    }
    return renameVaultAccount(password, index, newLabel);
  }

  Future<void> saveVaultAccountWithSession({
    required String label,
    required EthPrivateKey key,
    String? mnemonic,
  }) {
    final password = _vaultSessionPassword;
    if (password == null) {
      throw StateError('Unlock the vault first.');
    }
    return saveVaultAccount(
      password,
      label: label,
      key: key,
      mnemonic: mnemonic,
    );
  }

  Future<VaultAccount> unlockVaultAccount(String password, int index) async {
    final cached = _vaultAccountsCache;
    final accounts = cached != null && _vaultSessionPassword == password
        ? cached
        : await loadVaultAccounts(password);
    if (index < 0 || index >= accounts.length) {
      throw StateError('Vault account not found.');
    }
    return accounts[index];
  }

  /// Opens a vault account and remembers only its public locator. The private
  /// key stays inside the encrypted vault record; the locator lets the next
  /// cold start reopen the same wallet after the vault is unlocked.
  Future<void> activateVaultAccount(VaultAccount account) async {
    if (highValueMode) {
      throw StateError(
        'High-value mode is watch-only. Open a cold signer to authorize '
        'transactions; this device will not load a private key.',
      );
    }
    await unlock(
      WalletCore.privateKeyFromHex(account.keystoreJson),
      mnemonic: account.mnemonic,
    );
    final id = _activeVaultId ?? AppStorage.activeVaultId ?? 'default';
    _lastVaultAccountVaultId = id;
    _lastVaultAccountAddress = account.address;
    await AppStorage.setLastVaultAccount(vaultId: id, address: account.address);
  }

  /// Reopens the last active vault wallet after [unlockVaultAccounts] has
  /// succeeded. Returns false when there is no saved locator, the vault was
  /// switched, or the account no longer exists.
  Future<bool> restoreLastVaultAccount() async {
    final id = _lastVaultAccountVaultId;
    final address = _lastVaultAccountAddress;
    final accounts = _vaultAccountsCache;
    final activeId = _activeVaultId ?? AppStorage.activeVaultId ?? 'default';
    if (id == null || address == null || accounts == null || id != activeId) {
      return false;
    }
    VaultAccount? match;
    for (final account in accounts) {
      if (account.address.toLowerCase() == address.toLowerCase()) {
        match = account;
        break;
      }
    }
    if (match == null) return false;
    await activateVaultAccount(match);
    return true;
  }

  Future<List<Map<String, dynamic>>?> _readVaultJson(String password) async {
    final blob = await AppStorage.readVault();
    if (blob == null) return null;
    final device = await AppStorage.getOrGenerateDeviceSecret();
    final json = await _runVaultDecrypt(password, blob, device);
    final file = await AppStorage.vaultFile();
    if (VaultCipher.isLegacy(blob)) {
      await _migrateVaultAt(file.path, blob, json, password, device);
    } else {
      // A crash after the v3 write can leave the temporary legacy copy behind.
      // It is only removed after the current v3 file decrypts successfully.
      final backup = File('${file.path}.pre-v3.bak');
      if (await backup.exists()) {
        final current = await AppStorage.readVaultAt(file.path);
        if (current != null &&
            VaultCipher.isV3(current) &&
            await VaultCipher.decrypt(password, current, device) == json) {
          try {
            await AppStorage.deleteVaultAt(backup.path);
          } catch (_) {}
        }
      }
    }
    return List<Map<String, dynamic>>.from(jsonDecode(json) as List);
  }

  /// Crash-safe v1/v2 → v3 migration for one vault file.
  ///
  /// The original is copied to a mode-0600 `.pre-v3.bak`, the v3 file is
  /// written atomically, then read back and decrypted. Only after the account
  /// addresses validate and the bytes match do we shred the temporary backup.
  /// Any failure leaves the original in place (or restores it) and throws.
  Future<void> _migrateVaultAt(
    String path,
    String legacyBlob,
    String clearJson,
    String password,
    String device,
  ) async {
    if (!VaultCipher.isLegacy(legacyBlob)) return;
    final decoded = jsonDecode(clearJson);
    if (decoded is! List) {
      throw const FormatException('Vault payload is not an account list.');
    }
    final accounts = List<Map<String, dynamic>>.from(decoded);
    // Validate every address and key before replacing the old envelope.
    _accountsFromJson(accounts);
    final file = File(path);
    final backup = File('$path.pre-v3.bak');
    final backupWrite = await atomicWrite(backup, legacyBlob);
    if (!backupWrite.committed) {
      throw StateError(
        'Vault migration backup failed: ${backupWrite.error ?? 'not committed'}',
      );
    }
    final replacement = await VaultCipher.encrypt(password, clearJson, device);
    final write = await atomicWrite(file, replacement);
    if (write.state != AtomicWriteState.committedVerified) {
      throw StateError(
        'Vault migration write was not verified: '
        '${write.error ?? 'not committed'}',
      );
    }
    final persisted = await AppStorage.readVaultAt(path);
    if (persisted == null ||
        await VaultCipher.decrypt(password, persisted, device) != clearJson) {
      // Put the legacy bytes back before reporting failure.
      await atomicWrite(file, legacyBlob);
      throw StateError('Vault migration read-back verification failed.');
    }
    // The replacement is authenticated; retire the temporary legacy copy.
    await AppStorage.deleteVaultAt(backup.path);
    rpc.note(
      'Vault upgraded to the v3 two-factor envelope.',
      kind: RpcStoryKind.ok,
    );
  }

  /// Told once per session, then never repeated: where the device key lives
  /// right now, in plain words. Honest about the keyring being off the hot
  /// path on desktops after the freeze reports.
  void _noteDeviceHome() {
    if (!AppStorage.lastDeviceSecretFromDrawer) return;
    if (_drawerNoteShown) return;
    _drawerNoteShown = true;
    rpc.note(
      'The second vault key is stored in an owner-only file on this computer. '
      'The desktop keyring is intentionally not used because it froze '
      'low-memory systems. The vault cannot be opened on another computer '
      'without this device.',
      kind: RpcStoryKind.info,
    );
  }

  bool _drawerNoteShown = false;

  /// The 64 MiB Argon2id work runs on a worker isolate so the window keeps
  /// answering the desktop while it happens (the Ubuntu "Force Quit / Wait"
  /// freeze the taste test caught). Narration keeps multi-second stretches
  /// looking like work — not like a hang.
  Future<String> _runVaultEncrypt(
    String password,
    String plaintext,
    String device,
  ) async {
    if (kDebugMode && vaultEncryptOverride != null) {
      return vaultEncryptOverride!(password, plaintext, device);
    }
    _noteDeviceHome();
    rpc.note(
      'Encrypting the vault with Argon2id (64 MiB)…',
      kind: RpcStoryKind.wait,
    );
    final watch = Stopwatch()..start();
    final blob = await compute(vaultEncryptJob, <String>[
      password,
      plaintext,
      device,
    ]);
    watch.stop();
    rpc.note(
      'Vault encrypted in ${watch.elapsedMilliseconds} ms on a helper worker; '
      'the window stayed responsive.',
      kind: RpcStoryKind.ok,
    );
    return blob;
  }

  Future<String> _runVaultDecrypt(
    String password,
    String blob,
    String device,
  ) async {
    if (kDebugMode && vaultDecryptOverride != null) {
      return vaultDecryptOverride!(password, blob, device);
    }
    _noteDeviceHome();
    rpc.note(
      'Decrypting the vault (Argon2id, 64 MiB)…',
      kind: RpcStoryKind.wait,
    );
    final watch = Stopwatch()..start();
    final json = await compute(vaultDecryptJob, <String>[
      password,
      blob,
      device,
    ]);
    watch.stop();
    rpc.note(
      'Vault opened in ${watch.elapsedMilliseconds} ms. Keys stay in this device only.',
      kind: RpcStoryKind.ok,
    );
    return json;
  }

  // ---- local receipts (encrypted) + pending transactions ----

  List<PendingTx> _pending = [];

  List<VaultEntry> _vaults = [];
  String? _activeVaultId;
  String? _lastVaultAccountVaultId;
  String? _lastVaultAccountAddress;

  /// Registered vaults, newest last.
  List<VaultEntry> get vaults => List.unmodifiable(_vaults);
  String? get activeVaultId => _activeVaultId;
  String get activeVaultLabel {
    for (final entry in _vaults) {
      if (entry.id == _activeVaultId) return entry.label;
    }
    return _vaults.isEmpty ? 'Main' : _vaults.first.label;
  }

  /// Outgoing transactions this device saw broadcast and not yet resolved.
  /// Public chain facts only — no keys, no secrets. Scoped to the active vault.
  List<PendingTx> get pendingTxs => List.unmodifiable(
    _pending.where((t) => t.vaultId == null || t.vaultId == _activeVaultId),
  );

  static List<PendingTx> _decodePending(String? json) {
    if (json == null || json.isEmpty) return [];
    final rows = jsonDecode(json) as List;
    return [
      for (final row in rows) PendingTx.fromJson(row as Map<String, dynamic>),
    ];
  }

  final _pendingLock = Lock();

  void _forgetOwnedPending() {
    _loadedPendingVault = null;
    _loadedPendingJson = '[]';
    if (AppStorage.metadataUnlocked) {
      _pending = _decodePending(AppStorage.getPendingTxsJson());
    }
  }

  Future<void> _editPending(List<PendingTx> Function() change) =>
      _pendingLock.synchronized(() async {
        final before = _pending;
        final after = change();
        if (identical(before, after)) return;
        _pending = after;
        try {
          await _persistPending();
        } catch (_) {
          if (AppStorage.metadataUnlocked) {
            // Reconcile from both authenticated stores on the next unlock.
            // A verified wallet write may already have committed.
            lockVaultSession();
          } else if (identical(_pending, after)) {
            _pending = before;
          }
          rethrow;
        }
      });

  Future<void> addPendingTx(PendingTx tx) => _editPending(() {
    final row =
        tx.vaultId == null &&
            !watchOnly &&
            (!AppStorage.metadataUnlocked || isSavedInVault(tx.from))
        ? tx.copyWith(vaultId: _activeVaultId)
        : tx;
    if (row.vaultId != null && row.vaultId != _activeVaultId) {
      throw StateError('Unlock the owning wallet first.');
    }
    return [
      row,
      ..._pending.where((t) => t.hash != row.hash || t.vaultId != row.vaultId),
    ];
  });

  /// True when a previous signed/broadcast transaction for [from] never got a
  /// definitive answer. New sends are blocked until it is checked, because
  /// retrying blindly can sign a second payment with the next nonce.
  bool hasUnresolvedBroadcast(String from) => _pending.any(
    (t) =>
        t.from.toLowerCase() == from.toLowerCase() &&
        (t.vaultId == null || t.vaultId == _activeVaultId) &&
        (t.status == 'unknown' || t.status == 'signed'),
  );

  /// Re-checks an uncertain broadcast against the active node and the
  /// configured fallback pool. Returns true when the transaction is confirmed
  /// (the row is removed). A transaction found in a mempool is marked
  /// broadcast so the next send is not blocked by a false unknown.
  Future<bool> checkPendingTx(String hash) async {
    PendingTx? row;
    for (final tx in pendingTxs) {
      if (tx.hash == hash) {
        row = tx;
        break;
      }
    }
    if (row == null) return true;
    try {
      final receipt = await rpc.receipt(hash);
      if (receipt != null) {
        await removePendingTx(hash);
        return true;
      }
      if (await rpc.isTransactionKnown(hash)) {
        await updatePendingTx(hash, (tx) => tx.copyWith(status: 'broadcast'));
      }
    } catch (_) {
      // A network failure is not evidence that the transaction failed.
    }
    return false;
  }

  /// Re-broadcasts the exact saved signed bytes. This is not a new payment:
  /// the hash and nonce are unchanged, so retrying is safe and standard.
  Future<bool> retryPendingBroadcast(String hash) async {
    PendingTx? row;
    for (final tx in pendingTxs) {
      if (tx.hash == hash) {
        row = tx;
        break;
      }
    }
    final raw = row?.rawHex;
    if (row == null || raw == null || raw.isEmpty) return false;
    await rpc.sendRawHex(raw);
    await updatePendingTx(hash, (tx) => tx.copyWith(status: 'broadcast'));
    return true;
  }

  Future<void> updatePendingTx(
    String hash,
    PendingTx Function(PendingTx) change,
  ) => _editPending(() {
    if (!pendingTxs.any((t) => t.hash == hash)) return _pending;
    return [
      for (final t in _pending)
        if (t.hash == hash &&
            (t.vaultId == null || t.vaultId == _activeVaultId))
          change(t)
        else
          t,
    ];
  });

  Future<void> removePendingTx(String hash) => _editPending(() {
    if (!pendingTxs.any((t) => t.hash == hash)) return _pending;
    return [
      for (final t in _pending)
        if (t.hash != hash ||
            (t.vaultId != null && t.vaultId != _activeVaultId))
          t,
    ];
  });

  String? _loadedPendingVault;
  String _loadedPendingJson = '[]';

  Future<void> _loadOwnedPending(String password) async {
    final id = _activeVaultId!;
    final records = await _readVaultJson(password);
    if (records == null) {
      throw StateError('Wallet vault unavailable.');
    }
    final staged = _decodePending(AppStorage.getPendingTxsJson());
    final owned = <String, PendingTx>{};
    final originalRows = [
      for (final account in records)
        ...((account['pendingTransactions'] as List?) ?? const []),
    ];
    for (final item in originalRows) {
      // The authenticated wallet envelope supplies ownership. Local registry
      // IDs may differ when a portable wallet backup is restored.
      final tx = PendingTx.fromJson(item as Map<String, dynamic>)
          .copyWith(vaultId: id);
      if (tx.hash.isEmpty || owned.containsKey(tx.hash)) {
        throw StateError('Invalid pending transaction collection.');
      }
      owned[tx.hash] = tx;
    }
    final originalOwned = jsonEncode(originalRows);
    for (final tx in staged.where((tx) => tx.vaultId == id)) {
      final existing = owned[tx.hash];
      if (existing != null &&
          jsonEncode(existing.toJson()) != jsonEncode(tx.toJson())) {
        throw StateError('Conflicting pending transaction. Migration stopped.');
      }
      owned[tx.hash] = tx;
    }
    if (_activeVaultId != id || _vaultSessionPassword != password) {
      throw StateError('Wallet changed.');
    }
    _loadedPendingVault = id;
    _loadedPendingJson = originalOwned;
    _pending = [...staged.where((tx) => tx.vaultId != id), ...owned.values];
    if (staged.any((tx) => tx.vaultId == id)) await _persistPending();
  }

  Future<void> _persistPending() async {
    final id = _activeVaultId;
    final password = _vaultSessionPassword;
    final snapshot = List<PendingTx>.of(_pending);
    if (AppStorage.metadataUnlocked && id != null && password != null) {
      await withVaultOperationLock(() async {
        if (_activeVaultId != id || _vaultSessionPassword != password) {
          throw StateError('Wallet changed.');
        }
        final records = await _readVaultJson(password);
        if (records == null || records.isEmpty) {
          throw StateError('Wallet vault unavailable.');
        }
        final previousOwned = [
          for (final account in records)
            ...((account['pendingTransactions'] as List?) ?? const []),
        ];
        if ((_loadedPendingVault != id && previousOwned.isNotEmpty) ||
            (_loadedPendingVault == id &&
                jsonEncode(previousOwned) != _loadedPendingJson)) {
          throw StateError(
            'Pending transactions changed. Unlock the wallet again.',
          );
        }
        final owned = snapshot.where((tx) => tx.vaultId == id).toList();
        for (final account in records) {
          account.remove('pendingTransactions');
        }
        // Store the vault-level collection once in the existing account-list payload.
        records.first['pendingTransactions'] = [
          for (final tx in owned) tx.toJson()..remove('vaultId'),
        ];
        final device = await AppStorage.getOrGenerateDeviceSecret();
        final clear = jsonEncode(records);
        final blob = await _runVaultEncrypt(password, clear, device);
        if (blob.length > 5 * 1024 * 1024) {
          throw StateError('Wallet vault exceeds size limit.');
        }
        if (_activeVaultId != id || _vaultSessionPassword != password) {
          throw StateError('Wallet changed.');
        }
        final entry = _vaultEntry(id);
        if (entry == null || AppStorage.activeVaultEntry?.id != id) {
          throw StateError('Wallet changed.');
        }
        final file = File(entry.file);
        (await atomicWrite(file, blob)).getOrThrow();
        final persisted = await AppStorage.readVaultAt(entry.file);
        if (persisted == null ||
            await _runVaultDecrypt(password, persisted, device) != clear) {
          throw StateError('Pending transaction verification failed.');
        }
        if (_activeVaultId != id || _vaultSessionPassword != password) {
          throw StateError('Wallet changed.');
        }
        _loadedPendingVault = id;
        _loadedPendingJson = jsonEncode(records.first['pendingTransactions']);
        final remaining = jsonEncode([
          for (final tx in snapshot)
            if (tx.vaultId != id) tx.toJson(),
        ]);
        if (remaining != (AppStorage.getPendingTxsJson() ?? '[]')) {
          await AppStorage.setPendingTxsJson(remaining);
        }
      });
    } else {
      if (AppStorage.metadataUnlocked &&
          id != null &&
          snapshot.any((tx) => tx.vaultId == id)) {
        throw StateError(
          'Unlock the owning wallet to change pending transactions.',
        );
      }
      await AppStorage.setPendingTxsJson(
        jsonEncode([for (final t in snapshot) t.toJson()]),
      );
    }
    _bumpDataRevision();
    notifyListeners();
  }

  /// The locally kept receipts, newest first. Empty when the wallet is
  /// locked or when the file cannot be opened with this wallet's key.
  Future<List<LocalReceipt>> loadLocalReceipts() async {
    final key = _key;
    if (key == null) return [];
    try {
      final encoded = await AppStorage.readReceipts();
      if (encoded == null) return [];
      final storeKey = await ReceiptStore.deriveKey(
        key.privateKey,
        await AppStorage.getOrGenerateDeviceSecret(),
      );
      return await ReceiptStore.decode(storeKey, encoded) ?? [];
    } catch (_) {
      return [];
    }
  }

  static final Lock _receiptMutationLock = Lock();

  /// Returns false if the existing archive cannot be safely read or saved.
  Future<bool> addLocalReceipt(LocalReceipt receipt) async {
    final key = _key;
    if (key == null) return false;
    return _mutateReceipts(
      key,
      (existing) => [receipt, ...existing.where((r) => r.hash != receipt.hash)],
    );
  }

  Future<void> updateLocalReceipt(
    String hash,
    LocalReceipt Function(LocalReceipt) change,
  ) async {
    final key = _key;
    if (key == null) return;
    await _mutateReceipts(
      key,
      (existing) => !existing.any((r) => r.hash == hash)
          ? null
          : [
              for (final r in existing)
                if (r.hash == hash) change(r) else r,
            ],
    );
  }

  Future<bool> _mutateReceipts(
    EthPrivateKey key,
    List<LocalReceipt>? Function(List<LocalReceipt>) change,
  ) async {
    try {
      final saved = await _receiptMutationLock.synchronized(
        () => withProcessStorageLock(() async {
          if (!identical(_key, key)) return false;
          final storeKey = await ReceiptStore.deriveKey(
            key.privateKey,
            await AppStorage.getOrGenerateDeviceSecret(),
          );
          final encoded = await AppStorage.readReceipts(strict: true);
          final existing = encoded == null
              ? <LocalReceipt>[]
              : await ReceiptStore.decode(storeKey, encoded);
          if (existing == null || !identical(_key, key)) return false;
          final updated = change(existing);
          if (updated == null) return false;
          final output = await ReceiptStore.encode(storeKey, updated);
          if (!identical(_key, key)) return false;
          await AppStorage.writeReceiptsAtomic(output);
          return true;
        }),
      );
      if (saved) {
        _bumpDataRevision();
        notifyListeners();
      }
      return saved;
    } catch (_) {
      return false;
    }
  }

  // ---- auto lock + full erase ----

  int get autoLockSeconds => AppStorage.autoLockSeconds;
  bool get autoLockEnabled => AppStorage.autoLockEnabled;
  bool get highValueMode => AppStorage.highValueMode;

  /// Enables the reviewable high-value coordinator mode. It requires that this
  /// process holds no hot key, that an app lock exists, and that auto-lock is
  /// on. It never converts a single-key balance into threshold custody.
  Future<void> setHighValueMode(bool enabled) async {
    if (enabled) {
      if (!coldMode && !onlineMode && !watchOnly) {
        throw StateError(
          'Switch to Online companion or Cold signer first. High-value mode '
          'must never sign from a hot software wallet on this device.',
        );
      }
      if (!_usePin) {
        throw StateError(
          'Set an app pattern or PIN before enabling high-value mode.',
        );
      }
      if (!AppStorage.autoLockEnabled) {
        await setAutoLockEnabled(true);
      }
      if (_key != null) {
        throw StateError(
          'A private key is loaded in this process. Lock it and reopen as a '
          'watch-only or cold session first.',
        );
      }
    }
    await AppStorage.setHighValueMode(enabled);
    notifyListeners();
  }

  Future<void> setAutoLockSeconds(int seconds) async {
    await AppStorage.setAutoLockSeconds(seconds);
    notifyListeners();
  }

  /// Master switch for app + wallet auto-lock. Turning it off keeps this
  /// session open and stores a device-key-wrapped unlock secret so a cold
  /// start also opens directly. Turning it back on deletes that secret.
  Future<void> setAutoLockEnabled(bool enabled) async {
    await AppStorage.setAutoLockEnabled(enabled);
    if (enabled) {
      try {
        await AppSecurity.clearNoLockSecrets();
      } catch (_) {
        // A keyring-less test/desktop session can still turn locking on.
      }
    } else {
      _appLocked = false;
      final settings = AppStorage.metadataSessionPassword;
      if (settings != null && settings.isNotEmpty) {
        try {
          await AppSecurity.storeNoLockSecrets(
            settingsPassword: settings,
            vaultPassword: _vaultSessionPassword,
          );
        } catch (_) {
          // The session is still unlocked; a cold start may ask for the
          // password if this device cannot wrap the secret.
        }
      }
    }
    notifyListeners();
  }

  int get wipeAfterFailures => AppStorage.wipeAfterFailures;
  Future<void> setWipeAfterFailures(int failures) async {
    await AppStorage.setWipeAfterFailures(failures.clamp(0, 50));
    notifyListeners();
  }

  bool get showUsd => AppStorage.showUsd;
  Future<void> setShowUsd(bool value) async {
    await AppStorage.setShowUsd(value);
    notifyListeners();
    if (value) {
      unawaited(PriceService.instance.loadCache());
      unawaited(PriceService.instance.refresh(force: true));
    } else {
      await PriceService.instance.clearForKillSwitch();
    }
  }

  String get priceProvider => AppStorage.priceProvider;
  Future<void> setPriceProvider(String value) async {
    await AppStorage.setPriceProvider(value);
    notifyListeners();
    if (showUsd) unawaited(PriceService.instance.refresh(force: true));
  }

  Future<String?> priceApiKey(String provider) =>
      AppStorage.getPriceApiKey(provider);
  Future<void> setPriceApiKey(String provider, String? key) async {
    final trimmed = key?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await AppStorage.clearPriceApiKey(provider);
    } else {
      await AppStorage.setPriceApiKey(provider, trimmed);
    }
    await PriceService.instance.reloadKeys();
    notifyListeners();
  }

  Future<void> setTorEnabled(bool value) async {
    if (value) {
      // Tor and a custom proxy are mutually exclusive. Keeping both selected
      // would make the effective route depend on an internal priority order.
      await AppStorage.clearProxy();
    }
    await AppStorage.setTorEnabled(value);
    await rpc.privacyChanged();
    notifyListeners();
  }

  bool get torEnabled => AppStorage.torEnabled;
  String get torHost => AppStorage.torHost;
  int get torPort => AppStorage.torPort;
  SpendingPolicy get spendingPolicy => SpendingPolicy(
    frozen: AppStorage.spendingFrozen,
    maxPerTxWei: AppStorage.spendingMaxPerTxWei,
    allowlist: AppStorage.spendingAllowlist.toSet(),
  );

  Future<void> setSpendingFrozen(bool value) async {
    await AppStorage.setSpendingFrozen(value);
    notifyListeners();
  }

  Future<void> setSpendingMaxPerTxWei(BigInt value) async {
    await AppStorage.setSpendingMaxPerTxWei(value);
    notifyListeners();
  }

  Future<void> setSpendingAllowlist(List<String> values) async {
    await AppStorage.setSpendingAllowlist(values);
    notifyListeners();
  }

  GlobalProxyConfig get torUpstream => AppStorage.torUpstream;
  int get torChainDepth => AppStorage.torChainDepth;

  Future<void> setTorUpstream(GlobalProxyConfig config) async {
    await AppStorage.setTorUpstream(config);
    await rpc.privacyChanged();
    notifyListeners();
  }

  Future<void> setTorChainDepth(int value) async {
    await AppStorage.setTorChainDepth(value);
    notifyListeners();
  }

  GlobalProxyConfig get globalProxy => AppStorage.globalProxy;

  bool get proxyEnabled => AppStorage.globalProxy.enabled;

  /// Saves and activates a custom proxy. Selecting a usable proxy turns Tor
  /// off, so exactly one privacy route is active at a time.
  Future<void> setGlobalProxy(GlobalProxyConfig config) async {
    if (config.type != ProxyType.none && !config.enabled) {
      throw ArgumentError('Proxy host and port are required.');
    }
    if (config.type != ProxyType.none) {
      await AppStorage.setTorEnabled(false);
    }
    await AppStorage.setGlobalProxy(config);
    await rpc.privacyChanged();
    notifyListeners();
  }

  Future<void> disableProxy() =>
      setGlobalProxy(const GlobalProxyConfig.disabled());

  Future<void> setTorHostPort(String host, int port) async {
    await AppStorage.setTorHost(host.trim());
    await AppStorage.setTorPort(port);
    rpc.privacyChanged();
    notifyListeners();
  }

  /// Move the encrypted vault to a custom path.
  ///
  /// Reads the vault with [password], decrypts it, and writes it to [newPath]
  /// using atomic write. The new path becomes the active vault location.
  ///
  /// Security guarantees:
  /// - Verifies password against active vault
  /// - Uses atomic write with secure temporary file
  /// - Rejects symlink destinations
  /// - Prevents concurrent vault operations
  /// - Verifies written content after move
  Future<void> moveVault(String password, String newPath) async {
    if (!hasVault) throw StateError('No vault exists to move.');
    if (newPath.trim().isEmpty) {
      throw ArgumentError('New path cannot be empty.');
    }

    await withVaultOperationLock(() async {
      final json = await _readVaultJson(password);
      if (json == null) throw StateError('Vault not found or wrong password.');

      final device = await AppStorage.getOrGenerateDeviceSecret();
      final blob = await _runVaultEncrypt(password, jsonEncode(json), device);

      // Write to new location atomically using secure atomic write
      final newFile = File(newPath);
      if (await isSymlink(newPath)) {
        throw StateError('Destination is a symbolic link, refusing to write.');
      }
      await AppStorage.ensureParentDir(newFile);
      final writeResult = await atomicWrite(newFile, blob);
      if (writeResult.state != AtomicWriteState.committedVerified) {
        throw StateError(
          'Vault move was not verified; active vault path was not changed: '
          '${writeResult.error}',
        );
      }

      // Update stored path and verify
      final verifyBlob = await readRegularFileNoFollow(
        newFile.path,
        maxBytes: 5 * 1024 * 1024,
        missingMessage: 'Moved vault disappeared before verification.',
        symlinkMessage:
            'Moved vault became a symbolic link before verification.',
      );
      if (verifyBlob == null || verifyBlob != blob) {
        throw StateError('Vault move verification failed.');
      }
      await AppStorage.setVaultPath(newPath);
      await AppStorage.updateActiveVaultPath(newPath);
      rpc.note('Vault moved to $newPath.', kind: RpcStoryKind.info);
      notifyListeners();
    });
  }

  /// Export the vault to a backup file at [exportPath].
  ///
  /// The exported file is a standard vault envelope (BNBVL004) that can be
  /// restored on this device or another with the same password + device secret.
  ///
  /// Security guarantees:
  /// - Verifies the supplied password against the active vault before export
  /// - Rejects incorrect passwords
  /// - Validates the vault envelope format (magic, version, structure)
  /// - Uses atomic output creation with restrictive permissions (0600)
  /// - Refuses to overwrite an existing file without explicit confirmation
  /// - Reads back and validates the exported file before reporting success
  /// - Never logs passwords, vault contents, seeds, or private keys
  /// - Prevents concurrent vault operations
  /// - Rejects symlink destinations
  /// Returns the validated encrypted vault blob for an Android SAF export.
  ///
  /// The password is verified and the envelope format is checked before the
  /// blob leaves the app. Nothing is written here.
  Future<String> exportVaultBlob(String password) async {
    if (!hasVault) throw StateError('No vault exists to export.');
    if (password.isEmpty) throw ArgumentError('Password cannot be empty.');
    return withVaultOperationLock(() async {
      final json = await _readVaultJson(password);
      if (json == null) {
        throw StateError('Wrong vault password. Export aborted.');
      }
      final blob = await PortableBackup.encrypt(
        password: password,
        accountsJson: jsonEncode(json),
        label: activeVaultLabel,
      );
      if (blob.length > 5 * 1024 * 1024) {
        throw StateError('Backup is too large. Export aborted.');
      }
      return blob;
    });
  }

  Future<void> exportVault(String password, String exportPath) async {
    if (!hasVault) throw StateError('No vault exists to export.');
    if (password.isEmpty) throw ArgumentError('Password cannot be empty.');

    // Acquire lock to prevent concurrent vault operations
    await withVaultOperationLock(() async {
      // Verify the password against the active vault BEFORE exporting.
      // This prevents exporting with a wrong password and ensures the user
      // knows the correct password for the exported vault.
      final json = await _readVaultJson(password);
      if (json == null) {
        throw StateError('Wrong vault password. Export aborted.');
      }

      // The disaster-recovery backup is deliberately portable: it depends on
      // the password only, so it can be restored on a new machine without the
      // old device secret.
      final blob = await PortableBackup.encrypt(
        password: password,
        accountsJson: jsonEncode(json),
        label: activeVaultLabel,
      );
      if (blob.length > 5 * 1024 * 1024) {
        throw StateError('Backup is too large. Export aborted.');
      }

      final exportFile = File(exportPath);

      // Refuse symlink destinations. The no-follow check is independent of
      // exists(), so a BROKEN symlink (over which exists() answers false) is
      // refused exactly like a valid one.
      if (await isSymlink(exportPath)) {
        throw StateError('Destination is a symbolic link, refusing to write.');
      }

      // Refuse to overwrite an existing backup without explicit user action.
      if (await exportFile.exists()) {
        throw StateError(
          'Export file already exists. Remove it first or choose a different path.',
        );
      }

      await AppStorage.ensureParentDir(exportFile);

      // Atomic write with restrictive permissions using secure temp file
      final writeResult = await atomicWrite(exportFile, blob);
      if (writeResult.state != AtomicWriteState.committedVerified) {
        throw StateError('Export was not verified: ${writeResult.error}');
      }

      // Read back and validate the exported file
      final verifyBlob = await readRegularFileNoFollow(
        exportFile.path,
        maxBytes: 5 * 1024 * 1024,
        missingMessage: 'Export disappeared before verification.',
        symlinkMessage: 'Export became a symbolic link before verification.',
      );
      if (verifyBlob == null || verifyBlob != blob) {
        throw StateError('Export verification failed: file content mismatch.');
      }

      // Validate the exported file can be parsed as a valid vault envelope
      _validateVaultMagic(verifyBlob);
      if (verifyBlob.length > 5 * 1024 * 1024) {
        throw StateError('Exported file validation failed.');
      }

      rpc.note('Vault exported to $exportPath.', kind: RpcStoryKind.info);
    });
  }

  /// Import a vault from a backup file at [importPath].
  ///
  /// Validates the envelope format and verifies the password against THE IMPORTED
  /// BACKUP (not the current vault). Replaces the active vault only after full
  /// validation and decryption succeeds.
  ///
  /// Security guarantees:
  /// - Reads and validates the SELECTED BACKUP file, not the current vault
  /// - Enforces regular-file checks, sensible size limits, recognized format/version
  /// - Verifies the supplied password by decrypting THE IMPORTED BACKUP
  /// - Verifies all required cryptographic authentication tags and device-key dependencies
  /// - Rejects truncated, malformed, corrupted, unsupported-version, wrong-password, and tampered files
  /// - Does NOT replace the active vault until validation and decryption succeed completely
  /// - Preserves the original vault if any step fails
  /// - Uses safe atomic replacement with restrictive permissions
  /// - Requires explicit user confirmation before replacing an existing vault
  /// - Reports success only after the new vault has been read back and validated
  /// - Prevents concurrent vault operations
  /// - Rejects symlink sources and destinations
  /// - Uses secure temporary files with restrictive permissions
  Future<void> importVault(
    String importPath, {
    String? password,
    bool verifyPassword = true, // Always verify by default for security
    required bool confirmReplace, // Explicit confirmation required
  }) async {
    if (password == null || password.isEmpty) {
      throw ArgumentError('Password is required to verify the backup.');
    }

    // Acquire lock to prevent concurrent vault operations
    await withVaultOperationLock(() async {
      // No-follow classification first: a symlink entry (valid or broken) at
      // the import path is refused BEFORE any read. The descriptor-pinned
      // re-refusal and O_NOFOLLOW open inside readRegularFileNoFollow close
      // the validate→use window that path-based prechecks cannot.
      if (await isSymlink(importPath)) {
        throw StateError('Import path is a symbolic link, refusing to read.');
      }

      // Pinned read (Linux): missing -> null; symlink/directory/special/
      // unreadable fail closed with honest StateErrors.
      final blob = await readRegularFileNoFollow(
        importPath,
        maxBytes: 5 * 1024 * 1024,
        tooLargeMessage: 'Import file is too large (max 5 MB).',
      );
      if (blob == null) {
        throw StateError('Import file not found: $importPath');
      }
      if (blob.isEmpty) throw StateError('Import file is empty.');

      // Validate the envelope format and version by checking base64-decoded magic bytes.
      final magic = _validateVaultMagic(blob);
      final bool portable = magic == 'BNBBKP01';
      String? portableAccountsJson;

      // Validate the backup can be decrypted with the provided password.
      // A portable backup needs only the password; a vault envelope also needs
      // this device's secret.
      try {
        final String decryptedJson;
        if (portable) {
          final data = await PortableBackup.decrypt(
            encoded: blob,
            password: password,
          );
          portableAccountsJson = data.accountsJson;
          decryptedJson = data.accountsJson;
        } else {
          final device = await AppStorage.getOrGenerateDeviceSecret();
          decryptedJson = await _decryptVaultBlob(blob, password, device);
        }
        final decoded = jsonDecode(decryptedJson) as List;
        if (decoded.isEmpty) {
          throw StateError('Imported vault contains no accounts.');
        }
        for (final item in decoded) {
          if (item is! Map<String, dynamic>) {
            throw StateError('Invalid vault account record format.');
          }
          if (item['label'] == null ||
              item['address'] == null ||
              item['privateKeyHex'] == null) {
            throw StateError(
              'Incomplete vault account record (missing label/address/key).',
            );
          }
        }
      } catch (e) {
        if (e is StateError || e is ArgumentError || e is VaultException) {
          rethrow;
        }
        throw StateError('Wrong password or corrupted/tampered backup file.');
      }

      // Require explicit user confirmation before replacing an existing vault
      if (!confirmReplace) {
        throw StateError(
          'Explicit confirmation required to replace the active vault.',
        );
      }

      // Check for existing vault and symlink destination
      final vaultFile = await AppStorage.vaultFile();
      if (hasVault) {
        if (!confirmReplace) {
          throw StateError(
            'A vault already exists. Explicit confirmation required to replace it.',
          );
        }
        if (await isSymlink(vaultFile.path)) {
          throw StateError(
            'Active vault destination is a symbolic link, refusing to replace.',
          );
        }
      }

      await AppStorage.ensureParentDir(vaultFile);

      // BACKUP ORIGINAL VAULT before replacement (if exists)
      String? originalBlob;
      if (hasVault) {
        originalBlob = await AppStorage.readVault();
        if (originalBlob == null) {
          throw StateError('Failed to read original vault for rollback.');
        }
      }

      try {
        // A portable backup is re-encrypted under this device's secret before
        // it becomes the active vault; a native vault envelope is written as-is.
        final blobToWrite = portable
            ? await _runVaultEncrypt(
                password,
                portableAccountsJson!,
                await AppStorage.getOrGenerateDeviceSecret(),
              )
            : blob;
        // Write the imported vault to a secure temporary location first, validate, then atomically replace
        final writeResult = await atomicWrite(vaultFile, blobToWrite);
        if (!writeResult.committed) {
          throw StateError('Import write failed: ${writeResult.error}');
        }
        if (writeResult.requiresRecovery) {
          throw StateError(
            'Import commit could not be verified: ${writeResult.error}',
          );
        }
        if (writeResult.error != null) {
          rpc.note(
            'Import write completed with durability warning: ${writeResult.error}',
            kind: RpcStoryKind.info,
          );
        }

        // Final validation: ensure the new vault can be opened with the password
        try {
          await _readVaultJson(password);
        } catch (_) {
          throw StateError(
            'Imported vault cannot be opened with the provided password after import.',
          );
        }

        _vaultExists = true;
        notifyListeners();

        rpc.note('Vault imported from $importPath.', kind: RpcStoryKind.info);
      } catch (e) {
        // ROLLBACK: Restore original vault on any failure
        if (originalBlob != null) {
          // Hook: before rollback write - for test injection
          StorageDebugHooks.beforeRollbackWrite?.call(
            vaultFile.path,
            originalBlob,
          );
          try {
            final injectRollbackFailure =
                StorageDebugHooks.injectRollbackWriteFailure;
            StorageDebugHooks.injectRollbackWriteFailure = false;
            final rollbackResult = await atomicWrite(
              vaultFile,
              originalBlob,
              injectPreCommitFailure: injectRollbackFailure,
            );
            StorageDebugHooks.afterRollbackWrite?.call(
              vaultFile.path,
              rollbackResult,
            );
            if (rollbackResult.state != AtomicWriteState.committedVerified) {
              rpc.note(
                'CRITICAL: Rollback was not verified - ${rollbackResult.error}. Manual recovery may be needed.',
                kind: RpcStoryKind.fail,
              );
            } else {
              // Verify rollback succeeded
              final rollbackBlob = await readRegularFileNoFollow(
                vaultFile.path,
                maxBytes: 5 * 1024 * 1024,
                missingMessage:
                    'Rollback destination disappeared before verification.',
                symlinkMessage: 'Rollback destination became a symbolic link before verification.',
              );
              if (rollbackBlob == null || rollbackBlob != originalBlob) {
                rpc.note(
                  'CRITICAL: Rollback failed - original vault may be corrupted!',
                  kind: RpcStoryKind.fail,
                );
              } else if (rollbackResult.error != null) {
                rpc.note(
                  'Import failed, original vault restored with warning: ${rollbackResult.error}',
                  kind: RpcStoryKind.info,
                );
              } else {
                rpc.note(
                  'Import failed, original vault restored successfully.',
                  kind: RpcStoryKind.info,
                );
              }
            }
          } catch (rollbackError) {
            rpc.note(
              'CRITICAL: Rollback failed with error: $rollbackError. Manual recovery may be needed.',
              kind: RpcStoryKind.fail,
            );
          }
        }
        rethrow;
      }
    });
  }

  /// Decrypts and validates a vault blob directly without touching the active vault.
  /// Used for validating imported backups with the provided password.
  Future<String> _decryptVaultBlob(
    String encoded,
    String password,
    String deviceSecret,
  ) async {
    return VaultCipher.validateAndDecrypt(encoded, password, deviceSecret);
  }

  /// Decrypts a specific vault during a switch/delete. Honors the test-only
  /// reversible override so multi-vault tests do not pay for 64 MiB Argon2id.
  Future<String> _decryptVaultForSwitch(
    String encoded,
    String password,
    String deviceSecret,
  ) async {
    if (kDebugMode && vaultDecryptOverride != null) {
      return vaultDecryptOverride!(password, encoded, deviceSecret);
    }
    return VaultCipher.validateAndDecrypt(encoded, password, deviceSecret);
  }

  /// Change the vault password.
  ///
  /// Reads the vault with [oldPassword], decrypts it, and re-encrypts with
  /// [newPassword] (new salt, new device KEK). Atomic write.
  ///
  /// Security guarantees:
  /// - Verifies old password against active vault
  /// - Generates new salt and re-encrypts with new password
  /// - Uses atomic write
  /// - Prevents concurrent vault operations
  Future<void> changeVaultPassword(
    String oldPassword,
    String newPassword,
  ) async {
    if (!hasVault) throw StateError('No vault exists.');
    if (oldPassword == newPassword) {
      throw ArgumentError('New password must be different from the old one.');
    }
    if (newPassword.isEmpty) {
      throw ArgumentError('The new password cannot be empty.');
    }

    await withVaultOperationLock(() async {
      final json = await _readVaultJson(oldPassword);
      if (json == null) throw StateError('Wrong password or vault not found.');

      final device = await AppStorage.getOrGenerateDeviceSecret();
      final blob = await _runVaultEncrypt(
        newPassword,
        jsonEncode(json),
        device,
      );

      await AppStorage.writeVaultAtomic(blob);
      _vaultSessionPassword = newPassword;
      rpc.note('Vault password changed.', kind: RpcStoryKind.info);
    });
  }

  /// Get information about the current vault.
  Future<Map<String, dynamic>> getVaultInfo() async {
    final file = await AppStorage.vaultFile();
    final customPath = AppStorage.getVaultPath();
    final exists = await file.exists();
    int? size;
    if (exists) {
      final stat = await file.stat();
      size = stat.size;
    }
    return {
      'path': file.path,
      'customPath': customPath,
      'exists': exists,
      'size': size,
      'isCustom': customPath != null,
    };
  }

  /// At most three independent vaults, each with its own password and file.
  static const int maxVaults = 3;

  VaultEntry? _vaultEntry(String id) {
    for (final entry in _vaults) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  Future<void> refreshVaults() async {
    _vaults = AppStorage.getVaultEntries();
    _activeVaultId = AppStorage.activeVaultEntry?.id;
    notifyListeners();
  }

  /// Creates an empty vault file and makes it active. The user then adds or
  /// imports the first wallet. The existing vault is left untouched.
  Future<void> createVault(String label, String password) async {
    final trimmed = label.trim();
    if (trimmed.isEmpty || trimmed.length > 60) {
      throw ArgumentError('Vault label must contain 1 to 60 characters.');
    }
    if (password.isEmpty) {
      throw ArgumentError('The vault password cannot be empty.');
    }
    if (_vaults.length >= maxVaults) {
      throw StateError(
        'At most $maxVaults vaults are supported on one device.',
      );
    }
    final id = 'v${DateTime.now().microsecondsSinceEpoch}';
    final file = await AppStorage.newVaultFile(id);
    final blob = await _runVaultEncrypt(
      password,
      '[]',
      await AppStorage.getOrGenerateDeviceSecret(),
    );
    final write = await atomicWrite(file, blob);
    if (write.state != AtomicWriteState.committedVerified) {
      throw StateError('New vault was not verified: ${write.error}');
    }
    final entry = VaultEntry(
      id: id,
      label: trimmed,
      file: file.path,
      createdAt: DateTime.now().toUtc().toIso8601String(),
    );
    final next = [..._vaults, entry];
    await AppStorage.saveVaultEntries(next, activeId: id);
    _vaults = next;
    _activeVaultId = id;
    _vaultExists = true;
    lock();
    _unlocked = false;
    notifyListeners();
    rpc.note('Vault "$trimmed" created.', kind: RpcStoryKind.info);
  }

  /// Verifies the target vault password, locks the current session, switches
  /// the active file and unlocks its accounts.
  Future<void> switchVault(String id, String password) async {
    final entry = _vaultEntry(id);
    if (entry == null) throw StateError('Vault not found.');
    final blob = await AppStorage.readVaultAt(entry.file);
    if (blob == null) throw StateError('Vault file not found.');
    final device = await AppStorage.getOrGenerateDeviceSecret();
    final json = await _decryptVaultForSwitch(blob, password, device);
    final decoded = jsonDecode(json);
    if (decoded is! List) {
      throw const FormatException('Vault payload is not an account list.');
    }
    final accounts = _accountsFromJson(
      List<Map<String, dynamic>>.from(decoded),
    );
    if (VaultCipher.isLegacy(blob)) {
      await _migrateVaultAt(entry.file, blob, json, password, device);
    }
    lock();
    await AppStorage.setActiveVaultId(id);
    _activeVaultId = id;
    _vaultExists = true;
    _vaultSessionPassword = password;
    if (AppStorage.metadataUnlocked) {
      try {
        await _pendingLock.synchronized(() => _loadOwnedPending(password));
      } catch (_) {
        lockVaultSession();
        rethrow;
      }
    }
    _vaultAccountsCache = accounts;
    _vaultKnownAddresses = {
      for (final account in accounts) account.address.toLowerCase(),
    };
    await restoreLastVaultAccount();
    notifyListeners();
    rpc.note('Switched to vault "${entry.label}".', kind: RpcStoryKind.info);
  }

  /// Selects a vault for the next unlock without needing its password.
  Future<void> selectVault(String id) async {
    final entry = _vaultEntry(id);
    if (entry == null) throw StateError('Vault not found.');
    lock();
    await AppStorage.setActiveVaultId(id);
    _activeVaultId = id;
    _vaultExists = await AppStorage.vaultExists();
    notifyListeners();
  }

  Future<void> renameVault(String id, String label) async {
    final trimmed = label.trim();
    if (trimmed.isEmpty || trimmed.length > 60) {
      throw ArgumentError('Vault label must contain 1 to 60 characters.');
    }
    if (_vaultEntry(id) == null) throw StateError('Vault not found.');
    final next = [
      for (final entry in _vaults)
        if (entry.id == id) entry.copyWith(label: trimmed) else entry,
    ];
    await AppStorage.saveVaultEntries(next, activeId: _activeVaultId);
    _vaults = next;
    notifyListeners();
  }

  /// Deletes one vault after verifying its password. The file is shredded;
  /// only the recovery phrase or a portable backup can restore it.
  Future<void> deleteVault(String id, String password) async {
    final entry = _vaultEntry(id);
    if (entry == null) throw StateError('Vault not found.');
    if (password.isEmpty) throw ArgumentError('Vault password is required.');
    final blob = await AppStorage.readVaultAt(entry.file);
    if (blob == null) throw StateError('Vault file not found.');
    final device = await AppStorage.getOrGenerateDeviceSecret();
    await _decryptVaultForSwitch(blob, password, device);
    lock();
    final removed = await AppStorage.deleteVaultAt(entry.file);
    if (!removed) {
      throw StateError('The vault file could not be removed completely.');
    }
    final next = [
      for (final item in _vaults)
        if (item.id != id) item,
    ];
    String? nextActive = _activeVaultId;
    if (_activeVaultId == id) {
      nextActive = next.isEmpty ? null : next.first.id;
    }
    await AppStorage.saveVaultEntries(next, activeId: nextActive);
    _vaults = next;
    _activeVaultId = nextActive;
    _vaultExists = nextActive != null && await AppStorage.vaultExists();
    notifyListeners();
    rpc.note('Vault "${entry.label}" deleted.', kind: RpcStoryKind.info);
  }

  /// Reset vault path to default (system app data directory).
  Future<void> resetVaultPath() async {
    await withVaultOperationLock(() async {
      await AppStorage.setVaultPath(null);
      _vaultExists = await AppStorage.vaultExists();
      notifyListeners();
      rpc.note('Vault path reset to default.', kind: RpcStoryKind.info);
    });
  }

  /// Erases every trace: vault (shredded after random overwrite), secrets in
  /// secure storage, all preferences, the story. Memory copies are dropped;
  /// the restored first-run state is clean. Funds recover only with the seed
  /// phrase. Returns anything the wipe could NOT remove (empty = clean).
  Future<List<String>> eraseAll() async {
    _signingSessionGeneration++;
    // The encrypted-log clear takes the same non-reentrant process lock used
    // by withVaultOperationLock. Doing it inside that wrapper deadlocks on
    // Linux, so the log is cleared first, then the vault transaction starts.
    try {
      await EncryptedLogStore.clear();
    } catch (_) {
      // The storage pass below removes the file even if the store was not
      // initialised.
    }
    return withVaultOperationLock(() async {
      final leftovers = await AppStorage.eraseAllData();
      _key = null;
      _mnemonic = null;
      _profiles = [];
      _nodes = [];
      _customTokens = [...DefaultTokens.all];
      _bscscanKey = null;
      _etherscanKey = null;
      _vaultSessionPassword = null;
      _vaultAccountsCache = null;
      _vaultKnownAddresses = {};
      _pending = [];
      _vaults = [];
      _activeVaultId = null;
      _unlocked = false;
      _vaultExists = false;
      _usePin = false;
      _usePattern = false;
      _appLocked = false;
      _drawerNoteShown = false;
      AppStorage.resetDeviceSecretMemo();
      rpc.setBscscanKey(null);
      rpc.setExplorerKey('ethereum', null);
      rpc.setKillSwitch(false);
      rpc.setCustomTokens(_customTokens);
      rpc.clearStory();
      if (AppStorage.metadataLocked) {
        NetworkGate.enterCold();
        rpc.setOffline(true);
      } else {
        await rpc.privacyChanged();
      }
      rpc.note(
        'Everything stored on this device was erased. The wallet starts clean.',
        kind: RpcStoryKind.info,
      );
      notifyListeners();
      return leftovers;
    });
  }
}

/// Shared application state. Import this from any screen.
final AppState appState = AppState();
