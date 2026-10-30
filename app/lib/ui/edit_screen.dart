import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/stage.dart';
import '../repository/car_repository.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 编辑页：新增车 / 修改已有车（车名、品牌、图片URL、亮点、时间线节点）。
/// 手动修改按字段级覆盖保存，刷新抓取数据时不被覆盖。
class EditScreen extends StatefulWidget {
  const EditScreen({super.key, this.car});

  /// null 表示新增车。
  final Car? car;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

class _HighlightDraft {
  _HighlightDraft({String title = '', String detail = ''})
      : titleCtrl = TextEditingController(text: title),
        detailCtrl = TextEditingController(text: detail);

  final TextEditingController titleCtrl;
  final TextEditingController detailCtrl;

  void dispose() {
    titleCtrl.dispose();
    detailCtrl.dispose();
  }
}

class _TimelineDraft {
  _TimelineDraft({
    required this.type,
    String date = '',
    this.confirmed = true,
    String note = '',
  })  : dateCtrl = TextEditingController(text: date),
        noteCtrl = TextEditingController(text: note);

  String type;
  final TextEditingController dateCtrl;
  final TextEditingController noteCtrl;
  bool confirmed;

  void dispose() {
    dateCtrl.dispose();
    noteCtrl.dispose();
  }
}

class _EditScreenState extends State<EditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _brandCtrl;
  late final TextEditingController _imageUrlCtrl;
  late final List<_HighlightDraft> _highlights;
  late final List<_TimelineDraft> _timeline;

  bool get _isNew => widget.car == null;

