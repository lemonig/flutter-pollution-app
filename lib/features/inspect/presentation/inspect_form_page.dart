import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../todo/data/order_repository.dart' show todoOrdersProvider;
import '../../todo/domain/todo_order.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/widgets/empty_placeholder.dart';
import '../data/inspect_repository.dart';
import '../domain/inspect_sheet.dart';

/// 巡检单填写页：一台仪器一张表（页签），逐项 √ / × / 不填（未检查）。
///
/// · 一键勾选分两级：AppBar 的勾全部表，页签里的只勾当前表；都只补未检查项，× 不动。
/// · 选 × 必须填处理记录；提交时还有未检查项会弹确认（服务端 UNCHECKED_REMAIN）。
/// · 每张表底部是「异常情况处理记录」（该仪器所有 × 项的处理记录自动汇总，只读）
///   和「本月巡检情况小结」（按仪器填写）；底栏只有 暂存 / 提交。
/// · 键盘弹出时头部（站点 / 统计）收起，把高度让给正在编辑的输入框。
/// · 提交成功 → 工单办结（状态 2），从待办消失。
class InspectFormPage extends ConsumerStatefulWidget {
  const InspectFormPage({super.key, required this.order, this.readOnly = false});

  /// 待办工单（取 id / 站点名展示）
  final TodoOrder order;
  final bool readOnly;

  @override
  ConsumerState<InspectFormPage> createState() => _InspectFormPageState();
}

class _InspectFormPageState extends ConsumerState<InspectFormPage> {
  InspectSheetData? _data;
  bool _loading = true;
  String? _error;
  bool _saving = false;

  /// 本地编辑：resultRowId → (result, note)
  final Map<int, _ItemEdit> _edits = <int, _ItemEdit>{};
  final TextEditingController _noteCtrl = TextEditingController();

