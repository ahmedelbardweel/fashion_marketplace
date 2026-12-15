import 'package:flutter_tts/flutter_tts.dart';
import 'package:flutter/foundation.dart';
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
  bool _english = false;
  int _generation = 0;

  Future<bool> _reconnect(int generation) async {
    if (kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        _closed ||
        generation != _generation) {
      return false;
    }
    try {
      final engines = await _tts.getEngines as List;
      if (engines.isEmpty || _closed || generation != _generation) return false;
      final preferred = await _tts.getDefaultEngine;
      final engine = engines.contains(preferred) ? preferred : engines.first;
      if (_closed || generation != _generation) return false;
      // flutter_tts completes without returning the Android status code.
      // Verify language availability on the newly bound engine in _select.
      await _tts
          .setEngine(engine.toString())
          .timeout(const Duration(seconds: 3));
      return !_closed && generation == _generation;
    } catch (_) {
      return false;
    }
  }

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
    _english = english;
    final generation = _generation;
    try {
      if (await _select(english)) return true;
    } catch (_) {
      // Android may reclaim the speech service while a model is running.
    }
    if (!await _reconnect(generation)) return false;
    return _select(english);
  }

  Future<bool> _select(bool english) async {
    await _tts.awaitSpeakCompletion(true);
    final preferFemale = AppColors.isWomen;
    await _tts.setSpeechRate(english ? 0.48 : 0.50);
    await _tts.setPitch(english ? 1.0 : (preferFemale ? 1.04 : 0.97));

    final prefix = english ? 'en' : 'ar';
    final matches = <String>[];
    try {
      final languages = await _tts.getLanguages;
      if (languages is Iterable) {
        matches.addAll(
          languages
              .map((v) => v.toString().replaceAll('_', '-'))
              .where((l) => l.toLowerCase().split('-').first == prefix),
        );
      }
    } catch (_) {
      // Some engines can select locales without enumerating them.
    }
    matches.addAll(
      english
          ? ['en-US', 'en-GB', 'en']
          : ['ar-PS', 'ar-JO', 'ar-EG', 'ar-SA', 'ar'],
    );
    if (!english) {
      matches.sort((a, b) => _localeRank(a).compareTo(_localeRank(b)));
    }
    var selected = false;
    for (final locale in matches.toSet().take(12)) {
      if (_closed) return false;
      try {
        final ok = await _tts.setLanguage(locale);
        if (ok == 1 || ok == true) {
          selected = true;
          break;
        }
      } catch (_) {
        continue;
      }
    }
    if (!selected || _closed) return false;
    List available;
    try {
      available = (await _tts.getVoices) as List? ?? const [];
    } catch (_) {
      return !_closed;
    }
    final voices = available
        .whereType<Map>()
        .where(
          (v) =>
              (v['locale'] ?? '').toString().toLowerCase().startsWith(prefix) &&
              !(v['features'] ?? '').toString().contains('notInstalled'),
        )
        .toList();

    if (voices.isNotEmpty && !_closed) {
      int scoreVoice(Map v) {
        final locale = (v['locale'] ?? '').toString().toLowerCase();
        final name = (v['name'] ?? '').toString().toLowerCase();
        final gender = (v['gender'] ?? '').toString().toLowerCase();
        var score = v['network_required'].toString() == '1' ? -300 : 0;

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
    final generation = _generation;
    try {
      if (await _tts.speak(clean) != 0) return;
    } catch (_) {
      // Retry once after reconnecting, unless the user interrupted playback.
    }
    if (_closed || generation != _generation) return;
    if (!await _reconnect(generation) || !await _select(_english)) {
      throw StateError('Voice unavailable');
    }
    if (_closed || generation != _generation) return;
    if (await _tts.speak(clean) == 0) throw StateError('Voice unavailable');
  }

  @override
  Future<void> stopSpeaking() async {
    _generation++;
    try {
      await _tts.stop();
    } catch (_) {
      // A disconnected speech service must not block a new text request.
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    await _speech.cancelListening();
    await stopSpeaking();
  }
}
