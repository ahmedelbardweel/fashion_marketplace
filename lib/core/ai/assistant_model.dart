import 'assistant_intent.dart';

abstract interface class AssistantModel {
  Future<void> load();
  Future<AssistantIntent> understand(
    String text, {
    AssistantIntent? previous,
    List<Map<String, String>> history = const [],
    required List<String> results,
    required bool hasSelection,
    bool quickMode = false,
  });
  Stream<String> reply(
    String request, {
    required List<Map<String, String>> history,
    required bool english,
    required String facts,
  });
  void cancel();
  Future<void> close();
}

class ModelMemoryPressure implements Exception {
  const ModelMemoryPressure();
}

/// Lightweight cloud-only placeholder kept for [AssistantController]
/// compatibility after removing on-device `llamadart` / `llama.cpp` binaries.
/// Live inference runs through `AssistantCloudClient` (Groq Edge Function) with
/// local fast-parser and catalog fallback when offline.
class LocalAssistantModel implements AssistantModel {
  @override
  Future<void> load() async {
    throw UnsupportedError('On-device LLM is disabled; cloud assistant active.');
  }

  @override
  Future<AssistantIntent> understand(
    String text, {
    AssistantIntent? previous,
    List<Map<String, String>> history = const [],
    required List<String> results,
    required bool hasSelection,
    bool quickMode = false,
  }) async {
    return AssistantIntent(query: text.trim());
  }

  @override
  Stream<String> reply(
    String request, {
    required List<Map<String, String>> history,
    required bool english,
    required String facts,
  }) {
    return const Stream<String>.empty();
  }

  @override
  void cancel() {}

  Future<void> unload() async {}

  @override
  Future<void> close() async {}
}
