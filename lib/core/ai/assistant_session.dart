import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../config/supabase_config.dart';
import '../../features/auth/domain/models/app_user.dart';
import '../theme/app_design.dart';
import 'assistant_catalog.dart';
import 'assistant_controller.dart';
import 'assistant_model.dart';
import 'assistant_voice.dart';
import 'assistant_cloud.dart';

/// Shares conversation context between Quick Talk and Deep Chat. Cloud history
/// is memory-only; the optional local model is never loaded twice.
class AssistantSessionManager with WidgetsBindingObserver {
  AssistantSessionManager._() {
    WidgetsBinding.instance.addObserver(this);
  }

  static final AssistantSessionManager instance = AssistantSessionManager._();

  static const Duration _idleUnloadDelay = Duration(seconds: 45);

  AssistantController? _controller;
  String? _sessionKey;
  int _activeClients = 0;
  Timer? _idleTimer;

  /// Acquires (or creates) the shared [AssistantController] for [user] and
  /// language [english]. Switching between Quick Talk and Deep Chat reuses the
  /// exact same loaded engine with zero reload overhead.
  AssistantController acquire({
    required AppUser user,
    required bool english,
    required bool quickMode,
  }) {
    _idleTimer?.cancel();
    _idleTimer = null;

    final nextKey =
        '${user.id}:${user.role.value}:$english:${AppColors.brandStyle.name}';
    if (_controller == null ||
        _controller!.isDisposed ||
        _sessionKey != nextKey) {
      _disposeNow();
      _sessionKey = nextKey;
      _controller = AssistantController(
        cloud: assistantCloudEnabled
            ? AssistantCloudClient(SupabaseConfig.client, userId: user.id)
            : null,
        model: LocalAssistantModel(),
        catalog: AssistantCatalog(
          SupabaseConfig.client,
          userId: user.id,
          role: user.role,
        ),
        voice: DeviceAssistantVoice(),
        english: english,
      );
    }
    _activeClients++;
    _controller!.quickMode = quickMode;
    return _controller!;
  }

  /// Releases one UI surface. When no surfaces remain open, immediately stops
  /// audio/microphone and schedules native engine disposal after 45s idle.
  void release(AssistantController controller) {
    if (!identical(_controller, controller)) return;
    _activeClients = (_activeClients - 1).clamp(0, 100);
    if (_activeClients == 0) {
      unawaited(controller.interrupt());
      _scheduleIdleUnload();
    }
  }

  void _scheduleIdleUnload() {
    _idleTimer?.cancel();
    _idleTimer = Timer(
      assistantCloudEnabled ? const Duration(minutes: 10) : _idleUnloadDelay,
      () {
        if (_activeClients == 0) {
          _disposeNow();
        }
      },
    );
  }

  void _disposeNow() {
    _idleTimer?.cancel();
    _idleTimer = null;
    final current = _controller;
    _controller = null;
    _sessionKey = null;
    if (current != null && !current.isDisposed) {
      current.dispose();
    }
  }

  /// Immediately clears the session (e.g. on sign-out).
  void clear() {
    _activeClients = 0;
    _disposeNow();
  }

  @override
  void didHaveMemoryPressure() {
    _controller?.releaseIdleModel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final current = _controller;
    if (current == null || current.isDisposed) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(current.interrupt());
      if (state == AppLifecycleState.paused ||
          state == AppLifecycleState.detached) {
        // Free native RAM immediately when backgrounded if no screen holds it.
        if (_activeClients == 0) {
          _disposeNow();
        }
      }
    }
  }
}
