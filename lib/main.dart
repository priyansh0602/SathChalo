// lib/main.dart
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'core/constants/app_constants.dart';
import 'core/constants/app_theme.dart';
import 'presentation/screens/safety/live_track_public_screen.dart';
import 'presentation/screens/splash_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  // Load environment variables
  await dotenv.load(fileName: ".env");

  // Lock to portrait
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);

  // Transparent status bar
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Colors.black,
    systemNavigationBarIconBrightness: Brightness.light,
  ));

  // Initialize Supabase
  await Supabase.initialize(
    url: AppConstants.supabaseUrl,
    anonKey: AppConstants.supabaseAnonKey,
    debug: false,
  );

  runApp(
    const ProviderScope(
      child: SathChaloApp(),
    ),
  );
}

class SathChaloApp extends ConsumerWidget {
  const SathChaloApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isPublicTrackLink =
        Uri.base.queryParameters.containsKey('track');
    return MaterialApp(
      title: 'SathChalo',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: isPublicTrackLink
          ? LiveTrackPublicScreen.fromUri(Uri.base)
          : const SplashScreen(),
    );
  }
}
