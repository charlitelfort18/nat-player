import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ExoTrackInfo {
  const ExoTrackInfo({
    required this.groupIndex,
    required this.trackIndex,
    required this.id,
    required this.label,
    required this.language,
    required this.codec,
    required this.channels,
    required this.selected,
    required this.supported,
  });

  final int groupIndex;
  final int trackIndex;
  final String id;
  final String label;
  final String language;
  final String codec;
  final int channels;
  final bool selected;
  final bool supported;

  factory ExoTrackInfo.fromMap(Map<Object?, Object?> map) {
    return ExoTrackInfo(
      groupIndex: (map['groupIndex'] as num?)?.toInt() ?? 0,
      trackIndex: (map['trackIndex'] as num?)?.toInt() ?? 0,
      id: map['id'] as String? ?? '',
      label: map['label'] as String? ?? '',
      language: map['language'] as String? ?? '',
      codec: map['codec'] as String? ?? '',
      channels: (map['channels'] as num?)?.toInt() ?? 0,
      selected: map['selected'] as bool? ?? false,
      supported: map['supported'] as bool? ?? true,
    );
  }
}

class ExoPlayerState {
  const ExoPlayerState({
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.buffered = Duration.zero,
    this.isPlaying = false,
    this.isBuffering = false,
    this.isCompleted = false,
    this.error,
    this.audioTracks = const [],
    this.subtitleTracks = const [],
  });

  final Duration position;
  final Duration duration;
  final Duration buffered;
  final bool isPlaying;
  final bool isBuffering;
  final bool isCompleted;
  final String? error;
  final List<ExoTrackInfo> audioTracks;
  final List<ExoTrackInfo> subtitleTracks;

  factory ExoPlayerState.fromMap(Map<Object?, Object?> map) {
    List<ExoTrackInfo> parseTracks(Object? raw) {
      if (raw is! List) return const [];
      return raw
          .whereType<Map<Object?, Object?>>()
          .map(ExoTrackInfo.fromMap)
          .toList();
    }

    return ExoPlayerState(
      position: Duration(milliseconds: (map['positionMs'] as num?)?.toInt() ?? 0),
      duration: Duration(milliseconds: (map['durationMs'] as num?)?.toInt() ?? 0),
      buffered: Duration(
        milliseconds: (map['bufferedPositionMs'] as num?)?.toInt() ?? 0,
      ),
      isPlaying: map['isPlaying'] as bool? ?? false,
      isBuffering: map['isBuffering'] as bool? ?? false,
      isCompleted: map['isCompleted'] as bool? ?? false,
      error: map['error'] as String?,
      audioTracks: parseTracks(map['audioTracks']),
      subtitleTracks: parseTracks(map['subtitleTracks']),
    );
  }
}

class AndroidExoPlayerController {
  MethodChannel? _methodChannel;
  EventChannel? _eventChannel;
  StreamSubscription<dynamic>? _eventSub;
  final Completer<void> _readyCompleter = Completer<void>();
  final StreamController<ExoPlayerState> _stateController =
      StreamController<ExoPlayerState>.broadcast();
  bool _disposed = false;

  ExoPlayerState state = const ExoPlayerState();

  Future<void> get ready => _readyCompleter.future;
  Stream<ExoPlayerState> get stateStream => _stateController.stream;

  void attachViewId(int viewId) {
    if (_disposed) return;
    _methodChannel = MethodChannel('com.natplayer.nat_player/exo_player_$viewId');
    _eventChannel =
        EventChannel('com.natplayer.nat_player/exo_player_events_$viewId');
    _eventSub?.cancel();
    _eventSub = _eventChannel!.receiveBroadcastStream().listen((event) {
      if (_disposed || event is! Map<Object?, Object?>) return;
      state = ExoPlayerState.fromMap(event);
      if (!_stateController.isClosed) {
        _stateController.add(state);
      }
    });
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.complete();
    }
  }

  Future<void> open({
    required String url,
    Duration? startPosition,
    List<Map<String, String>> externalSubtitles = const [],
  }) async {
    await ready;
    if (_disposed) return;
    await _methodChannel?.invokeMethod('open', {
      'url': url,
      'startPositionMs': startPosition?.inMilliseconds ?? 0,
      'externalSubtitles': externalSubtitles,
    });
  }

  Future<void> play() async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('play');
  }

  Future<void> pause() async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('pause');
  }

  Future<void> togglePlayPause() async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('togglePlayPause');
  }

  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('seekTo', {
      'positionMs': position.inMilliseconds.clamp(0, 1 << 50),
    });
  }

  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('setSpeed', {'speed': speed});
  }

  Future<void> setVolume(double volume01) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod(
      'setVolume',
      {'volume': volume01.clamp(0.0, 1.0)},
    );
  }

  Future<void> setFillScreen(bool fill) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('setFillScreen', {'fill': fill});
  }

  Future<void> selectAudioTrack(int groupIndex, int trackIndex) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('selectAudioTrack', {
      'groupIndex': groupIndex,
      'trackIndex': trackIndex,
    });
  }

  Future<void> selectSubtitleTrack(int groupIndex, int trackIndex) async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('selectSubtitleTrack', {
      'groupIndex': groupIndex,
      'trackIndex': trackIndex,
    });
  }

  Future<void> disableSubtitles() async {
    if (_disposed) return;
    await _methodChannel?.invokeMethod('disableSubtitles');
  }

  Future<void> stop() async {
    if (_disposed) return;
    try {
      await _methodChannel?.invokeMethod('stop');
    } catch (_) {}
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _eventSub?.cancel();
    _stateController.close();
  }
}

/// Renders native Android Media3 / ExoPlayer onto a genuine SurfaceView using
/// Flutter Hybrid Composition (zero-copy MediaCodec -> SurfaceView).
class AndroidExoPlayerView extends StatelessWidget {
  const AndroidExoPlayerView({
    super.key,
    required this.controller,
  });

  final AndroidExoPlayerController controller;

  @override
  Widget build(BuildContext context) {
    const viewType = 'nat_exo_player_view';
    return PlatformViewLink(
      viewType: viewType,
      surfaceFactory: (context, platformController) {
        return AndroidViewSurface(
          controller: platformController as AndroidViewController,
          gestureRecognizers: const <Factory<OneSequenceGestureRecognizer>>{},
          hitTestBehavior: PlatformViewHitTestBehavior.transparent,
        );
      },
      onCreatePlatformView: (params) {
        return PlatformViewsService.initSurfaceAndroidView(
          id: params.id,
          viewType: viewType,
          layoutDirection: TextDirection.ltr,
          creationParams: const <String, dynamic>{},
          creationParamsCodec: const StandardMessageCodec(),
          onFocus: () => params.onFocusChanged(true),
        )
          ..addOnPlatformViewCreatedListener((id) {
            params.onPlatformViewCreated(id);
            controller.attachViewId(id);
          })
          ..create();
      },
    );
  }
}
