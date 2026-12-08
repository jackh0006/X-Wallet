import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:xrpl_dart/xrpl_dart.dart';

import '../net/privacy_client.dart';
import 'xrp_wallet.dart';

/// Minimal JSON-RPC bridge for xrpl_dart that uses the wallet's privacy
/// transport. The XRP node therefore follows the same Direct/Tor/proxy route
/// and cold-mode guard as every other wallet request.
class XrpHttpService with XRPServiceProvider {
  XrpHttpService(this.url, this.client, {this.killSwitch});

  @override
  final String url;
  final http.Client client;
  final bool Function()? killSwitch;
  final Duration defaultTimeout = const Duration(seconds: 25);

  @override
  Future<XRPServiceResponse> doRequest(
    XRPRequestDetails params, {
    Duration? timeout,
  }) async {
    if (killSwitch?.call() == true) {
      throw StateError(
        'The network kill switch is on: no XRP request is allowed.',
      );
    }
    final response = await client
        .post(
          params.encodeUrl(url),
          headers: params.headers,
          body: params.encodeBody(),
        )
        .timeout(timeout ?? defaultTimeout);
    return params.toResponse(
      response.bodyBytes,
      statusCode: response.statusCode,
    );
  }
}

class XrpAccountInfo {
  const XrpAccountInfo({
    required this.address,
    required this.balanceDrops,
    required this.sequence,
    required this.ownerCount,
    required this.exists,
    this.ledgerIndex,
  });

  final String address;
  final BigInt balanceDrops;
  final int sequence;
  final int ownerCount;
  final bool exists;
  final int? ledgerIndex;

  static XrpAccountInfo empty(String address) => XrpAccountInfo(
    address: address,
    balanceDrops: BigInt.zero,
    sequence: 0,
    ownerCount: 0,
    exists: false,
  );
}

class XrpFees {
  const XrpFees({
    required this.openFeeDrops,
    required this.baseReserveDrops,
    required this.ownerReserveDrops,
  });

  final BigInt openFeeDrops;
  final BigInt baseReserveDrops;
  final BigInt ownerReserveDrops;
}

class XrpHistoryRow {
  const XrpHistoryRow({
    required this.hash,
    required this.type,
    required this.ledgerIndex,
    required this.success,
    required this.validated,
    required this.direction,
    required this.amountDrops,
    this.destination,
  });

  final String hash;
  final String type;
  final int? ledgerIndex;
  final bool success;
  final bool validated;
  final String direction; // in, out, self, other
  final BigInt? amountDrops;
  final String? destination;
}

class XrpPreparedPayment {
  const XrpPreparedPayment({
    required this.transaction,
    required this.feeDrops,
    required this.sequence,
    required this.lastLedgerSequence,
  });

  final Payment transaction;
  final BigInt feeDrops;
  final int sequence;
  final int lastLedgerSequence;
}

class XrpService {
  XrpService({
    required this.network,
    String? rpcUrl,
    http.Client? client,
    bool Function()? killSwitch,
  }) {
    _client = client ?? createRpcClient();
    _provider = XRPProvider(
      XrpHttpService(rpcUrl ?? network.rpcUrl, _client, killSwitch: killSwitch),
    );
  }

  final XrpNetworkSpec network;
  late final http.Client _client;
  late final XRPProvider _provider;

  XRPProvider get provider => _provider;

  Future<XrpAccountInfo> accountInfo(String address) async {
    try {
      final result = await _provider.request(
        XRPRequestAccountInfo(account: address),
      );
      return XrpAccountInfo(
        address: address,
        balanceDrops: BigInt.parse(result.accountData.balance),
        sequence: result.accountData.sequence,
        ownerCount: result.accountData.ownerCount,
        exists: true,
        ledgerIndex: result.ledgerIndex,
      );
    } on Exception catch (error) {
      final text = error.toString();
      if (text.contains('actNotFound')) {
        return XrpAccountInfo.empty(address);
      }
      rethrow;
    }
  }

