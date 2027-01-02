import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/server_config.dart';
import '../providers/seerr_providers.dart';
import '../providers/session_provider.dart';
import 'arr_api.dart';
import 'jellyfin_realtime.dart';
import 'seerr_api.dart';

/// Remote command emitted by the Phone Companion web remote.
class TvRemoteCommand {
  const TvRemoteCommand({
    required this.id,
    this.tabIndex,
    this.searchQuery,
    this.refreshLibrary = false,
  });

  final int id;
  final int? tabIndex;
  final String? searchQuery;
  final bool refreshLibrary;
}

class TvRemoteCommandNotifier extends Notifier<TvRemoteCommand?> {
  int _seq = 0;

  @override
  TvRemoteCommand? build() => null;

  void switchTab(int tabIndex) {
    state = TvRemoteCommand(id: ++_seq, tabIndex: tabIndex);
  }

  void search(String query) {
    state = TvRemoteCommand(id: ++_seq, tabIndex: 3, searchQuery: query);
  }

  void refreshLibrary() {
    state = TvRemoteCommand(id: ++_seq, refreshLibrary: true);
  }
}

final tvRemoteCommandProvider =
    NotifierProvider<TvRemoteCommandNotifier, TvRemoteCommand?>(
  TvRemoteCommandNotifier.new,
);

/// Local Wi-Fi HTTP server running on Fire TV so any phone on the same Wi-Fi
/// can scan a QR code to:
/// 1. Paste & save Seerr / Sonarr / Radarr URLs and API keys without TV typing.
/// 2. Use the phone as a NAT TV Remote & Search Keyboard.
class TvCompanionServer {
  TvCompanionServer(this._ref);

  final Ref _ref;
  HttpServer? _server;
  String? _url;

  String? get url => _url;
  bool get isRunning => _server != null;

