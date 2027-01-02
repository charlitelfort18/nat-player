import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/device_layout.dart';
import '../../app/theme.dart';
import '../../core/models/server_config.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';
import '../../widgets/tv_text_field.dart';

class ProfilePickerScreen extends ConsumerStatefulWidget {
  const ProfilePickerScreen({super.key});

  @override
  ConsumerState<ProfilePickerScreen> createState() =>
      _ProfilePickerScreenState();
}

class _ProfilePickerScreenState extends ConsumerState<ProfilePickerScreen> {
  static const _avatarColors = [
    Color(0xFFE50914),
    Color(0xFF0EA5E9),
    Color(0xFF8B5CF6),
    Color(0xFF10B981),
    Color(0xFFD97706),
    Color(0xFFEC4899),
  ];

  void _openAddProfile(BuildContext context, bool? forceTvMode) {
    // Opaque full-screen route on #141414 so Who's Watching? never bleeds through.
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: const Duration(milliseconds: 140),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (_, _, _) => _AddProfileScreen(forceTvMode: forceTvMode),
        transitionsBuilder: (_, animation, _, child) =>
            FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    if (config == null) return const SizedBox.shrink();
    final isTv = DeviceLayout.isTv(context, forceTvMode: config.forceTvMode);

    final profiles = List<SavedProfile>.from(config.savedProfiles);
    if (!profiles.any((p) => p.userId == config.jellyfinUserId)) {
      profiles.insert(
        0,
        SavedProfile(
          userId: config.jellyfinUserId,
          username: config.jellyfinUsername,
          accessToken: config.jellyfinAccessToken,
        ),
      );
    }

    return Scaffold(
      backgroundColor: NatColors.background,
      // On Fire TV, physical remote Back handles navigation — omit focusable back arrow.
      appBar: isTv
          ? null
          : AppBar(
              backgroundColor: NatColors.background,
              title: const Text('Profiles'),
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "Who's Watching?",
                    style: TextStyle(
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.4,
                      color: NatColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Select a profile to switch, or add another family member.',
                    style: TextStyle(
                      color: NatColors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 28),
                  Wrap(
                    spacing: 24,
                    runSpacing: 24,
                    alignment: WrapAlignment.center,
                    children: [
                      for (var i = 0; i < profiles.length; i++)
                        _ProfileTile(
                          name: profiles[i].username,
                          color: _avatarColors[i % _avatarColors.length],
                          isActive:
                              profiles[i].userId == config.jellyfinUserId,
                          autofocus: isTv && i == 0,
                          onTap: () async {
                            await ref
                                .read(sessionProvider.notifier)
                                .switchProfile(profiles[i]);
                            ref.invalidate(homeFeedProvider);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          onLongPress:
                              profiles[i].userId == config.jellyfinUserId
                                  ? null
                                  : () async {
                                      await ref
                                          .read(sessionProvider.notifier)
                                          .removeProfile(profiles[i].userId);
                                    },
                        ),
                      _AddProfileTile(
                        onTap: () =>
                            _openAddProfile(context, config.forceTvMode),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _AddProfileScreen extends ConsumerStatefulWidget {
  const _AddProfileScreen({this.forceTvMode});

  final bool? forceTvMode;

  @override
  ConsumerState<_AddProfileScreen> createState() => _AddProfileScreenState();
}

class _AddProfileScreenState extends ConsumerState<_AddProfileScreen> {
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _userCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final username = _userCtrl.text.trim();
    if (username.isEmpty) {
      setState(() => _error = 'Please enter a username.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).addProfile(
            username: username,
            password: _passCtrl.text,
            switchImmediately: false,
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Added "$username"! Select their avatar anytime to switch.',
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Sign in failed: $e';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isTv = DeviceLayout.isTv(context, forceTvMode: widget.forceTvMode);
    return Scaffold(
      backgroundColor: NatColors.background,
      appBar: isTv
          ? null
          : AppBar(
              backgroundColor: NatColors.background,
              title: const Text('Add Profile'),
            ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Card(
                color: NatColors.surface,
                child: Padding(
                  padding: const EdgeInsets.all(26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Add Profile',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: NatColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Sign in with another family member\'s account on your server so they get their own Continue Watching & My List.',
                        style: TextStyle(
                          fontSize: 13,
                          color: NatColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 20),
                      TvTextFormField(
                        controller: _userCtrl,
                        autofocus: true,
                        forceTvMode: widget.forceTvMode,
                        decoration: const InputDecoration(
                          labelText: 'Username',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TvTextFormField(
                        controller: _passCtrl,
                        obscureText: true,
                        forceTvMode: widget.forceTvMode,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          prefixIcon: Icon(Icons.lock_outline),
                        ),
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _error!,
                          style: const TextStyle(
                            color: NatColors.danger,
                            fontSize: 13,
                          ),
                        ),
                      ],
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _loading
                                  ? null
                                  : () => Navigator.of(context).pop(),
                              child: const Text('Cancel'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              style: ButtonStyle(
                                backgroundColor: WidgetStateProperty.resolveWith(
                                  (states) {
                                    if (states.contains(WidgetState.focused)) {
                                      return Colors.white;
                                    }
                                    return NatColors.netflixRed;
                                  },
                                ),
                                foregroundColor: WidgetStateProperty.resolveWith(
                                  (states) {
                                    if (states.contains(WidgetState.focused)) {
                                      return NatColors.background;
                                    }
                                    return Colors.white;
                                  },
                                ),
                                side: WidgetStateProperty.resolveWith((states) {
                                  if (states.contains(WidgetState.focused)) {
                                    return const BorderSide(
                                      color: NatColors.netflixRed,
                                      width: 2.5,
                                    );
                                  }
                                  return BorderSide.none;
                                }),
                              ),
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Add Profile'),
                            ),
                          ),
                        ],
                      ),
                    ],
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

class _ProfileTile extends StatelessWidget {
  const _ProfileTile({
    required this.name,
    required this.color,
    required this.isActive,
    required this.onTap,
    this.autofocus = false,
    this.onLongPress,
  });

  final String name;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;
  final bool autofocus;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: Column(
        children: [
          FocusableCard(
            autofocus: autofocus,
            borderRadius: 14,
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                color: color,
                border: isActive
                    ? Border.all(color: NatColors.netflixRed, width: 3)
                    : null,
              ),
              alignment: Alignment.center,
              child: Text(
                name.isEmpty ? 'U' : name[0].toUpperCase(),
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 42,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: isActive ? FontWeight.w800 : FontWeight.w500,
              color: isActive ? Colors.white : NatColors.textSecondary,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

class _AddProfileTile extends StatelessWidget {
  const _AddProfileTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: Column(
        children: [
          FocusableCard(
            borderRadius: 14,
            onTap: onTap,
            child: Container(
              width: 104,
              height: 104,
              color: NatColors.surfaceElevated,
              alignment: Alignment.center,
              child: const Icon(
                Icons.add_rounded,
                size: 42,
                color: NatColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Add Profile',
            style: TextStyle(color: NatColors.textSecondary, fontSize: 14),
          ),
        ],
      ),
    );
  }
}
