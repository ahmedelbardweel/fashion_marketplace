import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../../config/supabase_config.dart';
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

/// Hybrid Palestinian Arabic & English voice engine:
/// 1) Primary: Cloud Gemini Flash TTS (`assistant-tts` Supabase Edge Function)
///    for ultra-natural, human Palestinian/Levantine speech (with zero-cost
///    replay cache & automatic quota cooldown).
/// 2) Instant Fallback: Upgraded on-device Neural TTS (unlocking Google Neural
///    Network voices + smart Palestinian diacritization) whenever quota is hit,
///    network is offline, or `GEMINI_API_KEY` is not yet configured.
class DeviceAssistantVoice implements AssistantVoice {
  static const MethodChannel _audioChannel = MethodChannel(
    'fashion/assistant_audio',
  );

  final FlutterTts _tts = FlutterTts();
  final VoiceSearchService _speech = VoiceSearchService.instance;
  final http.Client _http = http.Client();

  bool _closed = false;
  bool _english = false;
  bool _deviceTtsReady = false;
  int _generation = 0;

  // Replay cache so tapping "اسمع الرد" replays in 0ms with 0 extra API quota.
  String? _cachedKey;
  List<Uint8List>? _cachedWavs;

  // Pre-synthesized first-chunk staging so the chat reply bubble and voice
  // playback start on the exact same instant (0ms gap).
  String? _preparedKey;
  Uint8List? _preparedFirstWav;
  String? _preparedFirstPath;
  Future<Uint8List?>? _preparedSecondFuture;

  // Cooldown timestamp after 429 quota / 503 unconfigured so we don't stall
  // subsequent replies waiting on a rate-limited cloud call.
  static DateTime? _cloudCooldownUntil;

  bool get _supportsNativeAudio =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  bool get _cloudAvailable {
    if (!_supportsNativeAudio) return false;
    final until = _cloudCooldownUntil;
    if (until != null && DateTime.now().isBefore(until)) return false;
    return true;
  }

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

  /// Cleans markdown, product hash IDs, currency symbols, and size codes into
  /// natural spoken text for both Cloud Gemini TTS and device fallback TTS.
  static String _prepareForSpeech(String text, {required bool english}) {
    var out = text
        // Strip markdown emphasis stars/underscores
        .replaceAll('**', '')
        .replaceAll('*', '')
        // Drop ".00" so prices sound natural ("191 شيكل" instead of "191 فاصلة صفر صفر")
        .replaceAllMapped(RegExp(r'(\d+)\.00\b'), (m) => m.group(1)!)
        // Remove synthetic product hash IDs like "#232"
        .replaceAll(RegExp(r'\s*#\d+\b'), '')
        // Replace middot separators with gentle pauses
        .replaceAll('·', '، ')
        .replaceAll('₪', english ? ' shekels ' : ' شيكل ')
        .replaceAll('%', english ? ' percent' : ' بالمية');

    if (!english) {
      out = out
          .replaceAll(RegExp(r'\bXXL\b', caseSensitive: false), 'دبل إكس لارج')
          .replaceAll(RegExp(r'\bXL\b', caseSensitive: false), 'إكس لارج')
          .replaceAll(RegExp(r'\bXS\b', caseSensitive: false), 'إكس سمول')
          .replaceAll(RegExp(r'(?<=\s|^)S(?=\s|$|[،.])'), 'سمول')
          .replaceAll(RegExp(r'(?<=\s|^)M(?=\s|$|[،.])'), 'ميديم')
          .replaceAll(RegExp(r'(?<=\s|^)L(?=\s|$|[،.])'), 'لارج');
    }

    return out.replaceAll(RegExp(r'\s{2,}'), ' ').trim();
  }

