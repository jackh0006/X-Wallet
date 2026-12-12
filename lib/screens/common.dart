import 'dart:async';
import 'dart:io';

import '../localized_text.dart';

import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_state.dart';
import '../chains.dart';
import '../models.dart';
import '../price_service.dart';
import '../wallet_core.dart';
import '../platform_files.dart';

/// Small shared UI helpers for every screen.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(top: 18, bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

/// Consistent card heading. Use instead of an inline bold `Text` so every
/// card has the same title size and optional subtitle/trailing widget.
class CardTitle extends StatelessWidget {
  const CardTitle(this.title, {super.key, this.subtitle, this.trailing});

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

/// Small state chip with text, never colour alone.
class StatusPill extends StatelessWidget {
  const StatusPill(this.label, {super.key, this.color, this.compact = false});

  final String label;
  final Color? color;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final effective = color ?? Theme.of(context).colorScheme.primary;
    final textColor = Theme.of(context).brightness == Brightness.light
        ? Color.lerp(effective, Colors.black, 0.35)!
        : Color.lerp(effective, Colors.white, 0.15)!;
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: effective.withValues(alpha: 0.12),
        border: Border.all(color: effective.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: compact ? 10 : 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }
}

/// Shared empty state: icon, short title, one explanation and an optional
/// real action. It never fakes data.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24),
      child: Column(
        children: [
          Icon(icon, size: 48, color: scheme.primary),
          const SizedBox(height: 12),
          Semantics(
            header: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}

/// One quick action on Home or the wallet header. `primary` is the filled
/// button; every button is at least 48 px tall for a comfortable tap.
class QuickAction {
  const QuickAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.primary = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool primary;
}

class _CompactAction extends StatelessWidget {
  const _CompactAction({required this.action, required this.onDark});
  final QuickAction action;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fg = onDark ? Colors.white : scheme.onSurface;
    return InkWell(
      onTap: action.onPressed,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        height: 68,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
        decoration: BoxDecoration(
          color: action.primary
              ? (onDark ? Colors.white : scheme.primary)
              : (onDark
                    ? Colors.white.withValues(alpha: 0.10)
                    : scheme.surfaceContainerHighest),
          borderRadius: BorderRadius.circular(16),
          border: onDark || action.primary
              ? null
              : Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              action.icon,
              size: 21,
              color: action.primary
                  ? (onDark ? const Color(0xFF5A4300) : scheme.onPrimary)
                  : fg,
            ),
            const SizedBox(height: 5),
            Text(
              action.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: action.primary
                    ? (onDark ? const Color(0xFF5A4300) : scheme.onPrimary)
                    : fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({
    super.key,
    required this.actions,
    this.onDark = false,
  });

  final List<QuickAction> actions;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 440;
        final columns = compact
            ? (actions.length > 4 ? 4 : actions.length)
            : actions.length;
        final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
        if (compact) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: _CompactAction(action: actions[i], onDark: onDark),
                ),
              ],
            ],
          );
        }
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final action in actions)
              SizedBox(
                width: width,
                child: action.primary
                    ? FilledButton.icon(
                        onPressed: action.onPressed,
                        icon: Icon(action.icon, size: 18),
                        label: Text(action.label, maxLines: 1),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          backgroundColor: onDark ? Colors.white : null,
                          foregroundColor: onDark
                              ? const Color(0xFF5A4300)
                              : null,
                        ),
                      )
                    : OutlinedButton.icon(
                        onPressed: action.onPressed,
                        icon: Icon(action.icon, size: 18),
                        label: Text(action.label, maxLines: 1),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          foregroundColor: onDark ? Colors.white : null,
                          side: onDark
                              ? BorderSide(
                                  color: Colors.white.withValues(alpha: 0.55),
                                )
                              : null,
                        ),
                      ),
              ),
          ],
        );
      },
    );
  }
}

/// Live native-coin USD value. It reads only fixed symbol prices from
/// [PriceService]; no address or balance leaves the device. If a price is
/// missing it says so instead of inventing a value.
class NativeUsdText extends StatelessWidget {
  const NativeUsdText({
    super.key,
    required this.raw,
    required this.decimals,
    required this.symbol,
    this.testnet = false,
    this.style,
  });

  final BigInt? raw;
  final int decimals;
  final String symbol;
  final bool testnet;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    if (appState.coldMode) {
      return Text(
        'Offline in cold mode',
        style:
            style ??
            TextStyle(
              fontSize: 12.5,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      );
    }
    if (!appState.showUsd) {
      if (testnet) return const SizedBox.shrink();
      return TextButton.icon(
        onPressed: () => appState.setShowUsd(true),
        icon: const Icon(Icons.currency_exchange, size: 16),
        label: const Text('Show USD prices'),
        style: TextButton.styleFrom(foregroundColor: style?.color),
      );
    }
    final resolved =
        style ??
        TextStyle(
          fontSize: 12.5,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );
    return AnimatedBuilder(
      animation: PriceService.instance,
      builder: (context, _) {
        if (testnet) {
          return Text('Testnet — no USD value', style: resolved);
        }
        final unit = PriceService.instance.price(symbol);
        if (unit == null) {
          return Text(
            PriceService.instance.loading
                ? 'Fetching price…'
                : 'Price unavailable',
            style: resolved,
          );
        }
        final usd = raw == null
            ? null
            : PriceService.instance.usdValue(raw!, decimals, unit);
        return Text(usd == null ? '—' : '≈ ${usdLabel(usd)}', style: resolved);
      },
    );
  }
}

