import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/server_config.dart';

class StorageService {
  static const _configKey = 'nat_player_server_config_v1';
  static const _deviceIdKey = 'nat_player_device_id';
  static const _lastJellyfinUrlKey = 'nat_player_last_jellyfin_url';
  static const _lastSeerrUrlKey = 'nat_player_last_seerr_url';

  Future<String> getOrCreateDeviceId() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_deviceIdKey);
    if (existing != null && existing.isNotEmpty) return existing;
    final created = const Uuid().v4();
    await prefs.setString(_deviceIdKey, created);
    return created;
  }

  Future<ServerConfig?> loadConfig() async {
    final prefs = await SharedPreferences.getInstance();
    return ServerConfig.decode(prefs.getString(_configKey));
  }

  Future<void> saveConfig(ServerConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_configKey, config.encode());
    if (config.jellyfinUrl.trim().isNotEmpty) {
      await prefs.setString(_lastJellyfinUrlKey, config.jellyfinUrl.trim());
    }
    if (config.seerrUrl.trim().isNotEmpty) {
      await prefs.setString(_lastSeerrUrlKey, config.seerrUrl.trim());
    }
  }

  Future<({String jellyfinUrl, String seerrUrl})> loadLastServerUrls() async {
    final prefs = await SharedPreferences.getInstance();
    return (
      jellyfinUrl: prefs.getString(_lastJellyfinUrlKey) ?? '',
      seerrUrl: prefs.getString(_lastSeerrUrlKey) ?? '',
    );
  }

  Future<void> clearConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_configKey);
  }
}