  /// Light diacritization applied ONLY for the on-device fallback TTS so
  /// common Palestinian & fashion words are pronounced clearly without garbling.
  static const Map<String, String> _palestinianTashkeel = {
    'بدي': 'بِدّي',
    'بدك': 'بِدَّك',
    'هسا': 'هَسّا',
    'هسّا': 'هَسّا',
    'اشي': 'إِشي',
    'إشي': 'إِشي',
    'مرتب': 'مُرَتَّب',
    'مرتبة': 'مُرَتَّبَة',
    'شيكل': 'شِيكِل',
    'هودي': 'هُودِي',
    'تيشيرت': 'تِيشِيرْت',
    'تيشيرتات': 'تِيشِيرْتَات',
    'جاكيت': 'جَاكِيت',
    'بليزر': 'بْلِيزَر',
    'بنطلون': 'بَنْطَلُون',
    'قميص': 'قَمِيص',
    'قطن': 'قُطُن',
    'أوفرسايز': 'أُوفَرْسَايْز',
    'اوفرسايز': 'أُوفَرْسَايْز',
    'كاجوال': 'كَاجْوَال',
    'متوفر': 'مُتَوَفِّر',
    'متوفرة': 'مُتَوَفِّرَة',
    'مقاس': 'مَقَاس',
    'خامة': 'خَامَة',
    'لقيتلك': 'لَقِيتْلَك',
    'ورجيني': 'وَرْجِينِي',
  };

  static String _applyFallbackTashkeel(String text) {
    var out = text;
    for (final entry in _palestinianTashkeel.entries) {
      out = out.replaceAll(
        RegExp('(?<![\\u0621-\\u064A])${RegExp.escape(entry.key)}(?![\\u0621-\\u064A])'),
        entry.value,
      );
    }
    return out;
  }

  @override
  Future<bool> configure(bool english) async {
    _english = english;
    final generation = _generation;
    var ok = false;
    try {
      ok = await _select(english);
    } catch (_) {
      ok = false;
    }
    if (!ok && await _reconnect(generation)) {
      ok = await _select(english);
    }
    _deviceTtsReady = ok;
    // Cloud Gemini TTS works on Android/iOS even if no local Arabic TTS pack is
    // installed on the device.
    return ok || _supportsNativeAudio;
  }

