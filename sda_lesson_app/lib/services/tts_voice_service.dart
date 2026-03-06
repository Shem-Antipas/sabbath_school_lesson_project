import 'dart:io';

import 'package:flutter_tts/flutter_tts.dart';

class TtsVoiceService {
  const TtsVoiceService._();

  static Future<void> configureBestVoice(
    FlutterTts tts, {
    required String languageCode,
  }) async {
    final normalized = _normalizeLanguageCode(languageCode);

    if (Platform.isAndroid) {
      try {
        await tts.setEngine('com.google.android.tts');
      } catch (_) {}
    }

    try {
      await tts.setLanguage(normalized);
    } catch (_) {}

    final voices = await _readVoices(tts);
    if (voices.isEmpty) return;

    final best = _pickBestVoice(voices, normalized);
    if (best == null) return;

    try {
      await tts.setVoice({'name': best.name, 'locale': best.locale});
    } catch (_) {}
  }

  static Future<List<_VoiceInfo>> _readVoices(FlutterTts tts) async {
    try {
      final dynamic raw = await tts.getVoices;
      if (raw is! List) return const [];

      final List<_VoiceInfo> parsed = [];
      for (final item in raw) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final name = (map['name'] ?? map['voice'] ?? '').toString().trim();
          final locale = (map['locale'] ?? map['language'] ?? '')
              .toString()
              .trim();
          if (name.isNotEmpty && locale.isNotEmpty) {
            parsed.add(_VoiceInfo(name: name, locale: locale));
          }
        }
      }
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  static _VoiceInfo? _pickBestVoice(
    List<_VoiceInfo> voices,
    String languageCode,
  ) {
    final String normalizedTarget = _normalizeLanguageCode(
      languageCode,
    ).toLowerCase();
    final String targetLang = normalizedTarget.split('-').first;

    int scoreFor(_VoiceInfo v) {
      final name = v.name.toLowerCase();
      final locale = v.locale.toLowerCase();

      int score = 0;
      if (locale == normalizedTarget) score += 100;
      if (locale.startsWith(targetLang)) score += 80;
      if (name.contains(targetLang)) score += 25;

      const naturalKeywords = <String>[
        'neural',
        'wavenet',
        'natural',
        'enhanced',
        'premium',
        'studio',
        'high',
      ];
      for (final k in naturalKeywords) {
        if (name.contains(k)) score += 18;
      }

      const roboticKeywords = <String>['espeak', 'legacy', 'compact'];
      for (final k in roboticKeywords) {
        if (name.contains(k)) score -= 20;
      }

      return score;
    }

    _VoiceInfo? best;
    int bestScore = -9999;
    for (final voice in voices) {
      final score = scoreFor(voice);
      if (score > bestScore) {
        bestScore = score;
        best = voice;
      }
    }
    return best;
  }

  static String _normalizeLanguageCode(String code) {
    final c = code.trim();
    if (c.isEmpty) return 'en-US';
    if (c.contains('_')) return c.replaceAll('_', '-');
    if (c.toLowerCase() == 'en') return 'en-US';
    if (c.toLowerCase() == 'sw') return 'sw-TZ';
    return c;
  }
}

class _VoiceInfo {
  final String name;
  final String locale;

  const _VoiceInfo({required this.name, required this.locale});
}
