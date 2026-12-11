import 'package:flutter_tts/flutter_tts.dart';
import '../search/voice_search_service.dart';
import '../theme/app_design.dart';

abstract interface class AssistantVoice {
  Future<bool> configure(bool english);
  Future<void> listen({
    required bool english,
    required void Function(String, bool) onResult,
    required void Function(String) onStatus,
    required void Function(String) onError,
  });
  Future<void> stopListening();
  Future<void> speak(String text);
  Future<void> stopSpeaking();
  Future<void> close();
}

class DeviceAssistantVoice implements AssistantVoice {
  final FlutterTts _tts = FlutterTts();
  final VoiceSearchService _speech = VoiceSearchService.instance;
  bool _closed = false;

  /// Preferred Arabic locales ordered closest to Palestinian/Levantine speech.
  static const _arabicLocalePriority = <String>[
    'ar-ps',
    'ar-jo',
    'ar-lb',
    'ar-sy',
    'ar-xa',
    'ar-eg',
    'ar-sa',
    'ar',
  ];

  static int _localeRank(String rawLocale) {
    final norm = rawLocale.toLowerCase().replaceAll('_', '-');
    for (var i = 0; i < _arabicLocalePriority.length; i++) {
      final target = _arabicLocalePriority[i];
      if (norm == target || norm.startsWith('$target-')) return i;
    }
    return norm.startsWith('ar') ? _arabicLocalePriority.length : 99;
  }

  static String _prepareForSpeech(String text) {
    return text
        // Drop ".00" so prices sound natural ("191 شيكل" instead of "191 فاصلة صفر صفر")
        .replaceAllMapped(RegExp(r'(\d+)\.00\b'), (match) => match.group(1)!)
        // Remove synthetic product hash IDs like "#89" from spoken output
        .replaceAll(RegExp(r'\s*#\d+\b'), '')
        // Replace middot separators with gentle spoken pauses
        .replaceAll('·', '، ')
        .trim();
  }

  @override
  Future<bool> configure(bool english) async {
    await _tts.awaitSpeakCompletion(true);
    final preferFemale = AppColors.isWomen;
    await _tts.setSpeechRate(english ? 0.48 : 0.50);
    await _tts.setPitch(english ? 1.0 : (preferFemale ? 1.04 : 0.97));

    final languages = ((await _tts.getLanguages) as List? ?? const [])
        .map((v) => v.toString())
        .toList();
    final prefix = english ? 'en' : 'ar';
    final matches = languages
        .where((l) => l.toLowerCase().startsWith(prefix))
        .toList();
    if (matches.isEmpty || _closed) return false;

    if (!english) {
      matches.sort((a, b) => _localeRank(a).compareTo(_localeRank(b)));
    }
    await _tts.setLanguage(matches.first);

    final voices = ((await _tts.getVoices) as List? ?? const [])
        .whereType<Map>()
        .where(
          (v) =>
              (v['locale'] ?? '').toString().toLowerCase().startsWith(prefix),
        )
        .toList();

    if (voices.isNotEmpty && !_closed) {
      int scoreVoice(Map v) {
        final locale = (v['locale'] ?? '').toString().toLowerCase();
        final name = (v['name'] ?? '').toString().toLowerCase();
        final gender = (v['gender'] ?? '').toString().toLowerCase();
        var score = 0;

        if (!english) {
          score += (20 - _localeRank(locale).clamp(0, 20)) * 10;
        }
        // Prefer natural/neural/enhanced voices over older robotic voices
        if (name.contains('neural') ||
            name.contains('wavenet') ||
            name.contains('enhanced') ||
            name.contains('premium') ||
            name.contains('network')) {
          score += 25;
        }
        // Match Men's / Women's brand theme when voice gender metadata exists
        final isFemaleVoice =
            gender.contains('female') ||
            name.contains('female') ||
            name.contains('sana') ||
            name.contains('layla') ||
            name.contains('laila') ||
            name.contains('mariam') ||
            name.contains('ard') ||
            name.contains('are');
        final isMaleVoice =
            gender.contains('male') && !gender.contains('female') ||
            name.contains('-male') ||
            name.contains('majed') ||
            name.contains('tarik') ||
            name.contains('taim') ||
            name.contains('arb');
        if (preferFemale && isFemaleVoice) score += 15;
        if (!preferFemale && isMaleVoice) score += 15;

        return score;
      }

      voices.sort((a, b) => scoreVoice(b).compareTo(scoreVoice(a)));
      final best = voices.first;
      try {
        await _tts.setVoice({
          'name': best['name'].toString(),
          'locale': best['locale'].toString(),
        });
      } catch (_) {
        // Keep selected language default if engine rejects explicit voice map.
      }
    }
    return !_closed;
  }

  @override
  Future<void> listen({
    required bool english,
    required void Function(String, bool) onResult,
    required void Function(String) onStatus,
    required void Function(String) onError,
  }) async {
    if (_closed) return;
    await _speech.cancelListening();
    if (_closed) return;
    await _speech.startListening(
      conversational: true,
      onResult: onResult,
      onStatus: onStatus,
      onError: onError,
      mode: english
          ? VoiceSearchLocaleMode.english
          : VoiceSearchLocaleMode.arabic,
    );
    if (_closed) await _speech.cancelListening();
  }

  @override
  Future<void> stopListening() => _speech.cancelListening();

  @override
  Future<void> speak(String text) async {
    if (_closed) return;
    final clean = _prepareForSpeech(text);
    if (clean.isEmpty) return;
    final result = await _tts.speak(clean);
    if (result == 0) throw StateError('Voice unavailable');
  }

  @override
  Future<void> stopSpeaking() async {
    await _tts.stop();
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _speech.cancelListening();
    await _tts.stop();
  }
}
