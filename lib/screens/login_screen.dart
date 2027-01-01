import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_routes.dart';
import '../brand.dart';
import '../models/home_server.dart';
import '../services/connection.dart';
import '../services/ha_auth.dart';
import '../services/storage.dart';
import '../widgets/brand_background.dart';
import '../widgets/brand_mark.dart';
import 'homes_screen.dart';
import 'permissions_screen.dart';

/// Quinteca sign-in. Talks to the controller's login API directly, so the
/// customer never sees a Home Assistant page.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.server, this.message});

  final HomeServer server;

  /// Optional note at the top, e.g. "Your session expired".
  final String? message;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _code = TextEditingController();
  final _codeFocus = FocusNode();

  String? _base;
  LoginStep? _step;
  String? _error;
  bool _busy = false;
  bool _hidePassword = true;

  HomeServer get server => widget.server;
  bool get _askingCode => _step?.needsCode ?? false;

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _code.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final base = _base ??= await Connection.pickBaseUrl(server);
      final previous = _step;
      LoginStep step;
      if (previous == null || !_askingCode) {
        step = await HaAuth.start(server, base);
        if (step.fields.any((f) => f.name == 'username')) {
          step = await HaAuth.submit(server, base, step, {
            'username': _username.text.trim(),
            'password': _password.text,
          });
        }
      } else {
        step = await HaAuth.submit(
            server, base, previous, {'code': _code.text.trim()});
      }
      // "Choose a 2FA method" step: take the first one automatically.
      for (var i = 0;
          i < 3 &&
              !step.done &&
              !step.needsCode &&
              step.error == null &&
              !step.fields.any((f) => f.name == 'username');
          i++) {
        step = await HaAuth.submit(server, base, step, const {});
      }
      if (!mounted) {
        return;
      }
      if (step.done) {
        HapticFeedback.mediumImpact();
        await _finish();
        return;
      }
      setState(() {
        _step = step;
        _error = step.error;
        if (step.needsCode) {
          _code.clear();
          WidgetsBinding.instance
              .addPostFrameCallback((_) => _codeFocus.requestFocus());
        }
      });
      if (_error != null) {
        HapticFeedback.heavyImpact();
      }
    } on AuthException catch (e) {
      setState(() {
        _error = e.message;
        _step = null;
      });
      HapticFeedback.heavyImpact();
    } catch (e) {
      setState(() {
        _error = 'Sign-in failed: $e';
        _step = null;
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _finish() async {
    if (!appStorage.permissionsAsked) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => const PermissionsScreen(isOnboarding: true),
        ),
      );
      if (!mounted) {
        return;
      }
    }
    openServer(context, server);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: const Color(0xFF07182B),
      ),
      child: Scaffold(
        backgroundColor: Brand.primary,
        body: BrandBackground(
          child: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: BrandMarkWhite(size: 84)),
                        const SizedBox(height: 18),
                        Text(
                          _askingCode
                              ? 'Two-step verification'
                              : 'Welcome home',
                          textAlign: TextAlign.center,
                          style: text.headlineSmall?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _askingCode
                              ? 'Enter the code from your authenticator app.'
                              : 'Sign in to ${server.name}',
                          textAlign: TextAlign.center,
                          style:
                              text.bodyMedium?.copyWith(color: Colors.white70),
                        ),
                        if (widget.message != null) ...[
                          const SizedBox(height: 16),
                          _Note(
                              text: widget.message!,
                              icon: Icons.info_outline_rounded),
                        ],
                        const SizedBox(height: 28),
                        GlassCard(
                          child: AnimatedSize(
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeOutCubic,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: _askingCode
                                  ? _codeFields()
                                  : _passwordFields(),
                            ),
                          ),
                        ),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: _error == null
                              ? const SizedBox(height: 20)
                              : Padding(
                                  key: ValueKey(_error),
                                  padding:
                                      const EdgeInsets.only(top: 16, bottom: 4),
                                  child: _Note(
                                    text: _error!,
                                    icon: Icons.error_outline_rounded,
                                    color: const Color(0xFFFFB4A9),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 8),
                        BrandButton(
                          label: _askingCode ? 'Verify' : 'Sign in',
                          busyLabel: 'Signing in...',
                          busy: _busy,
                          onPressed: _submit,
                        ),
                        const SizedBox(height: 12),
                        if (_askingCode)
                          TextButton(
                            style: TextButton.styleFrom(
                                foregroundColor: Colors.white70),
                            onPressed: _busy
                                ? null
                                : () => setState(() {
                                      _step = null;
                                      _error = null;
                                    }),
                            child: const Text('Back'),
                          )
                        else
                          TextButton(
                            style: TextButton.styleFrom(
                                foregroundColor: Colors.white70),
                            onPressed: () => Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                  builder: (_) => const HomesScreen()),
                            ),
                            child: const Text('Change home'),
                          ),
                        const SizedBox(height: 20),
                        Text(
                          '${Brand.company} · ${Brand.tagline}',
                          textAlign: TextAlign.center,
                          style:
                              text.bodySmall?.copyWith(color: Colors.white38),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _passwordFields() => [
        TextFormField(
          controller: _username,
          style: const TextStyle(color: Colors.white),
          cursorColor: Brand.accent,
          autocorrect: false,
          enableSuggestions: false,
          autofillHints: const [AutofillHints.username],
          textInputAction: TextInputAction.next,
          decoration: brandInput('Username', Icons.person_outline_rounded),
          validator: (v) =>
              (v ?? '').trim().isEmpty ? 'Enter your username' : null,
        ),
        const SizedBox(height: 14),
        TextFormField(
          controller: _password,
          style: const TextStyle(color: Colors.white),
          cursorColor: Brand.accent,
          obscureText: _hidePassword,
          autofillHints: const [AutofillHints.password],
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          decoration: brandInput(
            'Password',
            Icons.lock_outline_rounded,
            suffix: IconButton(
              color: Colors.white70,
              icon: Icon(_hidePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined),
              onPressed: () => setState(() => _hidePassword = !_hidePassword),
            ),
          ),
          validator: (v) => (v ?? '').isEmpty ? 'Enter your password' : null,
        ),
      ];

  List<Widget> _codeFields() => [
        TextFormField(
          controller: _code,
          focusNode: _codeFocus,
          style: const TextStyle(
              color: Colors.white, fontSize: 22, letterSpacing: 8),
          textAlign: TextAlign.center,
          cursorColor: Brand.accent,
          keyboardType: TextInputType.number,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 8,
          onFieldSubmitted: (_) => _submit(),
          decoration:
              brandInput('Code', Icons.pin_outlined).copyWith(counterText: ''),
          validator: (v) =>
              (v ?? '').trim().length < 6 ? 'Enter the 6-digit code' : null,
        ),
      ];
}

class _Note extends StatelessWidget {
  const _Note(
      {required this.text, required this.icon, this.color = Colors.white70});

  final String text;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(text, style: TextStyle(color: color))),
      ],
    );
  }
}
