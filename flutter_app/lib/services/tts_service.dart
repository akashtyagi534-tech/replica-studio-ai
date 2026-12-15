import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class VoiceReadAloudService {
  VoiceReadAloudService._();
  static final VoiceReadAloudService instance = VoiceReadAloudService._();

  final FlutterTts _tts = FlutterTts();
  final ValueNotifier<String?> speakingItemId = ValueNotifier<String?>(null);
  bool _initialized = false;

  Future<void> _ensureInit() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.setSpeechRate(kIsWeb ? 0.95 : 0.48);
      await _tts.setVolume(1.0);
      await _tts.setPitch(1.0);
      _tts.setCompletionHandler(() {
        speakingItemId.value = null;
      });
      _tts.setCancelHandler(() {
        speakingItemId.value = null;
      });
      _tts.setErrorHandler((_) {
        speakingItemId.value = null;
      });
    } catch (_) {
      // Safe fallback on headless VM/unit tests without native TTS binding
    }
  }

  /// Strips markdown syntax & URLs so voice playback sounds natural.
  String cleanMarkdownForSpeech(String markdown) {
    var txt = markdown
        .replaceAll(RegExp(r'```[\s\S]*?```'), ' Code snippet generated. ')
        .replaceAll(RegExp(r'https?://\S+'), ' link ')
        .replaceAll(RegExp(r'\[([^\]]+)\]\([^\)]+\)'), r'$1')
        .replaceAll(RegExp(r'[#*_`~>|]'), ' ')
        .replaceAll(RegExp(r'^\s*[-•]\s*', multiLine: true), '. ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (txt.length > 3200) {
      txt = '${txt.substring(0, 3200)}. End of summary.';
    }
    return txt;
  }

  Future<void> toggleSpeak(String itemId, String text) async {
    await _ensureInit();
    if (speakingItemId.value == itemId) {
      await stop();
      return;
    }
    await speak(itemId, text);
  }

  Future<void> speak(String itemId, String rawText) async {
    await _ensureInit();
    final clean = cleanMarkdownForSpeech(rawText);
    if (clean.isEmpty) return;

    try {
      await _tts.stop();
      final hasDevanagari = RegExp(r'[\u0900-\u097F]').hasMatch(clean);
      await _tts.setLanguage(hasDevanagari ? 'hi-IN' : 'en-IN');
      speakingItemId.value = itemId;
      await _tts.speak(clean);
    } catch (_) {
      speakingItemId.value = null;
    }
  }

  Future<void> stop() async {
    speakingItemId.value = null;
    try {
      await _tts.stop();
    } catch (_) {}
  }
}
