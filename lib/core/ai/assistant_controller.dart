import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../features/customer/domain/models/customer_product.dart';
import 'assistant_catalog.dart';
import 'assistant_cloud.dart';
import 'assistant_fast_parser.dart';
import 'assistant_intent.dart';
import 'assistant_model.dart';
import 'assistant_reply.dart';
import 'assistant_voice.dart';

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
    required this.catalog,
    required this.voice,
    required this.english,
    this.cloud,
  });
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
  AssistantIntent? lastSearch;
  String transcript = '';
  String? error;
  String? voiceNotice;
  bool voiceEnabled = true;
  bool quickMode = false;
  bool _voiceAvailable = false;
  bool _ready = false;
  bool _modelLoaded = false;
  bool _disposed = false;
  bool _initializing = false;
  int _epoch = 0;
  Timer? _speechEnd;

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
    if (cloud != null) {
      voiceNotice = label(
        'مساعد سحابي عبر Groq بحصة استخدام محدودة. تُرسل المحادثة وبيانات المنتجات العامة للمزوّد. لا تشارك معلومات شخصية أو سرية.',
        'Cloud assistant via Groq with usage limits. Conversation and public product facts are sent to the provider. Do not share personal or confidential information.',
      );
    }
    // Mark ready immediately so Quick Talk & Deep Chat open with zero wait;
    // voice configures in milliseconds and the heavy LLM loads lazily only if
    // a complex phrasing falls back beyond AssistantFastParser.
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
      if (cloud != null) {
        final reply = await cloud!.send(
          message: request,
          history: List<Map<String, String>>.from(_cloudHistory),
          productIds: products.map((p) => p.id).toList(),
          selectedId: selected?.id,
          english: english,
        );
        if (!_active(epoch)) return;
        if (reply.products != null) products = reply.products!;
        if (reply.selectedChanged) selected = reply.selected;
        if (selected != null) {
          products = products
              .map((p) => p.id == selected!.id ? selected! : p)
              .toList();
        }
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
      final productNames = products.map((p) => p.name).toList();
      AssistantIntent? intent = AssistantFastParser.tryParse(
        request,
        previous: lastSearch,
        results: productNames,
        hasSelection: selected != null,
      );
      if (intent == null) {
        if (!_modelLoaded) {
          await model.load();
          if (!_active(epoch)) return;
          _modelLoaded = true;
        }
        intent = await model.understand(
          request,
          previous: lastSearch,
          results: productNames,
          hasSelection: selected != null,
          quickMode: quickMode,
        );
      }
      if (!_active(epoch)) return;
      switch (intent.action) {
        case AssistantAction.help:
          await _answer(
            label(
              'يا هلا فيك! بقدر أدوّرلك عالمنتجات وأحكيلك أسعارها وخامتها والمقاسات والألوان المتوفرة. احكيلي شو بتدوّر عليه هسّا؟',
              'I can find products and tell you their prices, materials, available sizes and colors. What are you looking for?',
            ),
            epoch,
          );
        case AssistantAction.search:
          state = ConversationState.searching;
          _notify();
          final found = await catalog.search(intent);
          if (!_active(epoch)) return;
          products = found;
          selected = null;
          lastSearch = intent;
          final showLowStock =
              intent.lowStock &&
              (catalog is! AssistantCatalog ||
                  (catalog as AssistantCatalog).role.value != 'customer');
          await _answer(
            AssistantReply.search(
              found,
              english: english,
              lowStock: showLowStock,
            ),
            epoch,
          );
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
            await _details(target.id, intent.field, epoch);
          }
      }
    } catch (e) {
      if (!_active(epoch)) return;
      if (e is AssistantCloudException) {
        error = _cloudError(e.code);
        return;
      }
      error = e is AssistantAccessException
          ? label(
              'هذه البيانات غير متاحة لحسابك. تحقق من تسجيل الدخول وصلاحياتك.',
              'This data is unavailable to your account. Check your sign-in and permissions.',
            )
          : e is FormatException || e is TimeoutException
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

  Future<void> _details(String id, String field, int epoch) async {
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
    await _answer(
      product == null
          ? label(
              'المنتج لم يعد متاحًا لحسابك.',
              'This product is no longer available to your account.',
            )
          : AssistantReply.details(product, english: english, field: field),
      epoch,
    );
  }

  Future<void> _answer(String text, int epoch) async {
    if (!_active(epoch)) return;
    _add(ConversationMessage(text));
    _notify();
    if (!voiceEnabled || !_voiceAvailable) return;
    state = ConversationState.speaking;
    _notify();
    try {
      await _speakAll(text, epoch);
    } catch (_) {
      if (_active(epoch)) {
        voiceNotice = label(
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
    if (replies.isEmpty || !_voiceAvailable) return;
    final epoch = ++_epoch;
    await voice.stopListening();
    await voice.stopSpeaking();
    if (!_active(epoch)) return;
    state = ConversationState.speaking;
    _notify();
    try {
      await _speakAll(replies.last.text, epoch);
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
    products = [];
    selected = null;
    lastSearch = null;
    transcript = '';
    error = null;
    _notify();
  }

  Future<void> interrupt() async {
    if (_disposed) return;
    ++_epoch;
    _speechEnd?.cancel();
    model.cancel();
    await voice.stopListening();
    await voice.stopSpeaking();
    if (!_disposed && _ready) state = ConversationState.ready;
    _notify();
  }

  @override
  void dispose() {
    _disposed = true;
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
