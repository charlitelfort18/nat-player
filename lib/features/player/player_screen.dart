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
import '../../core/providers/session_provider.dart';
import '../../core/services/app_logger.dart';
import '../../core/services/download_service.dart';
import '../../core/services/jellyfin_api.dart';
import '../../core/services/jellyfin_realtime.dart';
import 'android_exo_player.dart';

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
  // On Android / Fire TV: native Media3 ExoPlayer rendering zero-copy directly
  // onto a hardware SurfaceView (1:1 with official Jellyfin Android TV).
  // On iOS / iPad / Desktop: media_kit (libmpv) with full Direct Play.
  final bool _useNativeExo = Platform.isAndroid;

  AndroidExoPlayerController? _exoController;
  Player? _player;
  VideoController? _videoController;

  JellyfinApi? _api;
  JellyfinRealtimeService? _realtime;

  final FocusNode _rootFocus = FocusNode(debugLabel: 'PlayerRoot');
  final FocusNode _playPauseFocus = FocusNode(debugLabel: 'PlayerPlayPause');
  final FocusNode _audioFocus = FocusNode(debugLabel: 'PlayerAudio');

  String _playSessionId = '';
  String _mediaSourceId = '';
  bool _isTranscoding = false;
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
  bool _lastReportedPlaying = false;
  double _playbackRate = 1.0;
  double _brightnessOverlay = 0.0; // 0.0 = full bright, 0.7 = dimmed
  double _volume = 100.0;
  String? _gestureToast;

  Timer? _hideControlsTimer;
  Timer? _gestureToastTimer;
  Timer? _progressReportTimer;
  StreamSubscription<ExoPlayerState>? _exoSub;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _playingSub;
  StreamSubscription<Tracks>? _tracksSub;
  StreamSubscription<String>? _errorSub;
  StreamSubscription<bool>? _completedSub;

  bool get _isOffline => widget.offlineDownload != null;

  bool get _isPlaying => _useNativeExo
      ? (_exoController?.state.isPlaying ?? false)
      : (_player?.state.playing ?? false);

  Duration get _position => _useNativeExo
      ? (_exoController?.state.position ?? Duration.zero)
      : (_player?.state.position ?? Duration.zero);

  Duration get _duration => _useNativeExo
      ? (_exoController?.state.duration ?? Duration.zero)
      : (_player?.state.duration ?? Duration.zero);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _api = ref.read(jellyfinApiProvider);
    _realtime = ref.read(jellyfinRealtimeProvider);
    _realtime?.setPlayingVideo(true);

    if (_useNativeExo) {
      _exoController = AndroidExoPlayerController();
    } else {
      _player = Player(
        configuration: const PlayerConfiguration(
          bufferSize: 64 * 1024 * 1024,
        ),
      );
      _videoController = VideoController(
        _player!,
        configuration: const VideoControllerConfiguration(
          enableHardwareAcceleration: true,
        ),
      );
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
      if (!_isDisposed && _isPlaying) {
        _pausePlayback();
      }
    }
  }

  void _playOrPause() {
    if (_useNativeExo) {
      unawaited(_exoController?.togglePlayPause());
    } else {
      _player?.playOrPause();
    }
  }

  void _pausePlayback() {
    if (_useNativeExo) {
      unawaited(_exoController?.pause());
    } else {
      _player?.pause();
    }
  }

  void _seekTo(Duration target) {
    if (_useNativeExo) {
      unawaited(_exoController?.seekTo(target));
    } else {
      _player?.seek(target);
    }
  }

  void _applyPreferredExoTracks(
    ExoPlayerState state,
    String prefAudio,
    String prefSub,
  ) {
    if (_didApplyPreferredTracks) return;
    if (state.audioTracks.isEmpty && state.subtitleTracks.isEmpty) return;
    _didApplyPreferredTracks = true;

    if (prefAudio.isNotEmpty && state.audioTracks.isNotEmpty) {
      final match = state.audioTracks.where((t) {
        final hay = '${t.language} ${t.label}'.toLowerCase();
        return hay.contains(prefAudio.toLowerCase());
      });
      if (match.isNotEmpty) {
        unawaited(
          _exoController?.selectAudioTrack(
            match.first.groupIndex,
            match.first.trackIndex,
          ),
        );
      }
    }

    if (prefSub == 'off') {
      unawaited(_exoController?.disableSubtitles());
    } else if (prefSub.isNotEmpty && state.subtitleTracks.isNotEmpty) {
      final match = state.subtitleTracks.where((t) {
        final hay = '${t.language} ${t.label}'.toLowerCase();
        return hay.contains(prefSub.toLowerCase());
      });
      if (match.isNotEmpty) {
        unawaited(
          _exoController?.selectSubtitleTrack(
            match.first.groupIndex,
            match.first.trackIndex,
          ),
        );
      }
    }
  }

  void _updateSegmentForPosition(Duration pos) {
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
  }

  Future<void> _initPlayback() async {
    final config = ref.read(sessionProvider).asData?.value;
    final prefAudio =
        widget.preferredAudioLang ?? config?.preferredAudioLang ?? '';
    final prefSub =
        widget.preferredSubtitleLang ?? config?.preferredSubtitleLang ?? 'eng';

    // Offline local file playback (flights / travel)
    if (_isOffline) {
      try {
        final dl = widget.offlineDownload!;
        if (_useNativeExo) {
          final extSubs = dl.localSubtitlePaths
              .map(
                (p) => <String, String>{
                  'url': Uri.file(p).toString(),
                  'language': prefSub.isNotEmpty ? prefSub : 'eng',
                  'label': 'Subtitles',
                  'mimeType': p.endsWith('.srt')
                      ? 'application/x-subrip'
                      : 'text/vtt',
                },
              )
              .toList();
          _exoSub = _exoController!.stateStream.listen((st) {
            if (_isDisposed || !mounted) return;
            _applyPreferredExoTracks(st, prefAudio, prefSub);
            if (mounted) setState(() {});
          });
          await _exoController!.open(
            url: Uri.file(dl.localVideoPath).toString(),
            externalSubtitles: extSubs,
          );
        } else {
          await _player!.open(Media(dl.localVideoPath), play: true);
          if (_isDisposed || !mounted) {
            await _player!.stop();
            return;
          }
          for (final subPath in dl.localSubtitlePaths) {
            await _player!.setSubtitleTrack(SubtitleTrack.uri(subPath));
          }
          _playingSub = _player!.stream.playing.listen((_) {
            if (mounted && !_isDisposed) setState(() {});
          });
        }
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
      _isTranscoding = streamUrl.contains('.m3u8') || !source.supportsDirectPlay;

      AppLogger.instance.log(
        'PLAYER',
        'Opening ${widget.item.name} via ${_useNativeExo ? "Media3 ExoPlayer (HW SurfaceView)" : "media_kit"} '
            '[${_isTranscoding ? "HLS Transcode" : "Direct Play"}]',
      );

      final startPos = widget.item.resumePosition.inSeconds > 5
          ? widget.item.resumePosition
          : null;

      if (_useNativeExo) {
        // Attach external Jellyfin subtitle tracks (embedded SRT/SUBRIP/ASS/PGS
        // are automatically discovered by ExoPlayer from the MKV/MP4/HLS stream).
        final extSubs = <Map<String, String>>[];
        for (final sub in source.subtitleStreams.where((s) => s.isExternal)) {
          final subUrl = api.externalSubtitleUrl(
            itemId: widget.item.id,
            mediaSourceId: source.id,
            streamIndex: sub.index,
            format: 'vtt',
          );
          extSubs.add({
            'url': subUrl,
            'language': sub.language ?? '',
            'label': sub.label,
            'mimeType': 'text/vtt',
          });
        }

        _exoSub = _exoController!.stateStream.listen((st) async {
          if (_isDisposed || !mounted) return;

          // Silent HLS transcode fallback if Direct Play encounters a MediaCodec/format error
          if (st.error != null && st.error!.isNotEmpty && !_didTryHlsFallback) {
            _didTryHlsFallback = true;
            _isTranscoding = true;
            AppLogger.instance.log(
              'PLAYER',
              'ExoPlayer Direct Play error (${st.error}); falling back to Jellyfin HLS',
            );
            final hlsUrl = api.buildHlsFallbackUrl(
              itemId: widget.item.id,
              mediaSourceId: _mediaSourceId,
              playSessionId: _playSessionId,
            );
            await _exoController!.open(
              url: hlsUrl,
              startPosition: st.position.inSeconds > 5 ? st.position : startPos,
              externalSubtitles: extSubs,
            );
            return;
          }

          _applyPreferredExoTracks(st, prefAudio, prefSub);
          _updateSegmentForPosition(st.position);

          if (st.isPlaying != _lastReportedPlaying) {
            _lastReportedPlaying = st.isPlaying;
            unawaited(
              api.reportPlaybackProgress(
                itemId: widget.item.id,
                mediaSourceId: _mediaSourceId,
                playSessionId: _playSessionId,
                position: st.position,
                isPaused: !st.isPlaying,
              ),
            );
          }

          if (st.isCompleted && _nextEpisode != null && mounted && !_isDisposed) {
            unawaited(_playNextEpisode());
            return;
          }

          if (mounted) setState(() {});
        });

        await _exoController!.open(
          url: streamUrl,
          startPosition: startPos,
          externalSubtitles: extSubs,
        );
        if (_isDisposed || !mounted) {
          await _exoController!.stop();
          return;
        }
      } else {
        // iOS / iPad / Desktop: media_kit (libmpv)
        _tracksSub = _player!.stream.tracks.listen((tracks) {
          if (_isDisposed || _didApplyPreferredTracks) return;
          if (tracks.audio.length <= 2 && tracks.subtitle.length <= 2) return;
          _didApplyPreferredTracks = true;

          if (prefAudio.isNotEmpty) {
            final match = tracks.audio.where((t) {
              final hay = '${t.language ?? ''} ${t.title ?? ''}'.toLowerCase();
              return hay.contains(prefAudio.toLowerCase());
            });
            if (match.isNotEmpty) {
              _player!.setAudioTrack(match.first);
            }
          }

          if (prefSub == 'off') {
            _player!.setSubtitleTrack(SubtitleTrack.no());
          } else if (prefSub.isNotEmpty) {
            final match = tracks.subtitle.where((t) {
              final hay = '${t.language ?? ''} ${t.title ?? ''}'.toLowerCase();
              return hay.contains(prefSub.toLowerCase());
            });
            if (match.isNotEmpty) {
              _player!.setSubtitleTrack(match.first);
            }
          }
        });

        _errorSub = _player!.stream.error.listen((errMsg) async {
          if (_isDisposed || _didTryHlsFallback || errMsg.trim().isEmpty) return;
          _didTryHlsFallback = true;
          _isTranscoding = true;
          final hlsUrl = api.buildHlsFallbackUrl(
            itemId: widget.item.id,
            mediaSourceId: _mediaSourceId,
            playSessionId: _playSessionId,
          );
          await _player!.open(Media(hlsUrl, start: startPos), play: true);
        });

        await _player!.open(Media(streamUrl, start: startPos), play: true);
        if (_isDisposed || !mounted) {
          await _player!.stop();
          return;
        }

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
              await _player!.setSubtitleTrack(
                SubtitleTrack.uri(
                  subUrl,
                  title: sub.label,
                  language: sub.language,
                ),
              );
              break;
            }
          }
        }

        _posSub = _player!.stream.position.listen((pos) {
          if (_isDisposed) return;
          if (!_didInitialSeek &&
              startPos != null &&
              _player!.state.duration > Duration.zero) {
            _didInitialSeek = true;
            if ((pos - startPos).abs().inSeconds > 8) {
              _player!.seek(startPos);
            }
          }
          _updateSegmentForPosition(pos);
        });

        _playingSub = _player!.stream.playing.listen((isPlaying) {
          if (_isDisposed || !mounted) return;
          setState(() {});
          api.reportPlaybackProgress(
            itemId: widget.item.id,
            mediaSourceId: _mediaSourceId,
            playSessionId: _playSessionId,
            position: _player!.state.position,
            isPaused: !isPlaying,
          );
        });

        _completedSub = _player!.stream.completed.listen((done) {
          if (done && _nextEpisode != null && mounted && !_isDisposed) {
            _playNextEpisode();
          }
        });
      }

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
          position: _position,
          isPaused: !_isPlaying,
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
      if (mounted && _isPlaying) {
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
    final current = _position;
    final total = _duration;
    var target = current + Duration(seconds: deltaSeconds);
    if (target < Duration.zero) target = Duration.zero;
    if (total > Duration.zero && target > total) target = total;
    _seekTo(target);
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

    if (key == LogicalKeyboardKey.mediaPlayPause) {
      _playOrPause();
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

    if (_showControls) {
      _scheduleHideControls();
      return KeyEventResult.ignored;
    }

    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space) {
      _playOrPause();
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

    var cleanTitle = (title ?? '')
        .replaceAll(
          RegExp(
            r'https?://\S+|www\.\S+|\S+\.(ac|com|net|org|tv|cc)\b',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(RegExp(r'[\[\]\(\)\-_]+'), ' ')
        .trim();

    final lowerTitle = cleanTitle.toLowerCase();
    final tags = <String>[];
    if (lowerTitle.contains('forced') || lowerTitle.contains('forzado')) {
      tags.add('Forced');
      cleanTitle = cleanTitle
          .replaceAll(
            RegExp(r'\b(forced|forzados?)\b', caseSensitive: false),
            '',
          )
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

    if (_useNativeExo) {
      final st = _exoController!.state;
      final tracks = isSubtitle ? st.subtitleTracks : st.audioTracks;
      final anySelected = tracks.any((t) => t.selected);

      await showModalBottomSheet<void>(
        context: context,
        backgroundColor: NatColors.surface,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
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
                  autofocus: !anySelected || tracks.isEmpty,
                  leading: const Icon(Icons.subtitles_off_outlined),
                  title: const Text('Off'),
                  trailing: !anySelected
                      ? const Icon(
                          Icons.check_rounded,
                          color: NatColors.netflixRed,
                        )
                      : null,
                  onTap: () {
                    unawaited(_exoController!.disableSubtitles());
                    Navigator.pop(ctx);
                  },
                ),
              ...tracks.asMap().entries.map((entry) {
                final idx = entry.key;
                final track = entry.value;
                final label = _formatTrackLabel(
                  language: track.language,
                  title: track.label,
                  fallbackIndex: idx,
                  isSubtitle: isSubtitle,
                );
                return ListTile(
                  autofocus: track.selected || (!isSubtitle && idx == 0),
                  leading: Icon(
                    isSubtitle
                        ? Icons.subtitles_outlined
                        : Icons.audiotrack_rounded,
                    color: track.selected ? NatColors.netflixRed : null,
                  ),
                  title: Text(
                    label,
                    style: TextStyle(
                      fontWeight:
                          track.selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                  trailing: track.selected
                      ? const Icon(
                          Icons.check_rounded,
                          color: NatColors.netflixRed,
                        )
                      : null,
                  onTap: () {
                    if (isSubtitle) {
                      unawaited(
                        _exoController!.selectSubtitleTrack(
                          track.groupIndex,
                          track.trackIndex,
                        ),
                      );
                    } else {
                      unawaited(
                        _exoController!.selectAudioTrack(
                          track.groupIndex,
                          track.trackIndex,
                        ),
                      );
                    }
                    Navigator.pop(ctx);
                  },
                );
              }),
            ],
          ),
        ),
      );
      _scheduleHideControls();
      return;
    }

    // iOS / iPad: media_kit track picker
    final rawTracks = isSubtitle
        ? _player!.state.tracks.subtitle
        : _player!.state.tracks.audio;

    final tracks = rawTracks.where((t) {
      final id = isSubtitle ? (t as SubtitleTrack).id : (t as AudioTrack).id;
      return id != 'auto' && id != 'no';
    }).toList();

    final activeId = isSubtitle
        ? _player!.state.track.subtitle.id
        : _player!.state.track.audio.id;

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
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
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
                      ? const Icon(
                          Icons.check_rounded,
                          color: NatColors.netflixRed,
                        )
                      : null,
                  onTap: () {
                    _player!.setSubtitleTrack(SubtitleTrack.no());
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
                      _player!.setSubtitleTrack(track as SubtitleTrack);
                    } else {
                      _player!.setAudioTrack(track as AudioTrack);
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
    if (_useNativeExo) {
      await _exoController?.setSpeed(next);
    } else {
      await _player?.setRate(next);
    }
    setState(() => _playbackRate = next);
    _showToast('${next}x');
  }

  Future<void> _stopPlaybackAndReport() async {
    if (_reportedStop) return;
    _reportedStop = true;
    final position = _position;
    try {
      if (_useNativeExo) {
        await _exoController?.pause();
        await _exoController?.stop();
      } else {
        await _player?.pause();
        await _player?.stop();
      }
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
    _exoSub?.cancel();
    _posSub?.cancel();
    _playingSub?.cancel();
    _tracksSub?.cancel();
    _errorSub?.cancel();
    _completedSub?.cancel();
    _rootFocus.dispose();
    _playPauseFocus.dispose();
    _audioFocus.dispose();

    final position = _position;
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

    if (_useNativeExo) {
      unawaited(_exoController?.stop());
      _exoController?.dispose();
    } else if (_player != null) {
      unawaited(_player!.stop().whenComplete(_player!.dispose));
    }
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

  Widget _buildSeekBar() {
    if (_useNativeExo) {
      return StreamBuilder<ExoPlayerState>(
        stream: _exoController!.stateStream,
        initialData: _exoController!.state,
        builder: (context, snapshot) {
          final st = snapshot.data ?? _exoController!.state;
          return _seekBarRow(st.position, st.duration);
        },
      );
    }
    return StreamBuilder<Duration>(
      stream: _player!.stream.position,
      builder: (context, snapshot) {
        final pos = snapshot.data ?? _player!.state.position;
        final dur = _player!.state.duration;
        return _seekBarRow(pos, dur);
      },
    );
  }

  Widget _seekBarRow(Duration pos, Duration dur) {
    final maxMs =
        dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1.0;
    final valMs =
        pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble();

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
      child: Row(
        children: [
          Text(_formatDuration(pos), style: const TextStyle(fontSize: 12)),
          Expanded(
            child: Slider(
              value: valMs,
              max: maxMs,
              activeColor: NatColors.netflixRed,
              inactiveColor: Colors.white24,
              onChanged: (v) {
                _seekTo(Duration(milliseconds: v.round()));
                _revealControls();
              },
            ),
          ),
          Text(_formatDuration(dur), style: const TextStyle(fontSize: 12)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final remaining = _duration - _position;
    final showNextUpBanner = _nextEpisode != null &&
        _duration.inSeconds > 60 &&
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
                setState(() {
                  _brightnessOverlay =
                      (_brightnessOverlay - delta * 0.01).clamp(0.0, 0.72);
                });
                final pct = ((1.0 - _brightnessOverlay / 0.72) * 100).round();
                _showToast('Brightness $pct%');
              } else {
                _volume = (_volume + delta).clamp(0.0, 100.0);
                if (_useNativeExo) {
                  unawaited(_exoController?.setVolume(_volume / 100.0));
                } else {
                  _player?.setVolume(_volume);
                }
                _showToast('Volume ${_volume.round()}%');
              }
            },
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_useNativeExo)
                  AndroidExoPlayerView(controller: _exoController!)
                else
                  Video(
                    controller: _videoController!,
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

                if (_loading ||
                    (_useNativeExo && (_exoController?.state.isBuffering ?? false)))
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
                        _seekTo(_activeSegment!.end);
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
                                    if (_useNativeExo) {
                                      unawaited(
                                        _exoController
                                            ?.setFillScreen(_fillScreen),
                                      );
                                    }
                                    _showToast(
                                      _fillScreen
                                          ? 'Fill Screen'
                                          : 'Original Fit',
                                    );
                                  },
                                ),
                                if (_useNativeExo)
                                  Container(
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.white.withValues(alpha: 0.14),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _isTranscoding ? 'HW · HLS' : 'HW',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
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
                                  _isPlaying
                                      ? Icons.pause_circle_filled_rounded
                                      : Icons.play_circle_fill_rounded,
                                ),
                                onPressed: () {
                                  _playOrPause();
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
                          _buildSeekBar(),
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
