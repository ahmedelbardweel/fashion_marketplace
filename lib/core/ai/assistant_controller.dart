import 'package:fashion_marketplace/core/utils/app_haptics.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../features/auth/domain/models/user_role.dart';
import '../../features/customer/domain/models/customer_product.dart';
import 'assistant_catalog.dart';
import 'assistant_cloud.dart';

import 'assistant_intent.dart';
import 'assistant_fast_parser.dart';
import 'assistant_model.dart';
import 'assistant_reply.dart';
import 'assistant_role_guard.dart';
import 'assistant_shop_action.dart';
import 'assistant_voice.dart';
import 'assistant_vocabulary.dart';
import 'outfit_search.dart';

enum ConversationState {
  loading,
  ready,
  listening,
  thinking,
  searching,
  speaking,
  failed,
}

class ConversationMessage {
  const ConversationMessage(this.text, {this.isUser = false});
  final String text;
  final bool isUser;
}

class AssistantController extends ChangeNotifier {
  AssistantController({
    required this.model,
    required AssistantCatalogReader catalog,
    required this.voice,
    required this.english,
    this.cloud,
    AssistantVocabulary? vocabulary,
  }) : catalog = catalog,
       vocabulary =
           vocabulary ??
           (catalog is AssistantCatalog && cloud == null
               ? AssistantVocabulary(catalog.userId, catalog.role.value)
               : null);
  final AssistantVocabulary? vocabulary;
  final AssistantCloudConversation? cloud;
  final List<Map<String, String>> _cloudHistory = [];
  final AssistantModel model;
  final AssistantCatalogReader catalog;
  final AssistantVoice voice;
  final bool english;

  ConversationState state = ConversationState.loading;
  final List<ConversationMessage> messages = [];
  List<CustomerProduct> products = [];
  CustomerProduct? selected;
  AssistantShopAction? pendingShopAction;
  AssistantIntent? lastSearch;
  String transcript = '';
  String partialReply = '';
  String? error;
  String? voiceNotice;
  bool voiceEnabled = true;
  bool quickMode = false;
  bool _voiceAvailable = false;
  late bool _voiceEnglish = english;
  late bool _replyEnglish = english;
  bool _ready = false;
  bool _modelLoaded = false;
  bool _disposed = false;
  bool _initializing = false;
  int _epoch = 0;
  Timer? _speechEnd;
  Timer? _idleModel;
  Future<void>? _releasing;

  void releaseIdleModel() {
    final local = model;
    if (busy || _disposed || !_modelLoaded || local is! LocalAssistantModel) {
      return;
    }
    _modelLoaded = false;
    _releasing = local.unload().catchError((_) {});
  }

  void _scheduleRelease() {
    _idleModel?.cancel();
    if (_modelLoaded && model is LocalAssistantModel && !_disposed) {
      // Keep the local model warm for 90s between messages so normal back-and-forth
      // chat never pays the cold reload penalty on every turn.
      _idleModel = Timer(const Duration(seconds: 90), releaseIdleModel);
    }
  }

  bool get isReady => _ready;
  bool get isDisposed => _disposed;
  bool get busy => const [
    ConversationState.loading,
    ConversationState.thinking,
    ConversationState.searching,
  ].contains(state);
  String label(String ar, String en) => english ? en : ar;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  bool _active(int epoch) => !_disposed && epoch == _epoch;

  Future<void> initialize({bool autoListen = false}) async {
    if (_disposed) return;
    if (_ready) {
      if (autoListen && !busy && state != ConversationState.listening) {
        unawaited(startListening());
      }
      return;
    }
    if (_initializing) return;
    _initializing = true;
    error = null;
    // Mark ready immediately so Quick Talk & Deep Chat open with zero wait;
    // voice configures in milliseconds and the heavy LLM loads lazily only if
    // the user sends the first local turn.
    _ready = true;
    state = ConversationState.ready;
    _notify();
    try {
      try {
        _voiceAvailable = await voice.configure(english);
      } catch (_) {
        _voiceAvailable = false;
      }
      if (!_voiceAvailable && !_disposed) {
        voiceNotice = label(
          'الصوت العربي أو الإنجليزي المطلوب غير متاح. ثبّت صوت اللغة من إعدادات الهاتف؛ الردود النصية متاحة.',
          'The selected voice is unavailable. Install it in your phone settings; text replies remain available.',
        );
      }
    } finally {
      _initializing = false;
      _notify();
    }
    if (_ready &&
        autoListen &&
        !_disposed &&
        state == ConversationState.ready) {
      unawaited(startListening());
    }
  }

