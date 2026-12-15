import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'app_picker_service.dart';

Future<String> downloadAndLaunchApkUpdate({
  required String apkUrl,
  required String version,
  required void Function(double progress, String label) onProgress,
}) async {
  final client = http.Client();
  try {
    onProgress(0.02, 'Connecting to GitHub Release...');
    final req = http.Request('GET', Uri.parse(apkUrl));
    req.headers['User-Agent'] = 'ForgePilotAI-Updater/5.2';
    final streamed = await client.send(req).timeout(const Duration(seconds: 30));
    if (streamed.statusCode >= 400) {
      throw Exception('Release download failed (HTTP ${streamed.statusCode})');
    }

    final dir = await getTemporaryDirectory();
    final safeVer = version.replaceAll(RegExp(r'[^0-9a-zA-Z._-]+'), '_');
    final outFile = File('${dir.path}/forgepilot_$safeVer.apk');
    if (await outFile.exists()) {
      await outFile.delete();
    }

    final total = streamed.contentLength ?? 0;
    var received = 0;
    final sink = outFile.openWrite();
    try {
      await for (final chunk in streamed.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          final pct = (received / total).clamp(0.0, 0.99);
          final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
          final mbTot = (total / (1024 * 1024)).toStringAsFixed(1);
          onProgress(pct, 'Downloading APK: $mbDone / $mbTot MB (${(pct * 100).round()}%)');
        } else {
          final mbDone = (received / (1024 * 1024)).toStringAsFixed(1);
          onProgress(0.5, 'Downloading APK: $mbDone MB...');
        }
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (received < 100 * 1024) {
      throw Exception('Downloaded APK looks incomplete ($received bytes).');
    }

    onProgress(1.0, 'Launching Android Installer...');
    final status = await AppPickerService().installApkFile(outFile.path);
    return status;
  } finally {
    client.close();
  }
}
