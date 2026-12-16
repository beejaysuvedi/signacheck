import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../navigation/app_shell.dart';
import '../theme/app_colors.dart';
import '../widgets/brand_logo.dart';

/// Splash screen: navy brand stage with a calm logo entrance, two floating
/// background shapes, a small loader and the developer credit.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final AnimationController _float = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat(reverse: true);

  late final Animation<double> _logoScale = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutBack,
  );

  late final Animation<double> _logoFade = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0, 0.6, curve: Curves.easeOut),
  );

  late final Animation<double> _textFade = CurvedAnimation(
    parent: _entrance,
    curve: const Interval(0.35, 1, curve: Curves.easeOut),
  );

  bool _navigated = false;
  Timer? _navigationTimer;

  @override
  void initState() {
    super.initState();
    _entrance.forward();

    // Hold the brand moment briefly, then hand over to the dashboard.
    _navigationTimer =
        Timer(const Duration(milliseconds: 2600), _goToDashboard);
  }

  void _goToDashboard() {
    if (!mounted || _navigated) return;
    _navigated = true;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const AppShell()),
    );
  }

  @override
  void dispose() {
    _navigationTimer?.cancel();
    _entrance.dispose();
    _float.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.primaryNavy,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // Two slow-drifting shapes: depth without noise.
            _BackgroundShapes(animation: _float),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  children: [
                    const Spacer(flex: 3),
                    FadeTransition(
                      opacity: _logoFade,
                      child: ScaleTransition(
                        scale: _logoScale,
                        child: const BrandLogo(size: 108, shadow: true),
                      ),
                    ),
                    const SizedBox(height: 28),
                    FadeTransition(
                      opacity: _textFade,
                      child: Column(
                        children: [
                          const Text(
                            'SignaCheck',
                            style: TextStyle(
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Every Signature Tells a Story.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.5,
                              color: AppColors.onDarkTextMuted,
                            ),
                          ),
                          const SizedBox(height: 22),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color:
                                  AppColors.accentCyan.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: AppColors.accentCyan
                                    .withValues(alpha: 0.35),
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
                    ),
                    const Spacer(flex: 3),
                    FadeTransition(
                      opacity: _textFade,
                      child: Column(
                        children: [
                          const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.accentCyan,
                              backgroundColor: Colors.white12,
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Preparing your workspace…',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.onDarkTextFaint,
                            ),
                          ),
                          const SizedBox(height: 36),
                          const Text(
                            'Developed by Bijaya Subedi',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w500,
                              color: AppColors.onDarkTextMuted,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Soft circles that drift slowly behind the logo.
class _BackgroundShapes extends StatelessWidget {
  const _BackgroundShapes({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final double t = animation.value;
        return Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: -70 + 18 * t,
              right: -60 + 12 * t,
              child: _circle(220, AppColors.primaryBlue.withValues(alpha: 0.35)),
            ),
            Positioned(
              bottom: -90 - 14 * t,
              left: -70 + 16 * t,
              child: _circle(250, AppColors.accentCyan.withValues(alpha: 0.18)),
            ),
            Positioned(
              top: 150 + 20 * t,
              left: -50,
              child: _circle(120, Colors.white.withValues(alpha: 0.04)),
            ),
          ],
        );
      },
    );
  }

  Widget _circle(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
