// Models representing Jellyfin API entities used across NAT Player.

class JellyfinLibraryView {
  const JellyfinLibraryView({
    required this.id,
    required this.name,
    this.collectionType,
    this.imageTag,
  });

  final String id;
  final String name;
  final String? collectionType;
  final String? imageTag;

  factory JellyfinLibraryView.fromJson(Map<String, dynamic> json) {
    final tags = json['ImageTags'] as Map<String, dynamic>?;
    return JellyfinLibraryView(
      id: json['Id'] as String? ?? '',
      name: json['Name'] as String? ?? 'Library',
      collectionType: json['CollectionType'] as String?,
      imageTag: tags?['Primary'] as String?,
    );
  }
}

class JellyfinMediaStream {
  const JellyfinMediaStream({
    required this.index,
    required this.type,
    this.codec,
    this.language,
    this.displayTitle,
    this.title,
    this.width,
    this.height,
    this.videoRange,
    this.videoRangeType,
    this.channels,
    this.channelLayout,
    this.profile,
    this.isDefault = false,
    this.isForced = false,
    this.isExternal = false,
  });

  final int index;
  final String type; // Video, Audio, Subtitle
  final String? codec;
  final String? language;
  final String? displayTitle;
  final String? title;
  final int? width;
  final int? height;
  final String? videoRange;
  final String? videoRangeType;
  final int? channels;
  final String? channelLayout;
  final String? profile;
  final bool isDefault;
  final bool isForced;
  final bool isExternal;

  String get label {
    if (displayTitle != null && displayTitle!.isNotEmpty) return displayTitle!;
    final parts = <String>[
      if (title != null && title!.isNotEmpty) title!,
      if (language != null && language!.isNotEmpty) language!.toUpperCase(),
      if (codec != null && codec!.isNotEmpty) codec!.toUpperCase(),
    ];
    return parts.isEmpty ? 'Track $index' : parts.join(' · ');
  }

  factory JellyfinMediaStream.fromJson(Map<String, dynamic> json) {
    return JellyfinMediaStream(
      index: (json['Index'] as num?)?.toInt() ?? 0,
      type: json['Type'] as String? ?? '',
      codec: json['Codec'] as String?,
      language: json['Language'] as String?,
      displayTitle: json['DisplayTitle'] as String?,
      title: json['Title'] as String?,
      width: (json['Width'] as num?)?.toInt(),
      height: (json['Height'] as num?)?.toInt(),
      videoRange: json['VideoRange'] as String?,
      videoRangeType: json['VideoRangeType'] as String?,
      channels: (json['Channels'] as num?)?.toInt(),
      channelLayout: json['ChannelLayout'] as String?,
      profile: json['Profile'] as String?,
      isDefault: json['IsDefault'] as bool? ?? false,
      isForced: json['IsForced'] as bool? ?? false,
      isExternal: json['IsExternal'] as bool? ?? false,
    );
  }
}

class JellyfinMediaSource {
  const JellyfinMediaSource({
    required this.id,
    this.container,
    this.path,
    this.bitrate,
    this.supportsDirectPlay = true,
    this.supportsDirectStream = true,
    this.supportsTranscoding = true,
    this.transcodingUrl,
    this.mediaStreams = const [],
  });

  final String id;
  final String? container;
  final String? path;
  final int? bitrate;
  final bool supportsDirectPlay;
  final bool supportsDirectStream;
  final bool supportsTranscoding;
  final String? transcodingUrl;
  final List<JellyfinMediaStream> mediaStreams;

  List<JellyfinMediaStream> get videoStreams =>
      mediaStreams.where((s) => s.type == 'Video').toList();
  List<JellyfinMediaStream> get audioStreams =>
      mediaStreams.where((s) => s.type == 'Audio').toList();
  List<JellyfinMediaStream> get subtitleStreams =>
      mediaStreams.where((s) => s.type == 'Subtitle').toList();

