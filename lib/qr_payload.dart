import 'wallet_core.dart';

/// A recipient decoded from a local QR scan.
///
/// Only public payment data is accepted: an address plus optional EIP-681
/// chain/value fields. No scanned text is uploaded or logged.
class QrRecipient {
  const QrRecipient({
    required this.address,
    this.chainId,
    this.amountRaw,
    this.tokenAddress,
  });

  /// The address that receives the payment. For an EIP-681 token transfer this
  /// is the `address` parameter, never the token contract.
  final String address;
  final int? chainId;

  /// Native value for a plain payment, or the token amount (`uint256`) for a
  /// token transfer. It is raw units; the Send screen applies the decimals.
  final BigInt? amountRaw;

  /// Token contract for an EIP-681 `transfer` call, or null for a plain
  /// native-coin payment.
  final String? tokenAddress;
}

/// Parses a plain address or an EIP-681 `ethereum:` payment URI.
///
/// Returns null for anything that does not contain a valid EVM address. The
/// Send screen decides whether the chain id matches the active network before
/// filling the form.
QrRecipient? parseQrRecipient(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;

  if (text.toLowerCase().startsWith('ethereum:')) {
    return _parseEthereumPayment(text);
  }

  if (WalletCore.isValidAddress(text)) {
    return QrRecipient(address: WalletCore.checksumAddress(text));
  }

  // A normal https/ethereum link may carry the address in a query parameter.
  final uri = Uri.tryParse(text);
  if (uri != null) {
    final candidate =
        uri.queryParameters['address'] ??
        uri.queryParameters['to'] ??
        uri.queryParameters['recipient'];
    if (candidate != null && WalletCore.isValidAddress(candidate)) {
      return QrRecipient(address: WalletCore.checksumAddress(candidate));
    }
  }
  return null;
}

QrRecipient? _parseEthereumPayment(String text) {
  final uri = Uri.tryParse(text);
  if (uri == null) return null;

  var target = uri.path;
  int? chainId;
  if (target.isEmpty && uri.host.isNotEmpty) {
    // Tolerate the non-standard ethereum://address@chain form.
    if (uri.userInfo.isNotEmpty) {
      target = Uri.decodeComponent(uri.userInfo);
      chainId = int.tryParse(uri.host);
    } else {
      target = uri.host;
    }
  }
  target = Uri.decodeComponent(target).replaceFirst(RegExp(r'^/+'), '');
  if (target.startsWith('pay-')) target = target.substring(4);

  String? functionName;
  final slash = target.indexOf('/');
  if (slash >= 0) {
    functionName = Uri.decodeComponent(target.substring(slash + 1));
    target = target.substring(0, slash);
  }
  if (chainId == null) {
    final at = target.lastIndexOf('@');
    if (at >= 0) {
      chainId = int.tryParse(target.substring(at + 1).split('/').first);
      target = target.substring(0, at);
    }
  }
  if (!WalletCore.isValidAddress(target)) return null;

  if (functionName != null && functionName.isNotEmpty) {
    // Only a token transfer is a payment. Contract calls such as approve or
    // swap must never prefill a send form.
    if (functionName != 'transfer') return null;
    final recipient = uri.queryParameters['address'];
    if (recipient == null || !WalletCore.isValidAddress(recipient)) {
      return null;
    }
    return QrRecipient(
      address: WalletCore.checksumAddress(recipient),
      chainId: chainId,
      tokenAddress: WalletCore.checksumAddress(target),
      amountRaw: _parseUint(uri.queryParameters['uint256']),
    );
  }

  return QrRecipient(
    address: WalletCore.checksumAddress(target),
    chainId: chainId,
    amountRaw: _parseUint(uri.queryParameters['value']),
  );
}

BigInt? _parseUint(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final clean = raw.trim();
  if (clean.startsWith('0x') || clean.startsWith('0X')) {
    return BigInt.tryParse(clean.substring(2), radix: 16);
  }
  return BigInt.tryParse(clean);
}
