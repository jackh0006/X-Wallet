import 'package:blockchain_utils/blockchain_utils.dart';
import 'package:ton_dart/ton_dart.dart' hide TonAccount;

/// Native TON network. TON uses ed25519 keys, 32-byte addresses with a
/// workchain id, cells/BOC serialization and wallet v4R2 external messages.
enum TonNetwork { mainnet, testnet }

class TonNetworkSpec {
  const TonNetworkSpec({
    required this.network,
    required this.name,
    required this.rpcUrl,
    required this.explorerBase,
    required this.isTestnet,
  });

  final TonNetwork network;
  final String name;

  /// TonCenter v2 JSON-RPC endpoint.
  final String rpcUrl;
  final String explorerBase;
  final bool isTestnet;

  String get key =>
      network == TonNetwork.mainnet ? 'ton-mainnet' : 'ton-testnet';
  String get nativeSymbol => 'TON';
  String get addressLabel => isTestnet ? 'TON testnet address' : 'TON address';
  TonChainId get chainId => isTestnet ? TonChainId.testnet : TonChainId.mainnet;

  String explorerAccount(String address) => '$explorerBase/$address';
  String explorerTx(String hash) =>
      '$explorerBase/transaction/${Uri.encodeComponent(hash)}';

  TonNetworkSpec copyWith({String? rpcUrl, String? explorerBase}) =>
      TonNetworkSpec(
        network: network,
        name: name,
        rpcUrl: rpcUrl ?? this.rpcUrl,
        explorerBase: explorerBase ?? this.explorerBase,
        isTestnet: isTestnet,
      );
}

class TonNetworks {
  TonNetworks._();

  static const mainnet = TonNetworkSpec(
    network: TonNetwork.mainnet,
    name: 'TON',
    rpcUrl: 'https://toncenter.com/api/v2/jsonRPC',
    explorerBase: 'https://tonviewer.com',
    isTestnet: false,
  );

  static const testnet = TonNetworkSpec(
    network: TonNetwork.testnet,
    name: 'TON Testnet',
    rpcUrl: 'https://testnet.toncenter.com/api/v2/jsonRPC',
    explorerBase: 'https://testnet.tonviewer.com',
    isTestnet: true,
  );

  static TonNetworkSpec spec(TonNetwork network) =>
      network == TonNetwork.mainnet ? mainnet : testnet;
}

class TonWalletException implements Exception {
  const TonWalletException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// One BIP44/SLIP-0010 TON account derived from the wallet's BIP39 phrase.
///
/// TON uses SLIP-44 coin type 607. The default path used here is
/// `m/44'/607'/0'` (the Trust Wallet TON path), with a 32-byte ed25519 key and
/// wallet v4R2. Testnet uses the same key/address with the TON test-only
/// address flag.
class TonAccount {
  const TonAccount({
    required this.network,
    required this.address,
    required this.bounceableAddress,
    required this.rawAddress,
    required this.publicKey,
    required this.privateKey,
    required this.path,
    required this.account,
  });

  final TonNetworkSpec network;

  /// Non-bounceable friendly address (`UQ...`/`kQ...`) for receive/QR.
  final String address;

  /// Bounceable friendly address (`EQ...`/`0Q...`).
  final String bounceableAddress;

  /// Raw `0:<64 hex>` address.
  final String rawAddress;

  /// 32-byte ed25519 public key.
  final List<int> publicKey;

  /// 32-byte ed25519 private key seed.
  final List<int> privateKey;
  final String path;
  final int account;

  TonAddress get addressObject => TonAddress(address);
}

class TonTransferPlan {
  const TonTransferPlan({
    required this.bocBase64,
    required this.externalHashHex,
    required this.signingHashHex,
    required this.signature,
    required this.seqno,
    required this.validUntil,
    required this.amountNano,
    required this.destination,
    required this.walletAddress,
    required this.sendMode,
    required this.includeStateInit,
    required this.bounce,
    this.internalBodyBase64,
    this.internalBodyHashHex,
  });

  final String bocBase64;
  final String externalHashHex;
  final String signingHashHex;
  final List<int> signature;
  final int seqno;
  final int validUntil;
  final BigInt amountNano;
  final String destination;
  final String walletAddress;
  final int sendMode;
  final bool includeStateInit;
  final bool bounce;

  /// The exact internal message body, when this plan carries one. This is the
  /// DeDust swap body or the TEP-74 jetton transfer body.
  final String? internalBodyBase64;
  final String? internalBodyHashHex;
}

class TonJettonTransferPlan {
  const TonJettonTransferPlan({
    required this.message,
    required this.jettonMaster,
    required this.senderJettonWallet,
    required this.destinationOwner,
    required this.jettonAmount,
    required this.attachedTon,
    required this.forwardTonAmount,
  });

