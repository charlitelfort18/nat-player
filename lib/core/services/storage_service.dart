import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/server_config.dart';

/// Persists session & server config redundantly in both SharedPreferences and
/// an app-support JSON backup file so in-place app updates never lose login state.
class StorageService {
  static const _configKey = 'nat_player_server_config_v1';
  static const _deviceIdKey = 'nat_player_device_id';
  static const _lastJellyfinUrlKey = 'nat_player_last_jellyfin_url';
  static const _lastSeerrUrlKey = 'nat_player_last_seerr_url';
  static const _backupFileName = 'nat_player_config_backup.json';

  Future<File?> _backupFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      return File('${dir.path}/$_backupFileName');
    } catch (_) {
      return null;
    }
  }

  Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await prefs.setString(_deviceIdKey, created);
    return created;
  }

  Future<ServerConfig?> loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fromPrefs = ServerConfig.decode(prefs.getString(_configKey));
      if (fromPrefs != null && fromPrefs.isJellyfinConnected) {
        return fromPrefs;
      }
    } catch (_) {}

    // Fallback to app-support JSON backup if SharedPreferences was unavailable/reset
    try {
      final file = await _backupFile();
      if (file != null && await file.exists()) {
        final raw = await file.readAsString();
        final fromFile = ServerConfig.decode(raw);
        if (fromFile != null && fromFile.isJellyfinConnected) {
          try {
            final prefs = await SharedPreferences.getInstance();
            await prefs.setString(_configKey, raw);
          } catch (_) {}
          return fromFile;
        }
      }
    } catch (_) {}

    return null;
  }

  Future<void> saveConfig(ServerConfig config) async {
    final encoded = config.encode();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_configKey, encoded);
      if (config.jellyfinUrl.trim().isNotEmpty) {
        await prefs.setString(_lastJellyfinUrlKey, config.jellyfinUrl.trim());
      }
      if (config.seerrUrl.trim().isNotEmpty) {
        await prefs.setString(_lastSeerrUrlKey, config.seerrUrl.trim());
      }
    } catch (_) {}

    try {
      final file = await _backupFile();
      if (file != null) {
        await file.writeAsString(encoded, flush: true);
      }
    } catch (_) {}
  }

  Future<({String jellyfinUrl, String seerrUrl})> loadLastServerUrls() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (
        jellyfinUrl: prefs.getString(_lastJellyfinUrlKey) ?? '',
        seerrUrl: prefs.getString(_lastSeerrUrlKey) ?? '',
      );
    } catch (_) {
      return (jellyfinUrl: '', seerrUrl: '');
    }
  }

  Future<void> clearConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_configKey);
    } catch (_) {}
    try {
      final file = await _backupFile();
      if (file != null && await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
