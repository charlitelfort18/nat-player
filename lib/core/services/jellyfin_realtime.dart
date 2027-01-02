import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/server_config.dart';
import '../providers/jellyfin_providers.dart';
import '../providers/seerr_providers.dart';
import '../providers/session_provider.dart';
import 'app_logger.dart';
import 'arr_api.dart';

/// Keeps NAT Player in sync with Jellyfin, Seerr, and Sonarr/Radarr via:
/// 1. Native Jellyfin WebSocket (/socket) with auth header + SessionsStart (instant push)
/// 2. Automatic 15-second foreground refresh fallback (works even if reverse proxy blocks WS)
/// 3. Instant refresh when returning to the app (AppLifecycleState.resumed)
/// 4. Delayed multi-stage refresh (+3s, +8s, +16s) right after deleting or requesting media
class JellyfinRealtimeService with WidgetsBindingObserver {
  JellyfinRealtimeService(this._ref) {
    WidgetsBinding.instance.addObserver(this);
  }

  final Ref _ref;
  WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _keepAliveTimer;
  Timer? _pollTimer;
  final List<Timer> _burstTimers = [];
  ServerConfig? _activeConfig;
  bool _disposed = false;
  bool _isForeground = true;
  bool _isPlayingVideo = false;
  String? lastWsError;

  bool get isWebSocketConnected => _socket != null;

