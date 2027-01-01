import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../navigation/app_router.dart';
import '../services/app_analytics.dart';
import '../services/app_settings.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/brand_logo.dart';
import '../widgets/buttons.dart';
import '../widgets/surface_card.dart';

/// Sign-in gate shown after the splash screen.
///
/// Collects a username and a Gmail address, validates both locally and
/// hands over to the dashboard. The details are stored in [AppSettings] so
/// the profile can show and edit them later.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();
  late final TextEditingController _usernameController;
  late final TextEditingController _gmailController;
  final FocusNode _gmailFocus = FocusNode();

  bool _submitting = false;

  /// `local-part@gmail.com` — the only domain this gate accepts.
  static final RegExp _gmailPattern =
      RegExp(r'^[A-Za-z0-9_.+-]+@gmail\.com$', caseSensitive: false);

  @override
  void initState() {
    super.initState();
    _usernameController = TextEditingController();
    _gmailController = TextEditingController();
    _prefillFromSettings();
  }

  /// Fill the fields with the last signed-in details once storage is
  /// readable. Never overwrites something the user already typed.
  Future<void> _prefillFromSettings() async {
    final AppSettings settings = AppSettings.instance;
    await settings.ensureLoaded();
    if (!mounted) return;
    if (_usernameController.text.isEmpty) {
      _usernameController.text = settings.username;
    }
    if (_gmailController.text.isEmpty) {
      _gmailController.text = settings.email;
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _gmailController.dispose();
    _gmailFocus.dispose();
    super.dispose();
  }

  String? _validateUsername(String? value) {
    final String username = (value ?? '').trim();
    if (username.isEmpty) return 'Enter your username';
    if (username.length < 3) return 'Username needs at least 3 characters';
    if (!RegExp(r'^[A-Za-z]+$').hasMatch(username)) {
      return 'Use letters only';
    }
    return null;
  }

  /// The gate only accepts Gmail addresses, so anything that is not a
  /// well-formed `…@gmail.com` is turned away with a message naming the
  /// domain that is actually required.
  String? _validateGmail(String? value) {
    final String email = (value ?? '').trim();
    if (email.isEmpty) return 'Enter your Gmail address';
    if (!email.contains('@')) {
      return 'Enter a valid address, e.g. name@gmail.com';
    }
    if (!_gmailPattern.hasMatch(email)) {
      return 'Only @gmail.com addresses are accepted';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final FormState? form = _formKey.currentState;
    if (form == null || !form.validate()) return;

    setState(() => _submitting = true);

    final AppSettings settings = AppSettings.instance;
    // Persist the signed-in details. The in-memory values update right
    // away; the disk write is best effort and must not gate the entry.
    unawaited(settings.setUsername(_usernameController.text));
    unawaited(settings.setEmail(_gmailController.text));

    // A short pause so the button reads as "signing in" instead of
    // jumping straight to the dashboard.
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted) return;

    unawaited(AppAnalytics.loginCompleted());
    unawaited(AppAnalytics.accountRegistered());
    Navigator.of(context).pushReplacementNamed(AppRoutes.shell);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.page,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _WelcomePanel(),
                  const SizedBox(height: 24),
                  SurfaceCard(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Sign in',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                              color: AppColors.primaryText,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'Use your username and Gmail to continue.',
                            style: TextStyle(
                              fontSize: 13.5,
                              height: 1.4,
                              color: AppColors.secondaryText,
                            ),
                          ),
                          const SizedBox(height: 22),
                          TextFormField(
                            key: const Key('login-username-field'),
                            controller: _usernameController,
                            enabled: !_submitting,
                            textInputAction: TextInputAction.next,
                            textCapitalization: TextCapitalization.none,
                            autofillHints: const [AutofillHints.username],
                            decoration: const InputDecoration(
                              labelText: 'Username',
                              hintText: 'e.g. bijaya',
                              prefixIcon: Icon(
                                Icons.person_outline_rounded,
                              ),
                            ),
                            validator: _validateUsername,
                            onFieldSubmitted: (_) {
                              FocusScope.of(context)
                                  .requestFocus(_gmailFocus);
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const Key('login-gmail-field'),
                            controller: _gmailController,
                            focusNode: _gmailFocus,
                            enabled: !_submitting,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.done,
                            autofillHints: const [AutofillHints.email],
                            decoration: const InputDecoration(
                              labelText: 'Gmail',
                              hintText: 'name@gmail.com',
                              prefixIcon: Icon(
                                Icons.mail_outline_rounded,
                              ),
                            ),
                            validator: _validateGmail,
                            onFieldSubmitted: (_) => _submit(),
                          ),
                          const SizedBox(height: 24),
                          PrimaryButton(
                            key: const Key('login-sign-in-button'),
                            label: 'Sign in',
                            icon: Icons.arrow_forward_rounded,
                            loading: _submitting,
                            onPressed: _submit,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Center(
                    child: Text(
                      'SignaCheck  ·  Similarity is not proof',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: AppColors.secondaryText,
                      ),
                    ),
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

/// Navy brand panel: logo, welcome line and what the account is for.
class _WelcomePanel extends StatelessWidget {
  const _WelcomePanel();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(24, 30, 24, 28),
      decoration: BoxDecoration(
        color: AppColors.primaryNavy,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [
          BoxShadow(
            color: Color(0x330B2450),
            blurRadius: 26,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        children: [
          const BrandLogo(size: 64, shadow: true),
          const SizedBox(height: 18),
          const Text(
            'Welcome back',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.4,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Sign in to continue comparing and\nverifying signatures.',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13.5,
              height: 1.5,
              color: AppColors.onDarkTextMuted,
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.accentCyan.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: AppColors.accentCyan.withValues(alpha: 0.35),
              ),
            ),
            child: const Text(
              'COMPARE  ·  VERIFY  ·  TRUST',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.4,
                color: AppColors.accentCyan,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
