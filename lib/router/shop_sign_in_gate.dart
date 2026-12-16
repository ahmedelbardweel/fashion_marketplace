import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_design.dart';
import '../features/shop/presentation/providers/shop_providers.dart';
import 'session_gate.dart';

/// Keeps the sign-in screen in place until the shop's destination is known,
/// without popping a separate modal spinner over the form (the auth screen's
/// own button shows inline loading, identical to Customer sign-in).
/// Only renders a clean retry card if loading the shop fails.
class ShopSignInGate extends ConsumerWidget {
  const ShopSignInGate({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gate = ref.watch(sessionGateProvider);
    if (!gate.awaitingShop) return child;
    if (gate.shopError == null) {
      return PopScope(
        canPop: false,
        child: AbsorbPointer(absorbing: true, child: child),
      );
    }
    return PopScope(
      canPop: false,
      child: Stack(
        children: [
          ExcludeFocus(child: ExcludeSemantics(child: child)),
          const ModalBarrier(dismissible: false, color: Colors.black26),
          Center(
            child: Container(
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(AppRadii.lg),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'تعذر تحميل بيانات المحل'.tr,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: AppFont.semiBold,
                      color: AppColors.text,
                    ),
                  ),
                  const SizedBox(height: 14),
                  ElevatedButton(
                    onPressed: () => ref.invalidate(myShopProvider),
                    style: ElevatedButton.styleFrom(
                      elevation: 0,
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.onPrimary,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(AppRadii.button),
                      ),
                    ),
                    child: Text('إعادة المحاولة'.tr),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
