// Models for Seerr (Jellyseerr / Overseerr) REST API v1.

enum SeerrMediaStatus {
  unknown(1),
  pending(2),
  processing(3),
  partiallyAvailable(4),
  available(5);

  const SeerrMediaStatus(this.code);
  final int code;

  static SeerrMediaStatus fromCode(int? code) {
    return SeerrMediaStatus.values.firstWhere(
      (e) => e.code == code,
      orElse: () => SeerrMediaStatus.unknown,
    );
  }

  String get label {
    switch (this) {
      case SeerrMediaStatus.available:
        return 'Available';
      case SeerrMediaStatus.partiallyAvailable:
        return 'Partial';
      case SeerrMediaStatus.processing:
        return 'Processing';
      case SeerrMediaStatus.pending:
        return 'Pending';
      case SeerrMediaStatus.unknown:
        return 'Request';
    }
  }

  bool get isPlayable =>
      this == SeerrMediaStatus.available ||
      this == SeerrMediaStatus.partiallyAvailable;
}

class SeerrMediaItem {
  const SeerrMediaItem({
    required this.tmdbId,
    required this.mediaType,
    required this.title,
    this.overview,
    this.posterPath,
    this.backdropPath,
    this.releaseDate,
    this.voteAverage,
    this.status = SeerrMediaStatus.unknown,
    this.jellyfinMediaId,
  });

  final int tmdbId;
  final String mediaType; // 'movie' or 'tv'
  final String title;
  final String? overview;
  final String? posterPath;
  final String? backdropPath;
  final String? releaseDate;
  final double? voteAverage;
  final SeerrMediaStatus status;
  final String? jellyfinMediaId;

  bool get isMovie => mediaType == 'movie';
  bool get isTv => mediaType == 'tv';

  String? get year {
    if (releaseDate == null || releaseDate!.length < 4) return null;
    return releaseDate!.substring(0, 4);
  }

  String? get posterUrl => posterPath == null || posterPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w500$posterPath';

  String? get backdropUrl => backdropPath == null || backdropPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w1280$backdropPath';

  factory SeerrMediaItem.fromJson(Map<String, dynamic> json) {
    final mediaInfo = json['mediaInfo'] as Map<String, dynamic>?;
    final mediaType = json['mediaType'] as String? ??
        (json.containsKey('firstAirDate') || json.containsKey('name')
            ? 'tv'
            : 'movie');

    return SeerrMediaItem(
      tmdbId: (json['id'] as num?)?.toInt() ?? 0,
      mediaType: mediaType,
      title: (json['title'] ?? json['name'] ?? json['originalTitle'] ?? 'Untitled')
          as String,
      overview: json['overview'] as String?,
      posterPath: json['posterPath'] as String?,
      backdropPath: json['backdropPath'] as String?,
      releaseDate: (json['releaseDate'] ?? json['firstAirDate']) as String?,
      voteAverage: (json['voteAverage'] as num?)?.toDouble(),
      status: SeerrMediaStatus.fromCode((mediaInfo?['status'] as num?)?.toInt()),
      jellyfinMediaId: mediaInfo?['jellyfinMediaId'] as String?,
    );
  }
}

class SeerrSeasonInfo {
  const SeerrSeasonInfo({
    required this.seasonNumber,
    required this.name,
    this.episodeCount = 0,
    this.airDate,
    this.status = SeerrMediaStatus.unknown,
  });

  final int seasonNumber;
  final String name;
  final int episodeCount;
  final String? airDate;
  final SeerrMediaStatus status;

  factory SeerrSeasonInfo.fromJson(
    Map<String, dynamic> json, {
    SeerrMediaStatus status = SeerrMediaStatus.unknown,
  }) {
    final numVal = (json['seasonNumber'] as num?)?.toInt() ?? 0;
    return SeerrSeasonInfo(
      seasonNumber: numVal,
      name: json['name'] as String? ?? 'Season $numVal',
      episodeCount: (json['episodeCount'] as num?)?.toInt() ?? 0,
      airDate: json['airDate'] as String?,
      status: status,
    );
  }
}

class SeerrMediaDetail {
  const SeerrMediaDetail({
    required this.item,
    this.tagline,
    this.runtimeMinutes,
    this.genres = const [],
    this.seasons = const [],
  });

  final SeerrMediaItem item;
  final String? tagline;
  final int? runtimeMinutes;
  final List<String> genres;
  final List<SeerrSeasonInfo> seasons;