  Future<bool> _select(bool english) async {
    await _tts.awaitSpeakCompletion(true);
    final preferFemale = AppColors.isWomen;
    await _tts.setSpeechRate(english ? 0.48 : 0.50);
    await _tts.setPitch(english ? 1.0 : (preferFemale ? 1.03 : 0.96));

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
          : ['ar-PS', 'ar-JO', 'ar-LB', 'ar-XA', 'ar-EG', 'ar-SA', 'ar'],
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
        final isNetwork =
            v['network_required'].toString() == '1' ||
            name.contains('network');

        var score = 0;
        if (!english) {
          score += (20 - _localeRank(locale).clamp(0, 20)) * 10;
        }
        // Strongly prefer natural Google Neural / WaveNet / iOS Enhanced voices
        // instead of forcing legacy robotic offline voices.
        if (name.contains('neural') ||
            name.contains('wavenet') ||
            name.contains('enhanced') ||
            name.contains('premium')) {
          score += 40;
        }
        if (isNetwork) {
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
            name.contains('arb') ||
            name.contains('arz');
        if (preferFemale && isFemaleVoice) score += 18;
        if (!preferFemale && isMaleVoice) score += 18;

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

  /// Splits longer replies into at most 2 natural chunks:
  /// - Chunk 1: just the opening sentence (35–135 chars) so Gemini generates
  ///   and starts speaking 2x–3x faster.
  /// - Chunk 2: the remainder, pre-fetched in parallel *while* Chunk 1 plays
  ///   so there is 0ms pause between them while keeping free-tier quota safe.
  static List<String> _splitForFastStart(String text) {
    if (text.length <= 135) return [text];

    final boundaryRe = RegExp(r'[.؟?!\n]');
    int splitAt = -1;
    for (final m in boundaryRe.allMatches(text)) {
      if (m.end >= 30 && m.end <= 145) {
        splitAt = m.end;
        break;
      }
      if (m.end > 145) break;
    }

    // Fallback to Arabic/English comma if the first sentence is very long
    if (splitAt == -1) {
      for (final m in RegExp(r'[،,]').allMatches(text)) {
        if (m.end >= 45 && m.end <= 135) {
          splitAt = m.end;
          break;
        }
      }
    }

    if (splitAt == -1) return [text];
    final first = text.substring(0, splitAt).trim();
    final rest = text.substring(splitAt).trim();
    if (first.isEmpty || rest.isEmpty) return [text];
    return [first, rest];
  }

  Future<Uint8List?> _fetchGeminiWav(
    String text, {
    required bool female,
    required int generation,
  }) async {
    if (!_cloudAvailable || _closed || generation != _generation) return null;
    final token = SupabaseConfig.client.auth.currentSession?.accessToken;
    if (token == null || token.isEmpty) return null;

    final uri = Uri.parse('${SupabaseConfig.url}/functions/v1/assistant-tts');
    try {
      final response = await _http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
              'apikey': SupabaseConfig.anonKey,
            },
            body: jsonEncode({
              'text': text,
              'english': _english,
              'female': female,
            }),
          )
          .timeout(const Duration(seconds: 9));

      if (_closed || generation != _generation) return null;

      if (response.statusCode == 429) {
        _cloudCooldownUntil = DateTime.now().add(const Duration(minutes: 10));
        return null;
      }
      if (response.statusCode == 503) {
        _cloudCooldownUntil = DateTime.now().add(const Duration(minutes: 30));
        return null;
      }
      if (response.statusCode != 200 || response.bodyBytes.length < 64) {
        return null;
      }
      return response.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _playWavBytes(
    Uint8List wavBytes, {
    required String slot,
    required int generation,
  }) async {
    if (_closed || generation != _generation) return true;
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/inshow_tts_$slot.wav');
      await file.writeAsBytes(wavBytes, flush: true);
      if (_closed || generation != _generation) return true;

      final played = await _audioChannel.invokeMethod<bool>('play', {
        'path': file.path,
      });
      if (_closed || generation != _generation) return true;
      return played == true;
    } catch (_) {
      return false;
    }
  }

  void _clearPrepared() {
    _preparedKey = null;
    _preparedFirstWav = null;
    _preparedFirstPath = null;
    _preparedSecondFuture = null;
  }

  /// Pre-fetches the first WAV chunk (and writes it to disk while kicking off
  /// chunk 2 in parallel) BEFORE the reply bubble is shown so text + voice
  /// launch together with 0ms silence.
  Future<void> prepareSpeech(String text) async {
    if (_closed || !_cloudAvailable) return;
    final clean = _prepareForSpeech(text, english: _english);
    if (clean.isEmpty) return;

    final female = AppColors.isWomen;
    final cacheKey = '${_english ? 'en' : 'ar'}:${female ? 'f' : 'm'}:$clean';
    if (_cachedKey == cacheKey &&
        _cachedWavs != null &&
        _cachedWavs!.isNotEmpty) {
      return;
    }

    final generation = _generation;
    final chunks = _splitForFastStart(clean);
    final firstWav = await _fetchGeminiWav(
      chunks.first,
      female: female,
      generation: generation,
    );
    if (_closed || generation != _generation || firstWav == null) return;

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/inshow_tts_a.wav');
      await file.writeAsBytes(firstWav, flush: true);
      if (_closed || generation != _generation) return;

      _preparedKey = cacheKey;
      _preparedFirstWav = firstWav;
      _preparedFirstPath = file.path;
      _preparedSecondFuture = chunks.length > 1
          ? _fetchGeminiWav(chunks[1], female: female, generation: generation)
          : null;
    } catch (_) {
      _clearPrepared();
    }
  }

