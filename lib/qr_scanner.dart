import 'package:flutter/services.dart';

/// Opens the native Android camera scanner.
///
/// Decoding is performed on-device by the embedded ZXing activity. No camera
/// frame, image or decoded text is sent to a network service. Desktop builds
/// have no camera channel; the Send screen hides the button there.
class QrScanner {
  QrScanner._();

  static const MethodChannel _channel = MethodChannel(
    'com.jackh0006.xwallet/qr',
  );

  static Future<String?> scan() async {
    try {
      final value = await _channel.invokeMethod<String>('scan');
      final trimmed = value?.trim();
      return trimmed == null || trimmed.isEmpty ? null : trimmed;
    } on MissingPluginException {
      throw const QrScanException(
        'Camera scanning is available in the Android app. On desktop, paste '
        'the address instead.',
      );
    } on PlatformException catch (error) {
      throw QrScanException(
        error.message?.trim().isNotEmpty == true
            ? error.message!.trim()
            : 'The camera scanner could not open.',
      );
    }
  }
}

class QrScanException implements Exception {
  const QrScanException(this.message);
  final String message;

  @override
  String toString() => message;
}
