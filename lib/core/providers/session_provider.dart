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
    final local = await storage.loadConfig();
    if (local != null &&
        local.isJellyfinConnected &&
        (!local.seerrUrl.trim().isNotEmpty || !local.hasArrConfigured)) {
      // Sync Seerr/Sonarr/Radarr prefs in the background so boot is instant
      // and a transient network/storage error can never kick the user to Login.
      Future<void>(() async {
        try {
          final synced = await _pullFromJellyfin(local, forceOverwrite: false);
          if (synced != local) {
            await storage.saveConfig(synced);
            state = AsyncData(synced);
          }
        } catch (_) {}
      });
    }
    return local;
  }

  Future<ServerConfig> _pullFromJellyfin(
    ServerConfig base, {
    required bool forceOverwrite,
  }) async {
    if (!base.isJellyfinConnected) return base;
    try {
      final api = JellyfinApi.fromConfig(base);
      final prefs = await api.getNatPlayerPrefs();
      if (prefs.isEmpty) return base;

      String pick(String key, String current) {
        final remote = (prefs[key] ?? '').trim();
        if (remote.isEmpty) return current;
        if (forceOverwrite || current.trim().isEmpty) return remote;
        return current;
      }

      final next = base.copyWith(
        seerrUrl: pick('seerrUrl', base.seerrUrl),
        seerrApiKey: pick('seerrApiKey', base.seerrApiKey),
        sonarrUrl: pick('sonarrUrl', base.sonarrUrl),
        sonarrApiKey: pick('sonarrApiKey', base.sonarrApiKey),
        radarrUrl: pick('radarrUrl', base.radarrUrl),
        radarrApiKey: pick('radarrApiKey', base.radarrApiKey),
        preferredAudioLang:
            pick('preferredAudioLang', base.preferredAudioLang),
        preferredSubtitleLang:
            pick('preferredSubtitleLang', base.preferredSubtitleLang),
      );
      return next;
    } catch (_) {
      return base;
    }
  }

  Future<void> _pushToJellyfin(ServerConfig config) async {
    if (!config.isJellyfinConnected) return;
    final prefs = <String, String>{
      if (config.seerrUrl.trim().isNotEmpty) 'seerrUrl': config.seerrUrl.trim(),
      if (config.seerrApiKey.trim().isNotEmpty)
        'seerrApiKey': config.seerrApiKey.trim(),
      if (config.sonarrUrl.trim().isNotEmpty)
        'sonarrUrl': config.sonarrUrl.trim(),
      if (config.sonarrApiKey.trim().isNotEmpty)
        'sonarrApiKey': config.sonarrApiKey.trim(),
      if (config.radarrUrl.trim().isNotEmpty)
        'radarrUrl': config.radarrUrl.trim(),
      if (config.radarrApiKey.trim().isNotEmpty)
        'radarrApiKey': config.radarrApiKey.trim(),
      'preferredAudioLang': config.preferredAudioLang,
      'preferredSubtitleLang': config.preferredSubtitleLang,
    };
    if (prefs.isEmpty) return;
    try {
      await JellyfinApi.fromConfig(config).saveNatPlayerPrefs(prefs);
    } catch (_) {}
  }

  /// Manually pulls the latest Seerr / Sonarr / Radarr config synced to your
  /// Jellyfin server from another device (e.g. iPhone/iPad → Firestick).
  Future<bool> syncFromJellyfinServer() async {
    final current = state.asData?.value;
    if (current == null || !current.isJellyfinConnected) return false;
    final api = JellyfinApi.fromConfig(current);
    final prefs = await api.getNatPlayerPrefs();
    if (prefs.isEmpty) return false;
    final synced = await _pullFromJellyfin(current, forceOverwrite: true);
    final storage = ref.read(storageServiceProvider);
    await storage.saveConfig(synced);
    state = AsyncData(synced);
    return true;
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

    var config = (previous ??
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

    // Pull any Seerr / Sonarr / Radarr config already synced on this Jellyfin server
    config = await _pullFromJellyfin(config, forceOverwrite: false);

    await storage.saveConfig(config);
    state = AsyncData(config);
    if (config.seerrUrl.trim().isNotEmpty || config.hasArrConfigured) {
      await _pushToJellyfin(config);
    }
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

    var config = ServerConfig(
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

    // Pull any Seerr / Sonarr / Radarr config already synced on this Jellyfin server
    config = await _pullFromJellyfin(config, forceOverwrite: false);

    await storage.saveConfig(config);
    state = AsyncData(config);
    if (config.seerrUrl.trim().isNotEmpty || config.hasArrConfigured) {
      await _pushToJellyfin(config);
    }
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
    // Sync Seerr / Sonarr / Radarr / language settings back to your Jellyfin
    // server so your iPhone, iPad, and Firestick all receive them automatically.
    await _pushToJellyfin(updated);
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
