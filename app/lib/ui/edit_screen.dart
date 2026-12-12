import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/stage.dart';
import '../repository/car_repository.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 编辑页：新增车 / 修改已有车（车名、品牌、图片URL、官网链接、车辆基本参数、时间线）。
///
/// 参数字段（数字输入，可清空）：只把**改动过**的字段存进手动覆盖
/// （source=manual，手动值优先、刷新不被覆盖）；清空 = 手动置空。
/// 能源类型用 未知/纯电/混动/燃油 四段选择 + 细分
/// （纯电/燃料电池、插混/增程、汽油柴油/油电混合）。
class EditScreen extends StatefulWidget {
  const EditScreen({super.key, this.car});

  /// null 表示新增车。
  final Car? car;

  @override
  State<EditScreen> createState() => _EditScreenState();
}

/// 数字参数字段的草稿：记录原始文本，保存时只提交改动过的。
class _ParamDraft {
  _ParamDraft(String initial) : ctrl = TextEditingController(text: initial);

  final TextEditingController ctrl;
  String get initial => ctrl.text;
}

class _TimelineDraft {
  _TimelineDraft({
    required this.type,
    String date = '',
    this.confirmed = true,
    String note = '',
  }) : dateCtrl = TextEditingController(text: date),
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
  late final TextEditingController _officialUrlCtrl;
  late final List<_TimelineDraft> _timeline;

  // 参数草稿（key = params 字段名）
  late final Map<String, _ParamDraft> _paramDrafts;

  // 能源类型选择：'bev' / 'hybrid' / 'ice' / null（未知）
  String? _energyType;
  String? _energySubType;

  bool get _isNew => widget.car == null;

  @override
  void initState() {
    super.initState();
    final car = widget.car;
    _nameCtrl = TextEditingController(text: car?.name ?? '');
    _brandCtrl = TextEditingController(text: car?.brand ?? '');
    _imageUrlCtrl = TextEditingController(text: car?.imageUrl ?? '');
    _officialUrlCtrl = TextEditingController(text: car?.officialUrl ?? '');
    _energyType = car?.energyType; // 已按三分类归一化（含旧 nev）
    _energySubType = car?.energySubType;
    _paramDrafts = {
      for (final key in kParamFieldKeys)
        key: _ParamDraft(car?.params[key]?.textValue ?? ''),
    };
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
    _officialUrlCtrl.dispose();
    for (final d in _paramDrafts.values) {
      d.ctrl.dispose();
    }
    for (final t in _timeline) {
      t.dispose();
    }
    super.dispose();
  }

  /// 保存时构建 params 覆盖：只含改动过的字段（数值非法返回错误信息）。
  String? _buildParamsChanges(Map<String, dynamic> changes) {
    bool dirty(String key) =>
        _paramDrafts[key]!.ctrl.text.trim() !=
        _paramDrafts[key]!.initial.trim();
    final nowIso = AppClock.now().toIso8601String();

    final params = <String, dynamic>{};
    for (final key in kParamFieldKeys) {
      if (!dirty(key)) continue;
      final text = _paramDrafts[key]!.ctrl.text.trim();
      if (text.isEmpty) {
        // 清空 = 手动置空
        params[key] = {
          'value': null,
          'source': 'manual',
          'fetched_at': nowIso,
          'source_url': null,
        };
        continue;
      }
      final isNum = kNumericParamKeys.contains(key);
      final num? v = isNum ? double.tryParse(text) : null;
      if (isNum && v == null) {
        return '${kParamFieldLabels[key]} 应为数字，或留空清除';
      }
      params[key] = {
        'value': isNum ? v : text,
        'source': 'manual',
        'fetched_at': nowIso,
        'source_url': null,
      };
    }

    // 官网链接改动才提交（manual 优先；清空 = 手动置空）
    if (_officialUrlCtrl.text.trim() != (widget.car?.officialUrl ?? '')) {
      final urlText = _officialUrlCtrl.text.trim();
      params['official_url'] = {
        'value': urlText.isEmpty ? null : urlText,
        'kind': null,
        'source': 'manual',
        'fetched_at': nowIso,
        'source_url': null,
      };
    }

    // 能源类型选择改动才提交
    if (_energyType != widget.car?.energyType ||
        _energySubType != widget.car?.energySubType) {
      params['energy_type'] = {
        'value': _energyType,
        'sub_type': _energySubType,
        'source': 'manual',
        'fetched_at': nowIso,
        'source_url': null,
      };
      params['energy_detail'] = {
        'value': _energyDetailLabel(_energyType, _energySubType),
        'source': 'manual',
        'fetched_at': nowIso,
        'source_url': null,
      };
    }
    if (params.isNotEmpty) changes['params'] = params;
    return null;
  }

