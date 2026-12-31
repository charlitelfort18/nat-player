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

  List<SavedProfile> _upsertProfile(
    List<SavedProfile> existing,
    SavedProfile profile,
  ) {
    final filtered =
        existing.where((p) => p.userId != profile.userId).toList();
    return [...filtered, profile];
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
    final previous = state.asData?.value;

    final jfApi = JellyfinApi(baseUrl: jellyfinUrl, deviceId: deviceId);
    final auth = await jfApi.authenticateByName(
      username: username,
      password: password,
    );

    final effectiveSeerrUrl =
        seerrUrl.trim().isNotEmpty ? seerrUrl.trim() : (previous?.seerrUrl ?? '');
    final effectiveSeerrKey = seerrApiKey.trim().isNotEmpty
        ? seerrApiKey.trim()
        : (previous?.seerrApiKey ?? '');

    var seerrCookie = previous?.seerrCookie ?? '';
    if (effectiveSeerrUrl.isNotEmpty && effectiveSeerrKey.isEmpty) {
      try {
        seerrCookie = await SeerrApi.authenticateWithJellyfin(
          seerrUrl: effectiveSeerrUrl,
          username: username,
          password: password,
        );
      } catch (_) {}
    }

    final newProfile = SavedProfile(
      userId: auth.userId,
      username: auth.username,
      accessToken: auth.accessToken,
    );

    final profiles = _upsertProfile(
      previous?.jellyfinUrl == jellyfinUrl.trim()
          ? (previous?.savedProfiles ?? const [])
          : const [],
      newProfile,
    );

    final config = (previous ??
            ServerConfig(
              jellyfinUrl: jellyfinUrl.trim(),
              jellyfinAccessToken: auth.accessToken,
              jellyfinUserId: auth.userId,
              jellyfinUsername: auth.username,
              deviceId: deviceId,
            ))
        .copyWith(
      jellyfinUrl: jellyfinUrl.trim(),
      jellyfinAccessToken: auth.accessToken,
      jellyfinUserId: auth.userId,
      jellyfinUsername: auth.username,
      jellyfinServerName: auth.serverName,
      deviceId: deviceId,
      seerrUrl: effectiveSeerrUrl,
      seerrApiKey: effectiveSeerrKey,
      seerrCookie: seerrCookie,
      savedProfiles: profiles,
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
    final previous = state.asData?.value;

    final jfApi = JellyfinApi(baseUrl: jellyfinUrl, deviceId: deviceId);
    final auth = await jfApi.authenticateWithQuickConnect(secret);

    final newProfile = SavedProfile(
      userId: auth.userId,
      username: auth.username,
      accessToken: auth.accessToken,
    );

    final profiles = _upsertProfile(
      previous?.jellyfinUrl == jellyfinUrl.trim()
          ? (previous?.savedProfiles ?? const [])
          : const [],
      newProfile,
    );

    final config = ServerConfig(
      jellyfinUrl: jellyfinUrl.trim(),
      jellyfinAccessToken: auth.accessToken,
      jellyfinUserId: auth.userId,
      jellyfinUsername: auth.username,
      jellyfinServerName: auth.serverName,
      deviceId: deviceId,
      seerrUrl: seerrUrl.trim().isNotEmpty
          ? seerrUrl.trim()
          : (previous?.seerrUrl ?? ''),
      seerrApiKey: seerrApiKey.trim().isNotEmpty
          ? seerrApiKey.trim()
          : (previous?.seerrApiKey ?? ''),
      sonarrUrl: previous?.sonarrUrl ?? '',
      sonarrApiKey: previous?.sonarrApiKey ?? '',
      radarrUrl: previous?.radarrUrl ?? '',
      radarrApiKey: previous?.radarrApiKey ?? '',
      savedProfiles: profiles,
    );

    await storage.saveConfig(config);
    state = AsyncData(config);
  }

  Future<void> switchProfile(SavedProfile profile) async {
    final current = state.asData?.value;
    if (current == null) return;
    final updated = current.copyWith(
      jellyfinUserId: profile.userId,
      jellyfinUsername: profile.username,
      jellyfinAccessToken: profile.accessToken,
    );
    await updateConfig(updated);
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
