import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/server_config.dart';
import '../providers/jellyfin_providers.dart';
import '../providers/seerr_providers.dart';
import '../providers/session_provider.dart';
import 'arr_api.dart';

/// Connects to Jellyfin's native WebSocket (/socket) so library additions,
/// deletions, and watch-progress updates refresh NAT Player in real time
/// across iPhone, iPad, and Firestick.
class JellyfinRealtimeService {
  JellyfinRealtimeService(this._ref);

  final Ref _ref;
  WebSocket? _socket;
  Timer? _reconnectTimer;
  Timer? _keepAliveTimer;
  ServerConfig? _activeConfig;
  bool _disposed = false;

  void connect(ServerConfig? config) {
    if (_disposed) return;
    if (config == null || !config.isJellyfinConnected) {
      disconnect();
      return;
    }
    if (_activeConfig?.jellyfinUrl == config.jellyfinUrl &&
        _activeConfig?.jellyfinAccessToken == config.jellyfinAccessToken &&
        _socket != null) {
      return;
    }
    _activeConfig = config;
    _openSocket();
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
      final ws = await WebSocket.connect(uri).timeout(
        const Duration(seconds: 10),
      );
      if (_disposed) {
        await ws.close();
        return;
      }
      _socket = ws;

      _keepAliveTimer?.cancel();
      _keepAliveTimer = Timer.periodic(const Duration(seconds: 30), (_) {
        try {
          _socket?.add(jsonEncode({'MessageType': 'KeepAlive'}));
        } catch (_) {}
      });

      ws.listen(
        _handleMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: _scheduleReconnect,
        cancelOnError: true,
      );
    } catch (_) {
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
          type == 'RefreshProgress') {
        _ref.invalidate(homeFeedProvider);
        _ref.invalidate(librariesProvider);
        _ref.invalidate(libraryItemsProvider);
        _ref.invalidate(seerrDiscoverProvider);
        _ref.invalidate(seerrRequestsProvider);
        _ref.invalidate(arrDiskSpaceProvider);
        _ref.invalidate(arrQueueProvider);
      }
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _cleanupSocket();
    if (_disposed || _activeConfig == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 8), _openSocket);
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
    _cleanupSocket();
  }

  void dispose() {
    _disposed = true;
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
