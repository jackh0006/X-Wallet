import 'package:flutter/material.dart';

import '../app_state.dart';
import '../models.dart';
import 'common.dart';

/// Creates a new encrypted vault from any screen that offers vault management.
Future<void> showCreateVaultFlow(BuildContext context) async {
  final label = await promptText(
    context,
    title: 'New vault',
    label: 'Vault name',
    initialValue: 'Vault ${appState.vaults.length + 1}',
    validator: (value) => value.trim().isEmpty ? 'Enter a vault name' : null,
  );
  if (label == null || !context.mounted) return;
  final password = await promptText(
    context,
    title: 'New vault password',
    label: 'Password',
    obscure: true,
    validator: (value) => value.isEmpty ? 'Password required' : null,
  );
  if (password == null || !context.mounted) return;
  final confirm = await promptText(
    context,
    title: 'Confirm password',
    label: 'Password again',
    obscure: true,
    validator: (value) => value == password ? null : 'Passwords do not match',
  );
  if (confirm == null || !context.mounted) return;
  try {
    await appState.createVault(label, password);
    if (context.mounted) {
      showInfo(context, 'Vault "$label" created. Unlock it to add a wallet.');
    }
  } catch (error) {
    if (context.mounted) {
      showError(context, 'Could not create the vault: $error');
    }
  }
}

/// Switches to one of the registered vaults. Locking is deliberate: the
/// current wallet session is closed before the selected vault is opened.
Future<void> showSwitchVaultFlow(BuildContext context) async {
  final vaults = appState.vaults;
  if (vaults.isEmpty) {
    await showCreateVaultFlow(context);
    return;
  }
  VaultEntry? selected;
  if (vaults.length == 1) {
    selected = vaults.first;
  } else {
    selected = await showDialog<VaultEntry>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('Switch vault'),
        children: [
          for (final vault in vaults)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, vault),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  vault.id == appState.activeVaultId
                      ? Icons.lock_rounded
                      : Icons.lock_open_rounded,
                ),
                title: Text(vault.label),
                subtitle: Text(
                  vault.file,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
        ],
      ),
    );
  }
  if (selected == null || !context.mounted) return;
  final password = await promptText(
    context,
    title: 'Unlock "${selected.label}"',
    label: 'Vault password',
    obscure: true,
    validator: (value) => value.isEmpty ? 'Password required' : null,
  );
  if (password == null || !context.mounted) return;
  try {
    await appState.switchVault(selected.id, password);
    if (context.mounted) {
      showInfo(context, 'Switched to "${selected.label}".');
    }
  } catch (error) {
    if (context.mounted) showError(context, 'Could not switch vault: $error');
  }
}
