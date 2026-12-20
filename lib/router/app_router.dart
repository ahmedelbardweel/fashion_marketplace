import '../features/operations/operations_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/ai/assistant_edge_pill.dart';
import '../core/theme/app_theme.dart';
import '../features/admin/presentation/screens/admin_banners_screen.dart';
import '../features/admin/presentation/screens/admin_categories_screen.dart';
import '../features/admin/presentation/screens/admin_dashboard_screen.dart';
import '../features/admin/presentation/screens/admin_notifications_screen.dart';
import '../features/admin/presentation/screens/admin_orders_screen.dart';
import '../features/admin/presentation/screens/admin_payment_methods_screen.dart';
import '../features/admin/presentation/screens/admin_products_screen.dart';
import '../features/admin/presentation/screens/admin_regions_screen.dart';
import '../features/admin/presentation/screens/admin_reports_screen.dart';
import '../features/admin/presentation/screens/admin_revenue_screen.dart';
import '../features/admin/presentation/screens/admin_settings_screen.dart';
import '../features/admin/presentation/screens/admin_shop_applications_screen.dart';
import '../features/admin/presentation/screens/admin_shop_review_screen.dart';
import '../features/admin/presentation/screens/admin_shops_manage_screen.dart';
import '../features/admin/presentation/screens/admin_stats_screen.dart';
import '../features/admin/presentation/screens/admin_subscription_plans_screen.dart';
import '../features/admin/presentation/screens/admin_users_screen.dart';
import '../features/auth/domain/models/user_role.dart';
import '../features/auth/presentation/providers/auth_provider.dart';
import '../features/auth/presentation/screens/login_screen.dart';
import '../features/auth/presentation/screens/onboarding_screen.dart';
import '../features/auth/presentation/screens/register_choice_screen.dart';
import '../features/auth/presentation/screens/register_customer_screen.dart';
import '../features/auth/presentation/screens/register_shop_screen.dart';
import '../features/auth/presentation/screens/splash_screen.dart';
import '../features/auth/presentation/screens/verify_email_otp_screen.dart';
import '../features/customer/presentation/screens/cart_screen.dart';
import '../features/customer/presentation/screens/checkout_screen.dart';
import '../features/customer/presentation/screens/customer_catalog_screen.dart';
import '../features/customer/presentation/screens/customer_complete_profile_screen.dart';
import '../features/customer/presentation/screens/customer_dashboard_screen.dart';
import '../features/customer/presentation/screens/customer_favorites_screen.dart';
import '../features/customer/presentation/screens/customer_notifications_screen.dart';
import '../features/customer/presentation/screens/customer_offers_screen.dart';
import '../features/customer/presentation/screens/customer_orders_screen.dart';
import '../features/customer/presentation/screens/customer_profile_screen.dart';
import '../features/customer/presentation/screens/customer_shops_screen.dart';
import '../features/customer/presentation/screens/order_details_screen.dart';
import '../features/customer/presentation/screens/decart_tryon_screen.dart';
import '../features/customer/presentation/screens/product_comparison_screen.dart';
import '../features/customer/presentation/screens/product_details_screen.dart';
import '../features/customer/presentation/screens/shop_public_profile_screen.dart';
import '../features/shop/domain/models/shop.dart';
import '../features/shop/presentation/screens/shop_application_status_screen.dart';
import '../features/shop/presentation/screens/shop_banners_screen.dart';
import '../features/shop/presentation/screens/shop_complete_profile_screen.dart';
import '../features/shop/presentation/screens/shop_dashboard_screen.dart';
import '../features/shop/presentation/screens/shop_notifications_screen.dart';
import '../features/shop/presentation/screens/shop_offers_screen.dart';
import '../features/shop/presentation/screens/shop_order_details_screen.dart';
import '../features/shop/presentation/screens/shop_orders_screen.dart';
import '../features/shop/presentation/screens/shop_product_form_screen.dart';
import '../features/shop/presentation/screens/shop_products_screen.dart';
import '../features/shop/presentation/screens/shop_profile_screen.dart';
import '../features/shop/presentation/screens/shop_subscription_renew_screen.dart';
import 'routes.dart';
import 'session_gate.dart';
import 'shop_sign_in_gate.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();

Page<void> _instantTabPage(GoRouterState state, Widget child) =>
    NoTransitionPage<void>(key: state.pageKey, child: child);

