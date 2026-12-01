import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/shop/presentation/providers/shop_providers.dart';
import '../core/theme/app_design.dart';
import 'session_gate.dart';

/// Keep the sign-in screen in place until the shop's destination is known.
class ShopSignInGate extends ConsumerWidget {
  const ShopSignInGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(sessionGateProvider);
    if (!gate.awaitingShop) return child;
    return PopScope(
      canPop: false,
      child: Stack(
        children: [
          ExcludeFocus(child: ExcludeSemantics(child: child)),
          const ModalBarrier(dismissible: false, color: Colors.black26),
          Center(
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (gate.shopError == null) ...[
                      const CircularProgressIndicator(),
                      const SizedBox(height: 16),
                      Text('جارٍ فتح حساب المحل'.tr),
                    ] else ...[
                      Text('تعذر تحميل بيانات المحل'.tr),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () => ref.invalidate(myShopProvider),
                        child: Text('إعادة المحاولة'.tr),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