  Future<void> startListening() async {
    if (!_ready || busy || _disposed) return;
    final epoch = ++_epoch;
    _speechEnd?.cancel();
    await voice.stopSpeaking();
    if (!_active(epoch)) return;
    transcript = '';
    error = null;
    AppHaptics.medium();
    state = ConversationState.listening;
    _notify();
    try {
      await voice.listen(
        english: english,
        onResult: (text, finalResult) {
          if (!_active(epoch) || state != ConversationState.listening) return;
          transcript = text;
          _notify();
          if (finalResult && text.trim().isNotEmpty) unawaited(send(text));
        },
        onStatus: (status) {
          if (!_active(epoch) || state != ConversationState.listening) return;
          if (status == 'done' || status == 'notListening') {
            _speechEnd?.cancel();
            _speechEnd = Timer(const Duration(milliseconds: 450), () {
              if (!_active(epoch) || state != ConversationState.listening) {
                return;
              }
              if (transcript.trim().isNotEmpty) {
                unawaited(send(transcript));
              } else {
                state = ConversationState.ready;
                _notify();
              }
            });
          }
        },
        onError: (_) {
          if (!_active(epoch) || state != ConversationState.listening) return;
          state = ConversationState.ready;
          error = label(
            'تعذّر سماعك. تأكد من إذن الميكروفون وخدمة التعرف الصوتي، أو اكتب طلبك.',
            'Could not hear you. Check microphone permission and speech recognition, or type your request.',
          );
          _notify();
        },
      );
    } catch (_) {
      if (!_active(epoch)) return;
      state = ConversationState.ready;
      error = label(
        'الميكروفون غير متاح. فعّل إذنه أو اكتب طلبك.',
        'Microphone unavailable. Enable its permission or type your request.',
      );
      _notify();
    }
  }

  Future<void> finishListening() async {
    if (transcript.trim().isNotEmpty) {
      await send(transcript);
    } else {
      await interrupt();
    }
  }