class GoRouterRefresh extends ChangeNotifier {
  GoRouterRefresh(Ref ref) {
    ref.listen<AuthSessionState>(
      authControllerProvider,
      (previous, next) => notifyListeners(),
    );
    ref.listen<SessionGate>(
      sessionGateProvider,
      (previous, next) => notifyListeners(),
    );
    ref.listen<bool>(
      splashCompletedProvider,
      (previous, next) => notifyListeners(),
    );
    ref.listen<bool>(
      onboardingCompletedProvider,
      (previous, next) => notifyListeners(),
    );
  }
}

final goRouterProvider = Provider<GoRouter>((ref) {
  final refresh = GoRouterRefresh(ref);

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: AppRoutes.splash,
    refreshListenable: refresh,
    observers: [AssistantModalRouteObserver.instance],
    redirect: (context, state) {
      final gate = ref.read(sessionGateProvider);
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;

      return sessionRedirect(
        gate: gate,
        auth: auth,
        location: location,
        isSplashDone: ref.read(splashCompletedProvider),
        onboardingDone: ref.read(onboardingCompletedProvider),
      );
    },
    routes: [
      GoRoute(
        path: AppRoutes.splash,
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          transitionDuration: const Duration(milliseconds: 220),
          reverseTransitionDuration: const Duration(milliseconds: 180),
          child: const SplashScreen(),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            return FadeTransition(
              opacity: CurvedAnimation(
                parent: animation,
                curve: Curves.easeOutCubic,
              ),
              child: child,
            );
          },
        ),
      ),
      GoRoute(
        path: AppRoutes.onboarding,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const OnboardingScreen()),
      ),
      GoRoute(
        path: AppRoutes.login,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopSignInGate(child: LoginScreen())),
      ),
      GoRoute(
        path: AppRoutes.register,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          const ShopSignInGate(child: RegisterChoiceScreen()),
        ),
      ),
      GoRoute(
        path: AppRoutes.registerCustomer,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          const ShopSignInGate(child: RegisterCustomerScreen()),
        ),
      ),
      GoRoute(
        path: AppRoutes.registerShop,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          const ShopSignInGate(child: RegisterShopScreen()),
        ),
      ),
      GoRoute(
        path: AppRoutes.verifyEmail,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          ShopSignInGate(
            child: VerifyEmailOtpScreen(
              email: state.uri.queryParameters['email'] ?? '',
              isLogin: state.uri.queryParameters['mode'] == 'login',
            ),
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.adminHome,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminDashboardScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminStats,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminStatsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminShopApplications,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminShopApplicationsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminShopReview,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          AdminShopReviewScreen(shopId: state.pathParameters['shopId']!),
        ),
      ),
      GoRoute(
        path: AppRoutes.adminShopsManage,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminShopsManageScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminCategories,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminCategoriesScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminProducts,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminProductsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminUsers,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminUsersScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminDelivery,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const OperationsScreen(mode: 0)),
      ),
      GoRoute(
        path: AppRoutes.adminFinance,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const OperationsScreen(mode: 1)),
      ),
      GoRoute(
        path: AppRoutes.shopFinance,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const OperationsScreen(mode: 2)),
      ),
      GoRoute(
        path: AppRoutes.adminOrders,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminOrdersScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminBanners,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminBannersScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminNotifications,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminNotificationsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminReports,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminReportsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminRegions,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminRegionsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminPaymentMethods,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminPaymentMethodsScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminSubscriptionPlans,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminSubscriptionPlansScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminRevenue,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminRevenueScreen()),
      ),
      GoRoute(
        path: AppRoutes.adminSettings,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const AdminSettingsScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopHome,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopDashboardScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopCompleteProfile,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopCompleteProfileScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopStatus,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopApplicationStatusScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopProducts,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopProductsScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopOffers,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopOffersScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopBanners,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopBannersScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopProductForm,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopProductFormScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopProductEdit,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          ShopProductFormScreen(productId: state.pathParameters['productId']),
        ),
      ),
      GoRoute(
        path: AppRoutes.shopOrders,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopOrdersScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopOrderDetails,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          ShopOrderDetailsScreen(
            orderId: state.pathParameters['orderId'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.shopSales,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const OperationsScreen(mode: 2)),
      ),
      GoRoute(
        path: AppRoutes.shopSubscriptionRenew,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopSubscriptionRenewScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopNotifications,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopNotificationsScreen()),
      ),
      GoRoute(
        path: AppRoutes.shopProfile,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ShopProfileScreen()),
      ),
      // Customer Routes
      GoRoute(
        path: AppRoutes.customerHome,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerDashboardScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerCompleteProfile,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerCompleteProfileScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerCatalog,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerCatalogScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerOffers,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerOffersScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerShops,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerShopsScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerShopProfile,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          ShopPublicProfileScreen(shopId: state.pathParameters['shopId'] ?? ''),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerProductDetails,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          ProductDetailsScreen(
            productId: state.pathParameters['productId'] ?? '',
          ),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerArTryon,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          DecartTryonScreen(productId: state.pathParameters['productId'] ?? ''),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerRealtimeTryon,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          DecartTryonScreen(productId: state.pathParameters['productId'] ?? ''),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerFavorites,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerFavoritesScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerCompare,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const ProductComparisonScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerCart,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CartScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerCheckout,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CheckoutScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerOrders,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerOrdersScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerOrderDetails,
        pageBuilder: (context, state) => _instantTabPage(
          state,
          OrderDetailsScreen(orderId: state.pathParameters['orderId'] ?? ''),
        ),
      ),
      GoRoute(
        path: AppRoutes.customerProfile,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerProfileScreen()),
      ),
      GoRoute(
        path: AppRoutes.customerNotifications,
        pageBuilder: (context, state) =>
            _instantTabPage(state, const CustomerNotificationsScreen()),
      ),
    ],
  );
});

