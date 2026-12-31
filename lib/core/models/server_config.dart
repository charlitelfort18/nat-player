import 'dart:convert';

/// Stores connection credentials and preferences for Jellyfin and Seerr.
class ServerConfig {
  const ServerConfig({
    required this.jellyfinUrl,
    required this.jellyfinAccessToken,
    required this.jellyfinUserId,
    required this.jellyfinUsername,
    required this.deviceId,
    this.jellyfinServerName = 'Jellyfin',
    this.seerrUrl = '',
    this.seerrApiKey = '',
    this.seerrCookie = '',
    this.forceTvMode,
    this.preferDirectPlay = true,
  });

  final String jellyfinUrl;
  final String jellyfinAccessToken;
  final String jellyfinUserId;
  final String jellyfinUsername;
  final String deviceId;
  final String jellyfinServerName;
  final String seerrUrl;
  final String seerrApiKey;
  final String seerrCookie;

  /// Null = auto-detect from screen size/input; true = force Fire TV layout; false = force touch layout.
  final bool? forceTvMode;
  final bool preferDirectPlay;

  bool get isJellyfinConnected =>
      jellyfinUrl.isNotEmpty &&
      jellyfinAccessToken.isNotEmpty &&
      jellyfinUserId.isNotEmpty;

  bool get isSeerrConfigured =>
      seerrUrl.isNotEmpty && (seerrApiKey.isNotEmpty || seerrCookie.isNotEmpty);

  String get normalizedJellyfinUrl => _trimTrailingSlash(jellyfinUrl);
  String get normalizedSeerrUrl => _trimTrailingSlash(seerrUrl);

  static String _trimTrailingSlash(String url) {
    final trimmed = url.trim();
    if (trimmed.endsWith('/')) {
      return trimmed.substring(0, trimmed.length - 1);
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
    bool? forceTvMode,
    bool clearForceTvMode = false,
    bool? preferDirectPlay,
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
      forceTvMode: clearForceTvMode ? null : (forceTvMode ?? this.forceTvMode),
      preferDirectPlay: preferDirectPlay ?? this.preferDirectPlay,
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
        'forceTvMode': forceTvMode,
        'preferDirectPlay': preferDirectPlay,
      };

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    return ServerConfig(
      jellyfinUrl: json['jellyfinUrl'] as String? ?? '',
      jellyfinAccessToken: json['jellyfinAccessToken'] as String? ?? '',
      jellyfinUserId: json['jellyfinUserId'] as String? ?? '',
      jellyfinUsername: json['jellyfinUsername'] as String? ?? '',
      deviceId: json['deviceId'] as String? ?? '',
      jellyfinServerName: json['jellyfinServerName'] as String? ?? 'Jellyfin',
      seerrUrl: json['seerrUrl'] as String? ?? '',
      seerrApiKey: json['seerrApiKey'] as String? ?? '',
      seerrCookie: json['seerrCookie'] as String? ?? '',
      forceTvMode: json['forceTvMode'] as bool?,
      preferDirectPlay: json['preferDirectPlay'] as bool? ?? true,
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
