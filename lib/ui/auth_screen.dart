// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'brand_mark.dart';

typedef EmailPasswordAction = Future<bool> Function(
  String email,
  String password,
);

enum AuthView { signIn, signUp, checkEmail }

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.onSignIn,
    required this.onSignUp,
    required this.onResend,
    required this.onRecover,
    required this.onCode,
    required this.busy,
    required this.error,
  });

  final EmailPasswordAction onSignIn, onSignUp;
  final Future<bool> Function(String email) onResend;
  final VoidCallback onRecover, onCode;
  final bool busy;
  final String? error;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final email = TextEditingController();
  final password = TextEditingController();
  AuthView view = AuthView.signIn;
  bool visible = false, resent = false;

  @override
  void dispose() {
    email.dispose();
    password.dispose();
    super.dispose();
  }

  void changeView(AuthView next) {
    setState(() {
      view = next;
      visible = false;
      resent = false;
      password.clear();
      form.currentState?.reset();
    });
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false)) return;
    FocusScope.of(context).unfocus();
    final ok = await (view == AuthView.signUp
        ? widget.onSignUp(email.text.trim(), password.text)
        : widget.onSignIn(email.text.trim(), password.text));
    if (mounted && ok && view == AuthView.signUp) {
      setState(() {
        view = AuthView.checkEmail;
        password.clear();
        resent = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = colors.brightness == Brightness.dark;
    final checking = view == AuthView.checkEmail;
    final signingUp = view == AuthView.signUp;
    return Scaffold(
      backgroundColor: dark ? colors.surface : const Color(0xfff3f6f3),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const BrandMark(size: 44),
                      const SizedBox(width: 12),
                      Text(
                        'TrackSwift',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.8,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: Form(
                      key: form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Icon(
                            checking
                                ? Icons.mark_email_read_outlined
                                : signingUp
                                ? Icons.person_add_alt_1_outlined
                                : Icons.lock_open_rounded,
                            color: colors.primary,
                            size: 30,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            checking
                                ? 'Check your inbox'
                                : signingUp
                                ? 'Create your account'
                                : 'Welcome back',
                            style: Theme.of(context).textTheme.headlineMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1,
                                ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            checking
                                ? 'Open the verification link on this device to return to TrackSwift.'
                                : signingUp
                                ? 'Verify your email first. You can set up your organization next.'
                                : 'Sign in to your company workspace.',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: colors.onSurfaceVariant,
                                  height: 1.4,
                                ),
                          ),
                          const SizedBox(height: 24),
                          if (checking) ...[
                            Text(
                              email.text.trim(),
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (resent) ...[
                              const SizedBox(height: 12),
                              const Text(
                                'If verification is still needed, a new link was requested.',
                              ),
                            ],
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: widget.busy
                                  ? null
                                  : () async {
                                      final ok = await widget.onResend(
                                        email.text.trim(),
                                      );
                                      if (mounted && ok)
                                        setState(() => resent = true);
                                    },
                              child: const Text('Resend verification link'),
                            ),
                            TextButton(
                              onPressed: widget.busy
                                  ? null
                                  : () => changeView(AuthView.signIn),
                              child: const Text('Back to sign in'),
                            ),
                          ] else ...[
                            TextFormField(
                              controller: email,
                              keyboardType: TextInputType.emailAddress,
                              autofillHints: const [AutofillHints.email],
                              decoration: const InputDecoration(
                                labelText: 'Email address',
                                prefixIcon: Icon(Icons.alternate_email),
                              ),
                              validator: (v) =>
                                  RegExp(r'^[^ @]+@[^ @]+\.[^ @]+$')
                                      .hasMatch((v ?? '').trim())
                                  ? null
                                  : 'Enter a valid email address',
                            ),
                            const SizedBox(height: 16),
                            TextFormField(
                              controller: password,
                              obscureText: !visible,
                              autofillHints: signingUp
                                  ? const [AutofillHints.newPassword]
                                  : const [AutofillHints.password],
                              decoration: InputDecoration(
                                labelText: 'Password',
                                prefixIcon: const Icon(Icons.lock_outline),
                                suffixIcon: IconButton(
                                  tooltip: visible
                                      ? 'Hide password'
                                      : 'Show password',
                                  onPressed: () =>
                                      setState(() => visible = !visible),
                                  icon: Icon(
                                    visible
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                ),
                              ),
                              validator: (v) => (v ?? '').length >= 8
                                  ? null
                                  : 'Use at least 8 characters',
                              onFieldSubmitted: (_) {
                                if (!widget.busy) submit();
                              },
                            ),
                            if (!signingUp)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: widget.busy
                                      ? null
                                      : widget.onRecover,
                                  child: const Text('Forgot password?'),
                                ),
                              ),
                            const SizedBox(height: 16),
                            FilledButton(
                              onPressed: widget.busy ? null : submit,
                              child: Text(
                                signingUp ? 'Create account' : 'Sign in',
                              ),
                            ),
                            TextButton(
                              onPressed: widget.busy
                                  ? null
                                  : () => changeView(
                                      signingUp
                                          ? AuthView.signIn
                                          : AuthView.signUp,
                                    ),
                              child: Text(
                                signingUp
                                    ? 'Already have an account? Sign in'
                                    : 'New to TrackSwift? Create an account',
                              ),
                            ),
                          ],
                          if (widget.error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              widget.error!,
                              style: TextStyle(color: colors.primary),
                            ),
                          ],
                          if (widget.busy) ...[
                            const SizedBox(height: 12),
                            const LinearProgressIndicator(),
                          ],
                        ],
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: widget.busy ? null : widget.onCode,
                    child: const Text('Have an invitation or reset code?'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