/// The same field order everywhere: From → To → Amount → Fee → Review.
/// The fee is calculated from live data later; this strip never shows a
/// guessed fee.
class SendSteps extends StatelessWidget {
  const SendSteps({super.key});

  static const _steps = ['From', 'To', 'Amount', 'Fee', 'Review'];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Send steps: from, to, amount, fee, review',
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (var i = 0; i < _steps.length; i++)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(
                '${i + 1} ${_steps[i]}',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Read-only sender row used by every send form. When the wallet is locked
/// it says exactly what is missing instead of leaving a silent disabled
/// button.
class SendFromRow extends StatelessWidget {
  const SendFromRow({super.key, required this.address});

  final String? address;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      children: [
        const Text('From', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(width: 8),
        Expanded(
          child: address == null
              ? Text(
                  'Wallet locked — open a wallet to choose the sender.',
                  style: TextStyle(fontSize: 12.5, color: scheme.error),
                )
              : Text(
                  shortAddress(address!),
                  style: TextStyle(
                    fontFamily: 'monospace',
                    color: scheme.onSurfaceVariant,
                  ),
                ),
        ),
        if (address != null)
          IconButton(
            tooltip: 'Copy sender address',
            onPressed: () => copyText(context, address!, 'Address'),
            icon: const Icon(Icons.copy, size: 18),
          ),
      ],
    );
  }
}

class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Padding(padding: const EdgeInsets.all(18), child: child),
    ),
  );
}

void showError(BuildContext context, Object error) {
  final message = error is Exception ? error.toString() : error.toString();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message.replaceFirst('Exception: ', ''))),
  );
}

void showInfo(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> copyText(BuildContext context, String text, String label) async {
  final lowerLabel = label.toLowerCase();
  final secretLabel =
      lowerLabel.contains('key') ||
      lowerLabel.contains('seed') ||
      lowerLabel.contains('phrase') ||
      lowerLabel.contains('password') ||
      lowerLabel.contains('secret');
  if (secretLabel || !ClipboardGuard.secretFree(text)) {
    if (context.mounted) {
      showError(
        context,
        'Secrets cannot be copied from this screen. Use the backup or reveal '
        'flow instead.',
      );
    }
    return;
  }
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) {
    showInfo(context, '$label copied · clears itself after 30 s');
  }
  // Clipboard auto-clear (spec §7): after 30 s the clipboard is emptied —
  // but ONLY if it still holds what this app copied, so a user who copied
  // something fresh in those 30 s never loses their content.
  _clipboardClearTimer?.cancel();
  _clipboardClearTimer = Timer(const Duration(seconds: 30), () async {
    try {
      final current = await Clipboard.getData('text/plain');
      if (current?.text == text) {
        await Clipboard.setData(const ClipboardData(text: ''));
      }
    } catch (_) {
      // Clipboard unreadable on this platform — leaving it alone is the
      // safe move.
    }
  });
}

Timer? _clipboardClearTimer;

String shortAddress(String address) => WalletCore.shortAddress(address);

String formatToken(BigInt value, int decimals) =>
    WalletCore.formatUnits(value, decimals);

Future<void> showQrDialog(BuildContext context, String address) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Receive address'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          QrImageView(
            data: address,
            version: QrVersions.auto,
            size: 240,
            backgroundColor: Colors.white,
          ),
          const SizedBox(height: 12),
          SelectableText(address, style: const TextStyle(fontSize: 13)),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => copyText(context, address, 'Address'),
          child: const Text('Copy'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? label,
  String? initialValue,
  bool obscure = false,
  TextInputType? keyboardType,
  String? Function(String)? validator,
  int? maxLines,
  String? hintText,
  bool trim = true,
}) {
  final controller = TextEditingController(text: initialValue);
  String? error;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          obscureText: obscure,
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          keyboardType: keyboardType,
          maxLines: maxLines ?? 1,
          decoration: InputDecoration(
            labelText: label == null ? null : tr(context, label),
            hintText: hintText == null ? null : tr(context, hintText),
            errorText: error,
          ),
          onChanged: (_) {
            if (error != null) setState(() => error = null);
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = trim ? controller.text.trim() : controller.text;
              if (validator != null) {
                final result = validator(value);
                if (result != null) {
                  setState(() => error = result);
                  return;
                }
              }
              Navigator.pop(context, value);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Ask before handing a transaction link to an external browser, whose
/// connection may not follow the wallet's network settings.
Future<bool> confirmExternalExplorer(BuildContext context) => confirmDialog(
  context,
  title: 'Open the block explorer?',
  message:
      'The explorer is a third-party website. Your browser may reveal your '
      'IP address and the transaction you are viewing. It may not use the '
      'wallet’s proxy or Tor settings.',
  confirmLabel: 'Open',
);

/// Prevent the wallet from launching network URLs while acting as a cold signer.
bool allowExternalNetwork(BuildContext context) {
  if (appState.coldMode || appState.rpc.offline) {
    showInfo(context, 'Cold-signer mode blocks opening network links.');
    return false;
  }
  return true;
}

Future<void> showMessage(BuildContext context, String title, String message) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(child: Text(message)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
      ],
    ),
  );
}