  @override
  void initState() {
    super.initState();
    final car = widget.car;
    _nameCtrl = TextEditingController(text: car?.name ?? '');
    _brandCtrl = TextEditingController(text: car?.brand ?? '');
    _imageUrlCtrl = TextEditingController(text: car?.imageUrl ?? '');
    _highlights = [
      for (final h in car?.highlights ?? const <Highlight>[])
        _HighlightDraft(title: h.title, detail: h.detail ?? ''),
    ];
    _timeline = [
      for (final e in car?.timeline ?? const <TimelineEvent>[])
        _TimelineDraft(
          type: e.type,
          date: formatDate(e.date) ?? '',
          confirmed: e.confirmed,
          note: e.note ?? '',
        ),
    ];
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _brandCtrl.dispose();
    _imageUrlCtrl.dispose();
    for (final h in _highlights) {
      h.dispose();
    }
    for (final t in _timeline) {
      t.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写车名')),
      );
      return;
    }
    final dateFormatError = _timeline.any((t) {
      final text = t.dateCtrl.text.trim();
      return text.isNotEmpty && parseDate(text) == null;
    });
    if (dateFormatError) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('日期格式应为 YYYY-MM-DD，或留空')),
      );
      return;
    }

    final brand = _brandCtrl.text.trim();
    final imageUrl = _imageUrlCtrl.text.trim();
    final nowIso = AppClock.now().toIso8601String();
    final highlights = <Map<String, dynamic>>[
      for (final h in _highlights)
        if (h.titleCtrl.text.trim().isNotEmpty)
          {
            'title': h.titleCtrl.text.trim(),
            'detail': h.detailCtrl.text.trim().isEmpty
                ? null
                : h.detailCtrl.text.trim(),
            'source': 'manual',
            'fetched_at': nowIso,
          },
    ];
    final timeline = <Map<String, dynamic>>[
      for (final t in _timeline)
        {
          'type': t.type,
          'date': t.dateCtrl.text.trim().isEmpty
              ? null
              : formatDate(parseDate(t.dateCtrl.text.trim())),
          'date_text': t.dateCtrl.text.trim().isEmpty
              ? '手动记录（日期未定）'
              : '${formatDateCn(parseDate(t.dateCtrl.text.trim())!)} · 手动记录',
          'confirmed': t.confirmed,
          'source': 'manual',
          'source_url': null,
          'fetched_at': nowIso,
          'note': t.noteCtrl.text.trim().isEmpty
              ? null
              : t.noteCtrl.text.trim(),
        },
    ];

    final changes = buildEditChanges(
      name: name,
      brand: brand.isEmpty ? null : brand,
      imageUrl: imageUrl.isEmpty ? null : imageUrl,
      highlights: highlights,
      timeline: timeline,
    );
    final repository = AppScope.of(context).repository;
    await repository.saveManualEdits(carId: widget.car?.id, changes: changes);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? '新增车辆' : '编辑 · ${widget.car!.name}'),
        actions: [
          TextButton(
            onPressed: _save,
            child: const Text(
              '保存',
              style: TextStyle(
                color: AppTheme.accent,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            if (_isNew)
              const Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  '手动新增的车辆会保存在本机，刷新抓取数据时保留。',
                  style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
                ),
              ),
            _sectionTitle('基本信息'),
            TextFormField(
              controller: _nameCtrl,
              decoration: const InputDecoration(
                labelText: '车名（必填）',
                hintText: '例如：小鹏 MONA L05',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? '请填写车名' : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _brandCtrl,
              decoration: const InputDecoration(
                labelText: '品牌',
                hintText: '例如：小鹏',
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _imageUrlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '图片URL',
                hintText: 'https://… （留空则不显示图片）',
              ),
            ),
            _sectionTitle('功能亮点'),
            for (var i = 0; i < _highlights.length; i++)
              _highlightCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                    () => _highlights.add(_HighlightDraft())),
                icon: const Icon(Icons.add, size: 18, color: AppTheme.accent),
                label: const Text(
                  '添加亮点',
                  style: TextStyle(color: AppTheme.accent, fontSize: 13),
                ),
              ),
            ),
            _sectionTitle('宣发时间线'),
            for (var i = 0; i < _timeline.length; i++)
              _timelineCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(() => _timeline.add(_TimelineDraft(
                      type: LaunchStages.launchEvent,
                      date: formatDate(AppClock.now()) ?? '',
                    ))),
                icon: const Icon(Icons.add, size: 18, color: AppTheme.accent),
                label: const Text(
                  '添加节点',
                  style: TextStyle(color: AppTheme.accent, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(
        title,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _highlightCard(int index) {
    final draft = _highlights[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.titleCtrl,
                  decoration: const InputDecoration(
                    labelText: '标题',
                    hintText: '例如：价格 / 续航 / 智驾',
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: '删除亮点',
                onPressed: () => setState(() => _highlights.removeAt(index)),
                icon: const Icon(Icons.delete_outline,
                    size: 19, color: AppTheme.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: draft.detailCtrl,
            decoration: const InputDecoration(
              labelText: '详情',
              hintText: '例如：预售27.58万起',
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _timelineCard(int index) {
    final draft = _timeline[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  initialValue: draft.type,
                  decoration: const InputDecoration(
                    labelText: '节点类型',
                    isDense: true,
                  ),
                  items: [
                    for (final t in LaunchStages.order)
                      DropdownMenuItem(
                        value: t,
                        child: Text(LaunchStages.typeLabel(t),
                            style: const TextStyle(fontSize: 13.5)),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => draft.type = v ?? draft.type),
                ),
              ),
              IconButton(
                tooltip: '删除节点',
                onPressed: () => setState(() => _timeline.removeAt(index)),
                icon: const Icon(Icons.delete_outline,
                    size: 19, color: AppTheme.textSecondary),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: draft.dateCtrl,
                  keyboardType: TextInputType.datetime,
                  decoration: const InputDecoration(
                    labelText: '日期',
                    hintText: 'YYYY-MM-DD（可留空）',
                    isDense: true,
                  ),
                ),
              ),
              IconButton(
                tooltip: '选择日期',
                onPressed: () => _pickDate(draft),
                icon: const Icon(Icons.calendar_today_outlined,
                    size: 17, color: AppTheme.accent),
              ),
            ],
          ),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              value: draft.confirmed,
              onChanged: (v) => setState(() => draft.confirmed = v),
              title: const Text(
                '日期已确认',
                style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
              ),
              subtitle: Text(
                draft.confirmed
                    ? '日期为官方明确给出'
                    : '推测/未确认（显示"待确认"标签）',
                style:
                    const TextStyle(color: AppTheme.textTertiary, fontSize: 11),
              ),
              contentPadding: EdgeInsets.zero,
              dense: true,
            ),
          ),
          TextField(
            controller: draft.noteCtrl,
            decoration: const InputDecoration(
              labelText: '备注',
              hintText: '例如：日期为估算',
              isDense: true,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickDate(_TimelineDraft draft) async {
    final text = draft.dateCtrl.text.trim();
    final initial = parseDate(text) ?? AppClock.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime(AppClock.now().year + 5, 12, 31),
      helpText: '选择节点日期',
    );
    if (picked != null) {
      setState(() => draft.dateCtrl.text = formatDate(picked) ?? '');
    }
  }
}
