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

  List<SavedProfile> _existingProfilesWithCurrent(ServerConfig? previous) {
    if (previous == null || !previous.isJellyfinConnected) return const [];
    final list = List<SavedProfile>.from(previous.savedProfiles);
    final hasCurrent = list.any((p) => p.userId == previous.jellyfinUserId);
    if (!hasCurrent) {
      list.insert(
        0,
        SavedProfile(
          userId: previous.jellyfinUserId,
          username: previous.jellyfinUsername,
          accessToken: previous.jellyfinAccessToken,
        ),
      );
    }
    return list;
  }

  /// Adds a new family profile to the saved list WITHOUT overwriting or deleting existing profiles.
  Future<SavedProfile> addProfile({
    required String username,
    required String password,
    bool switchImmediately = false,
  }) async {
    final current = state.asData?.value;
    if (current == null || !current.isJellyfinConnected) {
      throw Exception('Connect to your server first.');
    }
    final jfApi = JellyfinApi(
      baseUrl: current.normalizedJellyfinUrl,
      deviceId: current.deviceId,
    );
    final auth = await jfApi.authenticateByName(
      username: username,
      password: password,
    );

    final newProfile = SavedProfile(
      userId: auth.userId,
      username: auth.username,
      accessToken: auth.accessToken,
    );

    final preserved = _existingProfilesWithCurrent(current);
    final updatedProfiles = _upsertProfile(preserved, newProfile);

    final updated = switchImmediately
        ? current.copyWith(
            jellyfinUserId: newProfile.userId,
            jellyfinUsername: newProfile.username,
            jellyfinAccessToken: newProfile.accessToken,
            savedProfiles: updatedProfiles,
          )
        : current.copyWith(savedProfiles: updatedProfiles);

    await updateConfig(updated);
    return newProfile;
  }

  Future<void> removeProfile(String userId) async {
    final current = state.asData?.value;
    if (current == null) return;
    if (current.jellyfinUserId == userId) return; // Don't remove active profile
    final updatedProfiles =
        _existingProfilesWithCurrent(current).where((p) => p.userId != userId).toList();
    await updateConfig(current.copyWith(savedProfiles: updatedProfiles));
  }

  Future<void> switchProfile(SavedProfile profile) async {
    final current = state.asData?.value;
    if (current == null) return;
    final preserved = _upsertProfile(
      _existingProfilesWithCurrent(current),
      profile,
    );
    final updated = current.copyWith(
      jellyfinUserId: profile.userId,
      jellyfinUsername: profile.username,
      jellyfinAccessToken: profile.accessToken,
      savedProfiles: preserved,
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
