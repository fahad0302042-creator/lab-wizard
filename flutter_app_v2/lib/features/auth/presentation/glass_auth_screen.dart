import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/providers.dart';
import '../../../core/build_info.dart';
import '../../../core/theme/glass_theme.dart';
import '../../../core/widgets/glass/glass.dart';
import '../../glass/glass_controls.dart';

/// The first screen, and the only one a person sees before they have a shelf.
///
/// Same three fields and the same three validations as before, on glass. One
/// deliberate change: a failed sign-in states the server's reason in its own
/// band above the button, rather than as a line of text under the password
/// field, where it read like a complaint about the password itself.
class GlassAuthScreen extends ConsumerStatefulWidget {
  const GlassAuthScreen({super.key});

  @override
  ConsumerState<GlassAuthScreen> createState() => _GlassAuthScreenState();
}

class _GlassAuthScreenState extends ConsumerState<GlassAuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _obscure = true;

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_form.currentState?.validate() != true) return;
    final auth = ref.read(authProvider.notifier);
    FocusScope.of(context).unfocus();
    if (_signUp) {
      await auth.signUp(_name.text, _email.text, _password.text);
    } else {
      await auth.signIn(_email.text, _password.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final auth = ref.watch(authProvider);

    if (auth.phase == AuthPhase.awaitingVerification) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: GlassPanel(
                  radius: GlassRadius.panel,
                  blur: 30,
                  gradient: glass.liftGradient,
                  padding: const EdgeInsets.fromLTRB(22, 26, 22, 26),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: glass.green.withValues(alpha: .18),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          Icons.mark_email_read_outlined,
                          size: 21,
                          color: glass.green,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Check your inbox',
                        style: GlassType.sheetTitle.copyWith(
                          color: glass.text,
                          fontSize: 21,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'We sent a confirmation link to ${_email.text}. '
                        'Confirm it, then sign in.',
                        textAlign: TextAlign.center,
                        style: GlassType.body.copyWith(
                          color: glass.textSoft,
                          fontSize: 13,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: glass.blue,
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Text(
                          'LAB WIZARD',
                          style: GlassType.mono.copyWith(
                            color: glass.textSoft,
                            fontSize: 10.5,
                            letterSpacing: 2.2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 26),
                    Text(
                      _signUp ? 'Start a shelf.' : 'Your shelf\nis waiting.',
                      style: GlassType.pageTitle.copyWith(
                        color: glass.text,
                        fontSize: 34,
                        height: 1.04,
                        letterSpacing: -1.6,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _signUp
                          ? 'One account, the same store room as the web app.'
                          : 'Sign in with the account you already use.',
                      style: GlassType.body.copyWith(
                        color: glass.textSoft,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                    const SizedBox(height: 26),
                    GlassPanel(
                      radius: GlassRadius.panel,
                      blur: 26,
                      gradient: glass.liftGradient,
                      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_signUp) ...[
                            GlassField(
                              controller: _name,
                              label: 'Your name',
                              textCapitalization: TextCapitalization.words,
                              validator: (value) =>
                                  (value ?? '').trim().isEmpty
                                  ? 'Enter your name'
                                  : null,
                            ),
                            const SizedBox(height: 12),
                          ],
                          GlassField(
                            controller: _email,
                            label: 'Email',
                            keyboardType: TextInputType.emailAddress,
                            validator: (value) => (value ?? '').contains('@')
                                ? null
                                : 'Enter a valid email',
                          ),
                          const SizedBox(height: 12),
                          GlassField(
                            controller: _password,
                            label: 'Password',
                            obscure: _obscure,
                            validator: (value) =>
                                (value ?? '').length < 6
                                ? 'At least 6 characters'
                                : null,
                            trailing: GestureDetector(
                              onTap: () =>
                                  setState(() => _obscure = !_obscure),
                              behavior: HitTestBehavior.opaque,
                              child: Padding(
                                padding: const EdgeInsets.only(left: 8),
                                child: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                  size: 17,
                                  color: glass.textDim,
                                ),
                              ),
                            ),
                          ),
                          if (auth.error != null) ...[
                            const SizedBox(height: 12),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: glass.red.withValues(alpha: .14),
                                borderRadius: BorderRadius.circular(
                                  GlassRadius.control,
                                ),
                                border: Border.all(
                                  color: glass.red.withValues(alpha: .35),
                                  width: .5,
                                ),
                              ),
                              child: Text(
                                auth.error!,
                                style: GlassType.body.copyWith(
                                  color: glass.red,
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 18),
                          GlassActionButton(
                            label: _signUp ? 'Create account' : 'Sign in',
                            busy: auth.isBusy,
                            onTap: _submit,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Center(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: auth.isBusy
                            ? null
                            : () => setState(() {
                                _signUp = !_signUp;
                                _form.currentState?.reset();
                              }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          child: Text(
                            _signUp
                                ? 'I already have an account'
                                : 'Create a new account',
                            style: GlassType.rowTitle.copyWith(
                              color: glass.blue,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Text(
                        'Lab Wizard 2 · $buildStamp',
                        style: GlassType.mono.copyWith(
                          color: glass.textDim,
                          fontSize: 9,
                          letterSpacing: .8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
