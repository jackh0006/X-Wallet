import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../security.dart';
import '../wallet_core.dart';
import '../widgets/pattern_pad.dart';
import 'common.dart';

/// Re-authenticates, then shows the active wallet's private key and recovery
/// phrase. The key is never logged. Clipboard copies self-clear after 15 s.
Future<void> showPrivateKeyDialog(
  BuildContext context,
  AppState appState,
) async {
  if (appState.highValueMode) {
    showError(
      context,
      'High-value mode disables private-key and recovery-phrase reveal on '
      'this device. Restore the signer from its independent offline backup.',
    );
    return;
  }
  if (appState.watchOnly || appState.privateKey == null) {
    showError(
      context,
      'This profile has no private key on this device. Open the wallet or '
      'unlock its vault first.',
    );
    return;
  }
  if (!await _requireReauth(context, appState) || !context.mounted) return;

  final key = appState.privateKey!;
  final privateKey = WalletCore.privateKeyHex(key);
  final rawKey = privateKey.substring(2);
  final mnemonic = appState.mnemonic;
  final address = appState.address!;
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Private key'),
      content: SizedBox(
        width: 540,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Anyone who sees this can take all funds. Do not screenshot, '
                'paste into chat, or keep it in cloud notes. The clipboard is '
                'cleared after 15 seconds, but other apps may read it first.',
              ),
              const SizedBox(height: 14),
              const Text(
                'Address',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(
                address,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Private key (0x, 66 characters)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(
                privateKey,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Private key (raw, 64 characters)',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(
                rawKey,
                style: const TextStyle(fontFamily: 'monospace'),
              ),
              const SizedBox(height: 12),
              const Text(
                'Recovery phrase',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              SelectableText(mnemonic ?? 'Not available for this import.'),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(
                  onPressed: () => showDialog<void>(
                    context: dialogContext,
                    builder: (qrContext) => AlertDialog(
                      title: const Text('Private key QR'),
                      content: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            color: Colors.white,
                            padding: const EdgeInsets.all(10),
                            child: QrImageView(
                              data: privateKey,
                              size: 260,
                              backgroundColor: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Anyone who scans this can take the funds.',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                        ],
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(qrContext),
                          child: const Text('Close'),
                        ),
                      ],
                    ),
                  ),
                  icon: const Icon(Icons.qr_code_2),
                  label: const Text('Show private-key QR'),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () =>
              _copySecret(dialogContext, privateKey, 'Private key'),
          child: const Text('Copy 0x key'),
        ),
        TextButton(
          onPressed: () => _copySecret(dialogContext, rawKey, 'Raw key'),
          child: const Text('Copy raw key'),
        ),
        if (mnemonic != null)
          TextButton(
            onPressed: () =>
                _copySecret(dialogContext, mnemonic, 'Recovery phrase'),
            child: const Text('Copy phrase'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<bool> _requireReauth(BuildContext context, AppState appState) async {
  if (appState.usePattern) {
    return await _askPattern(context);
  }
  if (appState.usePin) {
    final pin = await promptText(
      context,
      title: 'Confirm app PIN',
      label: 'PIN',
      obscure: true,
      keyboardType: TextInputType.number,
      validator: (value) => value.isEmpty ? 'Enter the app PIN.' : null,
    );
    if (pin == null) return false;
    if (!await AppSecurity.verifyPin(pin)) {
      if (context.mounted) showError(context, 'Incorrect PIN.');
      return false;
    }
    return true;
  }
  return confirmDialog(
    context,
    title: 'Show private key?',
    message:
        'Anyone who can see this screen can steal all funds. Only reveal the '
        'key on a trusted, private device.',
    confirmLabel: 'Reveal',
  );
}

Future<bool> _askPattern(BuildContext context) async {
  String? error;
  var busy = false;
  final size = MediaQuery.sizeOf(context).width;
  final dimension = (size - 96).clamp(210.0, 300.0);
  return await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
          builder: (dialogContext, setState) => AlertDialog(
            title: const Text('Confirm app pattern'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Draw your pattern to confirm it is you before revealing '
                  'the private key.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 12),
                PatternPad(
                  minDots: 4,
                  dimension: dimension,
                  enabled: !busy,
                  onComplete: (pattern) async {
                    if (busy) return;
                    setState(() {
                      busy = true;
                      error = null;
                    });
                    final ok = await AppSecurity.verifyPattern(pattern);
                    if (!dialogContext.mounted) return;
                    if (ok) {
                      Navigator.pop(dialogContext, true);
                    } else {
                      setState(() {
                        busy = false;
                        error = 'Incorrect pattern. Try again.';
                      });
                    }
                  },
                ),
                if (busy) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 3),
                ],
                if (error != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    error!,
                    style: TextStyle(
                      color: Theme.of(dialogContext).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : () => Navigator.pop(dialogContext),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ) ??
      false;
}

Future<void> _copySecret(
  BuildContext context,
  String secret,
  String label,
) async {
  final copy = await confirmDialog(
    context,
    title: 'Copy $label?',
    message:
        'This puts your $label on the system clipboard for 15 seconds. '
        'Other applications may be able to read it.',
    confirmLabel: 'Copy for 15 seconds',
  );
  if (!copy) return;
  await Clipboard.setData(ClipboardData(text: secret));
  if (context.mounted) {
    showInfo(context, '$label copied · clears in 15 seconds');
  }
  Future<void>.delayed(const Duration(seconds: 15), () async {
    try {
      final current = await Clipboard.getData('text/plain');
      if (current?.text == secret) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // Clipboard access can be unavailable after the window closes.
    }
  });
}
