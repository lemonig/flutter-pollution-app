import 'package:flutter/material.dart';

/// 时 / 分 / 秒 时间点。
class PickedTime {
  const PickedTime(this.hour, this.minute, this.second);

  final int hour;
  final int minute;
  final int second;

  /// 'HH:mm:ss'（做样时间精确到秒，datatime 等值匹配）。
  String get label =>
      '${_p(hour)}:${_p(minute)}:${_p(second)}';

  static String _p(int v) => v.toString().padLeft(2, '0');
}

/// 时/分/秒 三列滚轮选择对话框。
///
/// 系统 `showTimePicker` 只到分钟；比对做样时间需要精确到秒
/// （按 datatime 等值匹配测量记录），故自建。
Future<PickedTime?> showSecondTimePicker(
  BuildContext context, {
  required PickedTime initial,
}) {
  return showDialog<PickedTime>(
    context: context,
    builder: (BuildContext context) => _SecondTimePickerDialog(initial: initial),
  );
}

class _SecondTimePickerDialog extends StatefulWidget {
  const _SecondTimePickerDialog({required this.initial});

  final PickedTime initial;

  @override
  State<_SecondTimePickerDialog> createState() => _SecondTimePickerDialogState();
}

class _SecondTimePickerDialogState extends State<_SecondTimePickerDialog> {
  late final FixedExtentScrollController _hourCtrl =
      FixedExtentScrollController(initialItem: widget.initial.hour.clamp(0, 23));
  late final FixedExtentScrollController _minuteCtrl =
      FixedExtentScrollController(initialItem: widget.initial.minute.clamp(0, 59));
  late final FixedExtentScrollController _secondCtrl =
      FixedExtentScrollController(initialItem: widget.initial.second.clamp(0, 59));

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minuteCtrl.dispose();
    _secondCtrl.dispose();
    super.dispose();
  }

  Widget _wheel(FixedExtentScrollController ctrl, int count, ThemeData theme) {
    return Expanded(
      child: ListWheelScrollView.useDelegate(
        controller: ctrl,
        itemExtent: 38,
        diameterRatio: 1.6,
        perspective: 0.006,
        physics: const FixedExtentScrollPhysics(),
        childDelegate: ListWheelChildBuilderDelegate(
          builder: (BuildContext context, int index) => Center(
            child: Text(
              index.toString().padLeft(2, '0'),
              style: theme.textTheme.titleMedium,
            ),
          ),
          childCount: count,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return AlertDialog(
      title: const Text('选择做样时间'),
      content: SizedBox(
        height: 220,
        child: Row(
          children: <Widget>[
            _wheel(_hourCtrl, 24, theme),
            Text('时', style: TextStyle(fontSize: 13, color: theme.hintColor)),
            _wheel(_minuteCtrl, 60, theme),
            Text('分', style: TextStyle(fontSize: 13, color: theme.hintColor)),
            _wheel(_secondCtrl, 60, theme),
            Text('秒', style: TextStyle(fontSize: 13, color: theme.hintColor)),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(PickedTime(
            _hourCtrl.selectedItem,
            _minuteCtrl.selectedItem,
            _secondCtrl.selectedItem,
          )),
          child: const Text('确定'),
        ),
      ],
    );
  }
}
