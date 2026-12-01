import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'offline_providers.dart';

extension ReadRecovery on Ref {
  /// Retain a read across short navigation, and revalidate on connectivity return.
  /// Use only in read providers, never mutation/action controllers.
  void recoverReadOnReconnect({void Function()? reload}) {
    final link = keepAlive();
    Timer? timer;
    onCancel(() {
      timer?.cancel();
      timer = Timer(const Duration(minutes: 2), link.close);
    });
    onResume(() => timer?.cancel());
    onDispose(() => timer?.cancel());
    listen<bool>(isOnlineProvider, (previous, online) {
      if (previous == false && online) {
        if (reload != null) {
          reload();
        } else {
          invalidateSelf();
        }
      }
    });
  }
}