  factory JellyfinMediaSource.fromJson(Map<String, dynamic> json) {
    final rawStreams = json['MediaStreams'] as List<dynamic>? ?? const [];
    return JellyfinMediaSource(
      id: json['Id'] as String? ?? '',
      container: json['Container'] as String?,
      path: json['Path'] as String?,
      bitrate: (json['Bitrate'] as num?)?.toInt(),
      supportsDirectPlay: json['SupportsDirectPlay'] as bool? ?? true,
      supportsDirectStream: json['SupportsDirectStream'] as bool? ?? true,
      supportsTranscoding: json['SupportsTranscoding'] as bool? ?? true,
      transcodingUrl: json['TranscodingUrl'] as String?,
      mediaStreams: rawStreams
          .whereType<Map<String, dynamic>>()
          .map(JellyfinMediaStream.fromJson)
          .toList(),
    );
  }
}

class JellyfinPerson {
  const JellyfinPerson({
    required this.id,
    required this.name,
    this.role,
    this.type = 'Actor',
    this.primaryImageTag,
  });

  final String id;
  final String name;
  final String? role;
  final String type; // Actor, Director, Writer, Producer
  final String? primaryImageTag;

  factory JellyfinPerson.fromJson(Map<String, dynamic> json) {
    return JellyfinPerson(
      id: json['Id'] as String? ?? '',
      name: json['Name'] as String? ?? '',
      role: json['Role'] as String?,
      type: json['Type'] as String? ?? 'Actor',
      primaryImageTag: json['PrimaryImageTag'] as String?,
    );
  }
}

class JellyfinItem {
  const JellyfinItem({
    required this.id,
    required this.name,
    required this.type,
    this.overview,
    this.productionYear,
    this.officialRating,
    this.communityRating,
    this.criticRating,
    this.runTimeTicks,
    this.playbackPositionTicks = 0,
    this.playedPercentage,
    this.isPlayed = false,
    this.isFavorite = false,
    this.seriesId,
    this.seriesName,
    this.seasonId,
    this.seasonName,
    this.parentIndexNumber,
    this.indexNumber,
    this.genres = const [],
    this.primaryImageTag,
    this.backdropImageTag,
    this.logoImageTag,
    this.parentBackdropItemId,
    this.mediaSources = const [],
    this.providerIds = const {},
    this.people = const [],
    this.locationType,
  });

  final String id;
  final String name;
  final String type; // Movie, Series, Season, Episode, BoxSet
  final String? overview;
  final int? productionYear;
  final String? officialRating;
  final double? communityRating;
  final double? criticRating;
  final int? runTimeTicks;
  final int playbackPositionTicks;
  final double? playedPercentage;
  final bool isPlayed;
  final bool isFavorite;
  final String? seriesId;
  final String? seriesName;
  final String? seasonId;
  final String? seasonName;
  final int? parentIndexNumber;
  final int? indexNumber;
  final List<String> genres;
  final String? primaryImageTag;
  final String? backdropImageTag;
  final String? logoImageTag;
  final String? parentBackdropItemId;
  final List<JellyfinMediaSource> mediaSources;
  final Map<String, String> providerIds;
  final List<JellyfinPerson> people;
  final String? locationType;

  bool get isMovie => type == 'Movie';
  bool get isSeries => type == 'Series';
  bool get isSeason => type == 'Season';
  bool get isEpisode => type == 'Episode';
  bool get isMissing => locationType == 'Virtual';
  bool get isAvailable => !isMissing;

  Duration get duration =>
      Duration(microseconds: (runTimeTicks ?? 0) ~/ 10);

  Duration get resumePosition =>
      Duration(microseconds: playbackPositionTicks ~/ 10);

  double get progressFraction {
    if (playedPercentage != null) {
      return (playedPercentage! / 100.0).clamp(0.0, 1.0);
    }
    if (runTimeTicks == null || runTimeTicks! <= 0) return 0.0;
    return (playbackPositionTicks / runTimeTicks!).clamp(0.0, 1.0);
  }

