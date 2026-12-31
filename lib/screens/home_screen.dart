import 'package:flutter/material.dart';

import '../models/comparison_record.dart';
import '../navigation/app_router.dart';
import '../services/app_settings.dart';
import '../services/history_store.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';
import '../theme/verdict_style.dart';
import '../utils/formatters.dart';
import '../widgets/brand_logo.dart';
import '../widgets/buttons.dart';
import '../widgets/section_header.dart';
import '../widgets/status_chip.dart';
import '../widgets/surface_card.dart';

/// Main dashboard: brand header, welcome block, hero action, feature grid,
/// recent comparisons, quick access and a privacy note.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, this.onTabSelected});

  /// Lets the header jump straight to another bottom-navigation tab.
  final ValueChanged<int>? onTabSelected;

  void _openNotifications(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => const _NotificationsSheet(),
    );
  }

  void _openPrivacy(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => const _PrivacySheet(),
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
              _Header(
                initials: settings.initials,
                onNotifications: () => _openNotifications(context),
                onProfile: () => onTabSelected?.call(3),
              ),
              const SizedBox(height: 20),
              _WelcomeSection(name: settings.name),
              const SizedBox(height: 24),
              HeroComparisonCard(
                onStart: () => Navigator.of(context).pushNamed(
                  AppRoutes.comparison,
                ),
              ),
              const SizedBox(height: 26),
              SectionHeader(
                title: 'What you can do',
                actionLabel: 'Compare now',
                onAction: () =>
                    Navigator.of(context).pushNamed(AppRoutes.comparison),
              ),
              _FeatureGrid(
                onDraw: () => Navigator.of(context).pushNamed(
                  AppRoutes.drawSignature,
                ),
                onUpload: () => Navigator.of(context).pushNamed(
                  AppRoutes.uploadSignature,
                ),
                onScan: () => Navigator.of(context).pushNamed(
                  AppRoutes.scanSignature,
                ),
                onCompare: () => Navigator.of(context).pushNamed(
                  AppRoutes.comparison,
                ),
              ),
              const SizedBox(height: 26),
              SectionHeader(
                title: 'Recent comparisons',
                actionLabel: 'See all',
                onAction: () => onTabSelected?.call(1),
              ),
              _RecentComparisons(records: store.records.take(3).toList()),
              const SizedBox(height: 26),
              const SectionHeader(title: 'Quick access'),
              _QuickAccess(
                onHistory: () => onTabSelected?.call(1),
                onPrivacy: () => _openPrivacy(context),
              ),
              const SizedBox(height: 20),
              const InfoBanner(
                icon: Icons.shield_outlined,
                title: 'Your signatures stay private',
                message:
                    'Signatures are used only for comparison. Unless you '
                    'turn on cloud comparison in your profile, nothing '
                    'leaves this device.',
              ),
              const SizedBox(height: 24),
              const Center(
                child: Text(
                  'SignaCheck  ·  Developed by Bijaya Subedi',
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
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({
    required this.initials,
    required this.onNotifications,
    required this.onProfile,
  });

  final String initials;
  final VoidCallback onNotifications;
  final VoidCallback onProfile;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const BrandLogo(size: 40),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'SignaCheck',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              color: AppColors.primaryText,
            ),
          ),
        ),
        _RoundIconButton(
          icon: Icons.notifications_none_rounded,
          onTap: onNotifications,
          badge: true,
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: onProfile,
          child: Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: AppColors.primaryNavy,
              shape: BoxShape.circle,
            ),
            child: Text(
              initials,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: Colors.white,
                letterSpacing: 0.4,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onTap,
    this.badge = false,
  });

  final IconData icon;
  final VoidCallback onTap;
  final bool badge;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Ink(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(AppRadius.md),
          border: Border.all(color: AppColors.border),
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(icon, size: 21, color: AppColors.primaryText),
            if (badge)
              Positioned(
                top: 9,
                right: 10,
                child: Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: AppColors.error,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Welcome
// ---------------------------------------------------------------------------

class _WelcomeSection extends StatelessWidget {
  const _WelcomeSection({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    final String first = name.split(' ').where((String w) => w.isNotEmpty).firstOrNull ?? name;
    final String greeting = Formatters.greeting(Formatters.now());

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$greeting, $first',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        const Text(
          'Draw or upload two handwritten signatures, then see how similar '
          'they look — side by side, in seconds.',
          style: TextStyle(
            fontSize: 14.5,
            height: 1.55,
            color: AppColors.secondaryText,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Hero card
// ---------------------------------------------------------------------------

/// Large "Smart Signature Comparison" card that anchors the dashboard.
class HeroComparisonCard extends StatelessWidget {
  const HeroComparisonCard({super.key, required this.onStart});

  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.secondaryNavy,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        boxShadow: const [
          BoxShadow(
            color: Color(0x29061638), // 16% navy
            blurRadius: 28,
            offset: Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: [
          const Positioned(
            right: -40,
            top: -30,
            child: _HeroDecor(radius: 120, color: AppColors.primaryBlue),
          ),
          const Positioned(
            right: 60,
            bottom: -70,
            child: _HeroDecor(radius: 140, color: AppColors.accentCyan),
          ),
          Positioned(
            right: -24,
            top: 34,
            child: Opacity(
              opacity: 0.30,
              child: BrandLogo(size: 160),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: AppColors.accentCyan.withValues(alpha: 0.45),
                    ),
                  ),
                  child: const Text(
                    'SIGNATURE VERIFICATION',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: AppColors.accentCyan,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Smart Signature Comparison',
                  style: TextStyle(
                    fontSize: 23,
                    height: 1.25,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Compare handwritten signatures with ease. Capture two '
                  'signatures, review them side by side and get a clear '
                  'similarity report.',
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.55,
                    color: AppColors.onDarkTextMuted,
                  ),
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  label: 'Start Comparison',
                  icon: Icons.arrow_forward_rounded,
                  onPressed: onStart,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroDecor extends StatelessWidget {
  const _HeroDecor({required this.radius, required this.color});

  final double radius;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: radius * 2,
      height: radius * 2,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.22),
        shape: BoxShape.circle,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Feature grid
// ---------------------------------------------------------------------------

class _FeatureGrid extends StatelessWidget {
  const _FeatureGrid({
    required this.onDraw,
    required this.onUpload,
    required this.onScan,
    required this.onCompare,
  });

  final VoidCallback onDraw;
  final VoidCallback onUpload;
  final VoidCallback onScan;
  final VoidCallback onCompare;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _FeatureTile(
                icon: Icons.draw_rounded,
                label: 'Draw Signature',
                hint: 'Write with your finger',
                onTap: onDraw,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FeatureTile(
                icon: Icons.upload_file_rounded,
                label: 'Upload Signature',
                hint: 'Use an image file',
                onTap: onUpload,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _FeatureTile(
                icon: Icons.document_scanner_outlined,
                label: 'Scan Signature',
                hint: 'Capture with the camera',
                onTap: onScan,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _FeatureTile(
                icon: Icons.compare_arrows_rounded,
                label: 'Compare',
                hint: 'See the similarity',
                onTap: onCompare,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: AppColors.primaryBlueSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(
              icon,
              size: 21,
              color: AppColors.primaryBlue,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            label,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: AppColors.primaryText,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hint,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              height: 1.35,
              color: AppColors.secondaryText,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent comparisons
// ---------------------------------------------------------------------------

class _RecentComparisons extends StatelessWidget {
  const _RecentComparisons({required this.records});

  final List<ComparisonRecord> records;

  @override
  Widget build(BuildContext context) {
    if (records.isEmpty) {
      return const SurfaceCard(
        child: Column(
          children: [
            Icon(Icons.history_toggle_off_rounded,
                size: 32, color: AppColors.secondaryText),
            SizedBox(height: 10),
            Text(
              'No comparisons yet. Start your first one.',
              style: TextStyle(fontSize: 13.5, color: AppColors.secondaryText),
            ),
          ],
        ),
      );
    }

    return SurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (int i = 0; i < records.length; i++) ...[
            if (i > 0) const Divider(indent: 56, endIndent: 16),
            _RecentTile(record: records[i]),
          ],
        ],
      ),
    );
  }
}

class _RecentTile extends StatelessWidget {
  const _RecentTile({required this.record});

  final ComparisonRecord record;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.primaryBlueSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: const Icon(
              Icons.compare_arrows_rounded,
              size: 20,
              color: AppColors.primaryBlue,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Comparison ${record.id}',
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${Formatters.dateTime(record.dateTime)}  ·  ${record.method}',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusChip(
            label: record.verdict.label,
            color: record.verdict.color,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick access
// ---------------------------------------------------------------------------

class _QuickAccess extends StatelessWidget {
  const _QuickAccess({required this.onHistory, required this.onPrivacy});

  final VoidCallback onHistory;
  final VoidCallback onPrivacy;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: _QuickTile(
            icon: Icons.history_rounded,
            label: 'Signature history',
            hint: 'All past records',
            onTap: onHistory,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _QuickTile(
            icon: Icons.verified_user_outlined,
            label: 'Privacy & security',
            hint: 'How data is handled',
            onTap: onPrivacy,
          ),
        ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({
    required this.icon,
    required this.label,
    required this.hint,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String hint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SurfaceCard(
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.cyanSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: Icon(icon, size: 19, color: AppColors.accentCyan),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.primaryText,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  hint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.secondaryText,
                  ),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            size: 20,
            color: AppColors.secondaryText,
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Bottom sheets
// ---------------------------------------------------------------------------

class _NotificationsSheet extends StatelessWidget {
  const _NotificationsSheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Notifications',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryText,
              ),
            ),
            const SizedBox(height: 14),
            const _NotificationItem(
              icon: Icons.tips_and_updates_outlined,
              title: 'Welcome to SignaCheck',
              body: 'Try drawing two signatures to see your first result.',
              time: 'Just now',
            ),
            const Divider(height: 26),
            const _NotificationItem(
              icon: Icons.privacy_tip_outlined,
              title: 'Privacy first',
              body: 'Your signatures never leave this device.',
              time: 'Today',
            ),
            const SizedBox(height: 18),
            SizedBox(
              width: double.infinity,
              child: SecondaryButton(
                label: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NotificationItem extends StatelessWidget {
  const _NotificationItem({
    required this.icon,
    required this.title,
    required this.body,
    required this.time,
  });

  final IconData icon;
  final String title;
  final String body;
  final String time;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(
            color: AppColors.primaryBlueSoft,
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: AppColors.primaryBlue),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: AppColors.primaryText,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                body,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.45,
                  color: AppColors.secondaryText,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                time,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: AppColors.secondaryText,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PrivacySheet extends StatelessWidget {
  const _PrivacySheet();

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Privacy & security',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AppColors.primaryText,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'SignaCheck is designed to keep your signatures yours:\n\n'
              '·  Drawn and uploaded signatures stay on this device.\n'
              '·  Nothing is sent to a server unless you turn on cloud '
              'comparison in your profile.\n'
              '·  Scores describe visual resemblance only — they never prove '
              'that a signature is authentic.\n'
              '·  You can clear your history at any time from your profile.',
              style: TextStyle(
                fontSize: 14,
                height: 1.6,
                color: AppColors.primaryText,
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: SecondaryButton(
                label: 'Close',
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