  Future<void> send(String text) async {
    final request = text.trim();
    if (!_ready || busy || _disposed || request.isEmpty) return;
    if (state == ConversationState.listening) AppHaptics.tap();
    if (cloud == null) {
      final ar = RegExp(r'[ء-ي]').allMatches(request).length;
      final en = RegExp('[a-zA-Z]').allMatches(request).length;
      if (ar + en > 1) _replyEnglish = en > ar;
    }
    if (request.length > (cloud != null ? 2000 : 400)) {
      error = label(
        'الطلب طويل جدًا؛ قسّمه إلى رسالتين.',
        'The request is too long; split it into two messages.',
      );
      _notify();
      return;
    }
    final epoch = ++_epoch;
    _speechEnd?.cancel();
    state = ConversationState.thinking;
    error = null;
    transcript = '';
    _add(ConversationMessage(request, isUser: true));
    _notify();
    try {
      await voice.stopListening();
      await voice.stopSpeaking();
      if (!_active(epoch)) return;
      // Enforce strict per-role boundaries & anti-jailbreak rules immediately
      // (independently re-verified server-side in `assistant-chat`).
      final currentCatalog = catalog;
      if (currentCatalog is AssistantCatalog) {
        final blocked = AssistantRoleGuard.evaluate(
          role: currentCatalog.role,
          rawMessage: request,
          english: _replyEnglish,
        );
        if (blocked != null) {
          await _answer(blocked, epoch);
          return;
        }
      }
      if (cloud != null) {
        // 1) Instant 0ms reply for pure greetings/thanks/help (saves quota).
        final quickReply = AssistantFastParser.tryQuickReply(
          request,
          english: _replyEnglish,
        );
        if (quickReply != null) {
          await _answer(quickReply, epoch);
          return;
        }
        final reply = await cloud!.send(
          message: request,
          history: List<Map<String, String>>.from(_cloudHistory),
          productIds: products.map((p) => p.id).toList(),
          selectedId: selected?.id,
          english: english,
        );
        if (!_active(epoch)) return;
        if (reply.products != null) {
          products = List<CustomerProduct>.of(reply.products!);
        }
        if (reply.selectedChanged) selected = reply.selected;
        if (reply.shopAction != null) {
          pendingShopAction = reply.shopAction;
        }
        if (selected != null) {
          products = products
              .map((p) => p.id == selected!.id ? selected! : p)
              .toList();
        }
        _notify();
        // Only the model's public reply enters cloud history. Protected facts
        // appended for local speech below never go back to the free-tier model.
        _cloudHistory.addAll([
          {'role': 'user', 'text': request},
          {'role': 'model', 'text': reply.text},
        ]);
        while (_cloudHistory.length > 12 ||
            _cloudHistory.fold<int>(0, (n, m) => n + m['text']!.length) >
                22000) {
          _cloudHistory.removeRange(0, 2);
        }
        var answer = reply.text;
        if (reply.privateFacts) {
          if (selected != null) {
            answer +=
                '\n${AssistantReply.details(selected!, english: english)}';
          } else if (reply.products?.isNotEmpty == true) {
            answer += '\n${AssistantReply.search(products, english: english)}';
          }
        }
        await _answer(answer, epoch);
        return;
      }
      final words = vocabulary;
      var interpreted = request;
      if (words != null) {
        final command = AssistantVocabulary.normalize(request);
        if (command == 'امسح كلماتي' || command == 'forget my words') {
          final removed = await words.forget();
          if (!_active(epoch)) return;
          if (removed) {
            messages.clear();
            lastSearch = null;
            selected = null;
            products = [];
          }
          await _answer(
            removed
                ? label(
                    'مسحت كلماتك المحفوظة على هالجهاز وبدأنا محادثة جديدة.',
                    'Saved words cleared on this device. Starting a new chat.',
                  )
                : label(
                    'ما قدرت أمسح الكلمات.',
                    'Could not clear saved words.',
                  ),
            epoch,
          );
          return;
        }
        final lesson = AssistantVocabulary.lesson(request);
        if (lesson != null) {
          final (source, target) = lesson;
          state = ConversationState.searching;
          _notify();
          final matches = await catalog.search(AssistantIntent(query: target));
          if (!_active(epoch)) return;
          if (matches.isEmpty) {
            await _answer(
              label(
                'ما لقيت «$target» بالمنتجات المتاحة إلك. جرّب اسم تاني.',
                'No matching products for "$target". Try another name.',
              ),
              epoch,
            );
            return;
          }
          final saved = await words.teach(source, target);
          if (!_active(epoch)) return;
          await _answer(
            saved
                ? label(
                    'تمام، رح أتذكّر على هالجهاز إنك لما تحكي «$source» بتقصد «$target».',
                    'On this device I’ll remember that "$source" means "$target".',
                  )
                : label('ما قدرت أحفظ الكلمة.', 'Could not save that word.'),
            epoch,
          );
          return;
        }
        try {
          interpreted = await words.expand(request);
          if (interpreted.length > 600) interpreted = request;
        } catch (_) {
          // A storage failure must not prevent a normal product search.
        }
        if (!_active(epoch)) return;
      }
      final names = products.map((p) => p.name).toList();
      final quickGreeting = AssistantFastParser.tryQuickReply(
        interpreted,
        english: _replyEnglish,
      );
      if (quickGreeting != null) {
        await _answer(quickGreeting, epoch);
        return;
      }
      final direct = AssistantFastParser.tryParse(
        interpreted,
        previous: lastSearch,
        results: names,
        hasSelection: selected != null,
      );
      if (direct == null && !_modelLoaded) {
        await _releasing;
        if (!_active(epoch)) return;
        await model.load();
        _modelLoaded = true;
        if (!_active(epoch)) {
          _scheduleRelease();
          return;
        }
      }
      final history = _recentHistory();
      final intent =
          direct ??
          await model.understand(
            interpreted,
            previous: lastSearch,
            history: history,
            results: names,
            hasSelection: selected != null,
            quickMode: quickMode,
          );
      if (!_active(epoch)) return;
      switch (intent.action) {
        case AssistantAction.help:
          await _streamAnswer(interpreted, history, epoch);
        case AssistantAction.search:
          state = ConversationState.searching;
          _notify();
          var effective = intent;
          var found = await catalog.search(intent);
          if (!_active(epoch)) return;
          final suggestion = found.isEmpty
              ? words?.correction(intent.query)
              : null;
          if (suggestion != null && suggestion.length <= 100) {
            final retry = AssistantIntent.fromJson({
              ...intent.toJson(),
              'query': suggestion,
            });
            found = await catalog.search(retry);
            if (found.isNotEmpty) effective = retry;
          }
          if (!_active(epoch)) return;
          words?.observe(found.expand((p) => [p.name, p.nameEn ?? '']));
          products = found;
          selected = null;
          lastSearch = effective;
          final showLowStock =
              intent.lowStock &&
              (catalog is! AssistantCatalog ||
                  (catalog as AssistantCatalog).role.value != 'customer');
          final facts = AssistantReply.search(
            found,
            english: _replyEnglish,
            lowStock: showLowStock,
            askFollowUp: !effective.needsRanking,
          );
          final note = effective == intent
              ? ''
              : label(
                  'دوّرت على «${effective.query}» بدل «${intent.query}». ',
                  'Searched for "${effective.query}" instead of "${intent.query}". ',
                );
          final summary = effective.needsRanking
              ? OutfitSearch(
                  effective,
                ).recommendation(found, facts, _replyEnglish)
              : facts;
          await _answer(note + summary, epoch);
        case AssistantAction.details:
          final index = intent.resultIndex - 1;
          final target = intent.resultIndex == 0
              ? selected ?? (products.length == 1 ? products.first : null)
              : index >= 0 && index < products.length
              ? products[index]
              : null;
          if (target == null) {
            await _answer(
              label(
                'أي منتج بتقصد؟ اضغط عليه أو احكيلي الأول أو الثاني من النتائج.',
                'Which product do you mean? Tap it or say first or second from the results.',
              ),
              epoch,
            );
          } else {
            await _details(target.id, intent.field, epoch, intent: intent);
          }
      }
    } catch (e) {
      if (!_active(epoch)) return;
      partialReply = '';
      if (e is AssistantCloudException) {
        debugPrint('[AssistantCloud] failed with code: ${e.code}');
        final isShop =
            catalog is AssistantCatalog &&
            (catalog as AssistantCatalog).role == UserRole.shop;
        final isShopAction = isShop && _isShopManagementPrompt(request);
        const fallbackCodes = {
          'quota_exceeded',
          'daily_limit',
          'timeout',
          'temporarily_unavailable',
          'provider_unavailable',
        };
        if (!isShopAction && fallbackCodes.contains(e.code)) {
          final handled = await _runFallbackSearch(request, epoch);
          if (handled || !_active(epoch)) return;
        }
        error = _cloudError(e.code);
        return;
      }
      if (e is ModelMemoryPressure) {
        final handled = await _runFallbackSearch(request, epoch);
        if (handled || !_active(epoch)) return;
        await _answer(
          _replyEnglish
              ? 'The phone is low on resources. I can still search the catalog directly, for example “black shoes under 300”.'
              : 'موارد الجهاز محدودة هسّا. بقدر أبحث بالمتجر مباشرة، مثلاً «بدي حذاء أسود تحت ٣٠٠ شيكل».',
          epoch,
        );
        return;
      }
      if (cloud == null &&
          e is TimeoutException &&
          state == ConversationState.thinking) {
        model.cancel();
        final handled = await _runFallbackSearch(request, epoch);
        if (handled || !_active(epoch)) return;
        await _answer(
          _replyEnglish
              ? 'The local model took too long. What item or occasion should I search for, and what’s your budget?'
              : 'النموذج تأخّر على هالجهاز. عشان أبحثلك بسرعة، شو القطعة أو المناسبة وقديش ميزانيتك؟',
          epoch,
        );
        return;
      }
      error = e is AssistantAccessException
          ? label(
              'هذه البيانات غير متاحة لحسابك. تحقق من تسجيل الدخول وصلاحياتك.',
              'This data is unavailable to your account. Check your sign-in and permissions.',
            )
          : e is TimeoutException
          ? state == ConversationState.searching
                ? label(
                    'البحث بالمتجر أخذ وقت طويل. جرّب مرة ثانية.',
                    'The catalog took too long to respond. Please retry.',
                  )
                : label(
                    'المساعد المحلي أخذ وقت طويل على هالجهاز. جرّب اسم المنتج والسعر مباشرة.',
                    'The local model timed out on this device. Try a product name and price.',
                  )
          : e is FormatException
          ? label(
              'ما قدرت أفهم الطلب بوضوح. جرّب سؤالًا أقصر أو حدّد المنتج.',
              'I could not interpret the request clearly. Try a shorter question or select a product.',
            )
          : label(
              'تعذّر إكمال الطلب. تحقق من الإنترنت وأعد المحاولة؛ لم أستخدم بيانات قديمة.',
              'Could not complete your request. Check your connection and retry; no stale data was used.',
            );
    } finally {
      if (_active(epoch)) {
        state = ConversationState.ready;
        _scheduleRelease();
        _notify();
      }
    }
  }

