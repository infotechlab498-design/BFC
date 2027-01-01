import 'package:flutter/material.dart';

import '../../core/errors/user_facing_error.dart';
import '../../core/theme/bfc_colors.dart';
import '../../core/theme/bfc_responsive.dart';
import '../../core/utils/formatters.dart';
import 'admin_json.dart';

class AdminConfigBanner extends StatelessWidget {
  const AdminConfigBanner({super.key, this.supabaseConfigured = false});

  final bool supabaseConfigured;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BfcColors.orangeSoft,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: BfcColors.gold),
      ),
      child: Text(
        supabaseConfigured
            ? 'Live marketplace data could not be loaded from Supabase. Navigation stays available. This page is not showing demo records as live data.'
            : 'Live marketplace data is unavailable because the public SUPABASE_ANON_KEY is not configured. Navigation stays available. This page is not showing demo records as live data.',
        style: const TextStyle(
          color: BfcColors.charcoal,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
      ),
    );
  }
}

class AdminKpiCard extends StatelessWidget {
  const AdminKpiCard({
    super.key,
    required this.label,
    required this.value,
    this.hint,
    this.color = BfcColors.red,
  });

  final String label;
  final String value;
  final String? hint;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 210,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BfcColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: BfcColors.mutedText,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: TextStyle(
              color: color,
              fontSize: 22,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(
              hint!,
              style: const TextStyle(color: BfcColors.subtleText, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

class AdminEmptyState extends StatelessWidget {
  const AdminEmptyState({
    super.key,
    required this.title,
    required this.message,
    this.icon = Icons.inbox_outlined,
  });

  final String title;
  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BfcColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 36, color: BfcColors.mutedText),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(color: BfcColors.mutedText, height: 1.4),
          ),
        ],
      ),
    );
  }
}

class AdminErrorState extends StatelessWidget {
  const AdminErrorState({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AdminEmptyState(
          icon: Icons.error_outline,
          title: 'Could not load this section',
          message: message,
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    );
  }
}

class AdminStatusChip extends StatelessWidget {
  const AdminStatusChip({super.key, required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final upper = label.toUpperCase();
    Color bg = BfcColors.surfaceVariant;
    Color fg = BfcColors.charcoal;
    if (upper.contains('ACTIVE') ||
        upper.contains('APPROVED') ||
        upper.contains('DELIVERED') ||
        upper.contains('PAID') ||
        upper.contains('VERIFIED')) {
      bg = BfcColors.successSoft;
      fg = BfcColors.success;
    } else if (upper.contains('PENDING') ||
        upper.contains('AWAITING') ||
        upper.contains('NEW')) {
      bg = BfcColors.orangeSoft;
      fg = BfcColors.orange;
    } else if (upper.contains('SUSPEND') ||
        upper.contains('REJECT') ||
        upper.contains('CANCEL') ||
        upper.contains('FAIL')) {
      bg = BfcColors.redSoft;
      fg = BfcColors.red;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class AdminSearchBar extends StatelessWidget {
  const AdminSearchBar({
    super.key,
    required this.controller,
    required this.hint,
    required this.onSubmit,
    this.trailing,
  });

  final TextEditingController controller;
  final String hint;
  final VoidCallback onSubmit;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: controller,
      onSubmitted: (_) => onSubmit(),
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: const Icon(Icons.search),
        filled: true,
        fillColor: BfcColors.white,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: BfcColors.border),
        ),
      ),
    );
    final searchButton = FilledButton(
      onPressed: onSubmit,
      child: const Text('Search'),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 640) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field,
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [searchButton, ?trailing],
              ),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: 8),
            searchButton,
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          ],
        );
      },
    );
  }
}

