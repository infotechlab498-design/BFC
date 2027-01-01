import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/auth_redirect.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/bfc_food_art.dart';
import '../../domain/models/bfc_models.dart';
import '../../state/app_controller.dart';
import '../../state/app_state.dart';

class WebLoginScreen extends ConsumerStatefulWidget {
  const WebLoginScreen({super.key, this.signup = false});

  final bool signup;

  @override
  ConsumerState<WebLoginScreen> createState() => _WebLoginScreenState();
}

class _WebLoginScreenState extends ConsumerState<WebLoginScreen> {
  late bool _signup = widget.signup;
  bool _passwordVisible = false;
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (mounted) {
        ref.read(appControllerProvider.notifier).finishSplash();
      }
    });
  }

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
      if (_name.text.trim().length < 3) {
        controller.setAuthError('Please enter your full name.');
        return;
      }
      if (_validateLogin() != null) {
        controller.setAuthError(_validateLogin()!);
        return;
      }
      if (_password.text != _confirm.text) {
        controller.setAuthError('Passwords do not match.');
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
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 900 && size.height >= 480;
    final brandHeight = size.height < 500 ? 96.0 : 168.0;

    return Scaffold(
      backgroundColor: BfcColors.background,
      body: wide
          ? Row(
              children: [
                const Expanded(child: _BrandPanel()),
                Expanded(
                  child: _LoginCard(form: _form(state), scrollable: true),
                ),
              ],
            )
          : ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(
                bottom: MediaQuery.viewInsetsOf(context).bottom,
              ),
              children: [
                SizedBox(
                  height: brandHeight,
                  child: const _BrandPanel(compact: true),
                ),
                _LoginCard(form: _form(state)),
              ],
            ),
    );
  }

  Widget _form(AppState state) {
    return AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _signup ? 'Create your BFC account' : 'Sign in to BFC',
            style: const TextStyle(
              fontFamily: 'Manrope',
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: BfcColors.charcoal,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _signup
                ? 'Use one account for customer, merchant, rider, or Super Admin access.'
                : 'Enter your email and password. Super Admin accounts open the dashboard after login.',
            style: const TextStyle(color: BfcColors.mutedText, height: 1.4),
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              _ModeChip(
                label: 'Login',
                selected: !_signup,
                onTap: () => setState(() => _signup = false),
              ),
              const SizedBox(width: 8),
              _ModeChip(
                label: 'Sign Up',
                selected: _signup,
                onTap: () => setState(() => _signup = true),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (_signup) ...[
            TextField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Full Name',
                prefixIcon: Icon(Icons.person_outline),
              ),
            ),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Email Address',
              prefixIcon: Icon(Icons.email_outlined),
            ),
          ),
          if (_signup) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Phone Number (03xx-xxxxxxx)',
                prefixIcon: Icon(Icons.phone_outlined),
              ),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: !_passwordVisible,
            autofillHints: const [AutofillHints.password],
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'Password',
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: _passwordVisible ? 'Hide password' : 'Show password',
                onPressed: () =>
                    setState(() => _passwordVisible = !_passwordVisible),
                icon: Icon(
                  _passwordVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
              ),
            ),
          ),
          if (_signup) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _confirm,
              obscureText: !_passwordVisible,
              onSubmitted: (_) => _submit(),
              decoration: const InputDecoration(
                labelText: 'Confirm Password',
                prefixIcon: Icon(Icons.lock_outline),
              ),
            ),
          ],
          if (state.authError != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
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
          const SizedBox(height: 18),
          BfcPrimaryButton(
            text: state.authBusy
                ? 'Please wait...'
                : (_signup ? 'Create Account' : 'Sign In'),
            enabled: !state.authBusy,
            onClick: _submit,
          ),
          if (!_signup)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: state.authBusy
                    ? null
                    : () => ref
                          .read(appControllerProvider.notifier)
                          .requestPasswordReset(_email.text),
                child: const Text(
                  'Forgot Password?',
                  style: TextStyle(color: BfcColors.red),
                ),
              ),
            ),
          TextButton(
            onPressed: () => context.go('/merchant/register'),
            child: const Text(
              'Register your business — become a merchant',
              style: TextStyle(
                color: BfcColors.red,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          TextButton(
            onPressed: () => context.go('/home'),
            child: const Text('Continue browsing the menu'),
          ),
        ],
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 24 : 48),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [BfcColors.redBright, BfcColors.red, BfcColors.redDark],
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const BfcBrandMark(iconSize: 46, taglineVisible: true),
          if (!compact) ...[
            const SizedBox(height: 28),
            const Text(
              'Sign in to order food, manage a kitchen, deliver orders, or open the Super Admin dashboard.',
              style: TextStyle(color: Colors.white, fontSize: 16, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

class _LoginCard extends StatelessWidget {
  const _LoginCard({required this.form, this.scrollable = false});

  final Widget form;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final card = Center(
      child: Padding(
        padding: EdgeInsets.all(
          MediaQuery.sizeOf(context).height < 500 ? 12 : 24,
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Material(
            color: BfcColors.white,
            elevation: 0,
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.fromLTRB(28, 28, 28, 18),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: BfcColors.border),
              ),
              child: form,
            ),
          ),
        ),
      ),
    );
    if (!scrollable) return card;
    return SingleChildScrollView(child: card);
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 42,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? BfcColors.red : BfcColors.surfaceVariant,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: selected ? Colors.white : BfcColors.charcoal,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
