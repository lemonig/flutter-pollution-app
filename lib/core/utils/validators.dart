/// 表单校验：错误文案保持口语化，与微信风格一致。
class Validators {
  const Validators._();

  static String? account(String? value) {
    final String text = value?.trim() ?? '';
    if (text.isEmpty) return '请输入账号';
    if (text.length < 2) return '账号至少 2 个字符';
    if (text.length > 32) return '账号过长';
    return null;
  }

  static String? password(String? value) {
    final String text = value ?? '';
    if (text.isEmpty) return '请输入密码';
    if (text.length < 6) return '密码至少 6 位';
    return null;
  }

  static String? required(String? value, {String label = '该项'}) {
    if (value == null || value.trim().isEmpty) return '请填写$label';
    return null;
  }
}

/// 时间/数值格式化统一走这里，避免各页面各写一套。
class Formatters {
  const Formatters._();

  static String two(int v) => v.toString().padLeft(2, '0');

  /// 2026-11-18 09:30
  static String dateTime(DateTime time) =>
      '${time.year}-${two(time.month)}-${two(time.day)} '
      '${two(time.hour)}:${two(time.minute)}';

  /// 09:30
  static String hm(DateTime time) => '${two(time.hour)}:${two(time.minute)}';

  /// 数值保留小数位，末尾不补零
  static String number(num? value, {int fractionDigits = 2}) {
    if (value == null) return '--';
    final String text = value.toStringAsFixed(fractionDigits);
    if (!text.contains('.')) return text;
    return text.replaceFirst(RegExp(r'\.?0+$'), '');
  }
}
