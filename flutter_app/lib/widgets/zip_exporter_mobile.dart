import 'dart:io';
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

Future<String> saveAndShareZipBytes(Uint8List bytes, String fileName) async {
  final dir = await getTemporaryDirectory();
  final safe = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]+'), '-');
  final outPath = '${dir.path}/$safe';
  final file = File(outPath);
  await file.writeAsBytes(bytes, flush: true);
  await Share.shareXFiles(
    [XFile(outPath)],
    subject: safe,
    text: 'Project bundle exported from Replica Studio AI Pro',
  );
  return outPath;
}
