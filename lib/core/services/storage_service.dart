import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/server_config.dart';

class StorageService {
  static const _configKey = 'nat_player_server_config_v1';
  static const _deviceIdKey = 'nat_player_device_id';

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
  }

  Future<void> clearConfig() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_configKey);
  }
}