  Future<XrpFees> fees() async {
    final fee = await _provider.request(XRPRequestFee());
    final state = await _provider.request(XRPRequestServerState());
    final ledger = state.state.validatedLedger;
    return XrpFees(
      openFeeDrops: fee.getFeeType(type: XrplFeeType.open),
      baseReserveDrops: BigInt.from(ledger?.reserveBase ?? 1000000),
      ownerReserveDrops: BigInt.from(ledger?.reserveInc ?? 200000),
    );
  }

  Future<List<XrpHistoryRow>> history(String address, {int limit = 20}) async {
    final result = await _provider.request(
      XRPRequestAccountTx(account: address, limit: limit),
    );
    final rows = <XrpHistoryRow>[];
    for (final row in result.transactions) {
      final hash = row.hash ?? '';
      if (hash.isEmpty) continue;
      final tx = row.txJson?.transaction;
      final json = tx?.toJson() ?? const <String, dynamic>{};
      final account = '${json['Account'] ?? ''}';
      final destination = json['Destination']?.toString();
      final type = '${json['TransactionType'] ?? 'Transaction'}';
      final rawAmount = json['Amount'];
      BigInt? amount;
      if (rawAmount is String && RegExp(r'^[0-9]+$').hasMatch(rawAmount)) {
        amount = BigInt.parse(rawAmount);
      }
      final direction = destination == null
          ? 'other'
          : destination.toLowerCase() == address.toLowerCase()
          ? 'in'
          : account.toLowerCase() == address.toLowerCase()
          ? 'out'
          : 'other';
      rows.add(
        XrpHistoryRow(
          hash: hash,
          type: type,
          ledgerIndex: row.ledgerIndex,
          success: row.meta?.transactionResult == 'tesSUCCESS',
          validated: row.validated == true,
          direction: direction,
          amountDrops: amount,
          destination: destination,
        ),
      );
    }
    return rows;
  }

  Future<XrpPreparedPayment> preparePayment({
    required XrpAccount account,
    required String destinationInput,
    required BigInt amountDrops,
    String? destinationTagInput,
  }) async {
    if (amountDrops <= BigInt.zero) {
      throw const XrpWalletException('Amount must be above zero.');
    }
    final (destination, xTag) = XrpWallet.parseDestination(
      destinationInput,
      network,
    );
    int? tag = xTag;
    final tagText = destinationTagInput?.trim() ?? '';
    if (tagText.isNotEmpty) {
      final parsed = int.tryParse(tagText);
      if (parsed == null || parsed < 0 || parsed > 0xFFFFFFFF) {
        throw const XrpWalletException('Destination tag must be 0–4294967295.');
      }
      if (tag != null && tag != parsed) {
        throw const XrpWalletException(
          'The X-address tag and the typed destination tag disagree.',
        );
      }
      tag = parsed;
    }
    final tx = Payment(
      amount: XRPAmount(amountDrops),
      destination: destination,
      destinationTag: tag,
      account: account.address,
      signer: XRPLSignature.signer(account.publicKeyHex),
    );
    await XRPHelper.autoFill(_provider, tx, feeType: XrplFeeType.open);
    final fee = tx.fee ?? BigInt.zero;
    final sequence = tx.sequence ?? 0;
    final lastLedger = tx.lastLedgerSequence ?? 0;
    return XrpPreparedPayment(
      transaction: tx,
      feeDrops: fee,
      sequence: sequence,
      lastLedgerSequence: lastLedger,
    );
  }

  Future<(String, SubmitResult)> signAndSubmit({
    required XrpPreparedPayment prepared,
    required XrpAccount account,
  }) async {
    final tx = prepared.transaction;
    final blob = tx.toSigningBlobBytes(account.signingAddress);
    final signature = account.privateKey.sign(blob);
    tx.setSignature(signature);
    final hash = tx.getHash();
    final txBlob = tx.toTransactionBlob();
    final result = await _provider.request(XRPRequestSubmit(txBlob: txBlob));
    return (hash, result);
  }

  Future<TxResult?> waitValidated(String hash) async {
    for (var attempt = 0; attempt < 20; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      try {
        final result = await _provider.request(XRPRequestTx(transaction: hash));
        if (result.validated == true) return result;
      } catch (_) {
        // A not-yet-validated transaction is not a failure.
      }
    }
    return null;
  }

  void dispose() {
    _client.close();
  }
}
