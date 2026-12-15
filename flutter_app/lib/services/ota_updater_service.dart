import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import '../models/studio_models.dart';
import 'ota_installer.dart';
import 'vault_storage.dart';
import 'wallet_service.dart';

class OtaUpdaterService {
  static const defaultGitHubOtaUrl =
      'https://raw.githubusercontent.com/akashtyagi534-tech/replica-studio-ai/main/ota_manifest.json';
  static const latestReleaseApiUrl =
      'https://api.github.com/repos/akashtyagi534-tech/replica-studio-ai/releases/latest';

  Future<String> getInstalledAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (info.version.trim().isNotEmpty) {
        return info.version.trim();
      }
    } catch (_) {}
    return '5.2.0';
  }

  /// Returns >0 if [remote] is strictly newer than [installed].
  static int compareSemver(String remote, String installed) {
    List<int> parse(String raw) {
      final cleaned = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
      final parts = cleaned.split('.').map((p) => int.tryParse(p.trim()) ?? 0).toList();
      while (parts.length < 3) {
        parts.add(0);
      }
      return parts.take(3).toList();
    }

    final a = parse(remote);
    final b = parse(installed);
    for (var i = 0; i < 3; i++) {
      if (a[i] != b[i]) return a[i] - b[i];
    }
    return 0;
  }

  /// 2-Way Live OTA Sync: Pulls updated 11-stage rules + config from backend OR GitHub raw ota_manifest.json.
  Future<({
    String version,
    List<SkillStageSpec> skills,
    RemotePublicConfig? config,
    String source,
  })?> syncLiveSkillsAndConfig({
    required String backendUrl,
    String? customOtaUrl,
    required VaultStorage vaultStorage,
    required WalletService walletService,
  }) async {
    final base = backendUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final urlsToTry = <({String url, String source})>[];
    if (base.isNotEmpty) {
      final norm = base.startsWith('http') ? base : 'https://$base';
      urlsToTry.add((url: '$norm/api/ota/skills-manifest', source: 'railway'));
    }
    final custom = (customOtaUrl ?? '').trim();
    if (custom.isNotEmpty) {
      urlsToTry.add((url: custom, source: 'custom_ota'));
    }
    final ts = DateTime.now().millisecondsSinceEpoch;
    urlsToTry.add((url: '$defaultGitHubOtaUrl?ts=$ts', source: 'github_ota'));

    for (final target in urlsToTry) {
      try {
        final res = await http
            .get(Uri.parse(target.url), headers: {'User-Agent': 'ForgePilotAI/5.2'})
            .timeout(const Duration(seconds: 9));
        if (res.statusCode != 200) continue;

        final decoded = jsonDecode(res.body) as Map<String, dynamic>;
        final version = (decoded['manifest_version'] ?? '5.2.0').toString();
        final rawSkills = (decoded['skills'] as List?) ?? const [];
        final skills = rawSkills
            .whereType<Map<String, dynamic>>()
            .map(SkillStageSpec.fromJson)
            .toList();

        if (skills.isNotEmpty) {
          await vaultStorage.saveOtaSkills(skills, version);
        }

        RemotePublicConfig? parsedCfg;
        if (decoded['config'] is Map<String, dynamic>) {
          parsedCfg = RemotePublicConfig.fromJson(decoded['config'] as Map<String, dynamic>);
          await walletService.saveCachedConfig(parsedCfg);
        }

        return (
          version: version,
          skills: skills.isNotEmpty ? skills : kDefault11Stages,
          config: parsedCfg,
          source: target.source,
        );
      } catch (_) {
        // Fallback smoothly to next OTA source
      }
    }
    return null;
  }

  /// Checks GitHub Releases `/latest` and compares tag_name against installed `package_info_plus` version.
  Future<AppReleaseUpdateInfo?> checkForApkUpdate({String? overrideInstalledVersion}) async {
    final installed = overrideInstalledVersion ?? await getInstalledAppVersion();
    try {
      final res = await http
          .get(
            Uri.parse(latestReleaseApiUrl),
            headers: const {
              'Accept': 'application/vnd.github+json',
              'User-Agent': 'ForgePilotAI-Updater/5.2',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final tagName = (json['tag_name'] ?? '').toString().trim();
      if (tagName.isEmpty) return null;
      final cleanVer = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      if (compareSemver(cleanVer, installed) <= 0) {
        return null;
      }

      final assets = (json['assets'] as List?) ?? const [];
      String apkUrl = '';
      String apkName = '';
      int apkSize = 0;
      for (final item in assets) {
        if (item is Map<String, dynamic>) {
          final name = (item['name'] ?? '').toString();
          if (name.toLowerCase().endsWith('.apk')) {
            apkName = name;
            apkUrl = (item['browser_download_url'] ?? '').toString();
            apkSize = (item['size'] as num?)?.toInt() ?? 0;
            break;
          }
        }
      }
      if (apkUrl.isEmpty) return null;

      return AppReleaseUpdateInfo(
        tagName: tagName,
        version: cleanVer,
        releaseNotes: (json['body'] ?? 'Includes latest ForgePilot AI features and fixes.').toString(),
        apkUrl: apkUrl,
        apkName: apkName,
        apkSizeBytes: apkSize,
        htmlUrl: (json['html_url'] ?? 'https://github.com/akashtyagi534-tech/replica-studio-ai/releases').toString(),
      );
    } catch (_) {
      return null;
    }
  }

  Future<String> downloadAndInstallUpdate(
    AppReleaseUpdateInfo release, {
    required void Function(double progress, String label) onProgress,
  }) {
    return downloadAndLaunchApkUpdate(
      apkUrl: release.apkUrl,
      version: release.version,
      onProgress: onProgress,
    );
  }
}
