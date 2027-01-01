import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'navigation/app_router.dart';
import 'services/app_analytics.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.dark,
      statusBarBrightness: Brightness.light,
    ),
  );

  // Firebase Analytics + Crashlytics. Best effort by design:
  // AppAnalytics.initialize never throws, so a configuration problem
  // can never stop the app from starting.
  await AppAnalytics.initialize();

  runApp(const SignaCheckApp());
}

/// Root widget of SignaCheck.
class SignaCheckApp extends StatelessWidget {
  const SignaCheckApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SignaCheck',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      initialRoute: AppRoutes.splash,
      onGenerateRoute: AppRouter.onGenerateRoute,
    );
  }
}
