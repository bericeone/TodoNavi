import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../data/profile_paths.dart';

/// Platform-secure storage for the user's AI API key.
///
/// Keys are scoped per local profile and are NEVER written to `ai-settings.json`,
/// logs, settings exports, or backups.
abstract interface class AiSecretStore {
  Future<String?> readApiKey();
  Future<void> writeApiKey(String key);
  Future<void> deleteApiKey();
}

class SecureAiSecretStore implements AiSecretStore {
  SecureAiSecretStore(String profilePath, {FlutterSecureStorage? storage})
    : storageKey =
          'todorbit.ai.${sha256.convert(utf8.encode(profilePath))}.api_key',
      _storage =
          storage ??
          const FlutterSecureStorage(
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  factory SecureAiSecretStore.forActiveProfile() =>
      SecureAiSecretStore(ProfilePaths.activeDirectory().path);

  final String storageKey;
  final FlutterSecureStorage _storage;

  @override
  Future<String?> readApiKey() => _storage.read(key: storageKey);

  @override
  Future<void> writeApiKey(String key) =>
      _storage.write(key: storageKey, value: key.trim());

  @override
  Future<void> deleteApiKey() => _storage.delete(key: storageKey);
}

/// Deterministic in-memory secret store for unit and widget tests.
class InMemoryAiSecretStore implements AiSecretStore {
  InMemoryAiSecretStore([this._value]);
  String? _value;

  @override
  Future<String?> readApiKey() async => _value;

  @override
  Future<void> writeApiKey(String key) async {
    _value = key.trim();
  }

  @override
  Future<void> deleteApiKey() async {
    _value = null;
  }
}