  final TonTransferPlan message;
  final String jettonMaster;
  final String senderJettonWallet;
  final String destinationOwner;
  final BigInt jettonAmount;
  final BigInt attachedTon;
  final BigInt forwardTonAmount;

  String get bocBase64 => message.bocBase64;
  String get externalHashHex => message.externalHashHex;
}

class TonWallet {
  TonWallet._();

  static const int nanoPerTon = 1000000000;
  static const int coinType = 607;
  static final BigInt maxCoins = (BigInt.one << 120) - BigInt.one;
  static const int defaultValidSeconds = 60;
  static const int defaultSendMode = 1; // pay fees separately

  static TonAccount derive({
    required String phrase,
    required TonNetworkSpec network,
    String passphrase = '',
    int account = 0,
  }) {
    if (account < 0) {
      throw const TonWalletException('Account must be zero or more.');
    }
    try {
      final mnemonic = Mnemonic.fromString(phrase.trim());
      final seed = Bip39SeedGenerator(mnemonic).generate(passphrase);
      return deriveFromSeed(seed: seed, network: network, account: account);
    } on TonWalletException {
      rethrow;
    } catch (error) {
      throw TonWalletException('Could not derive the TON account: $error');
    }
  }

  static TonAccount deriveFromSeed({
    required List<int> seed,
    required TonNetworkSpec network,
    int account = 0,
  }) {
    if (account < 0) {
      throw const TonWalletException('Account must be zero or more.');
    }
    try {
      final derived = Bip32Slip10Ed25519.fromSeed(seed)
          .derivePath("m/44'/607'/$account'");
      final privateKey = List<int>.from(derived.privateKey.raw);
      final compressed = List<int>.from(derived.publicKey.compressed);
      final publicKey = compressed.length == 33
          ? compressed.sublist(1)
          : compressed;
      return _account(
        network: network,
        privateKey: privateKey,
        publicKey: publicKey,
        path: "m/44'/607'/$account'",
        account: account,
      );
    } on TonWalletException {
      rethrow;
    } catch (error) {
      throw TonWalletException('Could not derive the TON account: $error');
    }
  }

  static TonAccount fromPrivateKeyBytes({
    required List<int> privateKey,
    required TonNetworkSpec network,
  }) {
    if (privateKey.length != 32) {
      throw const TonWalletException(
        'A TON ed25519 private key must be 32 bytes.',
      );
    }
    try {
      final key = Ed25519PrivateKey.fromBytes(privateKey);
      final compressed = List<int>.from(key.publicKey.compressed);
      final publicKey = compressed.length == 33
          ? compressed.sublist(1)
          : compressed;
      return _account(
        network: network,
        privateKey: List<int>.from(privateKey),
        publicKey: publicKey,
        path: 'imported-private-key',
        account: 0,
      );
    } catch (error) {
      throw TonWalletException('Invalid TON private key: $error');
    }
  }

  /// A raw 32-byte ed25519 key, accepted as 64 hex characters with an optional
  /// 0x prefix.
  static TonAccount fromPrivateKeyHex({
    required String privateKeyHex,
    required TonNetworkSpec network,
  }) {
    var text = privateKeyHex.trim();
    if (text.startsWith('0x') || text.startsWith('0X')) {
      text = text.substring(2);
    }
    if (!RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(text)) {
      throw const TonWalletException(
        'A TON private key must be 64 hexadecimal characters.',
      );
    }
    return fromPrivateKeyBytes(
      privateKey: BytesUtils.fromHexString(text),
      network: network,
    );
  }

  static TonAccount _account({
    required TonNetworkSpec network,
    required List<int> privateKey,
    required List<int> publicKey,
    required String path,
    required int account,
  }) {
    final wallet = WalletV4.create(
      publicKey: publicKey,
      chainId: network.chainId,
    );
    return TonAccount(
      network: network,
      address: wallet.address.toString(),
      bounceableAddress: wallet.address.toFriendly(bounceable: true).toString(),
      rawAddress: wallet.address.toRawAddress(),
      publicKey: List<int>.unmodifiable(publicKey),
      privateKey: List<int>.unmodifiable(privateKey),
      path: path,
      account: account,
    );
  }

  static TonAddress parseAddress(String input, TonNetworkSpec network) {
    final text = input.trim();
    if (text.isEmpty) {
      throw const TonWalletException('Enter a TON address.');
    }
    try {
      final address = TonAddress(text);
      if (address.workchain.id != TonWorkChain.basechain.id) {
        throw const TonWalletException(
          'TON wallet addresses must use the basechain workchain.',
        );
      }
      if (address.isFriendly && address.isTestOnly != network.isTestnet) {
        throw const TonWalletException(
          'This address belongs to a different TON network.',
        );
      }
      return address;
    } on TonWalletException {
      rethrow;
    } catch (error) {
      throw TonWalletException('Not a valid TON address: $error');
    }
  }

