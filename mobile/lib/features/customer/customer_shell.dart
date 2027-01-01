import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/bfc_food_art.dart';
import '../../state/app_controller.dart';

export 'home_screen.dart';

class CustomerShell extends ConsumerWidget {
  const CustomerShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  BfcBottomTab get _tab {
    if (location.startsWith('/categories') || location.startsWith('/listing')) {
      return BfcBottomTab.categories;
    }
    if (location.startsWith('/offers') ||
        location.startsWith('/offer') ||
        location.startsWith('/deal')) {
      return BfcBottomTab.offers;
    }
    if (location.startsWith('/orders')) {
      return BfcBottomTab.orders;
    }
    if (location.startsWith('/profile') || location.startsWith('/reviews')) {
      return BfcBottomTab.profile;
    }
    return BfcBottomTab.home;
  }

  bool get _showPrimaryNav {
    return location == '/home' ||
        location == '/categories' ||
        location == '/offers' ||
        location == '/orders' ||
        location == '/profile';
  }

  void _go(BuildContext context, BfcBottomTab tab) {
    switch (tab) {
      case BfcBottomTab.categories:
        context.go('/categories');
      case BfcBottomTab.offers:
        context.go('/offers');
      case BfcBottomTab.orders:
        context.go('/orders');
      case BfcBottomTab.profile:
        context.go('/profile');
      case BfcBottomTab.home:
        context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(appControllerProvider);
    final responsive = BfcResponsive.fromContext(context);
    final showNav = _showPrimaryNav;

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: SafeArea(
        bottom: false,
        child: Row(
          children: [
            if (showNav && responsive.useNavigationRail)
              NavigationRail(
                backgroundColor: BfcColors.white,
                scrollable: true,
                selectedIndex: _tab.index,
                onDestinationSelected: (index) =>
                    _go(context, BfcBottomTab.values[index]),
                labelType: NavigationRailLabelType.all,
                leading: Column(
                  children: [
                    const SizedBox(height: 8),
                    const BfcClocheIcon(
                      size: 34,
                      color: BfcColors.red,
                      accentColor: BfcColors.gold,
                    ),
                    const SizedBox(height: 10),
                    BfcCartIconButton(
                      cartCount: state.cartCount,
                      onClick: () => context.push('/cart'),
                      tint: BfcColors.red,
                    ),
                  ],
                ),
                destinations: const [
                  NavigationRailDestination(
                    icon: Icon(Icons.home_outlined),
                    selectedIcon: Icon(Icons.home),
                    label: Text('Home'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.grid_view_outlined),
                    selectedIcon: Icon(Icons.grid_view),
                    label: Text('Categories'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.local_offer_outlined),
                    selectedIcon: Icon(Icons.local_offer),
                    label: Text('Offers'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.receipt_long_outlined),
                    selectedIcon: Icon(Icons.receipt_long),
                    label: Text('Orders'),
                  ),
                  NavigationRailDestination(
                    icon: Icon(Icons.person_outline),
                    selectedIcon: Icon(Icons.person),
                    label: Text('Profile'),
                  ),
                ],
              ),
            Expanded(child: child),
          ],
        ),
      ),
      bottomNavigationBar: showNav && !responsive.useNavigationRail
          ? BfcBottomNavBar(
              selectedTab: _tab,
              activeOrdersCount: state.activeOrdersCount,
              onSelectTab: (tab) => _go(context, tab),
            )
          : null,
    );
  }
}