  /// 每台仪器一个「本月巡检情况小结」输入框（deviceId → controller）
  final Map<int, TextEditingController> _summaryCtrls = <int, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    for (final TextEditingController c in _summaryCtrls.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final InspectSheetData data =
          await ref.read(inspectRepositoryProvider).order(widget.order.id);
      if (!mounted) return;
      setState(() {
        _data = data;
        for (final TextEditingController c in _summaryCtrls.values) {
          c.dispose();
        }
        _summaryCtrls.clear();
        for (final InspectDeviceSheet sheet in data.sheets) {
          _summaryCtrls[sheet.deviceId] = TextEditingController(text: sheet.summary ?? '');
          for (final row in sheet.items) {
            _edits[row.id] = _ItemEdit(result: row.result, note: row.note);
          }
        }
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  // ------------------------------------------------------------------ 勾选操作

  void _setResult(InspectItemRow row, String? result) {
    if (widget.readOnly) return;
    setState(() {
      final _ItemEdit edit = _edits[row.id] ?? _ItemEdit();
      if (edit.result == result) {
        // 再点一下已亮的取消，恢复未检查
        _edits[row.id] = _ItemEdit(result: null, note: edit.note);
      } else {
        _edits[row.id] = _ItemEdit(result: result, note: edit.note);
      }
    });
  }

  void _setNote(InspectItemRow row, String note) {
    final _ItemEdit edit = _edits[row.id] ?? _ItemEdit();
    _edits[row.id] = _ItemEdit(result: edit.result, note: note.isEmpty ? null : note);
    // ListView(children:) 在构建时生成整棵子树，不 setState 的话表底汇总还是旧文本
    setState(() {});
  }

  /// 该仪器当前 × 项的处理记录实时汇总：「内容：处理记录；…」；没有 × 返回 null。
  /// 与服务端落库口径一致（app_inspect_device_report.remark）。
  String? _deviceRemark(InspectDeviceSheet sheet) {
    final List<String> lines = <String>[];
    for (final InspectItemRow row in sheet.items) {
      if (_edits[row.id]?.result != 'ABNORMAL') {
        continue;
      }
      final String note = _edits[row.id]?.note ?? '';
      lines.add('${row.itemName}：${note.isEmpty ? '未填写' : note}');
    }
    return lines.isEmpty ? null : lines.join('；');
  }

  /// 一键勾选：只把未检查的项打成 √，已打 × 的不动
  void _checkAll(List<InspectDeviceSheet> sheets) {
    if (widget.readOnly) return;
    setState(() {
      for (final InspectDeviceSheet sheet in sheets) {
        for (final InspectItemRow row in sheet.items) {
          final _ItemEdit edit = _edits[row.id] ?? _ItemEdit();
          if (edit.result == null) {
            _edits[row.id] = _ItemEdit(result: 'NORMAL', note: edit.note);
          }
        }
      }
    });
  }

  List<Map<String, dynamic>> _resultsPayload() {
    final List<Map<String, dynamic>> results = <Map<String, dynamic>>[];
    _edits.forEach((int id, _ItemEdit edit) {
      results.add(<String, dynamic>{
        'id': id,
        'result': edit.result,
        'note': ?edit.note,
      });
    });
    return results;
  }

  /// 每台仪器的小结（deviceId + summary）
  List<Map<String, dynamic>> _reportsPayload() {
    final InspectSheetData? data = _data;
    if (data == null) {
      return const <Map<String, dynamic>>[];
    }
    return <Map<String, dynamic>>[
      for (final InspectDeviceSheet sheet in data.sheets)
        <String, dynamic>{
          'deviceId': sheet.deviceId,
          'summary': ?_summaryText(sheet),
        },
    ];
  }

  /// 该仪器小结输入框的当前值（空串归一为 null）
  String? _summaryText(InspectDeviceSheet sheet) {
    final String? v = _summaryCtrls[sheet.deviceId]?.text.trim();
    return v == null || v.isEmpty ? null : v;
  }

  // ------------------------------------------------------------------ 暂存 / 提交

  Future<void> _save() async {
    await _persist(false);
  }

  Future<void> _submit() async {
    await _persist(true);
  }

  Future<void> _persist(bool submit) async {
    if (_saving) return;
    setState(() => _saving = true);
    final InspectRepository repo = ref.read(inspectRepositoryProvider);
    try {
      if (submit) {
        await repo.submit(widget.order.id,
            results: _resultsPayload(), reports: _reportsPayload());
      } else {
        await repo.save(widget.order.id,
            results: _resultsPayload(), reports: _reportsPayload());
      }
      if (!mounted) return;
      setState(() => _saving = false);
      if (submit) {
        ref.invalidate(todoOrdersProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('巡检单已提交，工单办结')));
        Navigator.of(context).pop(true);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已暂存')));
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      if (submit && e.code == 'UNCHECKED_REMAIN') {
        _confirmWithUnchecked(e.message);
        return;
      }
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(e.message), backgroundColor: Colors.red));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    }
  }

  /// 还有未检查项：弹确认后带 confirm 重发
  Future<void> _confirmWithUnchecked(String message) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('确认提交'),
        content: Text(message),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('再检查一下')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('确认提交')),
        ],
      ),
    );
    if (ok == true && mounted) {
      final InspectRepository repo = ref.read(inspectRepositoryProvider);
      setState(() => _saving = true);
      try {
        await repo.submit(widget.order.id,
            results: _resultsPayload(), reports: _reportsPayload(), confirm: true);
        if (!mounted) return;
        ref.invalidate(todoOrdersProvider);
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('巡检单已提交，工单办结')));
        Navigator.of(context).pop(true);
      } on ApiException catch (e) {
        if (!mounted) return;
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message), backgroundColor: Colors.red));
      }
    }
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return DefaultTabController(
      length: _data?.sheets.isEmpty == false ? _data!.sheets.length : 1,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.readOnly ? '巡检单（只读）' : '巡检单'),
          actions: <Widget>[
            if (!widget.readOnly && _data != null)
              TextButton(
                onPressed: _saving ? null : () => _checkAll(_data!.sheets),
                child: const Text('一键勾选全部'),
              ),
          ],
        ),
        body: _buildBody(theme),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          const SizedBox(height: 60),
          EmptyPlaceholder(icon: Icons.error_outline, title: '巡检单加载失败', message: '$_error\n\n下拉重试'),
        ],
      );
    }
    final InspectSheetData data = _data!;
    if (data.sheets.isEmpty) {
      return const Center(child: Text('该巡检单没有清单行'));
    }

    final bool finished = data.order.taskStatus == 2;
    final bool readOnly = widget.readOnly || finished;
    // 键盘弹出时收起头部：小屏 + 键盘时中间只剩五六十像素，站点 / 统计让位给正在编辑的输入框
    final bool keyboardOpen = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Column(
      children: <Widget>[
        // 头部信息 + 统计
        if (!keyboardOpen)
          Container(
            width: double.infinity,
            color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        '${data.order.stationName} · 计划 ${data.order.planDate}',
                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    _finishChip(theme, data.order.taskStatus),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '已检查 ${data.stats.checked}/${data.stats.total} · 正常 ${data.stats.normal} · '
                  '异常 ${data.stats.abnormal} · 未检查 ${data.stats.unchecked}',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                ),
              ],
            ),
          ),
        // 仪器页签
        TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          tabs: <Widget>[
            for (final InspectDeviceSheet sheet in data.sheets)
              Tab(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(sheet.factorName),
                    if (readOnly) ...<Widget>[
                      const SizedBox(width: 4),
                      Icon(
                        sheet.allChecked ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 13,
                        color: sheet.allChecked ? Colors.green : theme.hintColor,
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: <Widget>[
              for (final InspectDeviceSheet sheet in data.sheets) _buildSheet(theme, sheet, readOnly),
            ],
          ),
        ),
        if (!readOnly) _buildBottomBar(theme),
      ],
    );
  }

  Widget _finishChip(ThemeData theme, int status) {
    final (String, Color) label = switch (status) {
      0 => ('待接单', Colors.orange),
      1 => ('填写中', theme.colorScheme.primary),
      _ => ('已提交', Colors.green),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: label.$2.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(label.$1, style: TextStyle(color: label.$2, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _buildSheet(ThemeData theme, InspectDeviceSheet sheet, bool readOnly) {
    return ListView(
      key: const Key('inspect-sheet-list'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 20),
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: Text(
                '${sheet.instrumentName.isEmpty ? sheet.factorName : sheet.instrumentName}'
                '${sheet.specModel.isEmpty ? '' : ' · ${sheet.specModel}'}',
                style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
              ),
            ),
            if (!readOnly)
              TextButton(
                onPressed: _saving ? null : () => _checkAll(<InspectDeviceSheet>[sheet]),
                child: const Text('一键勾选'),
              ),
          ],
        ),
        for (int i = 0; i < sheet.items.length; i++)
          _buildItem(theme, sheet.items[i], i > 0 ? sheet.items[i - 1] : null, readOnly),
        _buildSheetReport(theme, sheet, readOnly),
      ],
    );
  }

  /// 表底：该仪器的「异常情况处理记录」（× 项处理记录实时汇总，只读）
  /// + 「本月巡检情况小结」（按仪器填写）。
  Widget _buildSheetReport(ThemeData theme, InspectDeviceSheet sheet, bool readOnly) {
    // 实时派生优先；本地清了 × 而服务端存过 remark 时用已存的兜底
    final String? remark = _deviceRemark(sheet) ?? sheet.remark;
    final bool remarkEmpty = remark == null;
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          _reportCaption(theme, '异常情况处理记录'),
          Text(
            remark ?? (readOnly ? '无 × 项' : '无 × 项；打 × 并填写处理记录后自动汇总在这里'),
            style: theme.textTheme.bodySmall?.copyWith(
              height: 1.6,
              color: remarkEmpty ? theme.hintColor : null,
            ),
          ),
          const SizedBox(height: 12),
          _reportCaption(theme, '本月巡检情况小结'),
          if (readOnly)
            Text(
              sheet.summary?.isNotEmpty == true ? sheet.summary! : '未填写',
              style: theme.textTheme.bodySmall?.copyWith(
                height: 1.6,
                color: sheet.summary?.isNotEmpty == true ? null : theme.hintColor,
              ),
            )
          else
            TextField(
              controller: _summaryCtrls[sheet.deviceId],
              minLines: 2,
              maxLines: 6,
              maxLength: 500,
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(
                hintText: '写该仪器本月的总体巡检情况',
                alignLabelWithHint: true,
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
        ],
      ),
    );
  }

  Widget _reportCaption(ThemeData theme, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: Text(text, style: theme.textTheme.labelMedium?.copyWith(color: theme.primaryColor)),
      );

  Widget _buildItem(ThemeData theme, InspectItemRow row, InspectItemRow? prev, bool readOnly) {
    final _ItemEdit edit = _edits[row.id] ?? _ItemEdit();
    final bool showGroup = prev == null || prev.groupName != row.groupName;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (showGroup)
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 10, 0, 4),
            child: Text(row.groupName,
                style: theme.textTheme.labelMedium?.copyWith(color: theme.primaryColor)),
          ),
        Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Text(row.itemName, style: theme.textTheme.bodyMedium),
                  ),
                  const SizedBox(width: 8),
                  _markButton(theme, row, 'NORMAL', '√', Colors.green, edit, readOnly),
                  const SizedBox(width: 8),
                  _markButton(theme, row, 'ABNORMAL', '×', Colors.red, edit, readOnly),
                ],
              ),
              if (!readOnly && edit.result == 'ABNORMAL') ...<Widget>[
                const SizedBox(height: 8),
                TextField(
                  controller: _noteCtrlFor(row),
                  focusNode: _noteFocusFor(row),
                  maxLines: 2,
                  maxLength: 500,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: const InputDecoration(
                    labelText: '处理记录 *',
                    hintText: '× 必填：处理过程、更换的备件等',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (String v) => _setNote(row, v),
                ),
              ],
              if (readOnly && (edit.note?.isNotEmpty == true)) ...<Widget>[
                const SizedBox(height: 6),
                Text('处理记录：${edit.note}', style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ],
    );
  }

  final Map<int, TextEditingController> _noteControllers = <int, TextEditingController>{};
  final Map<int, FocusNode> _noteFocusNodes = <int, FocusNode>{};

  TextEditingController _noteCtrlFor(InspectItemRow row) {
    return _noteControllers.putIfAbsent(row.id, () {
      final TextEditingController c = TextEditingController(text: _edits[row.id]?.note ?? '');
      return c;
    });
  }

  FocusNode _noteFocusFor(InspectItemRow row) {
    return _noteFocusNodes.putIfAbsent(row.id, () => FocusNode());
  }

  Widget _markButton(
    ThemeData theme,
    InspectItemRow row,
    String value,
    String label,
    Color color,
    _ItemEdit edit,
    bool readOnly,
  ) {
    final bool on = edit.result == value;
    return SizedBox(
      width: 52,
      height: 34,
      child: OutlinedButton(
        onPressed: readOnly ? null : () => _setResult(row, value),
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          side: BorderSide(color: on ? color : theme.dividerColor, width: on ? 1.6 : 1),
          backgroundColor: on ? color.withValues(alpha: 0.14) : null,
          foregroundColor: on ? color : theme.hintColor,
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        child: Text(label),
      ),
    );
  }

  /// 底栏只有 暂存 / 提交
  Widget _buildBottomBar(ThemeData theme) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(top: BorderSide(color: theme.dividerColor)),
        ),
        child: Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: _saving ? null : _save,
                child: const Text('暂存'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: _saving ? null : _submit,
                child: Text(_saving ? '提交中…' : '提交'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ItemEdit {
  _ItemEdit({this.result, this.note});

  final String? result;
  final String? note;
}
