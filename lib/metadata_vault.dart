import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:synchronized/synchronized.dart';

import 'storage.dart';
import 'vault.dart';
import 'workers.dart';

/// Password-protected device metadata. Callers must supply credentials on
/// each operation. No password or decrypted cache is persisted by this class.
class MetadataVault {
  MetadataVault(this.file);
  final File file;
  static const _limit = 5 * 1024 * 1024;

  Future<String?> _read() =>
      readRegularFileNoFollow(file.path, maxBytes: _limit);

  Future<Map<String, dynamic>> _open(
    String encoded,
    String password,
    String device,
  ) async {
    final clear = await compute(vaultDecryptJob, [password, encoded, device]);
    final body = jsonDecode(clear);
    if (body is! Map ||
        body['schema'] != 'x-wallet/device-metadata/1' ||
        body['values'] is! Map<String, dynamic>) {
      throw const FormatException('Invalid metadata envelope.');
    }
    return body['values'] as Map<String, dynamic>;
  }

  Future<void> _writeVerified(
    Map<String, dynamic> values,
    String password,
    String device,
  ) async {
    final clear = jsonEncode({
      'schema': 'x-wallet/device-metadata/1',
      'values': values,
    });
    final blob = await compute(vaultEncryptJob, [password, clear, device]);
    if (blob.length > _limit) {
      throw StateError('Metadata archive is too large.');
    }
    (await atomicWrite(file, blob)).getOrThrow();
    final persisted = await _read();
    if (persisted == null ||
        jsonEncode(await _open(persisted, password, device)) !=
            jsonEncode(values)) {
      throw StateError('Metadata verification failed.');
    }
  }

  /// Read the latest authenticated state under the storage lock before each
  /// edit so a second writer cannot replace an unrelated settings change.
  Future<Map<String, dynamic>> update(
    String password,
    String device,
    void Function(Map<String, dynamic>) edit,
  ) => withProcessStorageLock(() async {
    final stored = await _read();
    if (stored == null) throw StateError('Metadata vault is missing.');
    final values = await _open(stored, password, device);
    edit(values);
    await _writeVerified(values, password, device);
    return values;
  }, metadata: true);

  /// Migrate only records selected by the caller. On restart after a partial
  /// cleanup, a conflicting legacy record requires explicit recovery.
  Future<Map<String, dynamic>> unlockAndMigrate({
    required String password,
    required String device,
    required SharedPreferences legacy,
    Set<String>? keys,
    required bool create,
  }) => withProcessStorageLock(() async {
    final before = await _read();
    if ((before == null) != create || password.isEmpty || device.isEmpty) {
      throw StateError('Cannot open metadata vault.');
    }
    final values = before == null
        ? <String, dynamic>{}
        : await _open(before, password, device);
    if (before != null && VaultCipher.isLegacy(before)) {
      final backup = File('${file.path}.pre-v3.bak');
      final backupWrite = await atomicWrite(backup, before);
      if (!backupWrite.committed) {
        throw StateError('Metadata migration backup failed.');
      }
      try {
        await _writeVerified(values, password, device);
        final persisted = await _read();
        if (persisted == null ||
            jsonEncode(await _open(persisted, password, device)) !=
                jsonEncode(values)) {
          throw StateError('Metadata migration verification failed.');
        }
        await backup.delete();
      } catch (_) {
        try {
          await atomicWrite(file, before);
        } catch (_) {}
        rethrow;
      }
    }
    await legacy.reload();
    final migrated = <String, Object>{};
    for (final key in keys ?? legacy.getKeys()) {
      final value = legacy.get(key);
      if (value == null) continue;
      if (values.containsKey(key) &&
          jsonEncode(values[key]) != jsonEncode(value)) {
        throw StateError('Conflicting legacy metadata. Migration stopped.');
      }
      migrated[key] = value;
    }
    values.addAll(migrated);
    if (before == null || migrated.isNotEmpty) {
      await _writeVerified(values, password, device);
      for (final entry in migrated.entries) {
        if (jsonEncode(legacy.get(entry.key)) != jsonEncode(entry.value) ||
            !await legacy.remove(entry.key)) {
          throw StateError('Legacy metadata cleanup is incomplete.');
        }
      }
      await legacy.reload();
      if (migrated.keys.any(legacy.containsKey)) {
        throw StateError('Legacy metadata cleanup is incomplete.');
      }
    }
    return values;
  }, metadata: true);
}

abstract interface class WalletPreferences {
  String? getString(String key);
  int? getInt(String key);
  bool? getBool(String key);
  List<String>? getStringList(String key);
  bool containsKey(String key);
  Future<bool> remove(String key);
  Future<bool> clear();
  Future<bool> setString(String key, String value);
  Future<bool> setInt(String key, int value);
  Future<bool> setBool(String key, bool value);
  Future<bool> setStringList(String key, List<String> value);
}

class BootstrapPreferences implements WalletPreferences {
  BootstrapPreferences(this.legacy);
  final SharedPreferences legacy;
  @override
  String? getString(String key) => legacy.getString(key);
  @override
  int? getInt(String key) => legacy.getInt(key);
  @override
  bool? getBool(String key) => legacy.getBool(key);
  @override
  List<String>? getStringList(String key) => legacy.getStringList(key);
  @override
  bool containsKey(String key) => legacy.containsKey(key);
  @override
  Future<bool> remove(String key) => legacy.remove(key);
  @override
  Future<bool> clear() => legacy.clear();
  @override
  Future<bool> setString(String key, String value) =>
      legacy.setString(key, value);
  @override
  Future<bool> setInt(String key, int value) => legacy.setInt(key, value);
  @override
  Future<bool> setBool(String key, bool value) => legacy.setBool(key, value);
  @override
  Future<bool> setStringList(String key, List<String> value) =>
      legacy.setStringList(key, value);
}

/// Typed access to authenticated settings after an explicit password unlock.
class MetadataPreferences implements WalletPreferences {
  MetadataPreferences(this.vault, this._password, this._device, this._values);
  final MetadataVault vault;
  final String _password;
  final String _device;

  /// The unlock secret for this process session only. It is never written to
  /// disk. AppState may reuse it to try the wallet vault with the same
  /// password, so a matching pair does not ask the user twice.
  String get sessionPassword => _password;

  Map<String, dynamic> _values;
  @override
  String? getString(String key) => _values[key] as String?;
  @override
  int? getInt(String key) => _values[key] as int?;
  @override
  bool? getBool(String key) => _values[key] as bool?;
  @override
  List<String>? getStringList(String key) =>
      (_values[key] as List?)?.cast<String>().toList();
  @override
  bool containsKey(String key) => _values.containsKey(key);
  @override
  Future<bool> setString(String key, String value) => _set(key, value);
  @override
  Future<bool> setInt(String key, int value) => _set(key, value);
  @override
  Future<bool> setBool(String key, bool value) => _set(key, value);
  @override
  Future<bool> setStringList(String key, List<String> value) =>
      _set(key, List.of(value));
  Future<bool> _set(String key, Object value) =>
      _edit((map) => map[key] = value);
  @override
  Future<bool> remove(String key) => _edit((map) => map.remove(key));
  @override
  Future<bool> clear() => _edit((map) => map.clear());
  final _edits = Lock();
  Future<bool> _edit(void Function(Map<String, dynamic>) apply) =>
      _edits.synchronized(() async {
        _values = await vault.update(_password, _device, (latest) {
          if (jsonEncode(latest) != jsonEncode(_values)) {
            throw StateError(
              'Metadata changed in another session. Unlock again.',
            );
          }
          apply(latest);
        });
        return true;
      });
}
