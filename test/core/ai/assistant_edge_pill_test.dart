import 'package:fashion_marketplace/core/ai/assistant_edge_pill.dart';
import 'package:fashion_marketplace/features/auth/data/auth_repository.dart';
import 'package:fashion_marketplace/features/auth/domain/models/app_user.dart';
import 'package:fashion_marketplace/features/auth/domain/models/user_role.dart';
import 'package:fashion_marketplace/features/auth/presentation/providers/auth_provider.dart';
import 'package:fashion_marketplace/features/auth/presentation/screens/splash_screen.dart';
import 'package:fashion_marketplace/router/routes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _StubAuthController extends AuthController {
  _StubAuthController(AuthSessionState initial)
      : super(_NoopAuthRepository()) {
    state = initial;
  }

  @override
  Future<void> restoreSession() async {}
}

class _NoopAuthRepository implements AuthRepository {
  @override
  Stream<AuthState> get authStateChanges => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  Widget buildTestApp({
    required GoRouter router,
    required AuthSessionState authState,
    bool splashDone = true,
  }) {
    return ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => _StubAuthController(authState)),
        splashCompletedProvider.overrideWith((_) => splashDone),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        builder: (context, child) => AssistantEdgePillHost(
          router: router,
          child: child ?? const SizedBox.shrink(),
        ),
      ),
    );
  }

  const activeCustomer = AppUser(
    id: 'u1',
    email: 'user@inshow.app',
    role: UserRole.customer,
    isActive: true,
    profileCompleted: true,
  );

  testWidgets('pill renders on customer home, tucks on scroll down, untucks on scroll up',
      (tester) async {
    final router = GoRouter(
      initialLocation: AppRoutes.customerHome,
      observers: [AssistantModalRouteObserver.instance],
      routes: [
        GoRoute(
          path: AppRoutes.customerHome,
          builder: (_, _) => Scaffold(
            body: ListView.builder(
              itemCount: 40,
              itemBuilder: (_, i) => SizedBox(
                height: 80,
                child: Text('Item $i'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.login,
          builder: (_, _) => const Scaffold(body: Text('Login')),
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestApp(
        router: router,
        authState: const AuthSessionState(
          status: AuthStatus.authenticated,
          user: activeCustomer,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('expanded')), findsOneWidget);
    expect(find.byKey(const ValueKey('tucked_true')), findsNothing);

    // Scroll down past tuck threshold -> smoothly morphs to tucked edge tab.
    await tester.drag(find.byType(ListView), const Offset(0, -260));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('tucked_true')), findsOneWidget);
    expect(find.byKey(const ValueKey('expanded')), findsNothing);

    // Scroll up -> untucks back to frosted glass orb.
    await tester.drag(find.byType(ListView), const Offset(0, 120));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('expanded')), findsOneWidget);

    // Navigating to /login hides the pill completely.
    router.go(AppRoutes.login);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('expanded')), findsNothing);
    expect(find.byKey(const ValueKey('tucked_true')), findsNothing);
  });

  testWidgets('modal popup route hides pill via AssistantModalRouteObserver',
      (tester) async {
    final router = GoRouter(
      initialLocation: AppRoutes.customerHome,
      observers: [AssistantModalRouteObserver.instance],
      routes: [
        GoRoute(
          path: AppRoutes.customerHome,
          builder: (context, _) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () {
                  showDialog<void>(
                    context: context,
                    builder: (_) => const AlertDialog(title: Text('Modal')),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ],
    );

    await tester.pumpWidget(
      buildTestApp(
        router: router,
        authState: const AuthSessionState(
          status: AuthStatus.authenticated,
          user: activeCustomer,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(AssistantModalRouteObserver.instance.hasActivePopup.value, isFalse);

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(AssistantModalRouteObserver.instance.hasActivePopup.value, isTrue);

    Navigator.of(tester.element(find.text('Modal'))).pop();
    await tester.pumpAndSettle();

    expect(AssistantModalRouteObserver.instance.hasActivePopup.value, isFalse);
  });
}
