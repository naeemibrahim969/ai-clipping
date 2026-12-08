import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'src/ads/ads_coordinator.dart';
import 'src/video/clip_library_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await dotenv.load(fileName: '.env');
    final prefs = await SharedPreferences.getInstance();
    await AdsCoordinator.instance.initialize(
      personalizedConsent: prefs.getBool('ad_personalized_consent'),
    );
  } catch (_) {
    // Ads and environment configuration are optional; core local editing starts without them.
  }
  runApp(const ProviderScope(child: ClipcraftApp()));
  unawaited(
    AndroidClipLibraryService().cleanTemporaryFiles().catchError((_) {}),
  );
}
