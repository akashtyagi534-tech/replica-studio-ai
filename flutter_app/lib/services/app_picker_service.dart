import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../models/studio_models.dart';

class AppPickerService {
  static const _channel = MethodChannel('com.kavach.replicastudio/app_picker');

  Future<List<InstalledAppInfo>> getInstalledApps() async {
    if (kIsWeb) {
      throw UnsupportedError('Installed app extraction is only available on Android devices.');
    }
    final raw = await _channel.invokeMethod<List<dynamic>>('getInstalledApps');
    if (raw == null) return [];
    return raw
        .whereType<Map<dynamic, dynamic>>()
        .map(InstalledAppInfo.fromMap)
        .toList();
  }

  Future<ApkExtractedMetadata> extractApkMetadata(String packageName) async {
    if (kIsWeb) {
      throw UnsupportedError('APK extraction is only available on Android devices.');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'extractApkMetadata',
      {'packageName': packageName},
    );
    if (raw == null) {
      throw Exception('Failed to extract metadata for $packageName');
    }
    return ApkExtractedMetadata.fromMap(raw);
  }

  Future<ApkExtractedMetadata?> pickAndInspectApkFile() async {
    if (kIsWeb) {
      throw UnsupportedError('Local APK file picking is only available on Android devices.');
    }
    final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>('pickAndInspectApkFile');
    if (raw == null) return null;
    return ApkExtractedMetadata.fromMap(raw);
  }

  Future<String> installApkFile(String filePath) async {
    if (kIsWeb) {
      throw UnsupportedError('Native APK installation is only available on Android devices.');
    }
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      'installApk',
      {'filePath': filePath},
    );
    return (res?['status'] ?? 'launched').toString();
  }
}
