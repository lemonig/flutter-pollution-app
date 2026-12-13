import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 未读提醒数：M3 接入提醒服务后由推送/接口刷新。
final NotifierProvider<UnreadReminderNotifier, int> unreadReminderCountProvider =
    NotifierProvider<UnreadReminderNotifier, int>(UnreadReminderNotifier.new);

class UnreadReminderNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void update(int count) => state = count < 0 ? 0 : count;

  void clear() => state = 0;
}
