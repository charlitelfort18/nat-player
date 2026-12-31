import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/seerr_api.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _seerrUrlCtrl = TextEditingController();
  final _seerrApiKeyCtrl = TextEditingController();
  bool _testingSeerr = false;
  bool _initialized = false;

  @override
  void dispose() {
    _seerrUrlCtrl.dispose();
    _seerrApiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSeerrSettings() async {
    final config = ref.read(sessionProvider).asData?.value;
    if (config == null) return;

    setState(() => _testingSeerr = true);
    final url = _seerrUrlCtrl.text.trim();
    final key = _seerrApiKeyCtrl.text.trim();

    final updated = config.copyWith(
      seerrUrl: url,
      seerrApiKey: key,
    );
    await ref.read(sessionProvider.notifier).updateConfig(updated);
    ref.invalidate(seerrDiscoverProvider);
    ref.invalidate(seerrRequestsProvider);

    var ok = false;
    if (updated.isSeerrConfigured) {
      ok = await SeerrApi.fromConfig(updated).testConnection();
    }

    if (mounted) {
      setState(() => _testingSeerr = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            !updated.isSeerrConfigured
                ? 'Seerr cleared.'
                : (ok
                    ? 'Connected to Seerr successfully!'
                    : 'Saved Seerr settings, but connection test failed. Check URL/API key.'),
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(sessionProvider).asData?.value;
    if (config == null) return const SizedBox.shrink();

    if (!_initialized) {
      _initialized = true;
      _seerrUrlCtrl.text = config.seerrUrl;
      _seerrApiKeyCtrl.text = config.seerrApiKey;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: NatColors.accent,
                child: Icon(Icons.person_rounded, color: Colors.white),
              ),
              title: Text(
                config.jellyfinUsername,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${config.jellyfinServerName} · ${config.normalizedJellyfinUrl}',
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Seerr Integration Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        color: NatColors.seerrPurple,
                      ),
                      const SizedBox(width: 10),
                      const Text(
                        'Seerr Integration',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: (config.isSeerrConfigured
                                  ? NatColors.success
                                  : NatColors.textSecondary)
                              .withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          config.isSeerrConfigured
                              ? 'Connected'
                              : 'Not Configured',
                          style: TextStyle(
                            color: config.isSeerrConfigured
                                ? NatColors.success
                                : NatColors.textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _seerrUrlCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Seerr / Jellyseerr URL',
                      hintText: 'https://seerr.yourdomain.com',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _seerrApiKeyCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Seerr API Key',
                      hintText: 'Found in Seerr Settings → General',
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    onPressed: _testingSeerr ? null : _saveSeerrSettings,
                    child: _testingSeerr
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Save & Test Seerr'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),

          // Playback & Layout Preferences
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Prefer Direct Play (libmpv)'),
                  subtitle: const Text(
                    'Play MKV/HEVC/AC3/DTS/ASS natively without server transcoding',
                  ),
                  value: config.preferDirectPlay,
                  onChanged: (val) => ref
                      .read(sessionProvider.notifier)
                      .updateConfig(config.copyWith(preferDirectPlay: val)),
                ),
                const Divider(height: 1, color: NatColors.border),
                ListTile(
                  title: const Text('Interface Layout'),
                  subtitle: Text(
                    config.forceTvMode == null
                        ? 'Auto (Fire TV on widescreen Android, Touch on iOS)'
                        : (config.forceTvMode!
                            ? 'Fire TV (10-foot D-pad Rail)'
                            : 'Mobile / Tablet (Bottom Tabs)'),
                  ),
                  trailing: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'auto', label: Text('Auto')),
                      ButtonSegment(value: 'tv', label: Text('TV')),
                      ButtonSegment(value: 'mobile', label: Text('Touch')),
                    ],
                    selected: {
                      if (config.forceTvMode == null)
                        'auto'
                      else if (config.forceTvMode!)
                        'tv'
                      else
                        'mobile',
                    },
                    onSelectionChanged: (sel) {
                      final choice = sel.first;
                      if (choice == 'auto') {
                        ref.read(sessionProvider.notifier).updateConfig(
                              config.copyWith(clearForceTvMode: true),
                            );
                      } else {
                        ref.read(sessionProvider.notifier).updateConfig(
                              config.copyWith(forceTvMode: choice == 'tv'),
                            );
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: NatColors.danger,
              side: const BorderSide(color: NatColors.danger),
            ),
            onPressed: () => ref.read(sessionProvider.notifier).signOut(),
            icon: const Icon(Icons.logout_rounded),
            label: const Text('Sign Out & Switch Server'),
          ),
        ],
      ),
    );
  }
}
