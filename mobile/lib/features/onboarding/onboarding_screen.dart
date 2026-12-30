import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/branding/bfc_brand.dart';
import '../../core/theme/bfc_colors.dart';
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
    return Scaffold(
      backgroundColor: BfcColors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
          child: Column(
            children: [
              Row(
                children: [
                  const BfcLogo(height: 36),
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
                    return Column(
                      children: [
                        const Spacer(),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 28,
                          ),
                          decoration: BoxDecoration(
                            color: BfcColors.background,
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(color: BfcColors.border),
                          ),
                          child: Column(
                            children: [
                              const BfcLogo(height: 118),
                              const SizedBox(height: 28),
                              Container(
                                width: 64,
                                height: 64,
                                decoration: const BoxDecoration(
                                  color: BfcColors.redSoft,
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  page.icon,
                                  color: BfcColors.red,
                                  size: 32,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Text(
                                page.title,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontFamily: 'Manrope',
                                  fontSize: 26,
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
                        const Spacer(),
                      ],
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