  /// Attempts high-fidelity Palestinian Arabic / English synthesis via the
  /// Supabase `assistant-tts` Edge Function (Gemini Flash TTS) with 2-chunk
  /// parallel pre-fetching so speech begins quickly and flows seamlessly.
  Future<bool> _trySpeakWithGeminiCloud(String clean, int generation) async {
    if (!_cloudAvailable || _closed || generation != _generation) return false;

    final female = AppColors.isWomen;
    final cacheKey = '${_english ? 'en' : 'ar'}:${female ? 'f' : 'm'}:$clean';

    // Instant 0ms replay from RAM cache (0 API calls)
    if (_cachedKey == cacheKey &&
        _cachedWavs != null &&
        _cachedWavs!.isNotEmpty) {
      for (var i = 0; i < _cachedWavs!.length; i++) {
        if (_closed || generation != _generation) return true;
        final ok = await _playWavBytes(
          _cachedWavs![i],
          slot: i.isEven ? 'a' : 'b',
          generation: generation,
        );
        if (!ok) return false;
      }
      return true;
    }

    final chunks = _splitForFastStart(clean);
    Uint8List? firstWav;
    Future<Uint8List?>? secondFuture;
    bool playedFirst;

    if (_preparedKey == cacheKey &&
        _preparedFirstWav != null &&
        _preparedFirstPath != null) {
      // Zero-latency path: chunk 1 is already synthesized & written to disk!
      firstWav = _preparedFirstWav;
      final readyPath = _preparedFirstPath!;
      secondFuture = _preparedSecondFuture;
      _clearPrepared();
      try {
        final played = await _audioChannel.invokeMethod<bool>('play', {
          'path': readyPath,
        });
        if (_closed || generation != _generation) return true;
        playedFirst = played == true;
      } catch (_) {
        playedFirst = false;
      }
    } else {
      _clearPrepared();
      firstWav = await _fetchGeminiWav(
        chunks.first,
        female: female,
        generation: generation,
      );
      if (_closed || generation != _generation) return true;
      if (firstWav == null) return false;

      if (chunks.length > 1) {
        secondFuture = _fetchGeminiWav(
          chunks[1],
          female: female,
          generation: generation,
        );
      }

      playedFirst = await _playWavBytes(
        firstWav,
        slot: 'a',
        generation: generation,
      );
      if (_closed || generation != _generation) return true;
    }

    if (!playedFirst || firstWav == null) return false;

    if (secondFuture == null) {
      _cachedKey = cacheKey;
      _cachedWavs = [firstWav];
      return true;
    }

    final secondWav = await secondFuture;
    if (_closed || generation != _generation) return true;
    if (secondWav != null) {
      final playedSecond = await _playWavBytes(
        secondWav,
        slot: 'b',
        generation: generation,
      );
      if (_closed || generation != _generation) return true;
      if (playedSecond) {
        _cachedKey = cacheKey;
        _cachedWavs = [firstWav, secondWav];
        return true;
      }
    }

    // If Chunk 2 hit quota/timeout mid-reply, seamlessly finish Chunk 2 via
    // upgraded on-device Neural TTS without repeating Chunk 1.
    await _speakWithDeviceFallback(chunks[1], generation);
    return true;
  }

  Future<void> _speakWithDeviceFallback(String clean, int generation) async {
    if (_closed || generation != _generation) return;
    final spokenFallback = _english ? clean : _applyFallbackTashkeel(clean);
    if (!_deviceTtsReady) {
      _deviceTtsReady = await _select(_english);
    }
    try {
      if (await _tts.speak(spokenFallback) != 0) return;
    } catch (_) {
      // Retry once after reconnecting, unless the user interrupted playback.
    }
    if (_closed || generation != _generation) return;
    if (!await _reconnect(generation) || !await _select(_english)) {
      throw StateError('Voice unavailable');
    }
    _deviceTtsReady = true;
    if (_closed || generation != _generation) return;
    if (await _tts.speak(spokenFallback) == 0) {
      throw StateError('Voice unavailable');
    }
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
    final clean = _prepareForSpeech(text, english: _english);
    if (clean.isEmpty) return;
    final generation = _generation;

    // 1) Primary: Human Palestinian / English voice via Gemini Flash TTS
    if (await _trySpeakWithGeminiCloud(clean, generation)) {
      return;
    }
    if (_closed || generation != _generation) return;

    // 2) Seamless Fallback: Upgraded on-device Neural TTS + Palestinian tashkeel
    await _speakWithDeviceFallback(clean, generation);
  }

  @override
  Future<void> stopSpeaking() async {
    _generation++;
    _clearPrepared();
    if (_supportsNativeAudio) {
      try {
        await _audioChannel.invokeMethod<bool>('stop');
      } catch (_) {}
    }
    try {
      await _tts.stop();
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    _closed = true;
    _generation++;
    _cachedKey = null;
    _cachedWavs = null;
    _http.close();
    await stopListening();
    await stopSpeaking();
  }
}