  static bool isValidAddress(String input, TonNetworkSpec network) {
    try {
      parseAddress(input, network);
      return true;
    } catch (_) {
      return false;
    }
  }

  static BigInt parseTon(String value) {
    final text = value.trim().replaceAll(',', '');
    if (!RegExp(r'^\d+(\.\d{0,9})?$').hasMatch(text)) {
      throw const TonWalletException(
        'Enter a TON amount with at most nine decimal places.',
      );
    }
    final parts = text.split('.');
    final whole = BigInt.parse(parts[0]);
    final fraction = parts.length == 1
        ? ''
        : parts[1].padRight(9, '0').substring(0, 9);
    return whole * BigInt.from(nanoPerTon) +
        BigInt.parse(fraction.isEmpty ? '0' : fraction);
  }

  static String formatTon(BigInt nano) {
    final negative = nano.isNegative;
    final value = negative ? -nano : nano;
    final whole = value ~/ BigInt.from(nanoPerTon);
    final fraction = (value % BigInt.from(nanoPerTon))
        .toString()
        .padLeft(9, '0')
        .replaceFirst(RegExp(r'0+$'), '');
    return '${negative ? '-' : ''}$whole'
        '${fraction.isEmpty ? '' : '.$fraction'}';
  }

  /// Builds and signs a wallet v4R2 external message containing one internal
  /// TON transfer.
  static TonTransferPlan buildTransfer({
    required TonAccount from,
    required String to,
    required BigInt amountNano,
    required int seqno,
    required bool active,
    required int validUntil,
    int sendMode = defaultSendMode,
    bool? bounce,
    bool Function()? canSign,
  }) {
    _validateAmount(amountNano, 'TON amount');
    final destination = parseAddress(to, from.network);
    final useBounce = bounce ?? destination.isBounceable;
    final outMessage = TonHelper.internal(
      destination: destination,
      amount: amountNano,
      bounce: useBounce,
    );
    return _buildExternal(
      from: from,
      outMessage: outMessage,
      amountNano: amountNano,
      destination: destination.toString(),
      seqno: seqno,
      active: active,
      validUntil: validUntil,
      sendMode: sendMode,
      bounce: useBounce,
      canSign: canSign,
    );
  }

  /// Builds and signs a wallet v4R2 external message containing one internal
  /// message with a caller-supplied body. Used for the DeDust native vault
  /// swap; the body is carried by the router/vault message.
  static TonTransferPlan buildInternalMessage({
    required TonAccount from,
    required String destination,
    required BigInt amountNano,
    required Cell body,
    required int seqno,
    required bool active,
    required int validUntil,
    int sendMode = defaultSendMode,
    bool? bounce,
    bool Function()? canSign,
  }) {
    _validateAmount(amountNano, 'TON amount');
    final destinationAddress = parseAddress(destination, from.network);
    final useBounce = bounce ?? destinationAddress.isBounceable;
    final outMessage = TonHelper.internal(
      destination: destinationAddress,
      amount: amountNano,
      body: body,
      bounce: useBounce,
    );
    return _buildExternal(
      from: from,
      outMessage: outMessage,
      amountNano: amountNano,
      destination: destinationAddress.toString(),
      seqno: seqno,
      active: active,
      validUntil: validUntil,
      sendMode: sendMode,
      bounce: useBounce,
      canSign: canSign,
    );
  }

  /// Standard TEP-74 jetton transfer body. The destination is the recipient
  /// owner, not the recipient jetton wallet.
  static Cell jettonTransferBody({
    required String destinationOwner,
    required TonNetworkSpec network,
    required String responseOwner,
    required BigInt amount,
    required BigInt forwardTonAmount,
    Cell? forwardPayload,
  }) {
    _validateAmount(amount, 'Jetton amount');
    if (forwardTonAmount < BigInt.zero) {
      throw const TonWalletException('Forward TON amount cannot be negative.');
    }
    final destination = parseAddress(destinationOwner, network);
    final response = parseAddress(responseOwner, network);
    return JettonWalletTransfer(
      amount: amount,
      destination: destination,
      responseDestination: response,
      forwardTonAmount: forwardTonAmount,
      forwardPayload: forwardPayload,
      queryId: BigInt.zero,
    ).toBody();
  }