  /// Pauses 15s background polling during video playback so Firestick/iOS CPU & network
  /// stay 100% dedicated to smooth playback, then refreshes immediately on exit.
  void setPlayingVideo(bool playing) {
    _isPlayingVideo = playing;
    if (!playing && !_disposed && _isForeground) {
      refreshAll();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) return;
    if (state == AppLifecycleState.resumed) {
      _isForeground = true;
      refreshAll();
      if (_socket == null && _activeConfig != null) {
        _openSocket();
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _isForeground = false;
    }
  }

  void connect(ServerConfig? config) {
    if (_disposed) return;
    if (config == null || !config.isJellyfinConnected) {
      disconnect();
      return;
    }
    if (_activeConfig?.jellyfinUrl == config.jellyfinUrl &&
        _activeConfig?.jellyfinAccessToken == config.jellyfinAccessToken &&
        _pollTimer != null) {
      return;
    }
    _activeConfig = config;
    _openSocket();
    _startForegroundPolling();
  }

  void _startForegroundPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_disposed || !_isForeground || _isPlayingVideo || _activeConfig == null) {
        return;
      }
      refreshAll();
    });
  }

  /// Invalidates all Jellyfin, Seerr, and *Arr providers so visible screens update cleanly.
  void refreshAll() {
    if (_disposed) return;
    _ref.invalidate(homeFeedProvider);
    _ref.invalidate(librariesProvider);
    _ref.invalidate(libraryItemsProvider);
    _ref.invalidate(itemDetailsProvider);
    _ref.invalidate(seriesSeasonsProvider);
    _ref.invalidate(seasonEpisodesProvider);
    _ref.invalidate(seerrDiscoverProvider);
    _ref.invalidate(seerrDetailProvider);
    _ref.invalidate(seerrSeasonEpisodesProvider);
    _ref.invalidate(seerrRequestsProvider);
    _ref.invalidate(arrDiskSpaceProvider);
    _ref.invalidate(arrQueueProvider);
  }

  /// User-triggered refresh (sidebar / toolbar / Settings button):
  /// 1. Reconnects the Jellyfin WebSocket if disconnected
  /// 2. Asks Jellyfin server to scan for new/deleted files (non-fatal if non-admin)
  /// 3. Immediately refreshes all UI providers + follows up in +4s after server scan
  Future<void> manualRefresh() async {
    if (_disposed) return;
    AppLogger.instance.log('SYNC', 'Manual refresh triggered by user');
    if (_socket == null && _activeConfig != null) {
      unawaited(_openSocket());
    }
    try {
      await _ref.read(jellyfinApiProvider)?.triggerLibraryRefresh();
    } catch (_) {}
    refreshAll();
    Timer(const Duration(seconds: 4), () {
      if (!_disposed) refreshAll();
    });
  }

  /// Schedules staged refreshes (+3s, +8s, +16s) after a delete or request,
  /// giving Jellyfin time to finish its library scan and push updates to the UI.
  void schedulePostMutationRefresh() {
    for (final t in _burstTimers) {
      t.cancel();
    }
    _burstTimers.clear();
    refreshAll();
    for (final secs in const [3, 8, 16]) {
      _burstTimers.add(
        Timer(Duration(seconds: secs), () {
          if (!_disposed) refreshAll();
        }),
      );
    }
  }

  Future<void> _openSocket() async {
    _cleanupSocket();
    final config = _activeConfig;
    if (_disposed || config == null || !config.isJellyfinConnected) return;

    final base = config.normalizedJellyfinUrl;
    final wsBase = base.startsWith('https://')
        ? base.replaceFirst('https://', 'wss://')
        : base.replaceFirst('http://', 'ws://');
    final uri =
        '$wsBase/socket?api_key=${Uri.encodeComponent(config.jellyfinAccessToken)}'
        '&deviceId=${Uri.encodeComponent(config.deviceId)}';

    try {
      final ws = await WebSocket.connect(
        uri,
        headers: {
          'Authorization':
              'MediaBrowser Client="NAT Player", Device="Mobile/TV", DeviceId="${config.deviceId}", Version="2.6.0", Token="${config.jellyfinAccessToken}"',
        },
      ).timeout(const Duration(seconds: 10));
      if (_disposed) {
        await ws.close();
        return;
      }
      _socket = ws;
      lastWsError = null;
      AppLogger.instance.log('WS', 'Connected to Jellyfin WebSocket');

      // Subscribe to Jellyfin session/library events
      try {
        ws.add(jsonEncode({'MessageType': 'SessionsStart', 'Data': '0,1500'}));
      } catch (_) {}

      _keepAliveTimer?.cancel();
      _keepAliveTimer = Timer.periodic(const Duration(seconds: 15), (_) {
        try {
          _socket?.add(jsonEncode({'MessageType': 'KeepAlive'}));
        } catch (_) {}
      });

      ws.listen(
        _handleMessage,
        onError: (Object err) {
          lastWsError = '$err';
          AppLogger.instance.log('WS', 'WebSocket stream error: $err');
          _scheduleReconnect();
        },
        onDone: () {
          AppLogger.instance.log('WS', 'WebSocket closed; scheduling reconnect');
          _scheduleReconnect();
        },
        cancelOnError: true,
      );
    } catch (e) {
      lastWsError = '$e';
      AppLogger.instance.log('WS', 'WebSocket connect failed (using 15s fallback): $e');
      _scheduleReconnect();
    }
  }

  void _handleMessage(dynamic raw) {
    if (_disposed || raw is! String) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final type = decoded['MessageType'] as String? ?? '';

      if (type == 'ForceKeepAlive' || type == 'KeepAlive') {
        _socket?.add(jsonEncode({'MessageType': 'KeepAlive'}));
        return;
      }

      if (type == 'LibraryChanged' ||
          type == 'UserDataChanged' ||
          type == 'RefreshProgress' ||
          type == 'ScheduledTaskEnded') {
        refreshAll();
      }
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _cleanupSocket();
    if (_disposed || _activeConfig == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 10), _openSocket);
  }

  void _cleanupSocket() {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
  }

  void disconnect() {
    _activeConfig = null;
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _pollTimer = null;
    for (final t in _burstTimers) {
      t.cancel();
    }
    _burstTimers.clear();
    _cleanupSocket();
  }

  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    disconnect();
  }
}

final jellyfinRealtimeProvider = Provider<JellyfinRealtimeService>((ref) {
  final service = JellyfinRealtimeService(ref);
  ref.listen<AsyncValue<ServerConfig?>>(
    sessionProvider,
    (_, next) => service.connect(next.asData?.value),
    fireImmediately: true,
  );
  ref.onDispose(service.dispose);
  return service;
});
