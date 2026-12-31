import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/jellyfin_api.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _jellyfinUrlCtrl = TextEditingController();
  final _usernameCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _seerrUrlCtrl = TextEditingController();
  final _seerrApiKeyCtrl = TextEditingController();

  bool _loading = false;
  bool _showAdvancedSeerr = false;
  String? _error;

  // Quick Connect state (great for Firestick remotes)
  String? _qcCode;
  String? _qcSecret;
  Timer? _qcTimer;

  @override
  void dispose() {
    _qcTimer?.cancel();
    _jellyfinUrlCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    _seerrUrlCtrl.dispose();
    _seerrApiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _submitCredentials() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).loginWithCredentials(
            jellyfinUrl: _jellyfinUrlCtrl.text,
            username: _usernameCtrl.text.trim(),
            password: _passwordCtrl.text,
            seerrUrl: _seerrUrlCtrl.text,
            seerrApiKey: _seerrApiKeyCtrl.text,
          );
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Sign in failed: $e');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _startQuickConnect() async {
    final url = _jellyfinUrlCtrl.text.trim();
    if (url.isEmpty || !url.startsWith('http')) {
      setState(() => _error = 'Enter your Jellyfin server URL first (e.g. http://192.168.1.50:8096).');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final storage = ref.read(storageServiceProvider);
      final deviceId = await storage.getOrCreateDeviceId();
      final api = JellyfinApi(baseUrl: url, deviceId: deviceId);
      final qc = await api.initiateQuickConnect();
      if (!mounted) return;
      setState(() {
        _qcCode = qc.code;
        _qcSecret = qc.secret;
        _loading = false;
      });

      _qcTimer?.cancel();
      _qcTimer = Timer.periodic(const Duration(seconds: 3), (timer) async {
        if (!mounted || _qcSecret == null) {
          timer.cancel();
          return;
        }
        try {
          final status = await api.checkQuickConnect(_qcSecret!);
          if (status.authenticated) {
            timer.cancel();
            await ref.read(sessionProvider.notifier).loginWithQuickConnect(
                  jellyfinUrl: url,
                  secret: _qcSecret!,
                  seerrUrl: _seerrUrlCtrl.text,
                  seerrApiKey: _seerrApiKeyCtrl.text,
                );
          }
        } catch (_) {}
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Quick Connect unavailable on this server: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [NatColors.accent, NatColors.seerrPurple],
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: 14),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'NAT Player',
                                    style: TextStyle(
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      color: NatColors.textPrimary,
                                    ),
                                  ),
                                  Text(
                                    'Jellyfin + Seerr for iOS & Fire TV',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: NatColors.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        TextFormField(
                          controller: _jellyfinUrlCtrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Jellyfin Server URL',
                            hintText: 'https://jellyfin.yourdomain.com',
                            prefixIcon: Icon(Icons.dns_outlined),
                          ),
                          validator: (v) {
                            if (v == null || v.trim().isEmpty) {
                              return 'Enter your Jellyfin server URL';
                            }
                            if (!v.trim().startsWith('http://') &&
                                !v.trim().startsWith('https://')) {
                              return 'URL must start with http:// or https://';
                            }
                            return null;
                          },
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _usernameCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Username',
                            prefixIcon: Icon(Icons.person_outline),
                          ),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? 'Enter your username'
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _passwordCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            prefixIcon: Icon(Icons.lock_outline),
                          ),
                          onFieldSubmitted: (_) => _submitCredentials(),
                        ),
                        const SizedBox(height: 18),
                        const Divider(color: NatColors.border),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _seerrUrlCtrl,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Seerr / Jellyseerr URL (Optional)',
                            hintText: 'https://seerr.yourdomain.com',
                            prefixIcon: Icon(Icons.auto_awesome_outlined),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: () => setState(
                              () => _showAdvancedSeerr = !_showAdvancedSeerr,
                            ),
                            icon: Icon(
                              _showAdvancedSeerr
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 18,
                            ),
                            label: const Text('Use Seerr API Key instead of Jellyfin SSO'),
                          ),
                        ),
                        if (_showAdvancedSeerr) ...[
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _seerrApiKeyCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Seerr API Key (Optional)',
                              hintText: 'Leave blank to sign in with Jellyfin account',
                              prefixIcon: Icon(Icons.key_outlined),
                            ),
                          ),
                        ],
                        if (_qcCode != null) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: NatColors.surfaceElevated,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: NatColors.accent),
                            ),
                            child: Column(
                              children: [
                                const Text(
                                  'Quick Connect Code',
                                  style: TextStyle(
                                    color: NatColors.textSecondary,
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _qcCode!,
                                  style: const TextStyle(
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 6,
                                    color: NatColors.accentGlow,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                const Text(
                                  'Approve this code in Jellyfin Dashboard → Quick Connect',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: NatColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 14),
                          Text(
                            _error!,
                            style: const TextStyle(
                              color: NatColors.danger,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        const SizedBox(height: 22),
                        FilledButton(
                          onPressed: _loading ? null : _submitCredentials,
                          child: _loading
                              ? const SizedBox(
                                  height: 20,
                                  width: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Text('Connect & Sign In'),
                        ),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: _loading ? null : _startQuickConnect,
                          icon: const Icon(Icons.qr_code_2_rounded, size: 18),
                          label: const Text('Sign in with Quick Connect'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
