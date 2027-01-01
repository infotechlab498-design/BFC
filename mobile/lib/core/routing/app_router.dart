import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/admin/admin_shell_screen.dart';
import '../../features/auth/auth_screen.dart';
import '../../features/auth/web_login_screen.dart';
import '../../features/customer/cart_checkout_screens.dart';
import '../../features/customer/catalog_screens.dart';
import '../../features/customer/customer_account_screens.dart';
import '../../features/customer/customer_shell.dart';
import '../../features/customer/location_gate_screen.dart';
import '../../features/merchant/create_deal_screen.dart';
import '../../features/merchant/deal_form_layout.dart';
import '../../features/merchant/incoming_order_alarm_host.dart';
import '../../features/merchant/merchant_availability_screen.dart';
import '../../features/merchant/merchant_dashboard_screen.dart';
import '../../features/merchant/merchant_order_details_screen.dart';
import '../../features/merchant/merchant_deal_areas_screen.dart';
import '../../features/merchant/merchant_register_screen.dart';
import '../../features/rider/rider_dashboard_screen.dart';
import '../../features/rider/rider_unlock_screen.dart';
import '../../features/splash/splash_screen.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import 'auth_redirect.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier<int>(0);
  ref.listen(appControllerProvider, (_, _) => refresh.value++);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, state) {
      final app = ref.read(appControllerProvider);
      if (!app.splashDone &&
          state.matchedLocation != '/splash' &&
          state.matchedLocation != '/login' &&
          state.matchedLocation != '/signup' &&
          state.matchedLocation != '/merchant/register') {
        pendingAuthLocation = state.uri.toString();
      }
      final redirect = resolveAuthRedirect(
        splashDone: app.splashDone,
        sessionReady: app.sessionReady,
        role: app.account?.role,
        signedIn: app.account != null,
        riderAccessUnlocked: app.riderAccessUnlocked,
        locationReady: app.locationReady,
        location: state.matchedLocation,
      );
      if (app.splashDone &&
          app.sessionReady &&
          state.matchedLocation == '/splash') {
        final pending = adminPathFromPending(pendingAuthLocation);
        pendingAuthLocation = null;
        if (pending != null) {
          if (app.account?.role == UserRole.superAdmin) {
            return pending;
          }
          return app.account == null
              ? '/login'
              : homeForRole(app.account?.role);
        }
      }
      return redirect;
    },
    routes: [
      GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
      GoRoute(path: '/location', builder: (_, _) => const LocationGateScreen()),
      GoRoute(
        path: '/login',
        builder: (_, _) => kIsWeb ? const WebLoginScreen() : const AuthScreen(),
      ),
      GoRoute(
        path: '/signup',
        builder: (_, _) => kIsWeb
            ? const WebLoginScreen(signup: true)
            : const AuthScreen(signup: true),
      ),
      GoRoute(path: '/cart', builder: (_, _) => const CartScreen()),
      GoRoute(path: '/checkout', builder: (_, _) => const CheckoutScreen()),
      GoRoute(
        path: '/notifications',
        builder: (_, _) {
          final role = ref.read(appControllerProvider).account?.role;
          const screen = NotificationsScreen();
          if (role == UserRole.merchant) {
            return const IncomingOrderAlarmHost(child: screen);
          }
          return screen;
        },
      ),
      GoRoute(path: '/reviews', builder: (_, _) => const ReviewsScreen()),
      GoRoute(
        path: '/listing',
        builder: (_, state) => ProductListingScreen(
          category: state.uri.queryParameters['category'],
          query: state.uri.queryParameters['q'] ?? '',
        ),
      ),
      GoRoute(
        path: '/product/:id',
        builder: (_, state) =>
            ProductDetailScreen(productId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/offer/:id',
        builder: (_, state) =>
            OfferDetailScreen(offerId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/deal/:id',
        builder: (_, state) =>
            DealDetailScreen(dealId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/order/:id',
        builder: (_, state) =>
            OrderDetailScreen(orderId: state.pathParameters['id']!),
      ),
      GoRoute(
        path: '/track/:id',
        builder: (_, state) => OrderDetailScreen(
          orderId: state.pathParameters['id']!,
          tracking: true,
        ),
      ),
      GoRoute(
        path: '/merchant/register',
        builder: (_, _) => const MerchantRegisterScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => IncomingOrderAlarmHost(child: child),
        routes: [
          GoRoute(
            path: '/merchant',
            builder: (_, _) => const MerchantDashboardScreen(),
          ),
          GoRoute(
            path: '/merchant/availability',
            builder: (_, _) => const MerchantAvailabilityScreen(),
          ),
          GoRoute(
            path: '/merchant/deals/new',
            pageBuilder: (context, state) =>
                _merchantFormPage(context, state, const CreateDealScreen()),
          ),
          GoRoute(
            path: '/merchant/areas',
            pageBuilder: (context, state) => _merchantFormPage(
              context,
              state,
              const MerchantDealAreasScreen(),
            ),
          ),
          GoRoute(
            path: '/merchant/orders/:orderCode',
            builder: (_, state) => MerchantOrderDetailsScreen(
              orderCode: state.pathParameters['orderCode'] ?? '',
            ),
          ),
        ],
      ),
      GoRoute(path: '/rider', builder: (_, _) => const RiderDashboardScreen()),
      GoRoute(
        path: '/rider/unlock',
        builder: (_, _) => const RiderUnlockScreen(),
      ),
      GoRoute(
        path: '/admin',
        builder: (_, state) => AdminShellScreen(
          initialSection: state.uri.queryParameters['section'],
        ),
      ),
      ShellRoute(
        builder: (context, state, child) =>
            CustomerShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/home', builder: (_, _) => const HomeScreen()),
          GoRoute(
            path: '/categories',
            builder: (_, _) => const CategoriesScreen(),
          ),
          GoRoute(path: '/offers', builder: (_, _) => const OffersScreen()),
          GoRoute(path: '/orders', builder: (_, _) => const OrdersScreen()),
          GoRoute(path: '/profile', builder: (_, _) => const ProfileScreen()),
        ],
      ),
    ],
  );
});

Page<void> _merchantFormPage(
  BuildContext context,
  GoRouterState state,
  Widget child,
) {
  final popup = DealFormLayout.isPopup(MediaQuery.sizeOf(context).width);
  if (!popup) {
    return MaterialPage<void>(key: state.pageKey, child: child);
  }
  return CustomTransitionPage<void>(
    key: state.pageKey,
    opaque: false,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 140),
    child: child,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      return FadeTransition(opacity: animation, child: child);
    },
  );
}
