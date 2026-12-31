import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/server_config.dart';
import '../services/jellyfin_api.dart';
import '../services/seerr_api.dart';
import '../services/storage_service.dart';

final storageServiceProvider = Provider<StorageService>((ref) {
  return StorageService();
});

class SessionNotifier extends AsyncNotifier<ServerConfig?> {
  @override
  Future<ServerConfig?> build() async {
    final storage = ref.read(storageServiceProvider);
    return storage.loadConfig();
  }

  Future<void> loginWithCredentials({
    required String jellyfinUrl,
    required String username,
    required String password,
    String seerrUrl = '',
    String seerrApiKey = '',
  }) async {
    final storage = ref.read(storageServiceProvider);
    final deviceId = await storage.getOrCreateDeviceId();

    final jfApi = JellyfinApi(baseUrl: jellyfinUrl, deviceId: deviceId);
    final auth = await jfApi.authenticateByName(
      username: username,
      password: password,
    );

    var seerrCookie = '';
    if (seerrUrl.trim().isNotEmpty && seerrApiKey.trim().isEmpty) {
      // Automatically sign into Seerr with the same Jellyfin credentials
      try {
        seerrCookie = await SeerrApi.authenticateWithJellyfin(
          seerrUrl: seerrUrl.trim(),
          username: username,
          password: password,
        );
      } catch (_) {
        // Non-fatal: user can still configure Seerr API key in Settings
      }
    }

    final config = ServerConfig(
      jellyfinUrl: jellyfinUrl.trim(),
      jellyfinAccessToken: auth.accessToken,
      jellyfinUserId: auth.userId,
      jellyfinUsername: auth.username,
      jellyfinServerName: auth.serverName,
      deviceId: deviceId,
      seerrUrl: seerrUrl.trim(),
      seerrApiKey: seerrApiKey.trim(),
      seerrCookie: seerrCookie,
    );

    await storage.saveConfig(config);
    state = AsyncData(config);
  }

  Future<void> loginWithQuickConnect({
    required String jellyfinUrl,
    required String secret,
    String seerrUrl = '',
    String seerrApiKey = '',
  }) async {
    final storage = ref.read(storageServiceProvider);
    final deviceId = await storage.getOrCreateDeviceId();

    final jfApi = JellyfinApi(baseUrl: jellyfinUrl, deviceId: deviceId);
    final auth = await jfApi.authenticateWithQuickConnect(secret);

    final config = ServerConfig(
      jellyfinUrl: jellyfinUrl.trim(),
      jellyfinAccessToken: auth.accessToken,
      jellyfinUserId: auth.userId,
      jellyfinUsername: auth.username,
      jellyfinServerName: auth.serverName,
      deviceId: deviceId,
      seerrUrl: seerrUrl.trim(),
      seerrApiKey: seerrApiKey.trim(),
    );

    await storage.saveConfig(config);
    state = AsyncData(config);
  }

  Future<void> updateConfig(ServerConfig updated) async {
    final storage = ref.read(storageServiceProvider);
    await storage.saveConfig(updated);
    state = AsyncData(updated);
  }

  Future<void> signOut() async {
    final storage = ref.read(storageServiceProvider);
    await storage.clearConfig();
    state = const AsyncData(null);
  }
}

final sessionProvider =
    AsyncNotifierProvider<SessionNotifier, ServerConfig?>(SessionNotifier.new);

final jellyfinApiProvider = Provider<JellyfinApi?>((ref) {
  final config = ref.watch(sessionProvider).asData?.value;
  if (config == null || !config.isJellyfinConnected) return null;
  return JellyfinApi.fromConfig(config);
});

final seerrApiProvider = Provider<SeerrApi?>((ref) {
  final config = ref.watch(sessionProvider).asData?.value;
  if (config == null || !config.isSeerrConfigured) return null;
  return SeerrApi.fromConfig(config);
});
