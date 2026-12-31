import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../app/theme.dart';
import '../../core/models/jellyfin_models.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';

class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.item});

  final JellyfinItem item;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player;
  late final VideoController _videoController;

  String _playSessionId = '';
  String _mediaSourceId = '';
  List<MediaSegment> _segments = const [];
  MediaSegment? _activeSegment;

  bool _loading = true;
  String? _error;
  bool _showControls = true;
  bool _didInitialSeek = false;

  Timer? _hideControlsTimer;
  Timer? _progressReportTimer;
  StreamSubscription<Duration>? _posSub;
  StreamSubscription<bool>? _playingSub;

  @override
  void initState() {
    super.initState();
    _player = Player(
      configuration: const PlayerConfiguration(bufferSize: 64 * 1024 * 1024),
    );
    _videoController = VideoController(_player);

    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);

    _initPlayback();
  }

  Future<void> _initPlayback() async {
    final api = ref.read(jellyfinApiProvider);
    final config = ref.read(sessionProvider).asData?.value;
    if (api == null || config == null) {
      setState(() {
        _loading = false;
        _error = 'Not connected to Jellyfin.';
      });
      return;
    }

    try {
      final results = await Future.wait([
        api.getPlaybackInfo(widget.item.id),
        api.getMediaSegments(widget.item.id),
      ]);
      final playbackInfo = results[0] as JellyfinPlaybackInfo;
      final segments = results[1] as List<MediaSegment>;

      if (playbackInfo.mediaSources.isEmpty) {
        throw Exception('No playable media source returned by Jellyfin.');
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

      await _player.open(Media(streamUrl), play: true);

      // Seek to saved resume position once duration is available
      _posSub = _player.stream.position.listen((pos) {
        if (!_didInitialSeek &&
            widget.item.resumePosition.inSeconds > 5 &&
            _player.state.duration > Duration.zero) {
          _didInitialSeek = true;
          _player.seek(widget.item.resumePosition);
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
        if (!mounted) return;
        setState(() {});
        api.reportPlaybackProgress(
          itemId: widget.item.id,
          mediaSourceId: _mediaSourceId,
          playSessionId: _playSessionId,
          position: _player.state.position,
          isPaused: !isPlaying,
        );
      });

      await api.reportPlaybackStart(
        itemId: widget.item.id,
        mediaSourceId: _mediaSourceId,
        playSessionId: _playSessionId,
        position: widget.item.resumePosition,
      );

      _progressReportTimer = Timer.periodic(const Duration(seconds: 10), (_) {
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
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Playback error: $e';
        });
      }
    }
  }

  void _scheduleHideControls() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _player.state.playing) {
        setState(() => _showControls = false);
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
    _revealControls();
  }

  KeyEventResult _handleRemoteKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;

    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      _player.playOrPause();
      _revealControls();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.mediaRewind) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.mediaFastForward) {
      _seekRelative(30);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      _revealControls();
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _showTrackPicker({required bool isSubtitle}) async {
    _hideControlsTimer?.cancel();
    final tracks = isSubtitle
        ? _player.state.tracks.subtitle
        : _player.state.tracks.audio;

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
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (isSubtitle)
                ListTile(
                  leading: const Icon(Icons.subtitles_off_outlined),
                  title: const Text('Off'),
                  onTap: () {
                    _player.setSubtitleTrack(SubtitleTrack.no());
                    Navigator.pop(ctx);
                  },
                ),
              ...tracks.map((track) {
                final title = isSubtitle
                    ? ((track as SubtitleTrack).title ??
                        track.language ??
                        track.id)
                    : ((track as AudioTrack).title ??
                        track.language ??
                        track.id);
                return ListTile(
                  leading: Icon(
                    isSubtitle
                        ? Icons.subtitles_outlined
                        : Icons.audiotrack_rounded,
                  ),
                  title: Text(title.isEmpty ? 'Track' : title),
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

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _progressReportTimer?.cancel();
    _posSub?.cancel();
    _playingSub?.cancel();

    final api = ref.read(jellyfinApiProvider);
    if (api != null && _mediaSourceId.isNotEmpty) {
      api.reportPlaybackStopped(
        itemId: widget.item.id,
        mediaSourceId: _mediaSourceId,
        playSessionId: _playSessionId,
        position: _player.state.position,
      );
      ref.invalidate(homeFeedProvider);
    }

    _player.dispose();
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
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        autofocus: true,
        onKeyEvent: _handleRemoteKey,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() {
            _showControls = !_showControls;
            if (_showControls) _scheduleHideControls();
          }),
          child: Stack(
            fit: StackFit.expand,
            children: [
              // Native libmpv Video surface
              Video(
                controller: _videoController,
                controls: NoVideoControls,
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
                          onPressed: () => Navigator.of(context).pop(),
                          child: const Text('Back'),
                        ),
                      ],
                    ),
                  ),
                ),

              // Intro Skipper / Skip Credits floating button
              if (_activeSegment != null)
                Positioned(
                  right: 28,
                  bottom: _showControls ? 116 : 36,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 12,
                      ),
                    ),
                    onPressed: () {
                      _player.seek(_activeSegment!.end);
                      setState(() => _activeSegment = null);
                    },
                    icon: const Icon(Icons.skip_next_rounded),
                    label: Text(_activeSegment!.buttonLabel),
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
                        // Top bar
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                icon: const Icon(Icons.arrow_back_rounded),
                                onPressed: () => Navigator.of(context).pop(),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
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
                              IconButton(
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

                        // Center play/pause & seek controls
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

                        // Bottom progress bar
                        StreamBuilder<Duration>(
                          stream: _player.stream.position,
                          builder: (context, snapshot) {
                            final pos = snapshot.data ?? _player.state.position;
                            final dur = _player.state.duration;
                            final maxMs = dur.inMilliseconds > 0
                                ? dur.inMilliseconds.toDouble()
                                : 1.0;
                            final valMs = pos.inMilliseconds
                                .clamp(0, dur.inMilliseconds)
                                .toDouble();

                            return Padding(
                              padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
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
                                      activeColor: NatColors.accent,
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
    );
  }
}
