import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/auth_redirect.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/bfc_food_art.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({super.key, this.signup = false});

  final bool signup;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  late bool _signup = widget.signup;
  bool _passwordVisible = false;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  String? _validateLogin() {
    final email = _email.text.trim();
    if (email.isEmpty) return 'Please enter your email address.';
    if (!email.contains('@') || !email.contains('.')) {
      return 'Please enter a valid email address.';
    }
    if (_password.text.isEmpty) return 'Please enter your password.';
    if (_password.text.length < 6) {
      return 'Password must be at least 6 characters.';
    }
    return null;
  }

  Future<void> _submit() async {
    final controller = ref.read(appControllerProvider.notifier);
    if (_signup) {
      if (_password.text != _confirm.text) {
        controller.showMessage('Passwords do not match');
        return;
      }
      await controller.signup(
        fullName: _name.text,
        email: _email.text,
        phone: _phone.text,
        password: _password.text,
      );
    } else {
      final validationError = _validateLogin();
      if (validationError != null) {
        controller.setAuthError(validationError);
        return;
      }
      await controller.login(_email.text, _password.text);
    }
    if (!mounted) return;
    final app = ref.read(appControllerProvider);
    final account = app.account;
    if (account != null) {
      if (app.pendingCheckoutAfterAuth && account.role == UserRole.customer) {
        context.go('/checkout');
      } else {
        context.go(homeForRole(account.role));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    return Scaffold(
      backgroundColor: BfcColors.background,
      body: ListView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Container(
            width: double.infinity,
            padding: EdgeInsets.fromLTRB(10, 10, 10, resp.isShort ? 10 : 16),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [BfcColors.redBright, BfcColors.red, BfcColors.redDark],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
            ),
            child: SafeArea(
              bottom: false,
              child: Column(
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: IconButton(
                      onPressed: () {
                        if (context.canPop()) {
                          context.pop();
                        } else {
                          context.go('/home');
                        }
                      },
                      icon: const Icon(Icons.arrow_back, color: Colors.white),
                    ),
                  ),
                  BfcBrandMark(
                    iconSize: resp.isShort ? 28 : 38,
                    taglineVisible: false,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Welcome to BFC',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: resp.isShort ? 20 : 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    state.pendingCheckoutAfterAuth
                        ? 'Sign in or create an account to complete your order'
                        : 'Fast ordering across Pakistan',
                    style: const TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 24),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: BfcColors.border.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      for (final entry in const [
                        (false, 'Login'),
                        (true, 'Sign Up'),
                      ])
                        Expanded(
                          child: InkWell(
                            onTap: () => setState(() => _signup = entry.$1),
                            child: Container(
                              height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: _signup == entry.$1
                                    ? BfcColors.red
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                entry.$2,
                                style: TextStyle(
                                  color: _signup == entry.$1
                                      ? Colors.white
                                      : BfcColors.charcoal,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: BfcColors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: BfcColors.border),
                  ),
                  child: Column(
                    children: [
                      if (_signup) ...[
                        TextField(
                          controller: _name,
                          decoration: const InputDecoration(
                            labelText: 'Full Name',
                            prefixIcon: Icon(Icons.person),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email Address',
                          prefixIcon: Icon(Icons.email),
                        ),
                      ),
                      if (_signup) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Phone Number (03xx-xxxxxxx)',
                            prefixIcon: Icon(Icons.phone),
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: !_passwordVisible,
                        decoration: InputDecoration(
                          labelText: 'Password',
                          prefixIcon: const Icon(Icons.lock),
                          suffixIcon: IconButton(
                            onPressed: () => setState(
                              () => _passwordVisible = !_passwordVisible,
                            ),
                            icon: Icon(
                              _passwordVisible
                                  ? Icons.visibility_off
                                  : Icons.visibility,
                            ),
                          ),
                        ),
                      ),
                      if (_signup) ...[
                        const SizedBox(height: 12),
                        TextField(
                          controller: _confirm,
                          obscureText: !_passwordVisible,
                          decoration: const InputDecoration(
                            labelText: 'Confirm Password',
                            prefixIcon: Icon(Icons.lock),
                          ),
                        ),
                      ],
                      if (state.authError != null) ...[
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: BfcColors.redSoft,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            state.authError!,
                            style: const TextStyle(color: BfcColors.redDark),
                          ),
                        ),
                      ],
                      if (state.authNotice != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          state.authNotice!,
                          style: const TextStyle(color: BfcColors.success),
                        ),
                      ],
                      const SizedBox(height: 12),
                      BfcPrimaryButton(
                        text: state.authBusy
                            ? 'Please wait...'
                            : (_signup ? 'Create Account' : 'Sign In'),
                        enabled: !state.authBusy,
                        onClick: _submit,
                      ),
                      if (!_signup)
                        TextButton(
                          onPressed: () => ref
                              .read(appControllerProvider.notifier)
                              .requestPasswordReset(_email.text),
                          child: const Text(
                            'Forgot Password?',
                            style: TextStyle(color: BfcColors.red),
                          ),
                        ),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            if (_signup) {
                              _name.text = 'Ayesha Khan';
                              _email.text = 'ayesha.khan@bfcpak.demo';
                              _phone.text = '0300-1234567';
                              _password.text = 'password123';
                              _confirm.text = 'password123';
                            } else {
                              _email.text = 'demo.customer@bfcpak.com';
                              _password.text = 'password123';
                            }
                          });
                        },
                        child: const Text('Fill Demo Customer Credentials'),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: () => context.push('/merchant/register'),
                        child: const Text(
                          'Register your business — become a merchant',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: BfcColors.red,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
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
