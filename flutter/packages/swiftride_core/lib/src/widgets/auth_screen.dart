import 'package:flutter/material.dart';

import '../api_client.dart';
import '../swift_app.dart';
import 'common.dart';

/// Sign in / create account. Pass [registerRole] to allow self sign-up (customer, driver, merchant).
class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, required this.appName, required this.tagline, required this.icon, this.registerRole, this.bullets = const []});
  final String appName;
  final String tagline;
  final IconData icon;
  final String? registerRole;
  final List<String> bullets;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _phone, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final session = SwiftScope.of(context).session;
    try {
      if (_register) {
        await session.register(
          fullName: _name.text,
          email: _email.text,
          phone: _phone.text,
          password: _password.text,
          role: widget.registerRole!,
        );
      } else {
        await session.signIn(_email.text, _password.text);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final form = _buildForm(theme);
    return Scaffold(
      appBar: AppBar(actions: const [ThemeToggleButton()], backgroundColor: Colors.transparent),
      extendBodyBehindAppBar: true,
      body: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 900) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 56, 24, 24),
              child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 440), child: form)),
            ),
          );
        }
        return Row(children: [
          Expanded(child: _BrandPanel(appName: widget.appName, tagline: widget.tagline, icon: widget.icon, bullets: widget.bullets)),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(32),
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: form),
              ),
            ),
          ),
        ]);
      }),
    );
  }

  Widget _buildForm(ThemeData theme) {
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(color: theme.colorScheme.primary, borderRadius: BorderRadius.circular(14)),
            child: Icon(widget.icon, color: theme.colorScheme.onPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(widget.appName, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700))),
        ]),
        const SizedBox(height: 24),
        Text(_register ? 'Create your account' : 'Welcome back', style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: 4),
        Text(_register ? 'It takes less than a minute.' : 'Sign in to continue.', style: theme.textTheme.bodyLarge),
        const SizedBox(height: 24),
        if (widget.registerRole != null) ...[
          SegmentedButton<bool>(
            segments: const [ButtonSegment(value: false, label: Text('Sign in')), ButtonSegment(value: true, label: Text('Create account'))],
            selected: {_register},
            onSelectionChanged: (s) => setState(() {
              _register = s.first;
              _error = null;
            }),
          ),
          const SizedBox(height: 20),
        ],
        if (_register) ...[
          TextFormField(
            controller: _name,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.name],
            decoration: const InputDecoration(labelText: 'Full name', prefixIcon: Icon(Icons.person_outline), border: OutlineInputBorder()),
            validator: (v) => (v ?? '').trim().length < 2 ? 'Enter your name' : null,
          ),
          const SizedBox(height: 14),
        ],
        TextFormField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          autofillHints: const [AutofillHints.email],
          decoration: InputDecoration(
            labelText: _register ? 'Email' : 'Email or phone',
            prefixIcon: const Icon(Icons.alternate_email),
            border: const OutlineInputBorder(),
          ),
          validator: (v) {
            final value = (v ?? '').trim();
            if (_register && !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(value)) return 'Enter a valid email';
            if (!_register && value.length < 3) return 'Enter your email or phone';
            return null;
          },
        ),
        const SizedBox(height: 14),
        if (_register) ...[
          TextFormField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.next,
            autofillHints: const [AutofillHints.telephoneNumber],
            decoration: const InputDecoration(labelText: 'Mobile number (optional)', prefixIcon: Icon(Icons.phone_outlined), border: OutlineInputBorder()),
          ),
          const SizedBox(height: 14),
        ],
        TextFormField(
          controller: _password,
          obscureText: !_showPassword,
          autofillHints: [_register ? AutofillHints.newPassword : AutofillHints.password],
          onFieldSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Password',
            prefixIcon: const Icon(Icons.lock_outline),
            border: const OutlineInputBorder(),
            helperText: _register ? 'At least 8 characters' : null,
            suffixIcon: IconButton(
              tooltip: _showPassword ? 'Hide password' : 'Show password',
              icon: Icon(_showPassword ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _showPassword = !_showPassword),
            ),
          ),
          validator: (v) => _register && (v ?? '').length < 8 ? 'Use at least 8 characters' : ((v ?? '').isEmpty ? 'Enter your password' : null),
        ),
        if (_error != null) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: theme.colorScheme.errorContainer, borderRadius: BorderRadius.circular(12)),
            child: Text(_error!, style: TextStyle(color: theme.colorScheme.onErrorContainer)),
          ),
        ],
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _submit,
          style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          child: _busy
              ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(_register ? 'Create account' : 'Sign in'),
        ),
      ]),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({required this.appName, required this.tagline, required this.icon, required this.bullets});
  final String appName;
  final String tagline;
  final IconData icon;
  final List<String> bullets;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.45)!], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      padding: const EdgeInsets.all(56),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 56, color: Colors.white),
        const SizedBox(height: 24),
        Text(appName, style: Theme.of(context).textTheme.displaySmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        const SizedBox(height: 12),
        Text(tagline, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Colors.white.withAlpha(220))),
        const SizedBox(height: 32),
        for (final b in bullets)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(children: [
              const Icon(Icons.check_circle_outline, color: Colors.white),
              const SizedBox(width: 12),
              Expanded(child: Text(b, style: const TextStyle(color: Colors.white, fontSize: 16))),
            ]),
          ),
      ]),
    );
  }
}
