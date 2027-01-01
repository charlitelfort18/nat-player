import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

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
      setState(
        () => _error =
            'Enter your Jellyfin server URL first (e.g. http://192.168.1.50:8096).',
      );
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

  /// Wraps a single-line [TextFormField] so Firestick D-pad Up/Down moves
  /// focus smoothly to the adjacent control instead of trapping the cursor.
  Widget _tvTextField({
    required TextEditingController controller,
    required InputDecoration decoration,
    TextInputType? keyboardType,
    TextInputAction textInputAction = TextInputAction.next,
    bool obscureText = false,
    bool autofocus = false,
    String? Function(String?)? validator,
    void Function(String)? onFieldSubmitted,
  }) {
    return Builder(
      builder: (fieldCtx) {
        return Focus(
          skipTraversal: true,
          onFocusChange: (focused) {
            if (focused) {
              Scrollable.ensureVisible(
                fieldCtx,
                alignment: 0.4,
                duration: const Duration(milliseconds: 160),
              );
            }
          },
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) {
              final key = event.logicalKey;
              if (key == LogicalKeyboardKey.arrowDown) {
                if (!FocusScope.of(fieldCtx)
                    .focusInDirection(TraversalDirection.down)) {
                  FocusScope.of(fieldCtx).nextFocus();
                }
                return KeyEventResult.handled;
              }
              if (key == LogicalKeyboardKey.arrowUp) {
                if (!FocusScope.of(fieldCtx)
                    .focusInDirection(TraversalDirection.up)) {
                  FocusScope.of(fieldCtx).previousFocus();
                }
                return KeyEventResult.handled;
              }
            }
            return KeyEventResult.ignored;
          },
          child: TextFormField(
            controller: controller,
            autofocus: autofocus,
            keyboardType: keyboardType,
            textInputAction: textInputAction,
            obscureText: obscureText,
            decoration: decoration,
            validator: validator,
            onFieldSubmitted: onFieldSubmitted,
          ),
        );
      },
    );
  }

  Widget _buildHeader({bool compact = false}) {
    return Row(
      children: [
        Container(
          width: compact ? 38 : 44,
          height: compact ? 38 : 44,
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [NatColors.accent, NatColors.seerrPurple],
            ),
            borderRadius: BorderRadius.circular(11),
          ),
          child: Icon(
            Icons.play_arrow_rounded,
            color: Colors.white,
            size: compact ? 24 : 28,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NAT Player',
                style: TextStyle(
                  fontSize: compact ? 20 : 22,
                  fontWeight: FontWeight.w800,
                  color: NatColors.textPrimary,
                ),
              ),
              const Text(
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
    );
  }

  Widget _buildJellyfinFields({bool dense = false}) {
    final gap = dense ? 10.0 : 14.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tvTextField(
          controller: _jellyfinUrlCtrl,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            isDense: dense,
            labelText: 'Jellyfin Server URL',
            hintText: 'https://jellyfin.yourdomain.com',
            prefixIcon: const Icon(Icons.dns_outlined),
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
        SizedBox(height: gap),
        _tvTextField(
          controller: _usernameCtrl,
          decoration: InputDecoration(
            isDense: dense,
            labelText: 'Username',
            prefixIcon: const Icon(Icons.person_outline),
          ),
          validator: (v) =>
              (v == null || v.trim().isEmpty) ? 'Enter your username' : null,
        ),
        SizedBox(height: gap),
        _tvTextField(
          controller: _passwordCtrl,
          obscureText: true,
          textInputAction: TextInputAction.done,
          decoration: InputDecoration(
            isDense: dense,
            labelText: 'Password',
            prefixIcon: const Icon(Icons.lock_outline),
          ),
          onFieldSubmitted: (_) => _submitCredentials(),
        ),
      ],
    );
  }

  Widget _buildSeerrFields({bool dense = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tvTextField(
          controller: _seerrUrlCtrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            isDense: dense,
            labelText: 'Seerr / Jellyseerr URL (Optional)',
            hintText: 'https://seerr.yourdomain.com',
            prefixIcon: const Icon(Icons.auto_awesome_outlined),
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () =>
                setState(() => _showAdvancedSeerr = !_showAdvancedSeerr),
            icon: Icon(
              _showAdvancedSeerr ? Icons.expand_less : Icons.expand_more,
              size: 18,
            ),
            label: const Text('Use Seerr API Key instead of Jellyfin SSO'),
          ),
        ),
        if (_showAdvancedSeerr) ...[
          const SizedBox(height: 6),
          _tvTextField(
            controller: _seerrApiKeyCtrl,
            textInputAction: TextInputAction.done,
            decoration: InputDecoration(
              isDense: dense,
              labelText: 'Seerr API Key (Optional)',
              hintText: 'Leave blank to sign in with Jellyfin account',
              prefixIcon: const Icon(Icons.key_outlined),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildQuickConnectCard() {
    if (_qcCode == null) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: NatColors.surfaceElevated,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: NatColors.accent, width: 1.5),
      ),
      child: Column(
        children: [
          const Text(
            'Quick Connect Code',
            style: TextStyle(color: NatColors.textSecondary, fontSize: 12),
          ),
          const SizedBox(height: 4),
          Text(
            _qcCode!,
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: 6,
              color: NatColors.accentGlow,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Approve this code in Jellyfin Dashboard → Quick Connect',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: NatColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner() {
    if (_error == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Text(
        _error!,
        style: const TextStyle(color: NatColors.danger, fontSize: 13),
      ),
    );
  }

  Widget _buildSignInButton() {
    return FilledButton(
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
    );
  }

  Widget _buildQuickConnectButton() {
    return OutlinedButton.icon(
      onPressed: _loading ? null : _startQuickConnect,
      icon: const Icon(Icons.qr_code_2_rounded, size: 18),
      label: const Text('Sign in with Quick Connect'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    // Fire TV / Android TV (16:9 540dp height) & wide landscape screens get a
    // compact 2-column layout so nothing is ever cut off at the bottom.
    final useTwoColumnTvLayout = size.width >= 740 && size.height < 720;

    return Scaffold(
      body: SafeArea(
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: useTwoColumnTvLayout ? 32 : 24,
                vertical: useTwoColumnTvLayout ? 14 : 24,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: useTwoColumnTvLayout ? 880 : 480,
                ),
                child: Card(
                  child: Padding(
                    padding: EdgeInsets.all(useTwoColumnTvLayout ? 22 : 28),
                    child: Form(
                      key: _formKey,
                      child: useTwoColumnTvLayout
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _buildHeader(compact: true),
                                const SizedBox(height: 16),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _buildJellyfinFields(dense: true),
                                          const SizedBox(height: 14),
                                          _buildSignInButton(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 24),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          _buildSeerrFields(dense: true),
                                          const SizedBox(height: 12),
                                          _buildQuickConnectButton(),
                                          _buildQuickConnectCard(),
                                          _buildErrorBanner(),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                _buildHeader(),
                                const SizedBox(height: 24),
                                _buildJellyfinFields(),
                                const SizedBox(height: 18),
                                const Divider(color: NatColors.border),
                                const SizedBox(height: 10),
                                _buildSeerrFields(),
                                _buildQuickConnectCard(),
                                _buildErrorBanner(),
                                const SizedBox(height: 22),
                                _buildSignInButton(),
                                const SizedBox(height: 10),
                                _buildQuickConnectButton(),
                              ],
                            ),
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
