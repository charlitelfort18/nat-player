import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/download_service.dart';
import '../../core/services/jellyfin_api.dart';
import '../../core/services/jellyfin_realtime.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({
    super.key,
    required this.item,
    this.offlineDownload,
    this.preferredAudioLang,
    this.preferredSubtitleLang,
  });

  final JellyfinItem item;
  final OfflineDownloadItem? offlineDownload;
  final String? preferredAudioLang;
  final String? preferredSubtitleLang;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen>
    with WidgetsBindingObserver {
  late final Player _player;
  late final VideoController _videoController;
  JellyfinApi? _api;
  JellyfinRealtimeService? _realtime;

  final FocusNode _rootFocus = FocusNode(debugLabel: 'PlayerRoot');
  final FocusNode _playPauseFocus = FocusNode(debugLabel: 'PlayerPlayPause');
  final FocusNode _audioFocus = FocusNode(debugLabel: 'PlayerAudio');

  String _playSessionId = '';
  String _mediaSourceId = '';
  List<MediaSegment> _segments = const [];
  MediaSegment? _activeSegment;
  JellyfinItem? _nextEpisode;

  bool _loading = true;
  String? _error;
  bool _showControls = true;
  bool _didInitialSeek = false;
  bool _didApplyPreferredTracks = false;
  bool _didTryHlsFallback = false;
  bool _isDisposed = false;
  bool _reportedStop = false;
  bool _fillScreen = false;
  bool _useSoftwareDecoder = false;
  double _playbackRate = 1.0;
  double _brightnessOverlay = 0.0; // 0.0 = full bright, 0.7 = dimmed
  double _volume = 100.0;
  String? _gestureToast;

  Timer? _hideControlsTimer;
  Timer? _gestureToastTimer;
  Timer? _progressReportTimer;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;

  bool get _isOffline => widget.offlineDownload != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = ref.read(jellyfinApiProvider);
    _realtime = ref.read(jellyfinRealtimeProvider);
    _realtime?.setPlayingVideo(true);
    _player = Player(
      configuration: PlayerConfiguration(
        // 24 MB on Android/Fire TV prevents Fire OS OOM kills during 4K/seek;
        // 64 MB on iOS/iPad where RAM is more plentiful.
        bufferSize: Platform.isAndroid ? 24 * 1024 * 1024 : 64 * 1024 * 1024,
      ),
    );
    _videoController = VideoController(
      _player,
      configuration: VideoControllerConfiguration(
        enableHardwareAcceleration: true,
        androidAttachSurfaceAfterVideoParameters: false,
      ),
    );

    // Fix Fire TV / Android MediaCodec zero-copy stride corruption (green lines),
    // cap back-buffer memory to stop crashes, and ensure crisp HDR tone-mapping.
    if (Platform.isAndroid && _player.platform is NativePlayer) {
      final native = _player.platform as NativePlayer;
      unawaited(native.setProperty('hwdec', 'mediacodec-copy'));
      unawaited(native.setProperty('gpu-dumb-mode', 'no'));
      unawaited(native.setProperty('scale', 'bilinear'));
      unawaited(native.setProperty('hdr-compute-peak', 'no'));
      unawaited(native.setProperty('tone-mapping', 'hable'));
      unawaited(native.setProperty('cache', 'yes'));
      unawaited(native.setProperty('demuxer-max-bytes', '24MiB'));
      unawaited(native.setProperty('demuxer-max-back-bytes', '8MiB'));
    }

    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);

    _initPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      if (!_isDisposed && _player.state.playing) {
        _player.pause();
      }
    }
  }

  Future<void> _initPlayback() async {
    final config = ref.read(sessionProvider).asData?.value;
    final prefAudio =
        widget.preferredAudioLang ?? config?.preferredAudioLang ?? '';
    final prefSub =
        widget.preferredSubtitleLang ?? config?.preferredSubtitleLang ?? 'eng';

    // Listen for track list so we auto-apply preferred audio & subtitle languages
    _tracksSub = _player.stream.tracks.listen((tracks) {
      if (_isDisposed || _didApplyPreferredTracks) return;
      if (tracks.audio.length <= 2 && tracks.subtitle.length <= 2) return;
      _didApplyPreferredTracks = true;

      if (prefAudio.isNotEmpty) {
        final match = tracks.audio.where((t) {
          final hay = '${t.language ?? ''} ${t.title ?? ''}'.toLowerCase();
          return hay.contains(prefAudio.toLowerCase());
        });
        if (match.isNotEmpty) {
          _player.setAudioTrack(match.first);
        }
      }

      if (prefSub == 'off') {
        _player.setSubtitleTrack(SubtitleTrack.no());
      } else if (prefSub.isNotEmpty) {
        final match = tracks.subtitle.where((t) {
          final hay = '${t.language ?? ''} ${t.title ?? ''}'.toLowerCase();
          return hay.contains(prefSub.toLowerCase());
        });
        if (match.isNotEmpty) {
          _player.setSubtitleTrack(match.first);
        }
      }
    });

    // Offline local file playback (flights / travel)
    if (_isOffline) {
      try {
        final dl = widget.offlineDownload!;
        await _player.open(Media(dl.localVideoPath), play: true);
        if (_isDisposed || !mounted) {
          await _player.stop();
          return;
        }
        for (final subPath in dl.localSubtitlePaths) {
          await _player.setSubtitleTrack(SubtitleTrack.uri(subPath));
        }
        _playingSub = _player.stream.playing.listen((_) {
          if (mounted && !_isDisposed) setState(() {});
        });
        if (mounted) {
          setState(() => _loading = false);
          _scheduleHideControls();
        }
      } catch (e) {
        if (mounted && !_isDisposed) {
          setState(() {
            _loading = false;
            _error = 'Could not play downloaded file: $e';
          });
        }
      }
      return;
    }

    final api = _api;
    if (api == null || config == null) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Not connected to your media server.';
        });
      }
      return;
    }

    try {
      final results = await Future.wait([
        api.getPlaybackInfo(widget.item.id),
        api.getMediaSegments(widget.item.id),
        api.getNextEpisode(widget.item),
      ]);
      if (_isDisposed || !mounted) return;

      final playbackInfo = results[0] as JellyfinPlaybackInfo;
      final segments = results[1] as List<MediaSegment>;
      _nextEpisode = results[2] as JellyfinItem?;

      if (playbackInfo.mediaSources.isEmpty) {
        throw Exception('No playable stream available.');
      }

      final source = playbackInfo.mediaSources.first;
      _playSessionId = playbackInfo.playSessionId;
      _mediaSourceId = source.id;
      _segments = segments;

      final streamUrl = api.buildStreamUrl(
        itemId: widget.item.id,
        source: source,
        preferDirectPlay: config.preferDirectPlay,
      );

      // Apply Android/Fire TV decoder properties AFTER VideoController finishes
      // initializing so media_kit_video doesn't overwrite hwdec back to mediacodec.
      // Auto-select Software decoding for 10-bit HEVC / Dolby Vision encodes on
      // Firestick to permanently eliminate green horizontal stride lines.
      if (Platform.isAndroid && _player.platform is NativePlayer) {
        await _videoController.platform.future;
        final native = _player.platform as NativePlayer;
        final vStream =
            source.videoStreams.isNotEmpty ? source.videoStreams.first : null;
        final profile = (vStream?.profile ?? '').toLowerCase();
        final range =
            '${vStream?.videoRangeType ?? ''} ${vStream?.videoRange ?? ''}'
                .toLowerCase();
        final is10BitOrDv = profile.contains('10') ||
            range.contains('dovi') ||
            range.contains('dolby') ||
            range.contains('hdr');
        if (is10BitOrDv) {
          _useSoftwareDecoder = true;
          await native.setProperty('hwdec', 'no');
        } else {
          await native.setProperty('hwdec', 'mediacodec-copy');
        }
      }

      final startPos = widget.item.resumePosition.inSeconds > 5
          ? widget.item.resumePosition
          : null;

      // Silent HLS transcode fallback if Direct Play encounters a stream error
      _errorSub = _player.stream.error.listen((errMsg) async {
        if (_isDisposed || _didTryHlsFallback || errMsg.trim().isEmpty) return;
        _didTryHlsFallback = true;
        final hlsUrl = api.buildHlsFallbackUrl(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
        );
        await _player.open(Media(hlsUrl, start: startPos), play: true);
      });

      await _player.open(Media(streamUrl, start: startPos), play: true);
      if (_isDisposed || !mounted) {
        await _player.stop();
        return;
      }

      // Load matching external Jellyfin subtitle track if present
      if (prefSub.isNotEmpty && prefSub != 'off') {
        final extSubs = source.subtitleStreams.where((s) => s.isExternal);
        for (final sub in extSubs) {
          final hay = '${sub.language ?? ''} ${sub.title ?? ''}'.toLowerCase();
          if (hay.contains(prefSub.toLowerCase())) {
            final subUrl = api.externalSubtitleUrl(
              itemId: widget.item.id,
              mediaSourceId: source.id,
              streamIndex: sub.index,
              format: 'vtt',
            );
            await _player.setSubtitleTrack(
              SubtitleTrack.uri(subUrl, title: sub.label, language: sub.language),
            );
            break;
          }
        }
      }

      _posSub = _player.stream.position.listen((pos) {
        if (_isDisposed) return;
        // If libmpv honored Media(start:), pos is already near startPos;
        // otherwise perform a single fallback seek once duration is known.
        if (!_didInitialSeek &&
            startPos != null &&
            _player.state.duration > Duration.zero) {
          _didInitialSeek = true;
          if ((pos - startPos).abs().inSeconds > 8) {
            _player.seek(startPos);
          }
        }

        MediaSegment? matched;
        for (final seg in _segments) {
          if (seg.contains(pos)) {
            matched = seg;
            break;
          }
        }
        if (matched != _activeSegment && mounted) {
          setState(() => _activeSegment = matched);
        }
      });

      _playingSub = _player.stream.playing.listen((isPlaying) {
        if (_isDisposed || !mounted) return;
        setState(() {});
        api.reportPlaybackProgress(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
          position: _player.state.position,
          isPaused: !isPlaying,
        );
      });

      _completedSub = _player.stream.completed.listen((done) {
        if (done && _nextEpisode != null && mounted && !_isDisposed) {
          _playNextEpisode();
        }
      });

      await api.reportPlaybackStart(
        itemId: widget.item.id,
        mediaSourceId: _mediaSourceId,
        playSessionId: _playSessionId,
        position: widget.item.resumePosition,
      );
      if (_isDisposed || !mounted) return;

      _progressReportTimer = Timer.periodic(const Duration(seconds: 10), (_) {
        if (_isDisposed) return;
        api.reportPlaybackProgress(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
          position: _player.state.position,
          isPaused: !_player.state.playing,
        );
      });

      if (mounted) {
        setState(() => _loading = false);
        _scheduleHideControls();
      }
    } catch (e) {
      if (mounted && !_isDisposed) {
        setState(() {
          _loading = false;
          _error = 'Could not start playback. Please try again.\n$e';
        });
      }
    }
  }

  void _showToast(String msg) {
    _gestureToastTimer?.cancel();
    setState(() => _gestureToast = msg);
    _gestureToastTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _gestureToast = null);
    });
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && _player.state.playing) {
        setState(() => _showControls = false);
        _rootFocus.requestFocus();
      }
    });
  }

  void _revealControls() {
    if (!_showControls) setState(() => _showControls = true);
    _scheduleHideControls();
  }

  void _seekRelative(int deltaSeconds) {
    final current = _player.state.position;
    final total = _player.state.duration;
    var target = current + Duration(seconds: deltaSeconds);
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    _player.seek(target);
    _showToast(deltaSeconds > 0 ? '+${deltaSeconds}s' : '${deltaSeconds}s');
    _revealControls();
  }

  Future<void> _playNextEpisode() async {
    final next = _nextEpisode;
    if (next == null || !mounted) return;
    await _stopPlaybackAndReport();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => PlayerScreen(
          item: next,
          preferredAudioLang: widget.preferredAudioLang,
          preferredSubtitleLang: widget.preferredSubtitleLang,
        ),
      ),
    );
  }

  Future<void> _showEpisodesDrawer() async {
    final api = _api;
    if (api == null || widget.item.seriesId == null || widget.item.seasonId == null) {
      return;
    }
    _hideControlsTimer?.cancel();
    final episodes = await api.getEpisodes(
      seriesId: widget.item.seriesId!,
      seasonId: widget.item.seasonId!,
    );
    if (!mounted) return;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NatColors.surface,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
              child: Text(
                'Episodes',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            ...episodes.map(
              (ep) => ListTile(
                selected: ep.id == widget.item.id,
                leading: Icon(
                  ep.id == widget.item.id
                      ? Icons.play_arrow_rounded
                      : Icons.tv_rounded,
                  color: ep.id == widget.item.id ? NatColors.netflixRed : null,
                ),
                title: Text('${ep.episodeCode ?? ''} · ${ep.name}'),
                onTap: () async {
                  Navigator.pop(ctx);
                  if (ep.id == widget.item.id) return;
                  await _stopPlaybackAndReport();
                  if (!mounted) return;
                  Navigator.of(context).pushReplacement(
                    MaterialPageRoute<void>(
                      builder: (_) => PlayerScreen(
                        item: ep,
                        preferredAudioLang: widget.preferredAudioLang,
                        preferredSubtitleLang: widget.preferredSubtitleLang,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
    _scheduleHideControls();
  }

  Future<void> _toggleDecoderMode() async {
    if (_player.platform is! NativePlayer) return;
    final nextSw = !_useSoftwareDecoder;
    final native = _player.platform as NativePlayer;
    await native.setProperty('hwdec', nextSw ? 'no' : 'mediacodec-copy');
    if (mounted) {
      setState(() => _useSoftwareDecoder = nextSw);
      _showToast(nextSw ? 'Decoder: Software (Safe)' : 'Decoder: Hardware');
      _scheduleHideControls();
    }
  }

  void _revealControlsAndFocus(FocusNode target) {
    setState(() => _showControls = true);
    _scheduleHideControls();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) target.requestFocus();
    });
  }

  KeyEventResult _handleRemoteKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    // Dedicated hardware media keys ALWAYS work even when HUD is visible.
    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _player.playOrPause();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaRewind) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      _seekRelative(30);
      return KeyEventResult.handled;
    }

    // When HUD is visible, let D-pad Up/Down/Left/Right/Select navigate
    // freely across top bar buttons (Audio, Subtitles, Episodes, Speed, etc.)
    // and center Play/Pause/Seek controls!
    if (_showControls) {
      _scheduleHideControls();
      return KeyEventResult.ignored;
    }

    // When HUD is hidden (fullscreen playback):
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space) {
      _player.playOrPause();
      _revealControlsAndFocus(_playPauseFocus);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      _seekRelative(30);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      // Up reveals the HUD and jumps straight to the top bar (Audio/Subtitles)
      _revealControlsAndFocus(_audioFocus);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      _revealControlsAndFocus(_playPauseFocus);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  static const _langNames = <String, String>{
    'en': 'English',
    'eng': 'English',
    'fr': 'French',
    'fre': 'French',
    'fra': 'French',
    'es': 'Spanish',
    'spa': 'Spanish',
    'ko': 'Korean',
    'kor': 'Korean',
    'ja': 'Japanese',
    'jpn': 'Japanese',
    'de': 'German',
    'ger': 'German',
    'deu': 'German',
    'it': 'Italian',
    'ita': 'Italian',
    'pt': 'Portuguese',
    'por': 'Portuguese',
    'zh': 'Chinese',
    'chi': 'Chinese',
    'zho': 'Chinese',
    'ar': 'Arabic',
    'ara': 'Arabic',
    'ru': 'Russian',
    'rus': 'Russian',
    'hi': 'Hindi',
    'hin': 'Hindi',
    'nl': 'Dutch',
    'dut': 'Dutch',
    'nld': 'Dutch',
    'pl': 'Polish',
    'pol': 'Polish',
    'tr': 'Turkish',
    'tur': 'Turkish',
    'sv': 'Swedish',
    'swe': 'Swedish',
    'und': 'Original',
  };

  String _formatTrackLabel({
    required String? language,
    required String? title,
    required int fallbackIndex,
    required bool isSubtitle,
  }) {
    final langKey = (language ?? '').trim().toLowerCase().split('-').first;
    final langName = _langNames[langKey] ??
        (langKey.isNotEmpty ? langKey.toUpperCase() : '');

    // Strip spammy release-group URLs like "www.hackstore.ac" from track titles
    var cleanTitle = (title ?? '')
        .replaceAll(RegExp(r'https?://\S+|www\.\S+|\S+\.(ac|com|net|org|tv|cc)\b', caseSensitive: false), '')
        .replaceAll(RegExp(r'[\[\]\(\)\-_]+'), ' ')
        .trim();

    final lowerTitle = cleanTitle.toLowerCase();
    final tags = <String>[];
    if (lowerTitle.contains('forced') || lowerTitle.contains('forzado')) {
      tags.add('Forced');
      cleanTitle = cleanTitle
          .replaceAll(RegExp(r'\b(forced|forzados?)\b', caseSensitive: false), '')
          .trim();
    }
    if (lowerTitle.contains('sdh') || lowerTitle.contains('cc')) {
      tags.add('SDH');
    }

    if (langName.isNotEmpty) {
      final parts = <String>[
        langName,
        ...tags,
        if (cleanTitle.isNotEmpty &&
            cleanTitle.toLowerCase() != langName.toLowerCase() &&
            cleanTitle.length <= 24)
          cleanTitle,
      ];
      return parts.join(' · ');
    }
    if (cleanTitle.isNotEmpty) {
      return tags.isEmpty ? cleanTitle : '$cleanTitle · ${tags.join(' · ')}';
    }
    return isSubtitle
        ? 'Subtitle ${fallbackIndex + 1}'
        : 'Audio ${fallbackIndex + 1}';
  }

  Future<void> _showTrackPicker({required bool isSubtitle}) async {
    _hideControlsTimer?.cancel();
    final rawTracks = isSubtitle
        ? _player.state.tracks.subtitle
        : _player.state.tracks.audio;

    // Filter out libmpv internal dummy tracks ('auto' and 'no')
    final tracks = rawTracks.where((t) {
      final id = isSubtitle ? (t as SubtitleTrack).id : (t as AudioTrack).id;
      return id != 'auto' && id != 'no';
    }).toList();

    final activeId = isSubtitle
        ? _player.state.track.subtitle.id
        : _player.state.track.audio.id;

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: NatColors.surface,
      builder: (ctx) {
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  isSubtitle ? 'Subtitles' : 'Audio Tracks',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              if (isSubtitle)
                ListTile(
                  autofocus: activeId == 'no' || tracks.isEmpty,
                  leading: const Icon(Icons.subtitles_off_outlined),
                  title: const Text('Off'),
                  trailing: activeId == 'no'
                      ? const Icon(Icons.check_rounded, color: NatColors.netflixRed)
                      : null,
                  onTap: () {
                    _player.setSubtitleTrack(SubtitleTrack.no());
                    Navigator.pop(ctx);
                  },
                ),
              ...tracks.asMap().entries.map((entry) {
                final idx = entry.key;
                final track = entry.value;
                final id = isSubtitle
                    ? (track as SubtitleTrack).id
                    : (track as AudioTrack).id;
                final lang = isSubtitle
                    ? (track as SubtitleTrack).language
                    : (track as AudioTrack).language;
                final rawTitle = isSubtitle
                    ? (track as SubtitleTrack).title
                    : (track as AudioTrack).title;
                final label = _formatTrackLabel(
                  language: lang,
                  title: rawTitle,
                  fallbackIndex: idx,
                  isSubtitle: isSubtitle,
                );
                final isSelected = id == activeId;
                return ListTile(
                  autofocus: isSelected || (!isSubtitle && idx == 0),
                  leading: Icon(
                    isSubtitle
                        ? Icons.subtitles_outlined
                        : Icons.audiotrack_rounded,
                    color: isSelected ? NatColors.netflixRed : null,
                  ),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                  trailing: isSelected
                      ? const Icon(
                          Icons.check_rounded,
                          color: NatColors.netflixRed,
                        )
                      : null,
                  onTap: () {
                    if (isSubtitle) {
                      _player.setSubtitleTrack(track as SubtitleTrack);
                    } else {
                      _player.setAudioTrack(track as AudioTrack);
                    }
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
    _scheduleHideControls();
  }

  Future<void> _cyclePlaybackSpeed() async {
    const speeds = [1.0, 1.25, 1.5, 2.0, 0.75];
    final nextIdx = (speeds.indexOf(_playbackRate) + 1) % speeds.length;
    final next = speeds[nextIdx];
    await _player.setRate(next);
    setState(() => _playbackRate = next);
    _showToast('${next}x');
  }

  Future<void> _stopPlaybackAndReport() async {
    if (_reportedStop) return;
    _reportedStop = true;
    final position = _player.state.position;
    try {
      await _player.pause();
      await _player.stop();
    } catch (_) {}
    if (!_isOffline && _api != null && _mediaSourceId.isNotEmpty) {
      unawaited(
        _api!.reportPlaybackStopped(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
          position: position,
        ),
      );
    }
  }

  Future<void> _exitPlayer() async {
    await _stopPlaybackAndReport();
    if (mounted) {
      ref.invalidate(homeFeedProvider);
      Navigator.of(context).pop();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _hideControlsTimer?.cancel();
    _gestureToastTimer?.cancel();
    _progressReportTimer?.cancel();
    _posSub?.cancel();
    _playingSub?.cancel();
    _tracksSub?.cancel();
    _errorSub?.cancel();
    _completedSub?.cancel();
    _rootFocus.dispose();
    _playPauseFocus.dispose();
    _audioFocus.dispose();

    final position = _player.state.position;
    if (!_reportedStop &&
        !_isOffline &&
        _api != null &&
        _mediaSourceId.isNotEmpty) {
      _reportedStop = true;
      unawaited(
        _api!.reportPlaybackStopped(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
          position: position,
        ),
      );
    }

    unawaited(_player.stop().whenComplete(_player.dispose));
    _realtime?.setPlayingVideo(false);
    WakelockPlus.disable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final mins = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mins:$secs' : '$mins:$secs';
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final remaining = _player.state.duration - _player.state.position;
    final showNextUpBanner = _nextEpisode != null &&
        _player.state.duration.inSeconds > 60 &&
        remaining.inSeconds <= 25 &&
        remaining.inSeconds >= 0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _exitPlayer();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Focus(
          focusNode: _rootFocus,
          autofocus: true,
          onKeyEvent: _handleRemoteKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() {
              _showControls = !_showControls;
              if (_showControls) _scheduleHideControls();
            }),
            onDoubleTapDown: (details) {
              if (details.localPosition.dx < size.width / 2) {
                _seekRelative(-10);
              } else {
                _seekRelative(10);
              }
            },
            onVerticalDragUpdate: (details) {
              final delta = -details.delta.dy * 0.4;
              if (details.localPosition.dx < size.width / 2) {
                // Left side: brightness dimmer overlay
                setState(() {
                  _brightnessOverlay =
                      (_brightnessOverlay - delta * 0.01).clamp(0.0, 0.72);
                });
                final pct = ((1.0 - _brightnessOverlay / 0.72) * 100).round();
                _showToast('Brightness $pct%');
              } else {
                // Right side: player volume
                _volume = (_volume + delta).clamp(0.0, 100.0);
                _player.setVolume(_volume);
                _showToast('Volume ${_volume.round()}%');
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                Video(
                  controller: _videoController,
                  controls: NoVideoControls,
                  fit: _fillScreen ? BoxFit.cover : BoxFit.contain,
                ),

                // Brightness dimmer overlay for left-side swipe gesture
                if (_brightnessOverlay > 0.01)
                  IgnorePointer(
                    child: Container(
                      color: Colors.black.withValues(alpha: _brightnessOverlay),
                    ),
                  ),

                if (_loading)
                  const Center(child: CircularProgressIndicator()),

                if (_error != null)
                  Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: NatColors.danger,
                            size: 48,
                          ),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: _exitPlayer,
                            child: const Text('Back'),
                          ),
                        ],
                      ),
                    ),
                  ),

                // Center gesture feedback toast (+10s, Volume, Brightness, Speed)
                if (_gestureToast != null)
                  Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.75),
                        borderRadius: BorderRadius.circular(24),
                      ),
                      child: Text(
                        _gestureToast!,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                        ),
                      ),
                    ),
                  ),

                // Intro Skipper / Skip Credits button
                if (_activeSegment != null)
                  Positioned(
                    right: 28,
                    bottom: _showControls ? 116 : 36,
                    child: FilledButton.icon(
                      onPressed: () {
                        _player.seek(_activeSegment!.end);
                        setState(() => _activeSegment = null);
                      },
                      icon: const Icon(Icons.skip_next_rounded),
                      label: Text(_activeSegment!.buttonLabel),
                    ),
                  ),

                // Netflix-style Next Episode prompt
                if (showNextUpBanner && _activeSegment == null)
                  Positioned(
                    right: 28,
                    bottom: _showControls ? 116 : 36,
                    child: FilledButton.icon(
                      onPressed: _playNextEpisode,
                      icon: const Icon(Icons.play_arrow_rounded),
                      label: Text(
                        'Next: ${_nextEpisode!.episodeCode ?? _nextEpisode!.name}',
                      ),
                    ),
                  ),

                // Playback controls HUD
                if (_showControls && !_loading && _error == null)
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Color(0xAA000000),
                          Colors.transparent,
                          Colors.transparent,
                          Color(0xCC000000),
                        ],
                        stops: [0.0, 0.25, 0.72, 1.0],
                      ),
                    ),
                    child: SafeArea(
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_back_rounded),
                                  onPressed: _exitPlayer,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        widget.item.isEpisode
                                            ? (widget.item.seriesName ??
                                                widget.item.name)
                                            : widget.item.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (widget.item.isEpisode)
                                        Text(
                                          '${widget.item.episodeCode ?? ''} · ${widget.item.name}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: NatColors.textSecondary,
                                            fontSize: 12,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (widget.item.isEpisode && !_isOffline)
                                  IconButton(
                                    tooltip: 'Episodes',
                                    icon: const Icon(Icons.playlist_play_rounded),
                                    onPressed: _showEpisodesDrawer,
                                  ),
                                TextButton(
                                  onPressed: _cyclePlaybackSpeed,
                                  child: Text(
                                    '${_playbackRate}x',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: _fillScreen ? 'Fit Screen' : 'Fill Screen',
                                  icon: Icon(
                                    _fillScreen
                                        ? Icons.fit_screen_rounded
                                        : Icons.aspect_ratio_rounded,
                                  ),
                                  onPressed: () {
                                    setState(() => _fillScreen = !_fillScreen);
                                    _showToast(
                                      _fillScreen ? 'Fill Screen' : 'Original Fit',
                                    );
                                  },
                                ),
                                if (Platform.isAndroid)
                                  TextButton(
                                    onPressed: _toggleDecoderMode,
                                    child: Text(
                                      _useSoftwareDecoder ? 'SW' : 'HW',
                                      style: TextStyle(
                                        color: _useSoftwareDecoder
                                            ? NatColors.warning
                                            : Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                IconButton(
                                  focusNode: _audioFocus,
                                  tooltip: 'Audio Tracks',
                                  icon: const Icon(Icons.audiotrack_rounded),
                                  onPressed: () =>
                                      _showTrackPicker(isSubtitle: false),
                                ),
                                IconButton(
                                  tooltip: 'Subtitles',
                                  icon: const Icon(Icons.subtitles_outlined),
                                  onPressed: () =>
                                      _showTrackPicker(isSubtitle: true),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.replay_10_rounded),
                                onPressed: () => _seekRelative(-10),
                              ),
                              const SizedBox(width: 28),
                              IconButton(
                                focusNode: _playPauseFocus,
                                autofocus: true,
                                iconSize: 58,
                                icon: Icon(
                                  _player.state.playing
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_fill_rounded,
                                ),
                                onPressed: () {
                                  _player.playOrPause();
                                  _revealControls();
                                },
                              ),
                              const SizedBox(width: 28),
                              IconButton(
                                iconSize: 38,
                                icon: const Icon(Icons.forward_30_rounded),
                                onPressed: () => _seekRelative(30),
                              ),
                            ],
                          ),
                          const Spacer(),
                          StreamBuilder<Duration>(
                            stream: _player.stream.position,
                            builder: (context, snapshot) {
                              final pos =
                                  snapshot.data ?? _player.state.position;
                              final dur = _player.state.duration;
                              final maxMs = dur.inMilliseconds > 0
                                  ? dur.inMilliseconds.toDouble()
                                  : 1.0;
                              final valMs = pos.inMilliseconds
                                  .clamp(0, dur.inMilliseconds)
                                  .toDouble();

                              return Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(20, 0, 20, 14),
                                child: Row(
                                  children: [
                                    Text(
                                      _formatDuration(pos),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    Expanded(
                                      child: Slider(
                                        value: valMs,
                                        max: maxMs,
                                        activeColor: NatColors.netflixRed,
                                        inactiveColor: Colors.white24,
                                        onChanged: (v) {
                                          _player.seek(
                                            Duration(milliseconds: v.round()),
                                          );
                                          _revealControls();
                                        },
                                      ),
                                    ),
                                    Text(
                                      _formatDuration(dur),
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
