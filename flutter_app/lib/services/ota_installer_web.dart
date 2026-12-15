import 'package:url_launcher/url_launcher.dart';

Future<String> downloadAndLaunchApkUpdate({
  required String apkUrl,
  required String version,
  required void Function(double progress, String label) onProgress,
}) async {
  onProgress(1.0, 'Opening release download in browser...');
  final uri = Uri.tryParse(apkUrl);
  if (uri != null) {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
  return 'opened_browser';
}
