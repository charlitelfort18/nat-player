import 'dart:convert';

class SavedProfile {
  const SavedProfile({
    required this.userId,
    required this.username,
    required this.accessToken,
    this.isAdmin = false,
  });

  final String userId;
  final String username;
  final String accessToken;
  final bool isAdmin;

  Map<String, dynamic> toJson() => {
        'userId': userId,
        'username': username,
        'accessToken': accessToken,
        'isAdmin': isAdmin,
      };

  factory SavedProfile.fromJson(Map<String, dynamic> json) {
    return SavedProfile(
      userId: json['userId'] as String? ?? '',
      username: json['username'] as String? ?? 'User',
      accessToken: json['accessToken'] as String? ?? '',
      isAdmin: json['isAdmin'] as bool? ?? false,
    );
  }
}

/// Stores connection credentials, profiles, and family-friendly preferences.
class ServerConfig {
  const ServerConfig({
    required this.jellyfinUrl,
    required this.jellyfinAccessToken,
    required this.jellyfinUserId,
    required this.jellyfinUsername,
    required this.deviceId,
    this.jellyfinServerName = 'Home Cinema',
    this.seerrUrl = '',
    this.seerrApiKey = '',
    this.seerrCookie = '',
    this.sonarrUrl = '',
    this.sonarrApiKey = '',
    this.radarrUrl = '',
    this.radarrApiKey = '',
    this.forceTvMode,
    this.preferDirectPlay = true,
    this.adminMode = false,
    this.preferredAudioLang = '',
    this.preferredSubtitleLang = 'eng',
    this.savedProfiles = const [],
  });

  final String jellyfinUrl;
  final String jellyfinAccessToken;
  final String jellyfinUserId;
  final String jellyfinUsername;
  final String deviceId;
  final String jellyfinServerName;

  // Optional Seerr / Sonarr / Radarr connections
  final String seerrUrl;
  final String seerrApiKey;
  final String seerrCookie;
  final String sonarrUrl;
  final String sonarrApiKey;
  final String radarrUrl;
  final String radarrApiKey;

  /// Null = auto-detect; true = force Fire TV layout; false = force touch layout.
  final bool? forceTvMode;
  final bool preferDirectPlay;

  /// Keeps technical controls (storage meter, delete & unmonitor, 4K toggle) hidden from family members.
  final bool adminMode;

  /// ISO 639-2 language codes (e.g. 'eng', 'kor', 'fre', or '' for original/default).
  final String preferredAudioLang;
  final String preferredSubtitleLang;

  final List<SavedProfile> savedProfiles;

  bool get isJellyfinConnected =>
      jellyfinUrl.isNotEmpty &&
      jellyfinAccessToken.isNotEmpty &&
      jellyfinUserId.isNotEmpty;

  bool get isSeerrConfigured =>
      seerrUrl.isNotEmpty && (seerrApiKey.isNotEmpty || seerrCookie.isNotEmpty);

  bool get isSonarrConfigured =>
      sonarrUrl.isNotEmpty && sonarrApiKey.isNotEmpty;

  bool get isRadarrConfigured =>
      radarrUrl.isNotEmpty && radarrApiKey.isNotEmpty;

  bool get hasArrConfigured => isSonarrConfigured || isRadarrConfigured;

  String get normalizedJellyfinUrl => _trimTrailingSlash(jellyfinUrl);
  String get normalizedSeerrUrl => _trimTrailingSlash(seerrUrl);
  String get normalizedSonarrUrl => _trimTrailingSlash(sonarrUrl);
  String get normalizedRadarrUrl => _trimTrailingSlash(radarrUrl);

