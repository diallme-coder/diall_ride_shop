import 'package:flutter/material.dart';

import '../models.dart';
import '../swift_app.dart';
import 'common.dart';

/// Change the signed-in user's password. Other devices are signed out.
Future<void> showChangePasswordDialog(BuildContext context) async {
  final changed = await showDialog<bool>(context: context, builder: (_) => const _ChangePasswordDialog());
  if (changed == true && context.mounted) showMessage(context, 'Password changed. Other devices were signed out.');
}

class _ChangePasswordDialog extends StatefulWidget {
  const _ChangePasswordDialog();

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    final api = SwiftScope.of(context).api;
    try {
      final data = asMap(await api.post('/me/password', {'currentPassword': _current.text, 'newPassword': _next.text}));
      await api.saveTokens('${data['accessToken']}', '${data['refreshToken']}');
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final staff = !const ['customer', 'driver', 'merchant'].contains(SwiftScope.of(context).session.user?.role);
    final minLength = staff ? 12 : 8;
    return AlertDialog(
      title: const Text('Change password'),
      content: SizedBox(
        width: 380,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(
              controller: _current,
              obscureText: true,
              autofillHints: const [AutofillHints.password],
              decoration: const InputDecoration(labelText: 'Current password'),
              validator: (v) => (v ?? '').isEmpty ? 'Required' : null,
            ),
            TextFormField(
              controller: _next,
              obscureText: true,
              autofillHints: const [AutofillHints.newPassword],
              decoration: InputDecoration(labelText: 'New password', helperText: 'At least $minLength characters'),
              validator: (v) => (v ?? '').length < minLength ? 'At least $minLength characters' : null,
            ),
            TextFormField(
              controller: _confirm,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Repeat new password'),
              validator: (v) => v != _next.text ? 'Passwords do not match' : null,
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: _busy ? null : _save, child: const Text('Change password')),
      ],
    );
  }
}