  String? get episodeCode {
    if (!isEpisode) return null;
    final s = parentIndexNumber;
    final e = indexNumber;
    if (s != null && e != null) {
      return 'S${s.toString().padLeft(2, '0')}E${e.toString().padLeft(2, '0')}';
    }
    if (e != null) return 'E${e.toString().padLeft(2, '0')}';
    return null;
  }

  String get displaySubtitle {
    if (isEpisode) {
      final parts = <String>[
        ?seriesName,
        ?episodeCode,
      ];
      return parts.join(' · ');
    }
    final parts = <String>[
      if (productionYear != null) '$productionYear',
      if (officialRating != null && officialRating!.isNotEmpty) officialRating!,
      if (runTimeTicks != null && runTimeTicks! > 0) _formatRuntime(duration),
    ];
    return parts.join(' · ');
  }

  int? get tmdbId {
    final raw = providerIds['Tmdb'] ?? providerIds['tmdb'];
    return raw == null ? null : int.tryParse(raw);
  }

  /// Extracts quality badges (4K/1080p, DV, HDR, Atmos, 5.1/7.1) from media streams.
  List<String> get qualityBadges {
    if (mediaSources.isEmpty) return const [];
    final source = mediaSources.first;
    final badges = <String>[];

    final video = source.videoStreams.isNotEmpty ? source.videoStreams.first : null;
    if (video != null) {
      final w = video.width ?? 0;
      final h = video.height ?? 0;
      if (w >= 3800 || h >= 2100) {
        badges.add('4K');
      } else if (w >= 1900 || h >= 1000) {
        badges.add('1080p');
      } else if (w >= 1200 || h >= 700) {
        badges.add('720p');
      }

      final rangeType = (video.videoRangeType ?? '').toUpperCase();
      final range = (video.videoRange ?? '').toUpperCase();
      if (rangeType.contains('DOVI') || rangeType.contains('DOLBY')) {
        badges.add('DV');
      } else if (rangeType.contains('HDR10PLUS') || rangeType.contains('HDR10+')) {
        badges.add('HDR10+');
      } else if (rangeType.contains('HDR') || range == 'HDR') {
        badges.add('HDR');
      }
    }

    final audio = source.audioStreams.isNotEmpty
        ? source.audioStreams.firstWhere(
            (a) => a.isDefault,
            orElse: () => source.audioStreams.first,
          )
        : null;
    if (audio != null) {
      final titleAndProfile =
          '${audio.displayTitle ?? ''} ${audio.profile ?? ''} ${audio.title ?? ''}'
              .toUpperCase();
      if (titleAndProfile.contains('ATMOS')) {
        badges.add('ATMOS');
      } else if (titleAndProfile.contains('DTS-HD') ||
          titleAndProfile.contains('DTS:X')) {
        badges.add('DTS');
      } else if ((audio.channels ?? 0) >= 8) {
        badges.add('7.1');
      } else if ((audio.channels ?? 0) >= 6) {
        badges.add('5.1');
      }
    }

    return badges;
  }

