import 'package:flutter/material.dart';

import '../models/comparison_arguments.dart';
import '../models/comparison_record.dart';
import '../screens/camera_signature_screen.dart';
import '../screens/comparison_results_screen.dart';
import '../screens/comparison_screen.dart';
import '../screens/draw_signature_screen.dart';
import '../screens/history_detail_screen.dart';
import '../screens/history_screen.dart';
import '../screens/home_screen.dart';
import '../screens/login_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/reports_screen.dart';
import '../screens/splash_screen.dart';
import '../screens/upload_signature_screen.dart';
import 'app_shell.dart';

/// All named routes of the application.
abstract class AppRoutes {
  static const String splash = '/';
  static const String login = '/login';
  static const String shell = '/shell';
  static const String drawSignature = '/draw';
  static const String uploadSignature = '/upload';
  static const String scanSignature = '/scan';
  static const String comparison = '/comparison';
  static const String results = '/results';
  static const String history = '/history';
  static const String historyDetail = '/history/detail';
  static const String reports = '/reports';
  static const String profile = '/profile';
}

/// Route generation with two gentle transition styles:
///  - [fadeRoute] for app-level changes (splash -> login -> dashboard)
///  - [slideRoute] for pushing a new feature screen on top of the stack
abstract class AppRouter {
  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    switch (settings.name) {
      case AppRoutes.splash:
        return fadeRoute(const SplashScreen(), settings: settings);
      case AppRoutes.login:
        return fadeRoute(const LoginScreen(), settings: settings);
      case AppRoutes.shell:
        return fadeRoute(const AppShell(), settings: settings);
      case AppRoutes.drawSignature:
        return slideRoute(const DrawSignatureScreen(), settings: settings);
      case AppRoutes.uploadSignature:
        return slideRoute(const UploadSignatureScreen(), settings: settings);
      case AppRoutes.scanSignature:
        return slideRoute(const CameraSignatureScreen(), settings: settings);
      case AppRoutes.comparison:
        return slideRoute(const ComparisonScreen(), settings: settings);
      case AppRoutes.results:
        final Object? arguments = settings.arguments;
        if (arguments is ComparisonArguments) {
          return slideRoute(
            ComparisonResultsScreen(arguments: arguments),
            settings: settings,
          );
        }
        // No payload (deep link or restored state): reopen the comparison
        // screen instead of crashing.
        return slideRoute(const ComparisonScreen(), settings: settings);
      case AppRoutes.historyDetail:
        final Object? arguments = settings.arguments;
        if (arguments is ComparisonRecord) {
          return slideRoute(
            HistoryDetailScreen(record: arguments),
            settings: settings,
          );
        }
        // The record only lives in memory: land on the shell instead of
        // showing a screen that cannot render.
        return fadeRoute(const AppShell(), settings: settings);
      case AppRoutes.history:
        return slideRoute(const HistoryScreen(), settings: settings);
      case AppRoutes.reports:
        return slideRoute(const ReportsScreen(), settings: settings);
      case AppRoutes.profile:
        return slideRoute(const ProfileScreen(), settings: settings);
      default:
        return fadeRoute(const HomeScreen(), settings: settings);
    }
  }

  static Route<dynamic> fadeRoute(
    Widget page, {
    RouteSettings? settings,
    Duration duration = const Duration(milliseconds: 420),
  }) {
    return PageRouteBuilder<void>(
      settings: settings,
      transitionDuration: duration,
      reverseTransitionDuration: const Duration(milliseconds: 320),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, _, child) {
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        );
      },
    );
  }

  static Route<dynamic> slideRoute(
    Widget page, {
    RouteSettings? settings,
    Duration duration = const Duration(milliseconds: 340),
  }) {
    return PageRouteBuilder<void>(
      settings: settings,
      transitionDuration: duration,
      reverseTransitionDuration: const Duration(milliseconds: 260),
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, animation, _, child) {
        final Animatable<Offset> tween = Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).chain(CurveTween(curve: Curves.easeOutCubic));

        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: tween.animate(animation),
            child: child,
          ),
        );
      },
    );
  }
}
