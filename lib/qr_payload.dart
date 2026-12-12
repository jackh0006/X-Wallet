import 'wallet_core.dart';

/// A recipient decoded from a local QR scan.
///
/// Only public payment data is accepted: an address plus optional EIP-681
/// chain/value fields. No scanned text is uploaded or logged.
class QrRecipient {
  const QrRecipient({required this.address, this.chainId, this.amountRaw});

  final String address;
  final int? chainId;
  final BigInt? amountRaw;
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
    final uri = Uri.tryParse(text);
    if (uri == null) return null;
    var target = uri.path;
    if (target.isEmpty) {
      // Some generators use ethereum://0x...; keep the path handling tolerant.
      target = uri.host;
    }
    target = Uri.decodeComponent(target).replaceFirst(RegExp(r'^/+'), '');
    if (target.startsWith('pay-')) {
      target = target.substring(4);
    }
    int? chainId;
    final at = target.lastIndexOf('@');
    if (at >= 0) {
      chainId = int.tryParse(target.substring(at + 1));
      target = target.substring(0, at);
    }
    if (!WalletCore.isValidAddress(target)) return null;
    final value = uri.queryParameters['value'];
    return QrRecipient(
      address: WalletCore.checksumAddress(target),
      chainId: chainId,
      amountRaw: _parseUint(value),
    );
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

BigInt? _parseUint(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final clean = raw.trim();
  if (clean.startsWith('0x') || clean.startsWith('0X')) {
    return BigInt.tryParse(clean.substring(2), radix: 16);
  }
  return BigInt.tryParse(clean);
}
