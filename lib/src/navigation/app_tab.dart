import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AppTab { clips, create, settings }

final selectedTabProvider =
    NotifierProvider<SelectedTabController, AppTab>(SelectedTabController.new);

class SelectedTabController extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.clips;

  void select(AppTab tab) => state = tab;
}