  Future<String?> ensureStarted() async {
    if (_server != null && _url != null) return _url;

    final ip = await _findLocalIpv4();
    if (ip == null) return null;

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 8766);
    } catch (_) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      } catch (_) {
        return null;
      }
    }

    _url = 'http://$ip:${_server!.port}/';
    _server!.listen(_handleRequest);
    return _url;
  }

  Future<void> stop() async {
    final s = _server;
    _server = null;
    _url = null;
    if (s != null) {
      try {
        await s.close(force: true);
      } catch (_) {}
    }
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (req.method == 'GET' && (path == '/' || path.isEmpty)) {
        final cfg = _ref.read(sessionProvider).asData?.value;
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.html
          ..write(_buildHtml(cfg));
        await req.response.close();
        return;
      }

      if (req.method == 'POST' && path == '/api/settings') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final current = _ref.read(sessionProvider).asData?.value;
        if (current == null) {
          await _json(req, 400, {'ok': false, 'error': 'Not signed in on TV.'});
          return;
        }

        String norm(String? raw) {
          final t = (raw ?? '').trim();
          if (t.isEmpty) return '';
          if (!t.startsWith('http://') && !t.startsWith('https://')) {
            return 'https://$t';
          }
          return t;
        }

        final updated = current.copyWith(
          seerrUrl: norm(data['seerrUrl'] as String?),
          seerrApiKey: (data['seerrApiKey'] as String? ?? '').trim(),
          sonarrUrl: norm(data['sonarrUrl'] as String?),
          sonarrApiKey: (data['sonarrApiKey'] as String? ?? '').trim(),
          radarrUrl: norm(data['radarrUrl'] as String?),
          radarrApiKey: (data['radarrApiKey'] as String? ?? '').trim(),
          adminMode: true,
        );

        await _ref.read(sessionProvider.notifier).updateConfig(updated);
        _ref.invalidate(seerrDiscoverProvider);
        _ref.invalidate(seerrRequestsProvider);
        _ref.invalidate(arrQueueProvider);
        _ref.invalidate(arrDiskSpaceProvider);

        var seerrOk = true;
        if (updated.isSeerrConfigured) {
          seerrOk = await SeerrApi.fromConfig(updated).testConnection();
        }

        await _json(req, 200, {
          'ok': true,
          'seerrOk': seerrOk,
          'message': updated.isSeerrConfigured
              ? (seerrOk
                  ? 'Saved & connected to Seerr!'
                  : 'Saved! (Seerr test failed — double-check URL/API key)')
              : 'Saved settings to Fire TV!',
        });
        return;
      }

      if (req.method == 'POST' && path == '/api/remote') {
        final body = await utf8.decoder.bind(req).join();
        final data = jsonDecode(body) as Map<String, dynamic>;
        final action = data['action'] as String? ?? '';

        if (action == 'tab') {
          final idx = (data['index'] as num?)?.toInt() ?? 0;
          _ref.read(tvRemoteCommandProvider.notifier).switchTab(idx);
          await _json(req, 200, {'ok': true});
          return;
        }
        if (action == 'search') {
          final q = (data['query'] as String? ?? '').trim();
          _ref.read(tvRemoteCommandProvider.notifier).search(q);
          await _json(req, 200, {'ok': true});
          return;
        }
        if (action == 'refresh') {
          _ref.read(jellyfinRealtimeProvider).refreshAll();
          _ref.read(tvRemoteCommandProvider.notifier).refreshLibrary();
          await _json(req, 200, {'ok': true});
          return;
        }

        await _json(req, 400, {'ok': false, 'error': 'Unknown action'});
        return;
      }

      req.response.statusCode = HttpStatus.notFound;
      await req.response.close();
    } catch (e) {
      await _json(req, 500, {'ok': false, 'error': '$e'});
    }
  }

  Future<void> _json(
    HttpRequest req,
    int status,
    Map<String, dynamic> payload,
  ) async {
    req.response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(payload));
    await req.response.close();
  }

  Future<String?> _findLocalIpv4() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (!addr.isLoopback && !addr.address.startsWith('169.254.')) {
            return addr.address;
          }
        }
      }
    } catch (_) {}
    return null;
  }

  String _esc(String s) => const HtmlEscape(HtmlEscapeMode.attribute).convert(s);

  String _buildHtml(ServerConfig? cfg) {
    return '''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>NAT TV Companion</title>
  <style>
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,sans-serif; background:#141414; color:#f5f5f5; padding:18px 14px 40px; }
    .wrap { max-width:460px; margin:0 auto; }
    .brand { display:flex; align-items:center; gap:12px; margin-bottom:16px; }
    .logo { width:36px; height:36px; border-radius:9px; background:#e50914; display:flex; align-items:center; justify-content:center; font-weight:900; font-size:20px; }
    h1 { font-size:20px; margin:0; }
    .sub { font-size:12px; color:#a3a3a3; margin:2px 0 0; }
    .tabs { display:flex; gap:8px; margin-bottom:16px; }
    .tab { flex:1; padding:11px; border-radius:10px; border:1px solid #333; background:#1c1c1c; color:#a3a3a3; font-weight:700; font-size:14px; cursor:pointer; }
    .tab.active { background:#e50914; color:#fff; border-color:#e50914; }
    .card { background:#1c1c1c; border:1px solid #333; border-radius:14px; padding:18px; margin-bottom:14px; }
    label { display:block; font-size:12px; color:#a3a3a3; margin:12px 0 5px; font-weight:600; }
    input { width:100%; padding:11px; border-radius:10px; border:1px solid #333; background:#262626; color:#fff; font-size:14px; box-sizing:border-box; }
    input:focus { outline:none; border-color:#e50914; }
    .btn { width:100%; margin-top:16px; padding:13px; border:none; border-radius:10px; background:#e50914; color:#fff; font-size:15px; font-weight:700; cursor:pointer; }
    .btn:disabled { opacity:0.6; }
    .grid { display:grid; grid-template-columns:1fr 1fr; gap:10px; margin-top:10px; }
    .rbtn { padding:14px 10px; border-radius:10px; border:1px solid #333; background:#262626; color:#fff; font-weight:700; font-size:14px; cursor:pointer; }
    .rbtn:active { background:#e50914; border-color:#e50914; }
    .msg { margin-top:12px; font-size:13px; text-align:center; min-height:18px; }
    .ok { color:#22c55e; font-weight:700; }
    .err { color:#ef4444; }
    .hide { display:none; }
  </style>
</head>
<body>
  <div class="wrap">
    <div class="brand">
      <div class="logo">N</div>
      <div>
        <h1>NAT TV Companion</h1>
        <p class="sub">Phone Remote, Keyboard &amp; Settings for Fire TV</p>
      </div>
    </div>

    <div class="tabs">
      <button id="t-settings" class="tab active" onclick="showTab('settings')">Settings (Paste)</button>
      <button id="t-remote" class="tab" onclick="showTab('remote')">Remote &amp; Search</button>
    </div>

    <div id="p-settings" class="card">
      <form id="sf">
        <label>Seerr / Jellyseerr URL</label>
        <input id="seerrUrl" type="url" placeholder="https://seerr.yourdomain.com" value="${_esc(cfg?.seerrUrl ?? '')}" />
        <label>Seerr API Key</label>
        <input id="seerrApiKey" type="text" placeholder="Paste Seerr API key" value="${_esc(cfg?.seerrApiKey ?? '')}" />

        <label>Sonarr URL</label>
        <input id="sonarrUrl" type="url" placeholder="https://sonarr.yourdomain.com" value="${_esc(cfg?.sonarrUrl ?? '')}" />
        <label>Sonarr API Key</label>
        <input id="sonarrApiKey" type="text" placeholder="Paste Sonarr API key" value="${_esc(cfg?.sonarrApiKey ?? '')}" />

        <label>Radarr URL</label>
        <input id="radarrUrl" type="url" placeholder="https://radarr.yourdomain.com" value="${_esc(cfg?.radarrUrl ?? '')}" />
        <label>Radarr API Key</label>
        <input id="radarrApiKey" type="text" placeholder="Paste Radarr API key" value="${_esc(cfg?.radarrApiKey ?? '')}" />

        <button id="saveBtn" class="btn" type="submit">Save &amp; Sync to Fire TV</button>
        <div id="smsg" class="msg"></div>
      </form>
    </div>

    <div id="p-remote" class="hide">
      <div class="card">
        <label style="margin-top:0">Instant TV Search Keyboard</label>
        <input id="searchBox" type="search" placeholder="Type any movie or show title..." />
        <button class="btn" type="button" onclick="sendSearch()">Search on Fire TV</button>
        <div id="rmsg" class="msg"></div>
      </div>
      <div class="card">
        <label style="margin-top:0">Jump to Section on TV</label>
        <div class="grid">
          <button class="rbtn" onclick="sendTab(0)">Home</button>
          <button class="rbtn" onclick="sendTab(1)">New &amp; Hot</button>
          <button class="rbtn" onclick="sendTab(2)">Library</button>
          <button class="rbtn" onclick="sendTab(3)">Search</button>
          <button class="rbtn" onclick="sendTab(4)">Requests</button>
          <button class="rbtn" onclick="sendTab(5)">Settings</button>
        </div>
        <button class="rbtn" style="width:100%;margin-top:10px" onclick="sendRefresh()">Refresh Jellyfin Library</button>
      </div>
    </div>
  </div>
  <script>
    function showTab(name) {
      document.getElementById('p-settings').classList.toggle('hide', name !== 'settings');
      document.getElementById('p-remote').classList.toggle('hide', name !== 'remote');
      document.getElementById('t-settings').classList.toggle('active', name === 'settings');
      document.getElementById('t-remote').classList.toggle('active', name === 'remote');
    }
    document.getElementById('sf').addEventListener('submit', async (e) => {
      e.preventDefault();
      const btn = document.getElementById('saveBtn');
      const msg = document.getElementById('smsg');
      btn.disabled = true;
      msg.className = 'msg';
      msg.textContent = 'Saving & testing on Fire TV...';
      try {
        const res = await fetch('/api/settings', {
          method: 'POST',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({
            seerrUrl: document.getElementById('seerrUrl').value,
            seerrApiKey: document.getElementById('seerrApiKey').value,
            sonarrUrl: document.getElementById('sonarrUrl').value,
            sonarrApiKey: document.getElementById('sonarrApiKey').value,
            radarrUrl: document.getElementById('radarrUrl').value,
            radarrApiKey: document.getElementById('radarrApiKey').value,
          }),
        });
        const data = await res.json();
        msg.className = data.ok && data.seerrOk !== false ? 'msg ok' : 'msg err';
        msg.textContent = data.message || data.error || 'Done';
      } catch (err) {
        msg.className = 'msg err';
        msg.textContent = 'Error: ' + err;
      } finally {
        btn.disabled = false;
      }
    });
    async function sendTab(index) {
      await fetch('/api/remote', { method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({action:'tab', index}) });
    }
    async function sendSearch() {
      const q = document.getElementById('searchBox').value;
      const msg = document.getElementById('rmsg');
      await fetch('/api/remote', { method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({action:'search', query:q}) });
      msg.className = 'msg ok';
      msg.textContent = 'Sent "' + q + '" to Fire TV!';
    }
    async function sendRefresh() {
      await fetch('/api/remote', { method:'POST', headers:{'Content-Type':'application/json'}, body:JSON.stringify({action:'refresh'}) });
    }
  </script>
</body>
</html>
''';
  }
}

final tvCompanionProvider = Provider<TvCompanionServer>((ref) {
  final server = TvCompanionServer(ref);
  ref.onDispose(() {
    unawaited(server.stop());
  });
  return server;
});