  Future<void> selectProduct(CustomerProduct product) async {
    if (!_ready || busy || _disposed) return;
    if (cloud != null) {
      selected = product;
      await send(
        label(
          'احكيلي تفاصيل المنتج المحدد.',
          'Tell me about the selected product.',
        ),
      );
      return;
    }
    final epoch = ++_epoch;
    _speechEnd?.cancel();
    try {
      await voice.stopListening();
      await voice.stopSpeaking();
      if (!_active(epoch)) return;
      await _details(product.id, 'all', epoch);
    } catch (_) {
      if (_active(epoch)) {
        error = label(
          'تعذّر جلب تفاصيل المنتج الحالية. أعد المحاولة.',
          'Could not retrieve current product details. Please retry.',
        );
      }
    } finally {
      if (_active(epoch)) {
        state = ConversationState.ready;
        _notify();
      }
    }
  }

  List<Map<String, String>> _recentHistory() {
    final recent = <Map<String, String>>[];
    var remaining = 650;
    for (final message in messages.reversed.skip(1).take(4)) {
      final text = String.fromCharCodes(message.text.runes.take(200));
      if (text.length > remaining) break;
      remaining -= text.length;
      recent.add({'role': message.isUser ? 'user' : 'assistant', 'text': text});
    }
    return recent.reversed.toList();
  }

