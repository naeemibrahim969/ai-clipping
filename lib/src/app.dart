import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'navigation/app_tab.dart';
import 'screens/clips_screen.dart';
import 'screens/create_screen.dart';
import 'screens/settings_screen.dart';
import 'theme/app_theme.dart';
import 'ads/ads_coordinator.dart';

import 'package:applovin_max/applovin_max.dart';

import 'video/clip_render_controller.dart';
import 'video/clip_analysis_controller.dart';

class ClipcraftApp extends StatelessWidget {
  const ClipcraftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Clipcraft',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      home: const AppShell(),
    );
  }
}

class AppShell extends ConsumerWidget {
  const AppShell({super.key});

  static const _pages = <Widget>[
    ClipsScreen(),
    CreateScreen(),
    SettingsScreen(),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedTab = ref.watch(selectedTabProvider);
    final adsReady = ref.watch(adsInitializedProvider);
    final rendering = ref.watch(clipRenderProvider).isRendering;
    final analyzing = ref.watch(clipAnalysisProvider).isAnalyzing;
    AdsCoordinator.instance.fullScreenAllowed =
        selectedTab == AppTab.clips && !rendering && !analyzing;

    return Scaffold(
      body: IndexedStack(index: selectedTab.index, children: _pages),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selectedTab == AppTab.clips &&
              adsReady &&
              AdsCoordinator.instance.bannerEnabled)
            MaxAdView(
              adUnitId: AdsCoordinator.instance.bannerId,
              adFormat: AdFormat.banner,
              placement: 'my_clips',
              isAdaptiveBannerEnabled: false,
              listener: const AdViewAdListener(
                onAdLoadedCallback: _onBannerLoaded,
                onAdLoadFailedCallback: _onBannerFailed,
                onAdClickedCallback: _onBannerClicked,
                onAdExpandedCallback: _onBannerExpanded,
                onAdCollapsedCallback: _onBannerCollapsed,
              ),
            ),
          NavigationBar(
            selectedIndex: selectedTab.index,
            onDestinationSelected: (index) {
              ref
                  .read(selectedTabProvider.notifier)
                  .select(AppTab.values[index]);
            },
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.video_library_outlined),
                selectedIcon: Icon(Icons.video_library_rounded),
                label: 'My Clips',
              ),
              NavigationDestination(
                icon: Icon(Icons.add_circle_outline_rounded),
                selectedIcon: Icon(Icons.add_circle_rounded),
                label: 'Create',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_rounded),
                label: 'Settings',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

void _onBannerLoaded(MaxAd _) {}
void _onBannerFailed(String _, MaxError _) {}
void _onBannerClicked(MaxAd _) {}
void _onBannerExpanded(MaxAd _) {}
void _onBannerCollapsed(MaxAd _) {}
