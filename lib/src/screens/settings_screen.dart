import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../theme/app_theme.dart';
import '../video/clip_library_service.dart';
import '../video/video_source.dart';
import '../ads/ads_coordinator.dart';

import 'package:applovin_max/applovin_max.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clips = ref.watch(clipLibraryProvider);
    final service = ref.read(clipLibraryServiceProvider);
    final records = clips.valueOrNull ?? const [];
    final bytes = records.fold<int>(0, (sum, c) => sum + c.sizeBytes);
    final adsInitialized = ref.watch(adsInitializedProvider);
    ref.watch(adsConfigRevisionProvider);
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
        children: [
          Text(
            'PREFERENCES',
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: AppTheme.muted,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(height: 10),
          Text('Settings', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 21),
          _row(
            Icons.privacy_tip_outlined,
            'Advertising privacy',
            adsInitialized
                ? 'Your MAX ad privacy choice is saved.'
                : 'Choose how MAX may use your consent signal.',
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: () async {
                if (!AdsCoordinator.instance.configured) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Add your MAX SDK key in the local .env file first.',
                      ),
                    ),
                  );
                  return;
                }
                final choice = await showDialog<bool>(
                  context: context,
                  builder: (context) => AlertDialog(
                    title: const Text('Advertising privacy'),
                    content: const Text(
                      'Ads support this free app. Choose how AppLovin MAX may use your consent signal. The local video workflow works either way.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('Contextual ads'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('Allow personalized ads'),
                      ),
                    ],
                  ),
                );
                if (choice == null) return;
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('ad_personalized_consent', choice);
                AppLovinMAX.setHasUserConsent(choice);
                if (!AdsCoordinator.instance.initialized) {
                  await AdsCoordinator.instance.initialize(
                    personalizedConsent: choice,
                  );
                }
                ref.read(adsInitializedProvider.notifier).state =
                    AdsCoordinator.instance.initialized;
                ref.read(adsConfigRevisionProvider.notifier).state++;
              },
              child: Text(
                adsInitialized
                    ? 'Change ad privacy choice'
                    : 'Set ad privacy choice',
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (AdsCoordinator.instance.testModeBlocked)
            _row(
              Icons.bug_report_outlined,
              'Test ads are paused',
              'MAX did not confirm test mode for this device. Add its advertising ID to APPLOVIN_TEST_DEVICE_ID or enable this device in the MAX dashboard. No ads were requested.',
            ),
          _row(
            Icons.phone_android_rounded,
            'On-device processing',
            'Source videos and transcripts stay on this device.',
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.folder_outlined, color: AppTheme.violet),
                      SizedBox(width: 10),
                      Text(
                        'Clip storage',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '${records.length} ${records.length == 1 ? 'clip' : 'clips'}  ·  ${formatBytes(bytes)} used',
                    style: const TextStyle(color: AppTheme.muted),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Saved in Clipcraft app storage. Export clips to Gallery to make them visible in other apps.',
                    style: TextStyle(
                      fontSize: 12,
                      color: AppTheme.muted,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      TextButton.icon(
                        onPressed: () async {
                          try {
                            await service.cleanTemporaryFiles();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Temporary files cleaned.'),
                                ),
                              );
                            }
                          } catch (_) {}
                        },
                        icon: const Icon(Icons.cleaning_services_outlined),
                        label: const Text('Clean temporary files'),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: records.isEmpty
                            ? null
                            : () async {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (context) => AlertDialog(
                                    title: const Text('Delete all clips?'),
                                    content: const Text(
                                      'This permanently removes all generated clips from Clipcraft. Original videos are not affected.',
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(context, false),
                                        child: const Text('Cancel'),
                                      ),
                                      FilledButton(
                                        onPressed: () =>
                                            Navigator.pop(context, true),
                                        child: const Text('Delete all'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  await ref
                                      .read(clipLibraryProvider.notifier)
                                      .clear();
                                }
                              },
                        child: const Text('Delete all'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          FutureBuilder<int>(
            future: service.storageBytes(),
            builder: (context, snapshot) => _row(
              Icons.sd_storage_outlined,
              'App storage folder',
              snapshot.hasData
                  ? '${formatBytes(snapshot.data!)} used by generated clips'
                  : 'Checking generated clip storage…',
            ),
          ),
          const SizedBox(height: 10),
          _row(
            Icons.info_outline_rounded,
            'About Clipcraft',
            'Android creator tools · Version 1.0.0',
          ),
        ],
      ),
    );
  }
}

Widget _row(IconData icon, String title, String subtitle) => Container(
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(17),
    border: Border.all(color: const Color(0xFFEDEDF2)),
  ),
  child: Row(
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: const Color(0xFFF1EEFF),
          borderRadius: BorderRadius.circular(13),
        ),
        child: Icon(icon, size: 19, color: AppTheme.violet),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 11,
                height: 1.35,
              ),
            ),
          ],
        ),
      ),
    ],
  ),
);