String? sessionRedirect({
  required SessionGate gate,
  required AuthSessionState auth,
  required String location,
  required bool isSplashDone,
  required bool onboardingDone,
}) {
  if (location.contains('login-callback')) {
    if (!isSplashDone) return AppRoutes.splash;
    if (auth.isAuthenticated) {
      return gate.destination() ?? AppRoutes.splash;
    }
    return AppRoutes.login;
  }

  final isSplash = location == AppRoutes.splash;
  if (!isSplashDone) {
    return isSplash ? null : AppRoutes.splash;
  }

  final isOnboarding = location == AppRoutes.onboarding;

  final isAuthRoute =
      location == AppRoutes.login ||
      location == AppRoutes.register ||
      location == AppRoutes.registerCustomer ||
      location == AppRoutes.registerShop ||
      location == AppRoutes.verifyEmail;

  if (auth.status == AuthStatus.unknown) {
    return isSplash ? null : AppRoutes.splash;
  }

  if (auth.status == AuthStatus.unauthenticated) {
    if (isOnboarding) return null;
    if (isSplash) {
      return onboardingDone ? AppRoutes.login : AppRoutes.onboarding;
    }
    if (isAuthRoute) return null;
    return onboardingDone ? AppRoutes.login : AppRoutes.onboarding;
  }

  if (isOnboarding) return null;

  final user = auth.user;
  if (user == null) return AppRoutes.login;

  final destination = gate.destination();
  if (destination == null) {
    // Keep Splash in place on cold start (never flash Login for signed-in
    // shop owners), and keep auth routes in place during active sign-in.
    if (isSplash || isAuthRoute) return null;
    return AppRoutes.splash;
  }

  if (isSplash || isAuthRoute) return destination;

  final goingAdmin = location.startsWith(AppRoutes.adminRoot);
  final goingShop = location.startsWith(AppRoutes.shopRoot);
  final goingCustomer = location.startsWith(AppRoutes.customerRoot);

  switch (user.role) {
    case UserRole.admin:
      if (goingShop || goingCustomer) return destination;
      return null;
    case UserRole.customer:
      if (goingAdmin || goingShop) return destination;
      if (!user.profileCompleted &&
          location != AppRoutes.customerCompleteProfile) {
        return AppRoutes.customerCompleteProfile;
      }
      if (user.profileCompleted &&
          location == AppRoutes.customerCompleteProfile) {
        return AppRoutes.customerHome;
      }
      return null;
    case UserRole.shop:
      if (goingAdmin || goingCustomer) return destination;
      final shopStatus = gate.shop?.visibleStatus;
      final rawStatus = gate.shop?.status;

      if (shopStatus == ShopStatus.approved) {
        final hasActiveSub = gate.shop?.isSubscriptionActive ?? false;
        if (!hasActiveSub) {
          return location == AppRoutes.shopSubscriptionRenew
              ? null
              : AppRoutes.shopSubscriptionRenew;
        }
        if (location == AppRoutes.shopStatus ||
            location == AppRoutes.shopCompleteProfile) {
          return AppRoutes.shopHome;
        }
        return goingShop ? null : destination;
      }

      if (rawStatus == null ||
          rawStatus == ShopStatus.draft ||
          shopStatus == ShopStatus.draft) {
        return location == AppRoutes.shopCompleteProfile
            ? null
            : AppRoutes.shopCompleteProfile;
      }

      if (location == AppRoutes.shopStatus) return null;
      if (location == AppRoutes.shopCompleteProfile &&
          gate.canShopEditProfile) {
        return null;
      }
      return AppRoutes.shopStatus;
  }
}
