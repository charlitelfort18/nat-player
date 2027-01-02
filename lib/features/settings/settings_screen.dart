import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../app/theme.dart';
import '../../core/providers/seerr_providers.dart';
import '../../core/providers/session_provider.dart';
import '../../core/services/app_logger.dart';
import '../../core/services/arr_api.dart';
import '../../core/services/jellyfin_realtime.dart';
import '../../core/services/seerr_api.dart';
import '../../core/services/tv_companion_server.dart';
import '../../core/services/update_service.dart';
import '../../widgets/tv_text_field.dart';
import '../auth/profile_picker_screen.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _seerrUrlCtrl = TextEditingController();
  final _seerrApiKeyCtrl = TextEditingController();
  final _sonarrUrlCtrl = TextEditingController();
  final _sonarrApiKeyCtrl = TextEditingController();
  final _radarrUrlCtrl = TextEditingController();
  final _radarrApiKeyCtrl = TextEditingController();
  final _updateService = UpdateService();

  bool _testingSeerr = false;
  bool _savingArr = false;
  bool _initialized = false;

  bool _checkingUpdate = false;
  bool _downloadingUpdate = false;
  double _downloadProgress = 0;
  AppUpdateInfo? _updateInfo;
  String? _updateError;

  static const _languageOptions = <(String, String)>[
    ('', 'Original / Default'),
    ('eng', 'English'),
    ('kor', 'Korean'),
    ('fre', 'French'),
    ('spa', 'Spanish'),
    ('jpn', 'Japanese'),
  ];

  static const _subtitleOptions = <(String, String)>[
    ('eng', 'English'),
    ('fre', 'French'),
    ('spa', 'Spanish'),
    ('kor', 'Korean'),
    ('off', 'Off'),
  ];

  @override
  void dispose() {
    _seerrUrlCtrl.dispose();
    _seerrApiKeyCtrl.dispose();
    _sonarrUrlCtrl.dispose();
    _sonarrApiKeyCtrl.dispose();
    _radarrUrlCtrl.dispose();
    _radarrApiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveSeerrSettings() async {
    final config = ref.read(sessionProvider).asData?.value;
    if (config == null) return;

    setState(() => _testingSeerr = true);
    final updated = config.copyWith(
      seerrUrl: _seerrUrlCtrl.text.trim(),
      seerrApiKey: _seerrApiKeyCtrl.text.trim(),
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
                ? 'Request server cleared.'
                : (ok
                    ? 'Connected to Seerr successfully!'
                    : 'Saved settings, but connection test failed. Check URL/API key.'),
          ),
        ),
      );
    }
  }

  Future<void> _saveArrSettings() async {
    final config = ref.read(sessionProvider).asData?.value;
    if (config == null) return;

    setState(() => _savingArr = true);
    final updated = config.copyWith(
      sonarrUrl: _sonarrUrlCtrl.text.trim(),
      sonarrApiKey: _sonarrApiKeyCtrl.text.trim(),
      radarrUrl: _radarrUrlCtrl.text.trim(),
      radarrApiKey: _radarrApiKeyCtrl.text.trim(),
    );
    await ref.read(sessionProvider.notifier).updateConfig(updated);
    ref.invalidate(arrQueueProvider);
    ref.invalidate(arrDiskSpaceProvider);

    if (mounted) {
      setState(() => _savingArr = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Saved Sonarr & Radarr settings!')),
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
          _updateError = 'Could not check for updates: $e';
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

  Future<void> _openPhoneCompanionQr() async {
    final companion = ref.read(tvCompanionProvider);
    final url = await companion.ensureStarted();
    if (!mounted) return;
    if (url == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Could not determine Fire TV local Wi-Fi IP address.'),
        ),
      );
      return;
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: NatColors.surface,
        title: const Text(
          'Edit Settings & Control from iPhone',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 440,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: QrImageView(
                  data: url,
                  size: 150,
                  backgroundColor: Colors.white,
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Scan with your iPhone camera (same Wi-Fi):',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '• Paste Seerr, Sonarr & Radarr URLs and API keys\n• Search movies & shows with your phone keyboard\n• Jump between TV tabs with 1 tap',
                      style: TextStyle(
                        color: NatColors.textSecondary,
                        fontSize: 12.5,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      url,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.white70,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            autofocus: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(sessionProvider, (_, next) {
      final updated = next.asData?.value;
      if (updated != null && mounted) {
        if (_seerrUrlCtrl.text != updated.seerrUrl) {
          _seerrUrlCtrl.text = updated.seerrUrl;
        }
        if (_seerrApiKeyCtrl.text != updated.seerrApiKey) {
          _seerrApiKeyCtrl.text = updated.seerrApiKey;
        }
        if (_sonarrUrlCtrl.text != updated.sonarrUrl) {
          _sonarrUrlCtrl.text = updated.sonarrUrl;
        }
        if (_sonarrApiKeyCtrl.text != updated.sonarrApiKey) {
          _sonarrApiKeyCtrl.text = updated.sonarrApiKey;
        }
        if (_radarrUrlCtrl.text != updated.radarrUrl) {
          _radarrUrlCtrl.text = updated.radarrUrl;
        }
        if (_radarrApiKeyCtrl.text != updated.radarrApiKey) {
          _radarrApiKeyCtrl.text = updated.radarrApiKey;
        }
      }
    });

    final config = ref.watch(sessionProvider).asData?.value;
    if (config == null) return const SizedBox.shrink();

    if (!_initialized) {
      _initialized = true;
      _seerrUrlCtrl.text = config.seerrUrl;
      _seerrApiKeyCtrl.text = config.seerrApiKey;
      _sonarrUrlCtrl.text = config.sonarrUrl;
      _sonarrApiKeyCtrl.text = config.sonarrApiKey;
      _radarrUrlCtrl.text = config.radarrUrl;
      _radarrApiKeyCtrl.text = config.radarrApiKey;
    }

    final diskAsync = config.adminMode && config.hasArrConfigured
        ? ref.watch(arrDiskSpaceProvider)
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Active Profile + Switch Profile
          Card(
            child: ListTile(
              leading: CircleAvatar(
                backgroundColor: NatColors.netflixRed,
                child: Text(
                  config.jellyfinUsername.isEmpty
                      ? 'U'
                      : config.jellyfinUsername[0].toUpperCase(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              title: Text(
                config.jellyfinUsername,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(config.jellyfinServerName),
              trailing: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const ProfilePickerScreen(),
                  ),
                ),
                child: const Text('Switch Profile'),
              ),
            ),
          ),
          if (Platform.isAndroid) ...[
            const SizedBox(height: 16),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(
                  children: [
                    const Icon(
                      Icons.qr_code_2_rounded,
                      size: 34,
                      color: NatColors.netflixRed,
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Edit Settings & Control from Phone (QR)',
                            style: TextStyle(
                              fontSize: 15.5,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          SizedBox(height: 3),
                          Text(
                            'Scan with your iPhone to paste Seerr / Sonarr / Radarr URLs & API keys or use your phone keyboard to search.',
                            style: TextStyle(
                              color: NatColors.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    FilledButton.icon(
                      onPressed: _openPhoneCompanionQr,
                      icon: const Icon(Icons.qr_code_rounded, size: 18),
                      label: const Text('Show QR'),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),

          // Preferred Audio & Subtitle Languages (family-friendly!)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Audio & Subtitles',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'Automatically pick your preferred languages when playing movies & shows.',
                    style: TextStyle(
                      color: NatColors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    initialValue: _languageOptions
                            .any((e) => e.$1 == config.preferredAudioLang)
                        ? config.preferredAudioLang
                        : '',
                    decoration: const InputDecoration(
                      labelText: 'Preferred Audio Language',
                    ),
                    items: _languageOptions
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.$1,
                            child: Text(e.$2),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val == null) return;
                      ref.read(sessionProvider.notifier).updateConfig(
                            config.copyWith(preferredAudioLang: val),
                          );
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: _subtitleOptions
                            .any((e) => e.$1 == config.preferredSubtitleLang)
                        ? config.preferredSubtitleLang
                        : 'eng',
                    decoration: const InputDecoration(
                      labelText: 'Preferred Subtitle Language',
                    ),
                    items: _subtitleOptions
                        .map(
                          (e) => DropdownMenuItem(
                            value: e.$1,
                            child: Text(e.$2),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val == null) return;
                      ref.read(sessionProvider.notifier).updateConfig(
                            config.copyWith(preferredSubtitleLang: val),
                          );
                    },
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // Admin Mode Toggle (keeps tech controls hidden from non-tech family members)
          Card(
            child: SwitchListTile(
              title: const Text('Admin & Server Tools'),
              subtitle: const Text(
                'Show 500GB storage meter, Seerr / Sonarr / Radarr setup, 4K requests, and Delete & Unmonitor.',
              ),
              value: config.adminMode,
              onChanged: (v) => ref
                  .read(sessionProvider.notifier)
                  .updateConfig(config.copyWith(adminMode: v)),
            ),
          ),

          if (config.adminMode) ...[
            const SizedBox(height: 16),

            // 500GB Bytesized Storage Meter
            if (diskAsync != null)
              diskAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
                data: (disk) {
                  if (disk == null) return const SizedBox.shrink();
                  final isTight = disk.usedFraction > 0.85;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  Icons.storage_rounded,
                                  color: isTight
                                      ? NatColors.danger
                                      : NatColors.success,
                                ),
                                const SizedBox(width: 10),
                                const Text(
                                  'Server Storage',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: disk.usedFraction,
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(4),
                              color: isTight
                                  ? NatColors.danger
                                  : NatColors.netflixRed,
                              backgroundColor: Colors.white12,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              disk.summary,
                              style: const TextStyle(
                                color: NatColors.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),

            // Cross-Device Sync Card (syncs Seerr / Sonarr / Radarr via your Jellyfin server)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sync Settings Across Devices',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Saving Seerr, Sonarr, or Radarr on your iPhone/iPad automatically stores them on your Jellyfin server so your Firestick pulls them automatically.',
                      style: TextStyle(
                        color: NatColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () async {
                        final ok = await ref
                            .read(sessionProvider.notifier)
                            .syncFromJellyfinServer();
                        final updated = ref.read(sessionProvider).asData?.value;
                        if (ok && updated != null) {
                          _seerrUrlCtrl.text = updated.seerrUrl;
                          _seerrApiKeyCtrl.text = updated.seerrApiKey;
                          _sonarrUrlCtrl.text = updated.sonarrUrl;
                          _sonarrApiKeyCtrl.text = updated.sonarrApiKey;
                          _radarrUrlCtrl.text = updated.radarrUrl;
                          _radarrApiKeyCtrl.text = updated.radarrApiKey;
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                ok
                                    ? 'Synced Seerr, Sonarr & Radarr from your Jellyfin server!'
                                    : 'No synced settings found on Jellyfin yet. Save them on iPhone/iPad first.',
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.cloud_sync_rounded, size: 18),
                      label: const Text('Pull Settings from Jellyfin Server'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Seerr Integration Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Seerr (Discovery & Requests)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TvTextFormField(
                      controller: _seerrUrlCtrl,
                      forceTvMode: config.forceTvMode,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Seerr / Jellyseerr URL',
                        hintText: 'https://seerr.yourdomain.com',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TvTextFormField(
                      controller: _seerrApiKeyCtrl,
                      forceTvMode: config.forceTvMode,
                      decoration: const InputDecoration(
                        labelText: 'Seerr API Key',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _testingSeerr ? null : _saveSeerrSettings,
                      child: _testingSeerr
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save & Test Seerr'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Sonarr & Radarr Integration Card
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Sonarr & Radarr (Live Queue & 500GB Cleanup)',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TvTextFormField(
                      controller: _sonarrUrlCtrl,
                      forceTvMode: config.forceTvMode,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Sonarr URL',
                        hintText: 'https://sonarr.yourdomain.com',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TvTextFormField(
                      controller: _sonarrApiKeyCtrl,
                      forceTvMode: config.forceTvMode,
                      decoration: const InputDecoration(
                        labelText: 'Sonarr API Key',
                      ),
                    ),
                    const SizedBox(height: 14),
                    TvTextFormField(
                      controller: _radarrUrlCtrl,
                      forceTvMode: config.forceTvMode,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Radarr URL',
                        hintText: 'https://radarr.yourdomain.com',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TvTextFormField(
                      controller: _radarrApiKeyCtrl,
                      forceTvMode: config.forceTvMode,
                      decoration: const InputDecoration(
                        labelText: 'Radarr API Key',
                      ),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _savingArr ? null : _saveArrSettings,
                      child: _savingArr
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Text('Save Sonarr & Radarr'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Playback & Layout Preferences
            Card(
              child: Column(
                children: [
                  SwitchListTile(
                    title: const Text('Prefer Direct Play (libmpv)'),
                    subtitle: const Text(
                      'Auto-falls back to transcoding silently if needed',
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
                          ? 'Auto (iPhone, iPad, or Fire TV)'
                          : (config.forceTvMode! ? 'Fire TV' : 'Touch'),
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
            const SizedBox(height: 16),
            const _ConnectionDiagnosticsCard(),
          ],

          const SizedBox(height: 16),

          // App Updates Card
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.system_update_rounded, color: Colors.white),
                      SizedBox(width: 10),
                      Text(
                        'App Updates',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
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
                      color: NatColors.netflixRed,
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
                        onPressed: (_checkingUpdate || _downloadingUpdate)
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
                                content: Text('Copied SideStore source URL!'),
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
          const SizedBox(height: 22),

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

class _ConnectionDiagnosticsCard extends ConsumerStatefulWidget {
  const _ConnectionDiagnosticsCard();

  @override
  ConsumerState<_ConnectionDiagnosticsCard> createState() =>
      _ConnectionDiagnosticsCardState();
}

class _ConnectionDiagnosticsCardState
    extends ConsumerState<_ConnectionDiagnosticsCard> {
  bool _running = false;
  final Map<String, String> _results = {};

  Future<void> _runHealthCheck() async {
    setState(() {
      _running = true;
      _results.clear();
    });
    final config = ref.read(sessionProvider).asData?.value;
    final jfApi = ref.read(jellyfinApiProvider);
    final seerrApi = ref.read(seerrApiProvider);
    final arrApi = ref.read(arrApiProvider);
    final realtime = ref.read(jellyfinRealtimeProvider);

    // 1. Jellyfin API
    if (jfApi == null) {
      _results['Jellyfin'] = 'Not connected';
    } else {
      try {
        final libs = await jfApi.getLibraries();
        _results['Jellyfin'] = 'OK (${libs.length} libraries)';
        AppLogger.instance.log('CHECK', 'Jellyfin OK (${libs.length} libs)');
      } catch (e) {
        _results['Jellyfin'] = 'ERROR: $e';
        AppLogger.instance.log('CHECK', 'Jellyfin ERROR: $e');
      }
    }

    // 2. WebSocket / Auto-Sync
    _results['Real-Time Sync'] = realtime.isWebSocketConnected
        ? 'OK (WebSocket live + 30s backup)'
        : 'Fallback active (30s auto-refresh)${realtime.lastWsError != null ? ' — WS: ${realtime.lastWsError}' : ''}';

    // 3. Seerr
    if (seerrApi == null) {
      _results['Seerr'] = 'Not configured';
    } else {
      final ok = await seerrApi.testConnection();
      _results['Seerr'] = ok ? 'OK (Connected)' : 'ERROR: Check URL / API Key';
      AppLogger.instance.log('CHECK', 'Seerr: ${_results['Seerr']}');
    }

    // 4. Sonarr & Radarr
    if (arrApi == null || config == null) {
      _results['Sonarr / Radarr'] = 'Not configured';
    } else {
      try {
        final q = await arrApi.getCombinedQueue();
        final disk = await arrApi.getDiskSpace();
        _results['Sonarr / Radarr'] =
            'OK (${q.length} active download(s)${disk != null ? ' · ${disk.freeGb.toStringAsFixed(0)} GB free' : ''})';
        AppLogger.instance.log('CHECK', 'Arr: ${_results['Sonarr / Radarr']}');
      } catch (e) {
        _results['Sonarr / Radarr'] = 'ERROR: $e';
        AppLogger.instance.log('CHECK', 'Arr ERROR: $e');
      }
    }

    if (mounted) setState(() => _running = false);
  }

  @override
  Widget build(BuildContext context) {
    final logs = AppLogger.instance.entries;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.health_and_safety_outlined, color: NatColors.success),
                SizedBox(width: 10),
                Text(
                  'Connection Health & Logs',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (_results.isNotEmpty) ...[
              ..._results.entries.map((e) {
                final isErr = e.value.startsWith('ERROR');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        isErr
                            ? Icons.cancel_rounded
                            : Icons.check_circle_rounded,
                        size: 16,
                        color: isErr ? NatColors.danger : NatColors.success,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${e.key}: ${e.value}',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 10),
            ],
            Wrap(
              spacing: 10,
              runSpacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _running ? null : _runHealthCheck,
                  icon: _running
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.network_check_rounded, size: 18),
                  label: const Text('Test All Connections'),
                ),
                OutlinedButton.icon(
                  onPressed: () async {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Refreshing library & requests...'),
                        duration: Duration(seconds: 2),
                      ),
                    );
                    await ref.read(jellyfinRealtimeProvider).manualRefresh();
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Library & requests refreshed!')),
                      );
                    }
                  },
                  icon: const Icon(Icons.refresh_rounded, size: 16),
                  label: const Text('Refresh Library Now'),
                ),
                OutlinedButton.icon(
                  onPressed: () {
                    Clipboard.setData(
                      ClipboardData(text: AppLogger.instance.dump()),
                    );
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Copied diagnostic logs (tokens automatically hidden)!',
                        ),
                      ),
                    );
                  },
                  icon: const Icon(Icons.copy_rounded, size: 16),
                  label: Text('Copy Logs (${logs.length})'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