  static String _trimTrailingSlash(String url) {
    var trimmed = url.trim();
    if (trimmed.isEmpty) return '';
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      trimmed = 'https://$trimmed';
    }
    while (trimmed.endsWith('/')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  ServerConfig copyWith({
    String? jellyfinUrl,
    String? jellyfinAccessToken,
    String? jellyfinUserId,
    String? jellyfinUsername,
    String? deviceId,
    String? jellyfinServerName,
    String? seerrUrl,
    String? seerrApiKey,
    String? seerrCookie,
    String? sonarrUrl,
    String? sonarrApiKey,
    String? radarrUrl,
    String? radarrApiKey,
    bool? forceTvMode,
    bool clearForceTvMode = false,
    bool? preferDirectPlay,
    bool? adminMode,
    String? preferredAudioLang,
    String? preferredSubtitleLang,
    List<SavedProfile>? savedProfiles,
  }) {
    return ServerConfig(
      jellyfinUrl: jellyfinUrl ?? this.jellyfinUrl,
      jellyfinAccessToken: jellyfinAccessToken ?? this.jellyfinAccessToken,
      jellyfinUserId: jellyfinUserId ?? this.jellyfinUserId,
      jellyfinUsername: jellyfinUsername ?? this.jellyfinUsername,
      deviceId: deviceId ?? this.deviceId,
      jellyfinServerName: jellyfinServerName ?? this.jellyfinServerName,
      seerrUrl: seerrUrl ?? this.seerrUrl,
      seerrApiKey: seerrApiKey ?? this.seerrApiKey,
      seerrCookie: seerrCookie ?? this.seerrCookie,
      sonarrUrl: sonarrUrl ?? this.sonarrUrl,
      sonarrApiKey: sonarrApiKey ?? this.sonarrApiKey,
      radarrUrl: radarrUrl ?? this.radarrUrl,
      radarrApiKey: radarrApiKey ?? this.radarrApiKey,
      forceTvMode: clearForceTvMode ? null : (forceTvMode ?? this.forceTvMode),
      preferDirectPlay: preferDirectPlay ?? this.preferDirectPlay,
      adminMode: adminMode ?? this.adminMode,
      preferredAudioLang: preferredAudioLang ?? this.preferredAudioLang,
      preferredSubtitleLang:
          preferredSubtitleLang ?? this.preferredSubtitleLang,
      savedProfiles: savedProfiles ?? this.savedProfiles,
    );
  }

  Map<String, dynamic> toJson() => {
        'jellyfinUrl': jellyfinUrl,
        'jellyfinAccessToken': jellyfinAccessToken,
        'jellyfinUserId': jellyfinUserId,
        'jellyfinUsername': jellyfinUsername,
        'deviceId': deviceId,
        'jellyfinServerName': jellyfinServerName,
        'seerrUrl': seerrUrl,
        'seerrApiKey': seerrApiKey,
        'seerrCookie': seerrCookie,
        'sonarrUrl': sonarrUrl,
        'sonarrApiKey': sonarrApiKey,
        'radarrUrl': radarrUrl,
        'radarrApiKey': radarrApiKey,
        'forceTvMode': forceTvMode,
        'preferDirectPlay': preferDirectPlay,
        'adminMode': adminMode,
        'preferredAudioLang': preferredAudioLang,
        'preferredSubtitleLang': preferredSubtitleLang,
        'savedProfiles': savedProfiles.map((p) => p.toJson()).toList(),
      };

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    final rawProfiles = json['savedProfiles'] as List<dynamic>? ?? const [];
    return ServerConfig(
      jellyfinUrl: json['jellyfinUrl'] as String? ?? '',
      jellyfinAccessToken: json['jellyfinAccessToken'] as String? ?? '',
      jellyfinUserId: json['jellyfinUserId'] as String? ?? '',
      jellyfinUsername: json['jellyfinUsername'] as String? ?? '',
      deviceId: json['deviceId'] as String? ?? '',
      jellyfinServerName: json['jellyfinServerName'] as String? ?? 'Home Cinema',
      seerrUrl: json['seerrUrl'] as String? ?? '',
      seerrApiKey: json['seerrApiKey'] as String? ?? '',
      seerrCookie: json['seerrCookie'] as String? ?? '',
      sonarrUrl: json['sonarrUrl'] as String? ?? '',
      sonarrApiKey: json['sonarrApiKey'] as String? ?? '',
      radarrUrl: json['radarrUrl'] as String? ?? '',
      radarrApiKey: json['radarrApiKey'] as String? ?? '',
      forceTvMode: json['forceTvMode'] as bool?,
      preferDirectPlay: json['preferDirectPlay'] as bool? ?? true,
      adminMode: json['adminMode'] as bool? ?? false,
      preferredAudioLang: json['preferredAudioLang'] as String? ?? '',
      preferredSubtitleLang: json['preferredSubtitleLang'] as String? ?? 'eng',
      savedProfiles: rawProfiles
          .whereType<Map<String, dynamic>>()
          .map(SavedProfile.fromJson)
          .toList(),
    );
  }

  String encode() => jsonEncode(toJson());

  static ServerConfig? decode(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return ServerConfig.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
