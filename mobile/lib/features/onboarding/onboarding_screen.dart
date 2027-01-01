import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/branding/bfc_brand.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../state/app_controller.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _pageController = PageController();
  int _page = 0;

  static const _pages = [
    _OnboardingPageData(
      title: 'Welcome to BFC',
      body: 'Order pizza, burgers, rolls, and family deals from partner kitchens across Pakistan.',
      icon: Icons.restaurant_menu_rounded,
    ),
    _OnboardingPageData(
      title: 'Choose your kitchen',
      body: 'Browse categories, pick half or full sizes, and build a cart from live BFC menus.',
      icon: Icons.storefront_outlined,
    ),
    _OnboardingPageData(
      title: 'Pay and track',
      body: 'Prepaid orders wait for payment verification. Track every kitchen and rider update in one place.',
      icon: Icons.delivery_dining_outlined,
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _finish() {
    return ref.read(appControllerProvider.notifier).completeOnboarding();
  }

  @override
  Widget build(BuildContext context) {
    final last = _page == _pages.length - 1;
    final resp = BfcResponsive.fromContext(context);
    final logoHeight = resp.isShort ? 56.0 : 118.0;
    return Scaffold(
      backgroundColor: BfcColors.white,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            resp.horizontalPadding + 10,
            12,
            resp.horizontalPadding + 10,
            20,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  BfcLogo(height: resp.isShort ? 28 : 36),
                  const Spacer(),
                  TextButton(onPressed: _finish, child: const Text('Skip')),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _pages.length,
                  onPageChanged: (index) => setState(() => _page = index),
                  itemBuilder: (context, index) {
                    final page = _pages[index];
                    return LayoutBuilder(
                      builder: (context, constraints) {
                        return SingleChildScrollView(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: constraints.maxHeight,
                            ),
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: resp.contentMaxWidth ?? 560,
                                ),
                                child: Container(
                                  width: double.infinity,
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: resp.isShort ? 16 : 28,
                                  ),
                                  decoration: BoxDecoration(
                                    color: BfcColors.background,
                                    borderRadius: BorderRadius.circular(28),
                                    border: Border.all(color: BfcColors.border),
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      BfcLogo(height: logoHeight),
                                      SizedBox(height: resp.isShort ? 12 : 28),
                                      Container(
                                        width: resp.isShort ? 48 : 64,
                                        height: resp.isShort ? 48 : 64,
                                        decoration: const BoxDecoration(
                                          color: BfcColors.redSoft,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          page.icon,
                                          color: BfcColors.red,
                                          size: resp.isShort ? 24 : 32,
                                        ),
                                      ),
                                      SizedBox(height: resp.isShort ? 12 : 20),
                                      Text(
                                        page.title,
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          fontFamily: 'Manrope',
                                          fontSize: resp.isShort ? 22 : 26,
                                          fontWeight: FontWeight.w800,
                                          color: BfcColors.ink,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        page.body,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(
                                          color: BfcColors.mutedText,
                                          height: 1.45,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 220),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: i == _page ? BfcColors.red : BfcColors.border,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () {
                    if (last) {
                      _finish();
                      return;
                    }
                    _pageController.nextPage(
                      duration: const Duration(milliseconds: 280),
                      curve: Curves.easeOutCubic,
                    );
                  },
                  child: Text(last ? 'Get started' : 'Next'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OnboardingPageData {
  const _OnboardingPageData({
    required this.title,
    required this.body,
    required this.icon,
  });

  final String title;
  final String body;
  final IconData icon;
}
