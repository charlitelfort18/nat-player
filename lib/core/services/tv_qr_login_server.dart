import 'dart:convert';
import 'dart:io';

typedef TvQrLoginHandler = Future<String?> Function({
  required String jellyfinUrl,
  required String username,
  required String password,
  required String seerrUrl,
});

/// Temporary local Wi-Fi web server for Fire TV Login.
///
/// Displays a QR code on the TV so the user can scan with their iPhone/iPad
/// camera, paste/autofill their Jellyfin URL + login on their phone in 2
/// seconds, and sign in on Firestick without typing on the TV remote.
class TvQrLoginServer {
  HttpServer? _server;
  String? _url;

  String? get url => _url;

  Future<String?> start({
    required TvQrLoginHandler onSubmit,
    String initialJellyfinUrl = '',
    String initialSeerrUrl = '',
  }) async {
    await stop();
    final ip = await _findLocalIpv4();
    if (ip == null) return null;

    try {
      _server = await HttpServer.bind(InternetAddress.anyIPv4, 8765);
    } catch (_) {
      try {
        _server = await HttpServer.bind(InternetAddress.anyIPv4, 0);
      } catch (_) {
        return null;
      }
    }

    final port = _server!.port;
    _url = 'http://$ip:$port/';

    _server!.listen((req) async {
      try {
        if (req.method == 'GET' && (req.uri.path == '/' || req.uri.path.isEmpty)) {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.html
            ..write(
              _buildHtml(
                initialJellyfinUrl: initialJellyfinUrl,
                initialSeerrUrl: initialSeerrUrl,
              ),
            );
          await req.response.close();
          return;
        }

        if (req.method == 'POST' && req.uri.path == '/login') {
          final body = await utf8.decoder.bind(req).join();
          final json = jsonDecode(body) as Map<String, dynamic>;
          final jfUrl = (json['jellyfinUrl'] as String? ?? '').trim();
          final username = (json['username'] as String? ?? '').trim();
          final password = json['password'] as String? ?? '';
          final seerrUrl = (json['seerrUrl'] as String? ?? '').trim();

          final err = await onSubmit(
            jellyfinUrl: jfUrl,
            username: username,
            password: password,
            seerrUrl: seerrUrl,
          );

          req.response
            ..statusCode = err == null ? HttpStatus.ok : HttpStatus.badRequest
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': err == null, 'error': err}));
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      } catch (e) {
        try {
          req.response
            ..statusCode = HttpStatus.internalServerError
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': false, 'error': '$e'}));
          await req.response.close();
        } catch (_) {}
      }
    });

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

  String _buildHtml({
    required String initialJellyfinUrl,
    required String initialSeerrUrl,
  }) {
    return '''
<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1" />
  <title>NAT Player — Sign In on Fire TV</title>
  <style>
    body { margin:0; font-family:-apple-system,BlinkMacSystemFont,sans-serif; background:#141414; color:#f5f5f5; display:flex; justify-content:center; padding:24px 16px; }
    .card { width:100%; max-width:420px; background:#1c1c1c; border:1px solid #333; border-radius:16px; padding:24px; box-sizing:border-box; }
    .brand { display:flex; align-items:center; gap:12px; margin-bottom:18px; }
    .logo { width:38px; height:38px; border-radius:9px; background:#e50914; display:flex; align-items:center; justify-content:center; font-weight:900; font-size:20px; }
    h1 { font-size:20px; margin:0; }
    p.sub { font-size:13px; color:#a3a3a3; margin:4px 0 0; }
    label { display:block; font-size:12px; color:#a3a3a3; margin:14px 0 6px; font-weight:600; }
    input { width:100%; padding:12px; border-radius:10px; border:1px solid #333; background:#262626; color:#fff; font-size:15px; box-sizing:border-box; }
    input:focus { outline:none; border-color:#e50914; }
    button { width:100%; margin-top:20px; padding:14px; border:none; border-radius:10px; background:#e50914; color:#fff; font-size:16px; font-weight:700; cursor:pointer; }
    button:disabled { opacity:0.6; }
    #msg { margin-top:14px; font-size:14px; text-align:center; }
    .ok { color:#22c55e; font-weight:700; }
    .err { color:#ef4444; }
  </style>
</head>
<body>
  <div class="card">
    <div class="brand">
      <div class="logo">N</div>
      <div>
        <h1>NAT Player</h1>
        <p class="sub">Sign in on your Fire TV from your phone</p>
      </div>
    </div>
    <form id="f">
      <label>Jellyfin Server URL</label>
      <input id="jf" type="url" required placeholder="https://jellyfin.yourdomain.com" value="${_esc(initialJellyfinUrl)}" />
      <label>Username</label>
      <input id="user" type="text" required autocomplete="username" placeholder="Your Jellyfin username" />
      <label>Password</label>
      <input id="pass" type="password" autocomplete="current-password" placeholder="Your Jellyfin password" />
      <label>Seerr / Jellyseerr URL (Optional)</label>
      <input id="seerr" type="url" placeholder="https://seerr.yourdomain.com" value="${_esc(initialSeerrUrl)}" />
      <button id="btn" type="submit">Sign In on Fire TV</button>
      <div id="msg"></div>
    </form>
  </div>
  <script>
    const f = document.getElementById('f');
    const btn = document.getElementById('btn');
    const msg = document.getElementById('msg');
    f.addEventListener('submit', async (e) => {
      e.preventDefault();
      btn.disabled = true;
      msg.className = '';
      msg.textContent = 'Signing in on Fire TV...';
      try {
        const res = await fetch('/login', {
          method: 'POST',
          headers: {'Content-Type': 'application/json'},
          body: JSON.stringify({
            jellyfinUrl: document.getElementById('jf').value,
            username: document.getElementById('user').value,
            password: document.getElementById('pass').value,
            seerrUrl: document.getElementById('seerr').value,
          }),
        });
        const data = await res.json();
        if (data.ok) {
          msg.className = 'ok';
          msg.textContent = 'Connected! Look at your TV.';
        } else {
          msg.className = 'err';
          msg.textContent = data.error || 'Sign in failed.';
          btn.disabled = false;
        }
      } catch (err) {
        msg.className = 'err';
        msg.textContent = 'Could not reach Fire TV: ' + err;
        btn.disabled = false;
      }
    });
  </script>
</body>
</html>
''';
  }
}
