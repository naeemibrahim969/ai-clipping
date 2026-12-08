import 'dart:async';
import 'dart:convert';

import 'package:applovin_max/applovin_max.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

final adsInitializedProvider = StateProvider<bool>(
  (ref) => AdsCoordinator.instance.initialized,
);
final adsConfigRevisionProvider = StateProvider<int>((ref) => 0);

class AdsCoordinator with WidgetsBindingObserver {
  AdsCoordinator._();
  static final instance = AdsCoordinator._();
  String _value(String key) =>
      dotenv.isInitialized ? dotenv.env[key]?.trim() ?? '' : '';
  String get _sdk => _value('APPLOVIN_SDK_KEY');
  String get bannerId => _value('APPLOVIN_BANNER_AD_UNIT_ID');
  String get rewardedId => _value('APPLOVIN_REWARDED_AD_UNIT_ID');
  String get interstitialId => _value('APPLOVIN_INTERSTITIAL_AD_UNIT_ID');
  String get appOpenId => _value('APPLOVIN_APP_OPEN_AD_UNIT_ID');
  bool get configured => _sdk.isNotEmpty;
  bool get initialized => _initialized;
  bool get bannerEnabled => configured && bannerId.isNotEmpty;
  bool get rewardedEnabled => configured && rewardedId.isNotEmpty;
  bool _initialized = false;
  bool testModeBlocked = false;
  bool fullScreenAllowed = true;
  Completer<bool>? _rewardResult;
  DateTime? _backgroundAt;

  Future<void> initialize({bool? personalizedConsent}) async {
    if (_initialized || !configured || personalizedConsent == null) return;
    try {
      AppLovinMAX.setHasUserConsent(personalizedConsent);
      AppLovinMAX.setVerboseLogging(_value('APPLOVIN_TEST_MODE') == 'true');
      final testDeviceId = _value('APPLOVIN_TEST_DEVICE_ID');
      if (testDeviceId.isNotEmpty) {
        AppLovinMAX.setTestDeviceAdvertisingIds([testDeviceId]);
      }
      final configuration = await AppLovinMAX.initialize(_sdk);
      if (configuration == null) return;
      final testModeRequested = _value('APPLOVIN_TEST_MODE') == 'true';
      if (testModeRequested && configuration.isTestModeEnabled != true) {
        testModeBlocked = true;
        return;
      }
      testModeBlocked = false;
      _initialized = true;
      _installListeners();
      if (rewardedEnabled) AppLovinMAX.loadRewardedAd(rewardedId);
      if (interstitialId.isNotEmpty) {
        AppLovinMAX.loadInterstitial(interstitialId);
      }
      if (appOpenId.isNotEmpty) AppLovinMAX.loadAppOpenAd(appOpenId);
      WidgetsBinding.instance.addObserver(this);
      final prefs = await SharedPreferences.getInstance();
      final previousUse = prefs.getInt('last_app_background') ?? 0;
      final returning = prefs.getBool('has_launched') ?? false;
      await prefs.setBool('has_launched', true);
      if (returning &&
          DateTime.now().millisecondsSinceEpoch - previousUse >=
              const Duration(hours: 4).inMilliseconds) {
        unawaited(
          Future<void>.delayed(const Duration(seconds: 2), _showAppOpenIfReady),
        );
      }
    } catch (_) {
      // The core editor and library continue to work if the ad SDK is unavailable.
    }
  }