/// Loads the selected chain's native balance and every configured token.
Future<Map<String, BigInt>> loadBalances(String address) async {
  final rpc = appState.rpc;
  await rpc.ensureConnected();
  final native = TokenInfo(
    symbol: rpc.chain.nativeSymbol,
    name: rpc.chain.nativeName,
    address: '',
    decimals: 18,
    network: rpc.network,
    native: true,
  );
  final tokens = <TokenInfo>[native, ...appState.tokensForNetwork];
  final out = <String, BigInt>{};
  for (final token in tokens) {
    try {
      if (token.native) {
        out[token.symbol] = await rpc.getNativeBalance(address);
      } else {
        out[token.symbol] = await rpc.getTokenBalance(token.address, address);
      }
    } catch (_) {
      out[token.symbol] = BigInt.from(-1);
    }
  }
  return out;
}

String explorerUrl(String network, String path) =>
    '${Chains.byKey(network).explorerBase}$path';

/// Writes an explicit export to a private temporary file. The file is for the
/// user's own import/backup action and is never uploaded.
Future<String?> exportToFile(String fileName, String content) async {
  if (PlatformFiles.isAndroid) {
    final saved = await PlatformFiles.saveText(fileName, content);
    return saved ? 'the location you chose' : null;
  }
  final file = await _privateExportFile(fileName);
  await file.writeAsString(content, flush: true);
  await _restrictExport(file);
  return file.path;
}

/// Binary sibling of [exportToFile] for receipt images.
Future<String?> exportBytesToFile(String fileName, List<int> bytes) async {
  if (PlatformFiles.isAndroid) {
    final saved = await PlatformFiles.saveBytes(
      fileName,
      Uint8List.fromList(bytes),
    );
    return saved ? 'the location you chose' : null;
  }
  final file = await _privateExportFile(fileName);
  await file.writeAsBytes(bytes, flush: true);
  await _restrictExport(file);
  return file.path;
}

String _safeExportName(String name) {
  final base = name.replaceAll(RegExp(r'[/\\:\x00-\x1f]'), '_').trim();
  return base.isEmpty ? 'x-wallet-export' : base;
}

Future<File> _privateExportFile(String fileName) async {
  final dir = await Directory.systemTemp.createTemp('x-wallet-export-');
  if (Platform.isLinux || Platform.isMacOS) {
    try {
      await Process.run('chmod', ['700', dir.path]);
    } catch (_) {
      // Best effort; the file itself is restricted below.
    }
  }
  return File('${dir.path}/${_safeExportName(fileName)}');
}

Future<void> _restrictExport(File file) async {
  if (!Platform.isLinux && !Platform.isMacOS) return;
  try {
    await Process.run('chmod', ['600', file.path]);
  } catch (_) {
    // The platform may not expose chmod. The app data directory remains the
    // primary boundary; this is defense in depth.
  }
}

/// Shared asset chooser for native-chain swaps.
class SwapAssetPicker extends StatelessWidget {
  const SwapAssetPicker({
    super.key,
    required this.initialValue,
    required this.decoration,
    required this.items,
    required this.onChanged,
  });

  final String initialValue;
  final InputDecoration decoration;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final selected = items.where((item) => item.value == initialValue);
    final label = decoration.labelText ?? 'Asset';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton(
            onPressed: onChanged == null
                ? null
                : () async {
                    final picked = await showDialog<String>(
                      context: context,
                      builder: (dialogContext) => SimpleDialog(
                        title: Text(label == 'Pay' ? 'You pay' : 'You receive'),
                        children: [
                          for (final item in items)
                            SimpleDialogOption(
                              onPressed: () =>
                                  Navigator.pop(dialogContext, item.value),
                              child: item.child,
                            ),
                        ],
                      ),
                    );
                    if (picked != null) onChanged?.call(picked);
                  },
            child: Row(
              children: [
                Expanded(
                  child: selected.isEmpty
                      ? const Text('Choose asset')
                      : selected.first.child,
                ),
                const Icon(Icons.keyboard_arrow_down),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