  static String _formatRuntime(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60);
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  factory JellyfinItem.fromJson(Map<String, dynamic> json) {
    final userData = json['UserData'] as Map<String, dynamic>? ?? const {};
    final imageTags = json['ImageTags'] as Map<String, dynamic>? ?? const {};
    final backdropTags = json['BackdropImageTags'] as List<dynamic>? ?? const [];
    final rawSources = json['MediaSources'] as List<dynamic>? ?? const [];
    final rawProviders = json['ProviderIds'] as Map<String, dynamic>? ?? const {};
    final rawPeople = json['People'] as List<dynamic>? ?? const [];

    return JellyfinItem(
      id: json['Id'] as String? ?? '',
      name: json['Name'] as String? ?? 'Untitled',
      type: json['Type'] as String? ?? 'Movie',
      overview: json['Overview'] as String?,
      productionYear: (json['ProductionYear'] as num?)?.toInt(),
      officialRating: json['OfficialRating'] as String?,
      communityRating: (json['CommunityRating'] as num?)?.toDouble(),
      criticRating: (json['CriticRating'] as num?)?.toDouble(),
      runTimeTicks: (json['RunTimeTicks'] as num?)?.toInt(),
      playbackPositionTicks:
          (userData['PlaybackPositionTicks'] as num?)?.toInt() ?? 0,
      playedPercentage: (userData['PlayedPercentage'] as num?)?.toDouble(),
      isPlayed: userData['Played'] as bool? ?? false,
      isFavorite: userData['IsFavorite'] as bool? ?? false,
      seriesId: json['SeriesId'] as String?,
      seriesName: json['SeriesName'] as String?,
      seasonId: json['SeasonId'] as String?,
      seasonName: json['SeasonName'] as String?,
      parentIndexNumber: (json['ParentIndexNumber'] as num?)?.toInt(),
      indexNumber: (json['IndexNumber'] as num?)?.toInt(),
      genres: (json['Genres'] as List<dynamic>? ?? const [])
          .whereType<String>()
          .toList(),
      primaryImageTag: imageTags['Primary'] as String?,
      backdropImageTag:
          backdropTags.isNotEmpty ? backdropTags.first as String? : null,
      logoImageTag: imageTags['Logo'] as String?,
      parentBackdropItemId: json['ParentBackdropItemId'] as String?,
      mediaSources: rawSources
          .whereType<Map<String, dynamic>>()
          .map(JellyfinMediaSource.fromJson)
          .toList(),
      providerIds: rawProviders.map((k, v) => MapEntry(k, '$v')),
      people: rawPeople
          .whereType<Map<String, dynamic>>()
          .map(JellyfinPerson.fromJson)
          .where((p) => p.name.isNotEmpty)
          .toList(),
      locationType: json['LocationType'] as String?,
    );
  }
}

class JellyfinPlaybackInfo {
  const JellyfinPlaybackInfo({
    required this.playSessionId,
    required this.mediaSources,
  });

  final String playSessionId;
  final List<JellyfinMediaSource> mediaSources;

  factory JellyfinPlaybackInfo.fromJson(Map<String, dynamic> json) {
    final rawSources = json['MediaSources'] as List<dynamic>? ?? const [];
    return JellyfinPlaybackInfo(
      playSessionId: json['PlaySessionId'] as String? ?? '',
      mediaSources: rawSources
          .whereType<Map<String, dynamic>>()
          .map(JellyfinMediaSource.fromJson)
          .toList(),
    );
  }
}

/// Represents a skippable media segment (Intro, Outro/Credits, Recap)
/// from Jellyfin 10.10+ MediaSegments API or the Intro Skipper plugin.
class MediaSegment {
  const MediaSegment({
    required this.type,
    required this.start,
    required this.end,
  });

  final String type; // Intro, Outro, Recap, Commercial
  final Duration start;
  final Duration end;

  String get buttonLabel {
    switch (type.toLowerCase()) {
      case 'intro':
        return 'Skip Intro';
      case 'outro':
      case 'credits':
        return 'Skip Credits';
      case 'recap':
        return 'Skip Recap';
      default:
        return 'Skip $type';
    }
  }

  bool contains(Duration position) => position >= start && position < end;
}

class QuickConnectState {
  const QuickConnectState({
    required this.secret,
    required this.code,
    required this.authenticated,
  });

  final String secret;
  final String code;
  final bool authenticated;

  factory QuickConnectState.fromJson(Map<String, dynamic> json) {
    return QuickConnectState(
      secret: json['Secret'] as String? ?? '',
      code: json['Code'] as String? ?? '',
      authenticated: json['Authenticated'] as bool? ?? false,
    );
  }
}
