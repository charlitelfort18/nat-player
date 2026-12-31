import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/models/server_config.dart';
import '../../core/providers/jellyfin_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../widgets/focusable_card.dart';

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
    Color(0xFFF59E0B),
    Color(0xFFEC4899),
  ];

  Future<void> _showAddProfileDialog(ServerConfig config) async {
    final userCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String? error;
    var loading = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: NatColors.surface,
          title: const Text('Add Profile'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Sign in with another family member\'s account on your server so they get their own Continue Watching & My List.',
                style: TextStyle(fontSize: 13, color: NatColors.textSecondary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: userCtrl,
                decoration: const InputDecoration(labelText: 'Username'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: passCtrl,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Password'),
              ),
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: const TextStyle(color: NatColors.danger, fontSize: 12),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: loading
                  ? null
                  : () async {
                      setDialogState(() {
                        loading = true;
                        error = null;
                      });
                      try {
                        await ref.read(sessionProvider.notifier).addProfile(
                              username: userCtrl.text.trim(),
                              password: passCtrl.text,
                              switchImmediately: false,
                            );
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                'Added "${userCtrl.text.trim()}"! Tap their avatar anytime to switch.',
                              ),
                            ),
                          );
                        }
                      } catch (e) {
                        setDialogState(() {
                          loading = false;
                          error = 'Sign in failed: $e';
                        });
                      }
                    },
              child: loading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Add Profile'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    if (config == null) return const SizedBox.shrink();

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
      appBar: AppBar(title: const Text('Profiles')),
      body: Center(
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
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tap a profile to switch, or add another family member.',
                  style: TextStyle(color: NatColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 28),
                Wrap(
                  spacing: 22,
                  runSpacing: 22,
                  alignment: WrapAlignment.center,
                  children: [
                    for (var i = 0; i < profiles.length; i++)
                      _ProfileTile(
                        name: profiles[i].username,
                        color: _avatarColors[i % _avatarColors.length],
                        isActive: profiles[i].userId == config.jellyfinUserId,
                        onTap: () async {
                          await ref
                              .read(sessionProvider.notifier)
                              .switchProfile(profiles[i]);
                          ref.invalidate(homeFeedProvider);
                          if (context.mounted) Navigator.of(context).pop();
                        },
                        onLongPress: profiles[i].userId == config.jellyfinUserId
                            ? null
                            : () async {
                                await ref
                                    .read(sessionProvider.notifier)
                                    .removeProfile(profiles[i].userId);
                              },
                      ),
                    _AddProfileTile(
                      onTap: () => _showAddProfileDialog(config),
                    ),
                  ],
                ),
              ],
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
    this.onLongPress,
  });

  final String name;
  final Color color;
  final bool isActive;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 112,
      child: Column(
        children: [
          FocusableCard(
            borderRadius: 14,
            onTap: onTap,
            onLongPress: onLongPress,
            child: Container(
              width: 104,
              height: 104,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [color, color.withValues(alpha: 0.65)],
                ),
                border: isActive
                    ? Border.all(color: Colors.white, width: 2.5)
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
                color: NatColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Add Profile',
            style: TextStyle(
              color: NatColors.textSecondary,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}
