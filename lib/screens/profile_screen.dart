import 'package:flutter/material.dart';

import '../navigation/app_router.dart';
import '../services/app_settings.dart';
import '../services/history_store.dart';
import '../services/signature_session.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Profile tab: who is using the app, the two preferences that change
/// behaviour, the data stored on this device and the about/privacy notes.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  /// Kept in sync with `pubspec.yaml`.
  static const String version = '1.0.0';

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    AppSettings.instance.ensureLoaded();
    HistoryStore.instance.ensureLoaded();
  }

  Future<void> _editProfile() async {
    final AppSettings settings = AppSettings.instance;
    final TextEditingController usernameController = TextEditingController(
      text: settings.username,
    );
    final TextEditingController nameController = TextEditingController(
      text: settings.name,
    );
    final TextEditingController emailController = TextEditingController(
      text: settings.email,
    );
    final GlobalKey<FormState> formKey = GlobalKey<FormState>();

    final bool saved =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Edit profile'),
            content: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextFormField(
                    controller: usernameController,
                    autofocus: true,
                    textCapitalization: TextCapitalization.none,
                    decoration: const InputDecoration(
                      labelText: 'Username',
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateUsername,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Name',
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateName,
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: emailController,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(
                      labelText: 'Email',
                      border: OutlineInputBorder(),
                    ),
                    validator: _validateEmail,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () {
                  // Only leave the dialog when every field is valid —
                  // the same rules the login form applies.
                  if (formKey.currentState!.validate()) {
                    Navigator.of(dialogContext).pop(true);
                  }
                },
                child: const Text('Save'),
              ),
            ],
          ),
        ) ??
        false;

    if (saved) {
      await settings.setUsername(usernameController.text);
      await settings.setName(nameController.text);
      await settings.setEmail(emailController.text);
    }

    // showDialog's future completes as soon as the route pops, while the
    // dialog is still animating out; releasing its controllers right away
    // makes the exiting TextField (and its focused caret) touch a disposed
    // controller. Wait out the transition first.
    await Future<void>.delayed(const Duration(milliseconds: 250));
    usernameController.dispose();
    nameController.dispose();
    emailController.dispose();
  }

  // Same rules as the login gate, so an account edited here stays valid.
  String? _validateUsername(String? value) {
    final String username = (value ?? '').trim();
    if (username.isEmpty) return 'Enter your username';
    if (username.length < 3) return 'Username needs at least 3 characters';
    if (!RegExp(r'^[A-Za-z]+$').hasMatch(username)) {
      return 'Use letters only';
    }
    return null;
  }

  String? _validateName(String? value) {
    if ((value ?? '').trim().isEmpty) return 'Enter your name';
    return null;
  }

  String? _validateEmail(String? value) {
    final String email = (value ?? '').trim();
    if (email.isEmpty) return 'Enter your Gmail address';
    if (!email.contains('@')) {
      return 'Enter a valid address, e.g. name@gmail.com';
    }
    if (!RegExp(
      r'^[A-Za-z0-9_.+-]+@gmail\.com$',
      caseSensitive: false,
    ).hasMatch(email)) {
      return 'Only @gmail.com addresses are accepted';
    }
    return null;
  }

  /// Back to the login gate: the shell is dropped from the stack so the
  /// back button cannot return to a signed-out session, and the captured
  /// signatures go with it so the next account cannot see them.
  void _signOut() {
    SignatureSession.reset();
    Navigator.of(context).pushNamedAndRemoveUntil(
      AppRoutes.login,
      (Route<dynamic> route) => false,
    );
  }

  Future<void> _confirmClearHistory() async {
    final bool confirmed =
        await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Clear all data?'),
            content: const Text(
              'Every saved comparison and its previews is deleted from '
              'this device.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text(
                  'Clear',
                  style: TextStyle(color: AppColors.error),
                ),
              ),
            ],
          ),
        ) ??
        false;

    if (!confirmed || !mounted) return;
    await HistoryStore.instance.clear();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('History cleared.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: ListenableBuilder(
        listenable: Listenable.merge(
          <Listenable>[AppSettings.instance, HistoryStore.instance],
        ),
        builder: (BuildContext context, _) {
          final AppSettings settings = AppSettings.instance;
          final HistoryStore store = HistoryStore.instance;

          return ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.page,
              AppSpacing.sm,
              AppSpacing.page,
              AppSpacing.xl,
            ),
            children: [
              const Text(
                'Profile',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                  color: AppColors.primaryText,
                ),
              ),
              const SizedBox(height: 16),
              _ProfileCard(
                name: settings.name,
                username: settings.username,
                email: settings.email,
                initials: settings.initials,
                onEdit: _editProfile,
              ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Account'),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _InfoRow(
                      icon: Icons.badge_outlined,
                      title: 'Username',
                      value: settings.username,
                    ),
                    const Divider(indent: 56, endIndent: 16),
                    _ActionRow(
                      icon: Icons.logout_rounded,
                      title: 'Sign out',
                      subtitle: 'Return to the login screen',
                      color: AppColors.primaryBlue,
                      onTap: _signOut,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Preferences'),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _SwitchRow(
                      icon: Icons.image_outlined,
                      title: 'Keep signature previews',
                      subtitle:
                          'Store small previews with each comparison so '
                          'history can show what was compared. Applies to '
                          'new records.',
                      value: settings.keepPreviews,
                      onChanged: settings.setKeepPreviews,
                    ),
                    const Divider(indent: 56, endIndent: 16),
                    _SwitchRow(
                      icon: Icons.cloud_outlined,
                      title: 'Use cloud comparison',
                      subtitle:
                          'Send comparisons to the backend when one is '
                          'configured. Otherwise everything stays on this '
                          'device.',
                      value: settings.cloudComparison,
                      onChanged: settings.setCloudComparison,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'Data on this device'),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _InfoRow(
                      icon: Icons.history_rounded,
                      title: 'Saved comparisons',
                      value: store.count == 0
                          ? 'None'
                          : '${store.count} · ${_formatBytes(store.storageBytes)}',
                    ),
                    const Divider(indent: 56, endIndent: 16),
                    _ActionRow(
                      icon: Icons.delete_outline_rounded,
                      title: 'Clear history',
                      subtitle: 'Delete every saved comparison',
                      color: AppColors.error,
                      onTap: store.count == 0 ? null : _confirmClearHistory,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeader(title: 'About'),
              SurfaceCard(
                padding: EdgeInsets.zero,
                child: Column(
                  children: [
                    _InfoRow(
                      icon: Icons.info_outline_rounded,
                      title: 'Version',
                      value: ProfileScreen.version,
                    ),
                    const Divider(indent: 56, endIndent: 16),
                    _InfoRow(
                      icon: Icons.code_rounded,
                      title: 'Developer',
                      value: 'Bijaya Subedi',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              const InfoBanner(
                icon: Icons.privacy_tip_outlined,
                title: 'Privacy',
                message:
                    'Signatures, previews and comparison scores stay on '
                    'this device unless you enable cloud comparison. Your '
                    'username and Gmail are stored locally and never '
                    'shared.',
                color: AppColors.accentCyan,
                background: AppColors.cyanSoft,
              ),
              const SizedBox(height: 20),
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
          );
        },
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes <= 0) return '0 KB';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

// ---------------------------------------------------------------------------
// Profile card
// ---------------------------------------------------------------------------

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.name,
    required this.username,
    required this.email,
    required this.initials,
    required this.onEdit,
  });

  final String name;
  final String username;
  final String email;
  final String initials;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      child: Row(
        children: [
          Container(
            width: 60,
            height: 60,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primaryNavy,
              shape: BoxShape.circle,
            ),
            child: Text(
              initials,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: 0.6,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '@$username',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primaryBlue,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  email,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          TextButton(
            onPressed: onEdit,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.primaryBlue,
              backgroundColor: AppColors.primaryBlueSoft,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.pill),
              ),
            ),
            child: const Text('Edit'),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Rows
// ---------------------------------------------------------------------------

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: AppColors.primaryBlueSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, size: 18, color: AppColors.primaryBlue),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: AppColors.primaryBlue,
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      child: Row(
        children: [
          Icon(icon, size: 19, color: AppColors.secondaryText),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primaryText,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            if (onTap != null)
              Icon(Icons.chevron_right_rounded, size: 20, color: color),
          ],
        ),
      ),
    );
  }
}
