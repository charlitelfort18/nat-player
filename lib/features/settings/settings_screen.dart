import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/seerr_api.dart';
import '../../core/services/update_service.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _seerrUrlCtrl = TextEditingController();
  final _seerrApiKeyCtrl = TextEditingController();
  final _updateService = UpdateService();

  bool _testingSeerr = false;
  bool _initialized = false;

  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  double _downloadProgress = 0;
  AppUpdateInfo? _updateInfo;
  String? _updateError;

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

  Future<void> _checkForUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _updateError = null;
    });
    try {
      final info = await _updateService.checkForUpdate();
      if (mounted) {
        setState(() {
          _updateInfo = info;
          _checkingUpdate = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _checkingUpdate = false;
          _updateError =
              'Could not check GitHub Releases. Ensure the repo is public and has a published release.\n$e';
        });
      }
    }
  }

  Future<void> _installFireTvUpdate() async {
    final url = _updateInfo?.apkDownloadUrl;
    if (url == null || url.isEmpty) return;
    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0;
      _updateError = null;
    });
    try {
      await _updateService.downloadAndInstallApk(
        apkUrl: url,
        onProgress: (p) {
          if (mounted) setState(() => _downloadProgress = p);
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() => _updateError = 'Update install failed: $e');
      }
    } finally {
      if (mounted) setState(() => _downloadingUpdate = false);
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
          const SizedBox(height: 18),

          // 1-Tap App Updates Card (Fire TV in-app APK + iOS SideStore Source)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.system_update_rounded, color: NatColors.accentGlow),
                      SizedBox(width: 10),
                      Text(
                        'App Updates',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_updateInfo != null) ...[
                    Text(
                      _updateInfo!.hasUpdate
                          ? 'Update available: ${_updateInfo!.latestTag} (installed: ${_updateInfo!.currentVersion}+${_updateInfo!.currentBuildNumber})'
                          : 'You are up to date (${_updateInfo!.currentVersion}+${_updateInfo!.currentBuildNumber}).',
                      style: TextStyle(
                        color: _updateInfo!.hasUpdate
                            ? NatColors.success
                            : NatColors.textSecondary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_downloadingUpdate) ...[
                    LinearProgressIndicator(
                      value: _downloadProgress > 0 ? _downloadProgress : null,
                      color: NatColors.accent,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Downloading update... ${(_downloadProgress * 100).round()}%',
                      style: const TextStyle(
                        fontSize: 12,
                        color: NatColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (_updateError != null) ...[
                    Text(
                      _updateError!,
                      style: const TextStyle(
                        color: NatColors.danger,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      OutlinedButton.icon(
                        onPressed:
                            (_checkingUpdate || _downloadingUpdate)
                                ? null
                                : _checkForUpdates,
                        icon: _checkingUpdate
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.refresh_rounded, size: 18),
                        label: const Text('Check for Updates'),
                      ),
                      if (Platform.isAndroid &&
                          (_updateInfo?.hasUpdate ?? false) &&
                          (_updateInfo?.apkDownloadUrl?.isNotEmpty ?? false))
                        FilledButton.icon(
                          onPressed:
                              _downloadingUpdate ? null : _installFireTvUpdate,
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Download & Install Update'),
                        ),
                      if (Platform.isIOS)
                        OutlinedButton.icon(
                          onPressed: () {
                            Clipboard.setData(
                              const ClipboardData(
                                text: UpdateService.sideStoreSourceUrl,
                              ),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text(
                                  'Copied SideStore source URL! Paste it in SideStore → Sources → +',
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          label: const Text('Copy SideStore Source URL'),
                        ),
                    ],
                  ),
                ],
              ),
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