  /// Builds and signs a wallet v4R2 external message that transfers jettons.
  ///
  /// [senderJettonWallet] must be the sender's jetton wallet address returned
  /// by the jetton master. The outer internal message goes to that wallet; the
  /// inner TEP-74 body names the recipient owner and lets the jetton wallet
  /// derive the recipient jetton wallet.
  static TonJettonTransferPlan buildJettonTransfer({
    required TonAccount from,
    required String jettonMaster,
    required String senderJettonWallet,
    required String destinationOwner,
    required BigInt amount,
    required BigInt attachedTon,
    required BigInt forwardTonAmount,
    required int seqno,
    required bool active,
    required int validUntil,
    int sendMode = defaultSendMode,
    Cell? forwardPayload,
    bool Function()? canSign,
  }) {
    _validateAmount(amount, 'Jetton amount');
    _validateAmount(attachedTon, 'Attached TON amount');
    if (forwardTonAmount < BigInt.zero || forwardTonAmount > attachedTon) {
      throw const TonWalletException(
        'Forward TON amount must fit inside the attached TON amount.',
      );
    }
    final jettonWallet = parseAddress(senderJettonWallet, from.network);
    final body = jettonTransferBody(
      destinationOwner: destinationOwner,
      network: from.network,
      responseOwner: from.address,
      amount: amount,
      forwardTonAmount: forwardTonAmount,
      forwardPayload: forwardPayload,
    );
    final outMessage = TonHelper.internal(
      destination: jettonWallet,
      amount: attachedTon,
      body: body,
      bounce: true,
    );
    final message = _buildExternal(
      from: from,
      outMessage: outMessage,
      amountNano: attachedTon,
      destination: jettonWallet.toString(),
      seqno: seqno,
      active: active,
      validUntil: validUntil,
      sendMode: sendMode,
      bounce: true,
      canSign: canSign,
    );
    return TonJettonTransferPlan(
      message: message,
      jettonMaster: jettonMaster,
      senderJettonWallet: senderJettonWallet,
      destinationOwner: destinationOwner,
      jettonAmount: amount,
      attachedTon: attachedTon,
      forwardTonAmount: forwardTonAmount,
    );
  }

  static TonTransferPlan _buildExternal({
    required TonAccount from,
    required MessageRelaxed outMessage,
    required BigInt amountNano,
    required String destination,
    required int seqno,
    required bool active,
    required int validUntil,
    required int sendMode,
    required bool bounce,
    bool Function()? canSign,
  }) {
    if (seqno < 0 || seqno > 0xFFFFFFFF) {
      throw const TonWalletException('TON seqno is out of range.');
    }
    if (validUntil <= 0 || validUntil > 0xFFFFFFFF) {
      throw const TonWalletException('TON valid_until is out of range.');
    }
    if (sendMode < 0 || sendMode > 0xFF) {
      throw const TonWalletException('TON send mode is out of range.');
    }
    final wallet = WalletV4.create(
      publicKey: from.publicKey,
      chainId: from.network.chainId,
    );
    final state = wallet.state;
    if (state is! SubWalletVersionedWalletState) {
      throw const TonWalletException('TON wallet v4R2 state is unavailable.');
    }
    final signingMessage = beginCell()
        .storeUint(state.subwallet, 32)
        .storeUint(validUntil, 32)
        .storeUint(seqno, 32)
        .storeUint(0, 8) // simple transfer op
        .storeUint(sendMode, 8)
        .storeRef(beginCell().store(outMessage).endCell())
        .endCell();
    final signingHash = signingMessage.hash();
    if (canSign != null && !canSign()) {
      throw const TonWalletException(
        'The wallet session changed before signing. Nothing was signed.',
      );
    }
    final signature = Ed25519Signer.fromKeyBytes(from.privateKey)
        .sign(signingHash);
    if (!Ed25519Verifier.fromKeyBytes(from.publicKey)
        .verify(signingHash, signature)) {
      throw const TonWalletException(
        'The locally produced TON signature did not verify; nothing was '
        'signed or sent.',
      );
    }
    final body = beginCell()
        .storeBuffer(signature)
        .storeSlice(signingMessage.beginParse())
        .endCell();
    final external = Message(
      init: active ? null : state.initialState(),
      info: CommonMessageInfoExternalIn(
        dest: wallet.address,
        importFee: BigInt.zero,
      ),
      body: body,
    );
    final externalCell = external.serialize();
    return TonTransferPlan(
      bocBase64: externalCell.toBase64(),
      externalHashHex: BytesUtils.toHexString(externalCell.hash()),
      signingHashHex: BytesUtils.toHexString(signingHash),
      signature: signature,
      seqno: seqno,
      validUntil: validUntil,
      amountNano: amountNano,
      destination: destination,
      walletAddress: wallet.address.toString(),
      sendMode: sendMode,
      includeStateInit: !active,
      bounce: bounce,
      internalBodyBase64: outMessage.body.toBase64(),
      internalBodyHashHex: BytesUtils.toHexString(outMessage.body.hash()),
    );
  }

  static void _validateAmount(BigInt amount, String label) {
    if (amount <= BigInt.zero) {
      throw TonWalletException('$label must be greater than zero.');
    }
    if (amount > maxCoins) {
      throw TonWalletException('$label is too large.');
    }
  }
}