class AdminRecordCard extends StatelessWidget {
  const AdminRecordCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.status,
    this.actions = const [],
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String subtitle;
  final String? status;
  final List<Widget> actions;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  ?leading,
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                  ),
                  if (status != null && status!.isNotEmpty)
                    AdminStatusChip(label: status!),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 6),
              Text(
                subtitle,
                style: const TextStyle(
                  color: BfcColors.mutedText,
                  height: 1.35,
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class AdminBarChart extends StatelessWidget {
  const AdminBarChart({
    super.key,
    required this.points,
    required this.valueKey,
  });

  final List<Map<String, dynamic>> points;
  final String valueKey;

  @override
  Widget build(BuildContext context) {
    if (points.isEmpty) {
      return const AdminEmptyState(
        title: 'No trend data',
        message: 'Daily order and revenue points will appear after live metrics load.',
      );
    }
    final values = [
      for (final point in points)
        adminNum(point, [valueKey, 'orders', 'gmv_pkr']),
    ];
    final max = values.fold<num>(
      1,
      (prev, value) => value > prev ? value : prev,
    );
    return Container(
      height: 180,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: BfcColors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: BfcColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < points.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: FractionallySizedBox(
                          heightFactor: (values[i] / max).clamp(0.04, 1),
                          child: Container(
                            decoration: BoxDecoration(
                              color: BfcColors.red,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      adminText(points[i], ['label', 'day_date'], '${i + 1}'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 10),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String adminPkr(Map<String, dynamic> row, List<String> keys) {
  return formatPkr(adminNum(row, keys));
}

Future<bool> confirmAdminAction(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Confirm',
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

Future<String?> promptAdminText(
  BuildContext context, {
  required String title,
  String hint = '',
  String initial = '',
  bool obscure = false,
  bool passwordRules = false,
}) {
  return showDialog<String>(
    context: context,
    builder: (context) => _AdminTextDialog(
      title: title,
      hint: hint,
      initial: initial,
      obscure: obscure,
      passwordRules: passwordRules,
    ),
  );
}

Future<Map<String, String>?> promptAdminForm(
  BuildContext context, {
  required String title,
  required List<AdminFormField> fields,
}) {
  return showDialog<Map<String, String>>(
    context: context,
    builder: (context) => _AdminFormDialog(title: title, fields: fields),
  );
}

class AdminFormField {
  const AdminFormField({
    required this.key,
    required this.label,
    this.initial = '',
    this.obscure = false,
    this.passwordRules = false,
    this.passwordOptional = false,
    this.readOnly = false,
    this.keyboardType,
  });

  final String key;
  final String label;
  final String initial;
  final bool obscure;
  final bool passwordRules;
  final bool passwordOptional;
  final bool readOnly;
  final TextInputType? keyboardType;
}

class AdminPasswordCheck {
  const AdminPasswordCheck(this.password);

  final String password;

  bool get hasMinLength => password.length >= 8;
  bool get hasLetter => RegExp('[A-Za-z]').hasMatch(password);
  bool get hasNumber => RegExp('[0-9]').hasMatch(password);
  bool get isValid => hasMinLength && hasLetter && hasNumber;

  String get suggestion {
    if (password.isEmpty) {
      return 'Use at least 8 characters, with a letter and a number.';
    }
    if (isValid) return 'Password meets the requirements.';
    final missing = <String>[
      if (!hasMinLength)
        '${8 - password.length} more character${8 - password.length == 1 ? '' : 's'}',
      if (!hasLetter) 'a letter',
      if (!hasNumber) 'a number',
    ];
    if (missing.length == 1) return 'Add ${missing.first}.';
    if (missing.length == 2) return 'Add ${missing.first} and ${missing.last}.';
    return 'Add ${missing[0]}, ${missing[1]}, and ${missing[2]}.';
  }
}

class AdminPasswordChecklist extends StatelessWidget {
  const AdminPasswordChecklist({
    super.key,
    required this.password,
    this.optional = false,
  });

  final String password;
  final bool optional;

  @override
  Widget build(BuildContext context) {
    final check = AdminPasswordCheck(password);
    final started = password.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            optional && !started
                ? 'Leave blank to keep the current password.'
                : check.suggestion,
            style: TextStyle(
              color: !started
                  ? BfcColors.mutedText
                  : check.isValid
                  ? BfcColors.success
                  : BfcColors.red,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 10,
            runSpacing: 4,
            children: [
              _PasswordRuleLine(
                met: check.hasMinLength,
                label: '8+ characters',
              ),
              _PasswordRuleLine(met: check.hasLetter, label: 'Letter'),
              _PasswordRuleLine(met: check.hasNumber, label: 'Number'),
            ],
          ),
        ],
      ),
    );
  }
}

class _PasswordRuleLine extends StatelessWidget {
  const _PasswordRuleLine({required this.met, required this.label});

  final bool met;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            met ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 14,
            color: met ? BfcColors.success : BfcColors.mutedText,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              color: met ? BfcColors.success : BfcColors.mutedText,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }
}

class _AdminTextDialog extends StatefulWidget {
  const _AdminTextDialog({
    required this.title,
    required this.hint,
    required this.initial,
    required this.obscure,
    required this.passwordRules,
  });

  final String title;
  final String hint;
  final String initial;
  final bool obscure;
  final bool passwordRules;

  @override
  State<_AdminTextDialog> createState() => _AdminTextDialogState();
}

class _AdminTextDialogState extends State<_AdminTextDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initial);
    if (widget.passwordRules) {
      _controller.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text.trim();
    if (widget.passwordRules && !AdminPasswordCheck(value).isValid) {
      setState(() {});
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _controller,
            obscureText: widget.obscure,
            autofocus: true,
            decoration: InputDecoration(hintText: widget.hint),
            onSubmitted: (_) => _save(),
          ),
          if (widget.passwordRules)
            AdminPasswordChecklist(password: _controller.text),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _AdminFormDialog extends StatefulWidget {
  const _AdminFormDialog({required this.title, required this.fields});

  final String title;
  final List<AdminFormField> fields;

  @override
  State<_AdminFormDialog> createState() => _AdminFormDialogState();
}

class _AdminFormDialogState extends State<_AdminFormDialog> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final field in widget.fields)
        field.key: TextEditingController(text: field.initial),
    };
    for (final field in widget.fields) {
      if (field.passwordRules) {
        _controllers[field.key]!.addListener(_refresh);
      }
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final field in widget.fields) {
      final controller = _controllers[field.key]!;
      if (field.passwordRules) controller.removeListener(_refresh);
      controller.dispose();
    }
    super.dispose();
  }

  bool get _passwordsValid {
    for (final field in widget.fields) {
      if (!field.passwordRules) continue;
      final password = _controllers[field.key]!.text.trim();
      if (field.passwordOptional && password.isEmpty) continue;
      if (!AdminPasswordCheck(password).isValid) {
        return false;
      }
    }
    return true;
  }

  void _save() {
    if (!_passwordsValid) {
      setState(() {});
      return;
    }
    Navigator.pop(context, {
      for (final entry in _controllers.entries)
        entry.key: entry.value.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: BfcResponsive.clampDialogWidth(context, 420),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.62,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final field in widget.fields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextField(
                          controller: _controllers[field.key],
                          obscureText: field.obscure,
                          readOnly: field.readOnly,
                          keyboardType: field.keyboardType,
                          decoration: InputDecoration(labelText: field.label),
                        ),
                        if (field.passwordRules)
                          AdminPasswordChecklist(
                            password: _controllers[field.key]!.text,
                            optional: field.passwordOptional,
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

void showAdminSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<void> showRiderCredentials(
  BuildContext context, {
  required String merchantId,
  required String riderCode,
  required String email,
  required String password,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Rider login'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Share these details with the rider. After sign-in, and again after logout, the rider must enter the merchant ID and rider ID before orders appear.',
          ),
          const SizedBox(height: 12),
          SelectableText('Merchant ID: $merchantId'),
          const SizedBox(height: 6),
          SelectableText('Rider ID: $riderCode'),
          const SizedBox(height: 6),
          SelectableText('Email: $email'),
          const SizedBox(height: 6),
          SelectableText('Temporary password: $password'),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

Future<void> showAdminCredentials(
  BuildContext context, {
  required String email,
  required String password,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Merchant login'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Share these credentials with the merchant. The password is shown only now because it is stored hashed.',
          ),
          const SizedBox(height: 12),
          SelectableText('Email: $email'),
          const SizedBox(height: 6),
          SelectableText('Temporary password: $password'),
          const SizedBox(height: 12),
          const Text(
            'When this merchant signs in, the app opens that kitchen dashboard.',
          ),
        ],
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

String? adminAccountFormError({
  required String name,
  required String email,
  required String password,
  int minNameLength = 2,
}) {
  if (name.trim().length < minNameLength) {
    return 'Enter a valid name of at least $minNameLength characters.';
  }
  final trimmedEmail = email.trim();
  if (!trimmedEmail.contains('@') || trimmedEmail.length < 5) {
    return 'Enter a valid email.';
  }
  if (password.length < 8 ||
      !RegExp('[A-Za-z]').hasMatch(password) ||
      !RegExp('[0-9]').hasMatch(password)) {
    return 'Password must be at least 8 characters and include a letter and a number.';
  }
  return null;
}

Future<void> runAdminAction(
  BuildContext context,
  Future<void> Function() action, {
  required VoidCallback onSuccess,
  String successMessage = 'Saved.',
}) async {
  try {
    await action();
    if (context.mounted) {
      showAdminSnack(context, successMessage);
      onSuccess();
    }
  } catch (error) {
    if (context.mounted) {
      showAdminSnack(context, userFacingError(error));
    }
  }
}
