import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/routing/auth_redirect.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/widgets/bfc_common_components.dart';
import '../../core/widgets/bfc_food_art.dart';
import '../../state/app_controller.dart';

class MerchantRegisterScreen extends ConsumerStatefulWidget {
  const MerchantRegisterScreen({super.key});

  @override
  ConsumerState<MerchantRegisterScreen> createState() =>
      _MerchantRegisterScreenState();
}

class _MerchantRegisterScreenState
    extends ConsumerState<MerchantRegisterScreen> {
  final _owner = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _cnic = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  final _business = TextEditingController();
  final _type = TextEditingController();
  final _city = TextEditingController(text: 'Rawalpindi');
  final _area = TextEditingController();
  final _address = TextEditingController();
  final _opening = TextEditingController(text: '11:00 AM');
  final _closing = TextEditingController(text: '01:00 AM');
  final _notes = TextEditingController();
  bool _passwordVisible = false;

  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      final controller = ref.read(appControllerProvider.notifier);
      controller.finishSplash();
      await controller.captureCustomerLocation();
      final app = ref.read(appControllerProvider);
      if (!mounted) return;
      if (_area.text.isEmpty && app.gpsAddressLabel.isNotEmpty) {
        _area.text = app.gpsAddressLabel;
      }
    });
  }

  @override
  void dispose() {
    _owner.dispose();
    _email.dispose();
    _phone.dispose();
    _cnic.dispose();
    _password.dispose();
    _confirm.dispose();
    _business.dispose();
    _type.dispose();
    _city.dispose();
    _area.dispose();
    _address.dispose();
    _opening.dispose();
    _closing.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final controller = ref.read(appControllerProvider.notifier);
    final app = ref.read(appControllerProvider);
    if (_password.text != _confirm.text) {
      controller.setAuthError('Passwords do not match.');
      return;
    }
    if (app.gpsLat == null || app.gpsLng == null) {
      await controller.captureCustomerLocation();
    }
    final latest = ref.read(appControllerProvider);
    if (latest.gpsLat == null || latest.gpsLng == null) {
      controller.setAuthError(
        'Turn on location so the kitchen GPS pin can be saved with this application.',
      );
      return;
    }
    await controller.registerMerchant(
      ownerName: _owner.text,
      email: _email.text,
      phone: _phone.text,
      password: _password.text,
      cnic: _cnic.text,
      businessName: _business.text,
      businessType: _type.text,
      city: _city.text,
      areaName: _area.text,
      address: _address.text,
      lat: latest.gpsLat!,
      lng: latest.gpsLng!,
      openingTime: _opening.text,
      closingTime: _closing.text,
      notes: _notes.text,
    );
    if (!mounted) return;
    final account = ref.read(appControllerProvider).account;
    if (account != null) {
      context.go(homeForRole(account.role));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(appControllerProvider);
    final resp = BfcResponsive.fromContext(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: BfcColors.background,
        body: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            _header(context),
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: resp.contentMaxWidth ?? 560,
                ),
                child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: BfcColors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: BfcColors.border),
                    ),
                    child: const Text(
                      'Submit your kitchen details for Super Admin verification. After you send this form you can open the merchant dashboard, and actions stay locked until the application is approved.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  _field(_owner, 'Owner full name', Icons.person),
                  _field(_email, 'Email address', Icons.email, email: true),
                  _field(_phone, 'Phone number', Icons.phone, phone: true),
                  _field(_cnic, 'CNIC number', Icons.badge),
                  _field(
                    _business,
                    'Business / kitchen name',
                    Icons.storefront,
                  ),
                  _field(
                    _type,
                    'Business type (e.g. Fast food)',
                    Icons.category,
                  ),
                  _field(_city, 'City', Icons.location_city),
                  _field(_area, 'Area / sector', Icons.map),
                  _field(_address, 'Full kitchen address', Icons.home),
                  _field(_opening, 'Opening time', Icons.schedule),
                  _field(_closing, 'Closing time', Icons.schedule),
                  _field(
                    _notes,
                    'Notes for verification (optional)',
                    Icons.notes,
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: state.locationBusy
                        ? null
                        : () => ref
                              .read(appControllerProvider.notifier)
                              .captureCustomerLocation(),
                    icon: const Icon(Icons.my_location, color: BfcColors.red),
                    label: Text(
                      state.gpsAddressLabel.isEmpty
                          ? 'Use current kitchen GPS location'
                          : 'Kitchen GPS: ${state.gpsAddressLabel}',
                    ),
                  ),
                  const SizedBox(height: 8),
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
                  const SizedBox(height: 12),
                  TextField(
                    controller: _confirm,
                    obscureText: !_passwordVisible,
                    decoration: const InputDecoration(
                      labelText: 'Confirm password',
                      prefixIcon: Icon(Icons.lock),
                    ),
                  ),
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
                  const SizedBox(height: 16),
                  BfcPrimaryButton(
                    text: state.authBusy
                        ? 'Submitting...'
                        : 'Submit for approval',
                    enabled: !state.authBusy,
                    onClick: _submit,
                  ),
                ],
              ),
            ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _header(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(6, 4, 14, 18),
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
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: () {
                  if (context.canPop()) {
                    context.pop();
                  } else {
                    context.go('/signup');
                  }
                },
                icon: const Icon(Icons.arrow_back, color: Colors.white),
              ),
            ),
            const BfcBrandMark(iconSize: 36, taglineVisible: true),
            const SizedBox(height: 8),
            const Text(
              'Register your business',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white,
                fontSize: 24,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Become a BFC kitchen partner',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white),
            ),
          ],
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label,
    IconData icon, {
    bool email = false,
    bool phone = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        keyboardType: email
            ? TextInputType.emailAddress
            : phone
            ? TextInputType.phone
            : TextInputType.text,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon)),
      ),
    );
  }
}
