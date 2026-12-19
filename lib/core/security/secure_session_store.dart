// Copyright (c) 2026 Mostakim. All Rights Reserved.
// Proprietary and confidential.

import 'package:billmaster_pro/core/utils/id_generator.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class KeyValueSecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements KeyValueSecretStore {
  FlutterSecureKeyValueStore([FlutterSecureStorage? storage])
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(encryptedSharedPreferences: true),
              iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock),
            );

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

class InMemorySecretStore implements KeyValueSecretStore {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);
}

class SecureSessionStore {
  SecureSessionStore(this._store);

  final KeyValueSecretStore _store;

  static const _kUserId = 'bm_active_user_id';
  static const _kOrgId = 'bm_active_org_id';
  static const _kDeviceFingerprint = 'bm_device_fingerprint';
  static const _kPinHash = 'bm_local_pin_hash';

  Future<String?> getActiveUserId() => _store.read(_kUserId);
  Future<void> setActiveUserId(String? userId) async {
    if (userId == null) {
      await _store.delete(_kUserId);
    } else {
      await _store.write(_kUserId, userId);
    }
  }

  Future<String?> getActiveOrgId() => _store.read(_kOrgId);
  Future<void> setActiveOrgId(String? orgId) async {
    if (orgId == null) {
      await _store.delete(_kOrgId);
    } else {
      await _store.write(_kOrgId, orgId);
    }
  }

  Future<String> getOrCreateDeviceFingerprint() async {
    final existing = await _store.read(_kDeviceFingerprint);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = 'dev-${IdGenerator.uuid()}';
    await _store.write(_kDeviceFingerprint, created);
    return created;
  }

  Future<String?> getPinHash() => _store.read(_kPinHash);
  Future<void> setPinHash(String hash) => _store.write(_kPinHash, hash);

  Future<void> clearSession() async {
    await _store.delete(_kUserId);
    await _store.delete(_kOrgId);
  }
}