  static String? _energyDetailLabel(String? type, String? sub) {
    return switch (type) {
      'bev' => sub == 'fcev' ? '燃料电池' : '纯电动',
      'hybrid' => switch (sub) {
        'phev' => '插电式混合动力',
        'reev' || 'erev' => '增程式',
        _ => '混合动力',
      },
      'ice' => sub == 'hev' ? '油电混合' : '汽油',
      _ => null,
    };
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请填写车名')));
      return;
    }
    final dateFormatError = _timeline.any((t) {
      final text = t.dateCtrl.text.trim();
      return text.isNotEmpty && parseDate(text) == null;
    });
    if (dateFormatError) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('日期格式应为 YYYY-MM-DD，或留空')));
      return;
    }

    final brand = _brandCtrl.text.trim();
    final imageUrl = _imageUrlCtrl.text.trim();
    final nowIso = AppClock.now().toIso8601String();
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
      timeline: timeline,
    );
    final paramError = _buildParamsChanges(changes);
    if (paramError != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(paramError)));
      return;
    }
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
            child: Text(
              '保存',
              style: TextStyle(
                color: context.colors.accent,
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
              Padding(
                padding: EdgeInsets.only(bottom: 10),
                child: Text(
                  '手动新增的车辆会保存在本机，刷新抓取数据时保留。',
                  style: TextStyle(
                    color: context.colors.textTertiary,
                    fontSize: 12,
                  ),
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
            const SizedBox(height: 10),
            TextFormField(
              controller: _officialUrlCtrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: '官网链接',
                hintText: 'https://… （留空 = 无官网链接）',
              ),
            ),
            _sectionTitle('车辆基本参数'),
            Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                '只保存改动过的字段；清空某字段 = 手动置空（显示"—"）。'
                '手动值优先，刷新抓取数据时不被覆盖。',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 12,
                ),
              ),
            ),
            _buildEnergySelector(),
            const SizedBox(height: 10),
            for (final key in kParamFieldKeys)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: TextFormField(
                  controller: _paramDrafts[key]!.ctrl,
                  keyboardType: kNumericParamKeys.contains(key)
                      ? const TextInputType.numberWithOptions(decimal: true)
                      : TextInputType.text,
                  decoration: InputDecoration(
                    labelText: kParamFieldLabels[key],
                    hintText: '未改动则不覆盖',
                    isDense: true,
                  ),
                ),
              ),
            _sectionTitle('宣发时间线'),
            for (var i = 0; i < _timeline.length; i++) _timelineCard(i),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => setState(
                  () => _timeline.add(
                    _TimelineDraft(
                      type: LaunchStages.launchEvent,
                      date: formatDate(AppClock.now()) ?? '',
                    ),
                  ),
                ),
                icon: Icon(Icons.add, size: 18, color: context.colors.accent),
                label: Text(
                  '添加节点',
                  style: TextStyle(color: context.colors.accent, fontSize: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnergySelector() {
    // v4 三分类细分选项：纯电（纯电/燃料电池）、混动（插混/增程）、
    // 燃油（汽油柴油/油电混合）
    final subOptions = switch (_energyType) {
      'bev' => const [(null, '纯电'), ('fcev', '燃料电池')],
      'hybrid' => const [('phev', '插混'), ('reev', '增程')],
      'ice' => const [(null, '汽油/柴油'), ('hev', '油电混合')],
      _ => const <(String?, String)>[],
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '能源类型',
          style: TextStyle(color: context.colors.textSecondary, fontSize: 13),
        ),
        const SizedBox(height: 8),
        SegmentedButton<String?>(
          segments: const [
            ButtonSegment(value: null, label: Text('未知')),
            ButtonSegment(value: 'bev', label: Text('纯电')),
            ButtonSegment(value: 'hybrid', label: Text('混动')),
            ButtonSegment(value: 'ice', label: Text('燃油')),
          ],
          selected: {_energyType},
          showSelectedIcon: false,
          onSelectionChanged: (sel) => setState(() {
            _energyType = sel.first;
            if (_energyType == null) {
              _energySubType = null;
            }
            if (_energyType == 'bev' && _energySubType != 'fcev') {
              _energySubType = null;
            }
            if (_energyType == 'hybrid' &&
                (_energySubType == null ||
                    (_energySubType != 'phev' &&
                        _energySubType != 'reev' &&
                        _energySubType != 'erev'))) {
              _energySubType = 'phev';
            }
            if (_energyType == 'ice' &&
                _energySubType != null &&
                _energySubType != 'hev') {
              _energySubType = null;
            }
          }),
        ),
        if (subOptions.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (value, label) in subOptions)
                ChoiceChip(
                  label: Text(label),
                  selected: _energySubType == value,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _energySubType = value),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 10),
      child: Text(
        title,
        style: TextStyle(
          color: context.colors.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _timelineCard(int index) {
    final draft = _timeline[index];
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: context.colors.border),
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
                        child: Text(
                          LaunchStages.typeLabel(t),
                          style: const TextStyle(fontSize: 13.5),
                        ),
                      ),
                  ],
                  onChanged: (v) =>
                      setState(() => draft.type = v ?? draft.type),
                ),
              ),
              IconButton(
                tooltip: '删除节点',
                onPressed: () => setState(() => _timeline.removeAt(index)),
                icon: Icon(
                  Icons.delete_outline,
                  size: 19,
                  color: context.colors.textSecondary,
                ),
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
                icon: Icon(
                  Icons.calendar_today_outlined,
                  size: 17,
                  color: context.colors.accent,
                ),
              ),
            ],
          ),
          Material(
            color: Colors.transparent,
            child: SwitchListTile(
              value: draft.confirmed,
              onChanged: (v) => setState(() => draft.confirmed = v),
              title: Text(
                '日期已确认',
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 13,
                ),
              ),
              subtitle: Text(
                draft.confirmed ? '日期为官方明确给出' : '推测/未确认（显示"待确认"标签）',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 11,
                ),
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

/// 编辑页参数字段清单（与 SCHEMA.md params 字段对应）。
const kParamFieldKeys = [
  'length_mm',
  'width_mm',
  'height_mm',
  'wheelbase_mm',
  'battery_kwh',
  'motor_kw',
  'displacement_l',
  'engine_kw',
  'range_km',
  'price_text',
];

const kNumericParamKeys = {
  'length_mm',
  'width_mm',
  'height_mm',
  'wheelbase_mm',
  'battery_kwh',
  'motor_kw',
  'displacement_l',
  'engine_kw',
  'range_km',
};

const kParamFieldLabels = {
  'length_mm': '长度 (mm)',
  'width_mm': '宽度 (mm)',
  'height_mm': '高度 (mm)',
  'wheelbase_mm': '轴距 (mm)',
  'battery_kwh': '电池容量 (kWh)',
  'motor_kw': '电机功率 (kW)',
  'displacement_l': '发动机排量 (L)',
  'engine_kw': '发动机功率 (kW)',
  'range_km': '续航 (CLTC, km)',
  'price_text': '指导价',
};
