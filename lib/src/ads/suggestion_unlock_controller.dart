import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'ads_coordinator.dart';

final suggestionUnlockProvider =
    AsyncNotifierProvider.family<SuggestionUnlockController, int, String>(
      SuggestionUnlockController.new,
    );

class SuggestionUnlockController extends FamilyAsyncNotifier<int, String> {
  @override
  Future<int> build(String sourceUri) async =>
      (await SharedPreferences.getInstance()).getInt(
        AdsCoordinator.keyForSource(sourceUri),
      ) ??
      0;
  Future<bool> unlockAfterReward(String sourceUri) async {
    final earned = await AdsCoordinator.instance.showRewardedUnlock();
    if (!earned) return false;
    final prefs = await SharedPreferences.getInstance();
    final key = AdsCoordinator.keyForSource(sourceUri);
    final value = ((prefs.getInt(key) ?? 0) + 1).clamp(0, 2);
    await prefs.setInt(key, value);
    state = AsyncData(value);
    return true;
  }
}