  factory SeerrMediaDetail.fromJson(
    Map<String, dynamic> json,
    String mediaType,
  ) {
    final item = SeerrMediaItem.fromJson({...json, 'mediaType': mediaType});
    final mediaInfo = json['mediaInfo'] as Map<String, dynamic>?;
    final mediaInfoSeasons =
        (mediaInfo?['seasons'] as List<dynamic>? ?? const [])
            .whereType<Map<String, dynamic>>();
    final statusBySeason = <int, SeerrMediaStatus>{
      for (final s in mediaInfoSeasons)
        if (s['seasonNumber'] is num)
          (s['seasonNumber'] as num).toInt():
              SeerrMediaStatus.fromCode((s['status'] as num?)?.toInt()),
    };

    final rawSeasons = (json['seasons'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where((s) => ((s['seasonNumber'] as num?)?.toInt() ?? 0) > 0)
        .map((s) {
      final numVal = (s['seasonNumber'] as num?)?.toInt() ?? 0;
      return SeerrSeasonInfo.fromJson(
        s,
        status: statusBySeason[numVal] ?? SeerrMediaStatus.unknown,
      );
    }).toList();

    final rawGenres = (json['genres'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((g) => g['name'] as String? ?? '')
        .where((name) => name.isNotEmpty)
        .toList();

    return SeerrMediaDetail(
      item: item,
      tagline: json['tagline'] as String?,
      runtimeMinutes: (json['runtime'] as num?)?.toInt(),
      genres: rawGenres,
      seasons: rawSeasons,
    );
  }
}

class SeerrEpisode {
  const SeerrEpisode({
    required this.episodeNumber,
    required this.seasonNumber,
    required this.name,
    this.overview,
    this.airDate,
    this.stillPath,
  });

  final int episodeNumber;
  final int seasonNumber;
  final String name;
  final String? overview;
  final String? airDate;
  final String? stillPath;

  String get code =>
      'S${seasonNumber.toString().padLeft(2, '0')}E${episodeNumber.toString().padLeft(2, '0')}';

  String? get stillUrl => stillPath == null || stillPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w400$stillPath';

  factory SeerrEpisode.fromJson(Map<String, dynamic> json) {
    return SeerrEpisode(
      episodeNumber:
          ((json['episodeNumber'] ?? json['episode_number']) as num?)?.toInt() ?? 0,
      seasonNumber:
          ((json['seasonNumber'] ?? json['season_number']) as num?)?.toInt() ?? 0,
      name: (json['name'] as String?) ?? 'Episode',
      overview: json['overview'] as String?,
      airDate: (json['airDate'] ?? json['air_date']) as String?,
      stillPath: (json['stillPath'] ?? json['still_path']) as String?,
    );
  }
}

class SeerrRequestRecord {
  const SeerrRequestRecord({
    required this.id,
    required this.requestStatus,
    required this.mediaStatus,
    required this.mediaType,
    required this.tmdbId,
    required this.createdAt,
    this.requestedBy,
    this.jellyfinMediaId,
    this.seasonNumbers = const [],
    this.title,
    this.posterPath,
  });

  final int id;
  final int requestStatus; // 1 = Pending Approval, 2 = Approved, 3 = Declined
  final SeerrMediaStatus mediaStatus;
  final String mediaType;
  final int tmdbId;
  final DateTime? createdAt;
  final String? requestedBy;
  final String? jellyfinMediaId;
  final List<int> seasonNumbers;
  final String? title;
  final String? posterPath;

  String get statusLabel {
    if (requestStatus == 3) return 'Declined';
    if (requestStatus == 1) return 'Pending Approval';
    return mediaStatus.label;
  }

  String? get posterUrl => posterPath == null || posterPath!.isEmpty
      ? null
      : 'https://image.tmdb.org/t/p/w300$posterPath';

  SeerrRequestRecord copyWith({String? title, String? posterPath}) {
    return SeerrRequestRecord(
      id: id,
      requestStatus: requestStatus,
      mediaStatus: mediaStatus,
      mediaType: mediaType,
      tmdbId: tmdbId,
      createdAt: createdAt,
      requestedBy: requestedBy,
      jellyfinMediaId: jellyfinMediaId,
      seasonNumbers: seasonNumbers,
      title: title ?? this.title,
      posterPath: posterPath ?? this.posterPath,
    );
  }

  factory SeerrRequestRecord.fromJson(Map<String, dynamic> json) {
    final media = json['media'] as Map<String, dynamic>? ?? const {};
    final requestedBy = json['requestedBy'] as Map<String, dynamic>?;
    final seasons = (json['seasons'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((s) => (s['seasonNumber'] as num?)?.toInt())
        .whereType<int>()
        .toList();

    return SeerrRequestRecord(
      id: (json['id'] as num?)?.toInt() ?? 0,
      requestStatus: (json['status'] as num?)?.toInt() ?? 1,
      mediaStatus: SeerrMediaStatus.fromCode((media['status'] as num?)?.toInt()),
      mediaType: (json['type'] ?? media['mediaType'] ?? 'movie') as String,
      tmdbId: (media['tmdbId'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.tryParse(json['createdAt'] as String? ?? ''),
      requestedBy:
          (requestedBy?['displayName'] ?? requestedBy?['jellyfinUsername'])
              as String?,
      jellyfinMediaId: media['jellyfinMediaId'] as String?,
      seasonNumbers: seasons,
    );
  }
}