  void _installListeners() {
    AppLovinMAX.setRewardedAdListener(
      RewardedAdListener(
        onAdLoadedCallback: (_) {},
        onAdLoadFailedCallback: (_, _) {},
        onAdDisplayedCallback: (_) {},
        onAdDisplayFailedCallback: (_, _) {
          _rewardResult?.complete(false);
          _rewardResult = null;
          AppLovinMAX.loadRewardedAd(rewardedId);
        },
        onAdClickedCallback: (_) {},
        onAdHiddenCallback: (_) {
          if (_rewardResult != null && !_rewardResult!.isCompleted) {
            _rewardResult!.complete(false);
          }
          _rewardResult = null;
          AppLovinMAX.loadRewardedAd(rewardedId);
        },
        onAdReceivedRewardCallback: (_, _) {
          if (_rewardResult != null && !_rewardResult!.isCompleted) {
            _rewardResult!.complete(true);
          }
        },
      ),
    );
    AppLovinMAX.setInterstitialListener(
      InterstitialListener(
        onAdLoadedCallback: (_) {},
        onAdLoadFailedCallback: (_, _) {},
        onAdDisplayedCallback: (_) {},
        onAdDisplayFailedCallback: (_, _) {
          _markFullScreen();
          AppLovinMAX.loadInterstitial(interstitialId);
        },
        onAdClickedCallback: (_) {},
        onAdHiddenCallback: (_) {
          _markFullScreen();
          AppLovinMAX.loadInterstitial(interstitialId);
        },
      ),
    );
    AppLovinMAX.setAppOpenAdListener(
      AppOpenAdListener(
        onAdLoadedCallback: (_) {},
        onAdLoadFailedCallback: (_, _) {},
        onAdDisplayedCallback: (_) {},
        onAdDisplayFailedCallback: (_, _) {
          _markFullScreen();
          AppLovinMAX.loadAppOpenAd(appOpenId);
        },
        onAdClickedCallback: (_) {},
        onAdHiddenCallback: (_) {
          _markFullScreen();
          AppLovinMAX.loadAppOpenAd(appOpenId);
        },
      ),
    );
  }

  Future<bool> showRewardedUnlock() async {
    if (!rewardedEnabled || !_initialized) return false;
    if (await AppLovinMAX.isRewardedAdReady(rewardedId) != true) {
      AppLovinMAX.loadRewardedAd(rewardedId);
      return false;
    }
    _rewardResult = Completer<bool>();
    AppLovinMAX.showRewardedAd(rewardedId, placement: 'suggestion_unlock');
    return _rewardResult!.future;
  }

  Future<void> onExportCompleted() async {
    final prefs = await SharedPreferences.getInstance();
    final count = (prefs.getInt('successful_exports') ?? 0) + 1;
    await prefs.setInt('successful_exports', count);
    if (!_initialized ||
        !fullScreenAllowed ||
        interstitialId.isEmpty ||
        count % 3 != 0) {
      return;
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final last = prefs.getInt('last_fullscreen_ad') ?? 0;
    if (now - last < const Duration(hours: 2).inMilliseconds) {
      return;
    }
    if (await AppLovinMAX.isInterstitialReady(interstitialId) == true) {
      AppLovinMAX.showInterstitial(interstitialId, placement: 'clip_export');
    }
  }

  Future<void> _markFullScreen() async {
    await (await SharedPreferences.getInstance()).setInt(
      'last_fullscreen_ad',
      DateTime.now().millisecondsSinceEpoch,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      final time = DateTime.now();
      _backgroundAt = time;
      unawaited(
        SharedPreferences.getInstance().then(
          (p) => p.setInt('last_app_background', time.millisecondsSinceEpoch),
        ),
      );
    } else if (state == AppLifecycleState.resumed) {
      final elapsed = _backgroundAt == null
          ? Duration.zero
          : DateTime.now().difference(_backgroundAt!);
      _backgroundAt = null;
      if (elapsed >= const Duration(hours: 4) && fullScreenAllowed) {
        unawaited(_showAppOpenIfReady());
      }
    }
  }

  Future<void> _showAppOpenIfReady() async {
    if (!_initialized || !fullScreenAllowed || appOpenId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final last = prefs.getInt('last_fullscreen_ad') ?? 0;
    if (DateTime.now().millisecondsSinceEpoch - last <
        const Duration(hours: 2).inMilliseconds) {
      return;
    }
    if (await AppLovinMAX.isAppOpenAdReady(appOpenId) == true) {
      AppLovinMAX.showAppOpenAd(appOpenId, placement: 'return_after_absence');
    }
  }

  static String keyForSource(String uri) =>
      'unlocks_${base64Url.encode(utf8.encode(uri))}';
}