  Future<bool> _runFallbackSearch(String rawText, int epoch) async {
    final lower = rawText.toLowerCase();

    // 1) If the user is comparing currently displayed products, answer directly
    //    from the existing results without wiping or replacing them!
    if (products.length >= 2 &&
        RegExp(
          r'(?:قارن|قارنلي|مقارنة|الفرق بين|أيهما أفضل|compare|difference)',
        ).hasMatch(lower)) {
      final first = await catalog.details(products[0].id) ?? products[0];
      final second = await catalog.details(products[1].id) ?? products[1];
      if (!_active(epoch)) return true;
      products = [first, second, ...products.skip(2)];
      final m1 = (first.details['material']?.toString().trim() ?? '');
      final m2 = (second.details['material']?.toString().trim() ?? '');
      final p1 = first.effectivePrice.toStringAsFixed(2);
      final p2 = second.effectivePrice.toStringAsFixed(2);
      final cheaper = first.effectivePrice <= second.effectivePrice
          ? first
          : second;
      final comparison = _replyEnglish
          ? '1) ${first.localizedName}: ₪$p1${m1.isNotEmpty ? ' · Material: $m1' : ''}.\n'
                '2) ${second.localizedName}: ₪$p2${m2.isNotEmpty ? ' · Material: $m2' : ''}.\n'
                'Cheaper option: ${cheaper.localizedName} (₪${cheaper.effectivePrice.toStringAsFixed(2)}).'
          : 'مقارنة سريعة بين أول خيارين:\n'
                '• الأول (${first.localizedName}): السعر $p1 شيكل${m1.isNotEmpty ? ' · الخامة: $m1' : ' · الخامة غير مذكورة'}.\n'
                '• الثاني (${second.localizedName}): السعر $p2 شيكل${m2.isNotEmpty ? ' · الخامة: $m2' : ' · الخامة غير مذكورة'}.\n'
                'الأوفر بينهم: ${cheaper.localizedName} بسعر ${cheaper.effectivePrice.toStringAsFixed(2)} شيكل.';
      await _answer(comparison, epoch);
      return true;
    }

    // 2) If asking about a specific displayed product (الأول / الثاني / الثالث),
    //    inspect that product instead of running a brand-new search.
    if (products.isNotEmpty) {
      int? targetIdx;
      if (RegExp(r'(?:الأول|الاول|اول واحد|أول واحد|\bfirst\b)').hasMatch(lower)) {
        targetIdx = 0;
      } else if (RegExp(r'(?:الثاني|التاني|ثاني واحد|\bsecond\b)').hasMatch(lower)) {
        targetIdx = 1;
      } else if (RegExp(r'(?:الثالث|التالت|ثالث واحد|\bthird\b)').hasMatch(lower)) {
        targetIdx = 2;
      }
      if (targetIdx != null && targetIdx < products.length) {
        final field = RegExp(r'(?:خامت|قماش|material)').hasMatch(lower)
            ? 'material'
            : RegExp(r'(?:سعر|بكم|قديش|price)').hasMatch(lower)
            ? 'price'
            : RegExp(r'(?:مقاس|حجم|size)').hasMatch(lower)
            ? 'sizes'
            : RegExp(r'(?:لون|ألوان|الوان|color)').hasMatch(lower)
            ? 'colors'
            : 'all';
        await _details(products[targetIdx].id, field, epoch);
        return true;
      }
    }

    final fallbackIntent = AssistantFastParser.tryLooseFallback(
      rawText,
      previous: lastSearch,
    );
    if (fallbackIntent == null) return false;
    state = ConversationState.searching;
    _notify();
    try {
      final found = await catalog.search(fallbackIntent);
      if (!_active(epoch)) return true;
      products = found;
      selected = null;
      lastSearch = fallbackIntent;
      final facts = AssistantReply.search(
        found,
        english: _replyEnglish,
        lowStock: false,
        askFollowUp: !fallbackIntent.needsRanking,
      );
      final summary = fallbackIntent.needsRanking
          ? OutfitSearch(
              fallbackIntent,
            ).recommendation(found, facts, _replyEnglish)
          : facts;
      await _answer(summary, epoch);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _streamAnswer(
    String request,
    List<Map<String, String>> history,
    int epoch,
  ) async {
    if (!_active(epoch)) return;
    state = ConversationState.thinking;
    partialReply = '';
    _notify();
    final buffer = StringBuffer();
    try {
      await for (final delta in model.reply(
        request,
        history: history,
        english: _replyEnglish,
        facts: '',
      )) {
        if (!_active(epoch)) return;
        buffer.write(delta);
        partialReply = buffer.toString();
        _notify();
      }
    } catch (_) {
      if (!_active(epoch)) return;
      model.cancel();
      rethrow;
    }
    if (!_active(epoch)) return;
    final answer = partialReply.trim();
    partialReply = '';
    if (answer.isEmpty) throw const FormatException('No reply');
    await _answer(answer, epoch);
  }

  Future<void> _details(
    String id,
    String field,
    int epoch, {
    AssistantIntent? intent,
  }) async {
    state = ConversationState.searching;
    selected = null;
    _notify();
    final product = await catalog.details(id);
    if (!_active(epoch)) return;
    selected = product;
    if (product != null) {
      products = products.map((p) => p.id == id ? product : p).toList();
    } else {
      products = products.where((p) => p.id != id).toList();
    }
    if (product == null) {
      await _answer(
        label(
          'المنتج لم يعد متاحًا لحسابك.',
          'This product is no longer available to your account.',
        ),
        epoch,
      );
      return;
    }
    final facts = AssistantReply.details(
      product,
      english: _replyEnglish,
      field: field,
      color: intent?.color ?? '',
      size: intent?.size ?? '',
    );
    await _answer(facts, epoch);
  }

  Future<void> _answer(String text, int epoch) async {
    if (!_active(epoch)) return;
    if (voiceEnabled && voice is DeviceAssistantVoice) {
      if (_voiceEnglish != _replyEnglish || !_voiceAvailable) {
        _voiceAvailable = await voice.configure(_replyEnglish);
        _voiceEnglish = _replyEnglish;
        if (!_active(epoch)) return;
      }
      // Prepare the opening voice audio BEFORE showing the reply bubble so
      // text and speech appear together on the exact same instant (0ms gap).
      try {
        final firstChunk = text.length > 1200 ? text.substring(0, 1200) : text;
        await (voice as DeviceAssistantVoice).prepareSpeech(firstChunk);
      } catch (_) {}
      if (!_active(epoch)) return;
    }
    _add(ConversationMessage(text));
    if (!voiceEnabled) {
      _notify();
      return;
    }
    state = ConversationState.speaking;
    _notify();
    try {
      await _speakAll(text, epoch);
      if (_active(epoch) && cloud == null) voiceNotice = null;
    } catch (_) {
      if (_active(epoch)) {
        voiceNotice = !_voiceAvailable && !_replyEnglish
            ? 'تعذّر الاتصال بصوت عربي. تأكّد من تثبيت صوت عربي بإعدادات تحويل النص إلى كلام، وجرّب إعادة التشغيل.'
            : label(
                'تعذّر تشغيل الصوت. يمكنك قراءة الرد وإعادة تشغيله.',
                'Audio playback failed. You can read or replay the reply.',
              );
      }
    }
  }

  void _add(ConversationMessage message) {
    messages.add(message);
    if (messages.length > 20) messages.removeRange(0, messages.length - 20);
  }

  Future<void> _speakAll(String text, int epoch) async {
    if (_voiceEnglish != _replyEnglish || !_voiceAvailable) {
      _voiceAvailable = await voice.configure(_replyEnglish);
      _voiceEnglish = _replyEnglish;
      if (!_active(epoch)) return;
      if (!_voiceAvailable) throw StateError('Voice unavailable');
      if (cloud == null) voiceNotice = null;
    }
    var remaining = text;
    while (remaining.isNotEmpty && _active(epoch) && voiceEnabled) {
      var end = remaining.length > 1200 ? 1200 : remaining.length;
      if (end < remaining.length) {
        final boundary = remaining.lastIndexOf(' ', end);
        if (boundary > 0) end = boundary;
      }
      await voice.speak(remaining.substring(0, end));
      remaining = remaining.substring(end).trimLeft();
    }
  }

  Future<void> replay() async {
    if (busy || !_ready || _disposed) return;
    final replies = messages.where((m) => !m.isUser);
    if (replies.isEmpty) return;
    final epoch = ++_epoch;
    await voice.stopListening();
    await voice.stopSpeaking();
    if (!_active(epoch)) return;
    state = ConversationState.speaking;
    _notify();
    try {
      await _speakAll(replies.last.text, epoch);
      if (_active(epoch) && cloud == null) voiceNotice = null;
    } catch (_) {
      if (_active(epoch)) {
        voiceNotice = label('تعذّر تشغيل الصوت.', 'Audio playback failed.');
      }
    } finally {
      if (_active(epoch)) {
        state = ConversationState.ready;
        _notify();
      }
    }
  }

  void dismissShopAction() {
    if (pendingShopAction == null) return;
    pendingShopAction = null;
    _notify();
  }

  void completeShopAction(String confirmationText) {
    pendingShopAction = null;
    _add(ConversationMessage(confirmationText));
    _cloudHistory.add({'role': 'model', 'text': confirmationText});
    _notify();
  }

  Future<void> toggleVoice() async {
    voiceEnabled = !voiceEnabled;
    if (!voiceEnabled && state == ConversationState.speaking) await interrupt();
    _notify();
  }

  Future<void> resetConversation() async {
    if (_disposed) return;
    await interrupt();
    messages.clear();
    _cloudHistory.clear();
    vocabulary?.reset();
    products = [];
    selected = null;
    pendingShopAction = null;
    lastSearch = null;
    transcript = '';
    error = null;
    _notify();
  }

  Future<void> interrupt() async {
    if (_disposed) return;
    if (state == ConversationState.listening) AppHaptics.warning();
    ++_epoch;
    partialReply = '';
    _speechEnd?.cancel();
    model.cancel();
    await voice.stopListening();
    await voice.stopSpeaking();
    if (!_disposed && _ready) state = ConversationState.ready;
    _scheduleRelease();
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
    _idleModel?.cancel();
    ++_epoch;
    _speechEnd?.cancel();
    model.cancel();
    unawaited(model.close().catchError((_) {}));
    unawaited(voice.close().catchError((_) {}));
    messages.clear();
    _cloudHistory.clear();
    products = [];
    selected = null;
    super.dispose();
  }

  static final RegExp _shopManagementPattern = RegExp(
    r'(?:ضيف|اضف|أضف|اضيف|أضيف|إضافة|اضافة|انشئ|أنشئ|انشر|اخفي|أخفي|احذف|مسودة|خصم|عرض|عدّل|عدل|غيّر|غير|احصائي|إحصائي|مبيعات|طلبات|ارباح|أرباح|مخزون|add\s+product|create\s+product|discount|offer|analytics|stats|sales|orders|update\s+(?:price|stock)|publish|draft)',
    caseSensitive: false,
  );

  static bool _isShopManagementPrompt(String text) =>
      _shopManagementPattern.hasMatch(text);

  String _cloudError(String code) => switch (code) {
    'assistant_not_configured' || 'not_configured' => label(
      'المساعد السحابي غير مفعّل بعد. يلزم إعداد الخدمة ومفتاحها من إدارة التطبيق.',
      'Cloud assistant is not configured yet. The app administrator must set up the service and its key.',
    ),
    'quota_exceeded' => label(
      'وصل مشروع الذكاء الاصطناعي إلى أحد حدود الاستخدام لدى المزوّد. قد يكون حدًا مؤقتًا أو يوميًا؛ جرّب لاحقًا.',
      'The AI project reached a provider usage limit. This may be a short-term or daily limit; please try later.',
    ),
    'daily_limit' => label(
      'وصلت إلى حد التجربة أو أرسلت طلبات بسرعة. انتظر قليلًا؛ الحد اليومي ٣٠ طلبًا.',
      'Trial limit reached or requests sent too quickly. Wait a moment; the daily limit is 30 requests.',
    ),
    'unauthorized' || 'access_denied' => label(
      'الجلسة أو صلاحيات الحساب تغيّرت. سجّل الدخول مجددًا.',
      'Your session or permissions changed. Please sign in again.',
    ),
    'model_unavailable' => label(
      'النموذج السحابي غير متاح بالإعداد الحالي. يلزم مراجعة إعداد الخدمة.',
      'The cloud model is unavailable with the current configuration. Service configuration needs review.',
    ),
    'provider_auth_failed' => label(
      'تعذّر تفعيل مزوّد المساعد. يلزم مراجعة مفتاح Groq وصلاحياته من إدارة التطبيق.',
      'The assistant provider could not be authorized. The administrator must check the Groq key and its permissions.',
    ),
    'provider_unavailable' => label(
      'مزوّد الذكاء الاصطناعي غير متاح حاليًا. جرّب بعد قليل.',
      'The AI provider is currently unavailable. Please try again shortly.',
    ),
    'database_unavailable' => label(
      'تعذّر جلب بيانات المنتجات حاليًا. جرّب لاحقًا.',
      'Product data could not be retrieved right now. Please try later.',
    ),
    'timeout' => label(
      'الرد أخذ وقتًا أطول من المتوقع. جرّب مرة أخرى.',
      'The reply took too long. Please try again.',
    ),
    _ => label(
      'تعذّر الاتصال بالمساعد السحابي. تحقق من الإنترنت وحاول مجددًا.',
      'Could not reach the cloud assistant. Check your connection and retry.',
    ),
  };
}
