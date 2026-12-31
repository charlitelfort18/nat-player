import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.latestTag,
    required this.latestVersion,
    required this.latestBuildNumber,
    required this.hasUpdate,
    this.releaseNotes = '',
    this.apkDownloadUrl,
    this.ipaDownloadUrl,
  });

  final String currentVersion;
  final int currentBuildNumber;
  final String latestTag;
  final String latestVersion;
  final int latestBuildNumber;
  final bool hasUpdate;
  final String releaseNotes;
  final String? apkDownloadUrl;
  final String? ipaDownloadUrl;
}

class UpdateService {
  UpdateService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 12),
                receiveTimeout: const Duration(minutes: 5),
              ),
            );

  static const repoOwner = 'charlitelfort18';
  static const repoName = 'nat-player';
  static const sideStoreSourceUrl =
      'https://github.com/$repoOwner/$repoName/releases/latest/download/apps.json';
  static const _channel = MethodChannel('com.natplayer.nat_player/updater');

  final Dio _dio;

  Future<AppUpdateInfo> checkForUpdate() async {
    final info = await PackageInfo.fromPlatform();
    final currentVersion = info.version;
    final currentBuild = int.tryParse(info.buildNumber) ?? 1;

    final resp = await _dio.get<Map<String, dynamic>>(
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest',
      options: Options(headers: {'Accept': 'application/vnd.github+json'}),
    );

    final data = resp.data ?? const <String, dynamic>{};
    final tag = (data['tag_name'] as String? ?? '').trim();
    final notes = (data['body'] as String? ?? '').trim();
    final assets = (data['assets'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>();

    String? apkUrl;
    String? ipaUrl;
    for (final asset in assets) {
      final name = (asset['name'] as String? ?? '').toLowerCase();
      final url = asset['browser_download_url'] as String?;
      if (name.endsWith('.apk')) apkUrl = url;
      if (name.endsWith('.ipa')) ipaUrl = url;
    }

    final parsed = _parseTag(tag);
    final hasUpdate = isNewerVersion(
      currentVersion: currentVersion,
      currentBuild: currentBuild,
      latestVersion: parsed.version,
      latestBuild: parsed.build,
    );

    return AppUpdateInfo(
      currentVersion: currentVersion,
      currentBuildNumber: currentBuild,
      latestTag: tag,
      latestVersion: parsed.version,
      latestBuildNumber: parsed.build,
      hasUpdate: hasUpdate,
      releaseNotes: notes,
      apkDownloadUrl: apkUrl,
      ipaDownloadUrl: ipaUrl,
    );
  }

  /// Downloads the Fire TV / Android APK and opens the native system installer.
  Future<void> downloadAndInstallApk({
    required String apkUrl,
    required void Function(double progress) onProgress,
  }) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('Direct APK install is only supported on Android/Fire TV.');
    }
    final dir = await getTemporaryDirectory();
    final apkFile = File('${dir.path}/nat-player-update.apk');
    if (await apkFile.exists()) {
      await apkFile.delete();
    }

    await _dio.download(
      apkUrl,
      apkFile.path,
      onReceiveProgress: (received, total) {
        if (total > 0) {
          onProgress((received / total).clamp(0.0, 1.0));
        }
      },
    );

    await _channel.invokeMethod<bool>('installApk', {'filePath': apkFile.path});
  }

  static ({String version, int build}) _parseTag(String tag) {
    final cleaned = tag.startsWith('v') ? tag.substring(1) : tag;
    if (cleaned.contains('+')) {
      final parts = cleaned.split('+');
      return (
        version: parts.first,
        build: int.tryParse(parts.last) ?? 0,
      );
    }
    if (cleaned.startsWith('build-')) {
      final buildNum = int.tryParse(cleaned.replaceFirst('build-', '')) ?? 0;
      return (version: '1.0.0', build: buildNum);
    }
    return (version: cleaned.isEmpty ? '1.0.0' : cleaned, build: 0);
  }

  static bool isNewerVersion({
    required String currentVersion,
    required int currentBuild,
    required String latestVersion,
    required int latestBuild,
  }) {
    final curParts = currentVersion.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final latParts = latestVersion.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final len = curParts.length > latParts.length ? curParts.length : latParts.length;
    for (var i = 0; i < len; i++) {
      final c = i < curParts.length ? curParts[i] : 0;
      final l = i < latParts.length ? latParts[i] : 0;
      if (l != c) return l > c;
    }
    return latestBuild > currentBuild;
  }
}
