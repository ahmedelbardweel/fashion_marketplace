import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fashion_marketplace/features/auth/domain/models/app_user.dart';
import 'package:fashion_marketplace/features/auth/domain/models/user_role.dart';
import 'package:fashion_marketplace/features/auth/presentation/providers/auth_provider.dart';
import 'package:fashion_marketplace/features/shop/domain/models/shop.dart';
import 'package:fashion_marketplace/features/shop/data/shop_repository.dart';
import 'package:fashion_marketplace/features/shop/presentation/providers/shop_providers.dart';
import 'package:fashion_marketplace/router/app_router.dart';
import 'package:fashion_marketplace/router/session_gate.dart';
import 'package:fashion_marketplace/router/shop_sign_in_gate.dart';
import 'package:fashion_marketplace/router/routes.dart';

const user = AppUser(
  id: 'owner',
  email: 'shop@test.com',
  role: UserRole.shop,
  isActive: true,
  profileCompleted: true,
);
const signedIn = AuthSessionState(status: AuthStatus.authenticated, user: user);
Shop shop(ShopStatus status) => Shop(
  id: 'shop',
  ownerId: 'owner',
  name: 'Shop',
  status: status,
  visibleStatus: status,
);

class TestAuth extends StateNotifier<AuthSessionState>
    implements AuthController {
  TestAuth()
    : super(const AuthSessionState(status: AuthStatus.unauthenticated));
  void login() => state = signedIn;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class Repo extends Fake implements ShopRepository {
  Completer<Shop?> result = Completer<Shop?>();
  @override
  Future<Shop?> fetchMyShop() => result.future;
}

String? redirect(SessionGate gate, String location) => sessionRedirect(
  gate: gate,
  auth: signedIn,
  location: location,
  isSplashDone: true,
  onboardingDone: true,
);
void main() {
  test(
    'login and OTP stay in place until shop is known, then go straight home',
    () {
      const waiting = SessionGate(
        status: AuthStatus.authenticated,
        user: user,
        shopLoading: true,
      );
      for (final route in [
        AppRoutes.splash,
        AppRoutes.login,
        AppRoutes.verifyEmail,
        AppRoutes.registerShop,
      ]) {
        expect(redirect(waiting, route), isNull);
        expect(
          redirect(
            SessionGate(
              status: AuthStatus.authenticated,
              user: user,
              shop: shop(ShopStatus.approved),
            ),
            route,
          ),
          AppRoutes.shopHome,
        );
      }
      final failed = SessionGate(
        status: AuthStatus.authenticated,
        user: user,
        shopError: Exception('offline'),
      );
      expect(failed.destination(), isNull);
      expect(redirect(failed, AppRoutes.splash), isNull);
      expect(redirect(failed, AppRoutes.login), isNull);
    },
  );
  test(
    'confirmed draft, missing, pending, rejected and suspended shops keep their proper destinations',
    () {
      for (final status in ShopStatus.values) {
        final expected = status == ShopStatus.approved
            ? AppRoutes.shopHome
            : status == ShopStatus.draft
            ? AppRoutes.shopCompleteProfile
            : AppRoutes.shopStatus;
        expect(
          redirect(
            SessionGate(
              status: AuthStatus.authenticated,
              user: user,
              shop: shop(status),
            ),
            AppRoutes.login,
          ),
          expected,
        );
      }
      expect(
        SessionGate(status: AuthStatus.authenticated, user: user).destination(),
        AppRoutes.shopCompleteProfile,
      );
    },
  );
  test(
    'previous signed-out null never becomes incomplete profile during sign in',
    () async {
      final auth = TestAuth();
      final repo = Repo();
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith((_) => auth),
          shopRepositoryProvider.overrideWithValue(repo),
        ],
      );
      addTearDown(container.dispose);
      await container.read(myShopProvider.future);
      container.listen(sessionGateProvider, (_, _) {});
      auth.login();
      expect(container.read(sessionGateProvider).destination(), isNull);
      repo.result.complete(shop(ShopStatus.approved));
      await container.read(myShopProvider.future);
      expect(
        container.read(sessionGateProvider).destination(),
        AppRoutes.shopHome,
      );
      repo.result = Completer<Shop?>();
      container.invalidate(myShopProvider);
      expect(
        container.read(sessionGateProvider).destination(),
        AppRoutes.shopHome,
      );
      repo.result.completeError(Exception('offline'));
      try {
        await container.read(myShopProvider.future);
      } catch (_) {}
      expect(
        container.read(sessionGateProvider).destination(),
        AppRoutes.shopHome,
      );
    },
  );
  testWidgets('resolution blocks sign-in actions and failure offers retry', (
    tester,
  ) async {
    final gate = StateProvider(
      (_) => const SessionGate(
        status: AuthStatus.authenticated,
        user: user,
        shopLoading: true,
      ),
    );
    final container = ProviderContainer(
      overrides: [sessionGateProvider.overrideWith((ref) => ref.watch(gate))],
    );
    addTearDown(container.dispose);
    var tapped = false;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: ShopSignInGate(
            child: Scaffold(
              body: TextButton(
                onPressed: () => tapped = true,
                child: const Text('login'),
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('login'), warnIfMissed: false);
    expect(tapped, false);
    container.read(gate.notifier).state = SessionGate(
      status: AuthStatus.authenticated,
      user: user,
      shopError: Exception('offline'),
    );
    await tester.pump();
    expect(find.text('إعادة المحاولة'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
