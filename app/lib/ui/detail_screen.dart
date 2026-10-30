import 'dart:ui';

import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/stage.dart';
import 'app_scope.dart';
import 'edit_screen.dart';
import 'theme.dart';
import 'widgets/car_image.dart';
import 'widgets/tags.dart';

/// 详情页：顶部大图 + 车名/能源/阶段 + 车辆基本参数（inset grouped）
/// + 宣发节奏时间线。右上角半透明毛玻璃编辑按钮。
class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.car});

  final Car car;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  Car? _car;

  @override
  void initState() {
    super.initState();
    _car = widget.car;
  }

  @override
  void didUpdateWidget(DetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 同一 State 换车（如测试里连续渲染不同车）时同步
    if (oldWidget.car.id != widget.car.id) {
      _car = widget.car;
    }
  }

  /// 编辑保存后重新从仓库取该车（合并手动修改后的最新状态）。
  Future<void> _reload() async {
    final repository = AppScope.of(context).repository;
    final result = await repository.load(refreshFromRemote: false);
    if (!mounted) return;
    Car? found;
    for (final c in result.cars) {
      if (c.id == widget.car.id) {
        found = c;
        break;
      }
    }
    if (found != null) setState(() => _car = found);
  }

  Future<void> _openEdit() async {
    final car = _car;
    if (car == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => EditScreen(car: car)),
    );
    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final car = _car;
    if (car == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final today = AppClock.now();
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 244,
            backgroundColor: AppTheme.bg,
            leading: Padding(
              padding: const EdgeInsets.all(8),
              child: _GlassButton(
                icon: Icons.arrow_back,
                onTap: () => Navigator.of(context).maybePop(),
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.all(8),
                child: _GlassButton(
                  icon: Icons.edit_outlined,
                  tooltip: '编辑',
                  onTap: _openEdit,
                ),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Hero(
                tag: 'car-image-${car.id}',
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CarImage(car: car),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xB3000000)],
                          stops: [0.55, 1],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    car.name,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      EnergyBadge(
                          energyType: car.energyType,
                          subType: car.energySubType),
                      const SizedBox(width: 8),
                      StageBadge(stage: car.stage),
                      const Spacer(),
                      if (car.fieldSources['name']?.source == 'manual' ||
                          car.id.startsWith('manual-'))
                        const SourceTag(source: 'manual'),
                    ],
                  ),
                  if (car.specs != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      [
                        if (car.specs!.company != null) car.specs!.company!,
                        if (car.specs!.vehicleType != null)
                          car.specs!.vehicleType!,
                        if (CarImagePlaceholder.miitBatch(car) != null)
                          CarImagePlaceholder.miitBatch(car)!,
                      ].join(' · '),
                      style: const TextStyle(
                          color: AppTheme.textTertiary, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(child: _buildParams(car)),
          SliverToBoxAdapter(child: _buildTimeline(car, today)),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 基本参数

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
      child: Text(
        title,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// 详情页参数行定义：(标签, 值文本, 参数键)。
  /// 展示规则（与 README 一致）：
  /// - 尺寸/轴距/能源类型/指导价/续航 始终展示；
  /// - 新能源（纯电等）：电池容量 + 电机功率；
  /// - 燃油：发动机排量 + 发动机功率；
  /// - 插混/增程/油电混合/能源未知：四项都展示。
  /// 缺值显示"—"。
  List<(String, String, String?)> _paramRows(Car car) {
    String orDash(Object? v) =>
        v?.toString().isEmpty ?? true ? '—' : v.toString();
    final rows = <(String, String, String?)>[
      (
        '车身尺寸',
        car.hasDims
            ? '${car.lengthMm}×${car.widthMm}×${car.heightMm} mm'
            : '—',
        car.hasDims ? 'length_mm' : null,
      ),
      (
        '轴距',
        car.wheelbaseMm != null ? '${car.wheelbaseMm} mm' : '—',
        'wheelbase_mm',
      ),
    ];
    final battery =
        car.batteryKwh != null ? '${car.batteryKwh} kWh' : '—';
    final motor = car.motorKw != null ? '${car.motorKw} kW' : '—';
    final displacement =
        car.displacementL != null ? '${car.displacementL} L' : '—';
    final engine = car.engineKw != null ? '${car.engineKw} kW' : '—';
    final et = car.energyType;
    if (et == 'nev' && !car.isHybridPowertrain) {
      rows.addAll([
        ('电池容量', battery, 'battery_kwh'),
        ('电机功率', motor, 'motor_kw'),
      ]);
    } else if (et == 'ice' && !car.isHybridPowertrain) {
      rows.addAll([
        ('发动机排量', displacement, 'displacement_l'),
        ('发动机功率', engine, 'engine_kw'),
      ]);
    } else {
      // 插混/增程/油电混合/未知：四项都显示
      rows.addAll([
        ('电池容量', battery, 'battery_kwh'),
        ('电机功率', motor, 'motor_kw'),
        ('发动机排量', displacement, 'displacement_l'),
        ('发动机功率', engine, 'engine_kw'),
      ]);
    }
    rows.addAll([
      ('能源类型', orDash(car.energyDetail), 'energy_detail'),
      ('指导价', orDash(car.priceText), 'price_text'),
      ('续航 (CLTC)', car.rangeKm != null ? '${car.rangeKm} km' : '—',
          'range_km'),
    ]);
    return rows;
  }

  Widget _buildParams(Car car) {
    final rows = _paramRows(car);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('车辆基本参数'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  _ParamRow(
                    label: rows[i].$1,
                    valueText: rows[i].$2,
                    param: rows[i].$3 == null ? null : car.params[rows[i].$3],
                  ),
                  if (i != rows.length - 1)
                    const Divider(
                        height: 1, indent: 14, endIndent: 14,
                        color: AppTheme.border),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ 时间线

  Widget _buildTimeline(Car car, DateTime today) {
    final events = car.timeline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('宣发节奏'),
        if (events.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              '暂无时间线记录',
              style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
            ),
          )
        else
          for (var i = 0; i < events.length; i++)
            _TimelineRow(
              event: events[i],
              happened: isHappened(events[i], today),
              isLast: i == events.length - 1,
            ),
      ],
    );
  }
}

/// 参数行：左标签、右值；点 ⓘ 或长按看来源与抓取时间（底部弹层）。
class _ParamRow extends StatelessWidget {
  const _ParamRow({required this.label, required this.valueText, this.param});

  final String label;
  final String valueText;
  final CarParam? param;

  void _showSource(BuildContext context) {
    final p = param;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surfaceHi,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              _sourceLine('来源',
                  p == null ? '—' : LaunchStages.sourceName(p.source)),
              _sourceLine(
                  '抓取时间',
                  p?.fetchedAt == null
                      ? '—'
                      : p!.fetchedAt!.replaceFirst('T', ' ').substring(0, 19)),
              if (p?.sourceUrl != null)
                _sourceLine('出处', p!.sourceUrl!, multiline: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sourceLine(String label, String value, {bool multiline = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: const TextStyle(
                  color: AppTheme.textTertiary, fontSize: 13),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: multiline ? 3 : 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                  color: AppTheme.textSecondary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: param != null ? () => _showSource(context) : null,
      onLongPress: param != null ? () => _showSource(context) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                    color: AppTheme.textSecondary, fontSize: 14),
              ),
            ),
            Text(
              valueText,
              style: const TextStyle(
                color: AppTheme.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (param != null) ...[
              const SizedBox(width: 6),
              const Icon(Icons.info_outline,
                  size: 14, color: AppTheme.textTertiary),
            ],
          ],
        ),
      ),
    );
  }
}

/// 半透明毛玻璃圆底按钮（详情页顶部：返回/编辑）。
class _GlassButton extends StatelessWidget {
  const _GlassButton({required this.icon, required this.onTap, this.tooltip});

  final IconData icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: ClipOval(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withValues(alpha: 0.35),
                  border: Border.all(
                      color: Colors.white.withValues(alpha: 0.2), width: 0.7),
                ),
                child: Icon(icon, size: 19, color: Colors.white),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.event,
    required this.happened,
    required this.isLast,
  });

  final TimelineEvent event;
  final bool happened;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = happened
        ? AppTheme.stageColor(event.type)
        : AppTheme.textTertiary;
    final dateText = event.dateText ??
        (event.date != null ? formatDateCn(event.date!) : '日期未定');
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                const SizedBox(height: 2),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: happened ? color : Colors.transparent,
                    border: Border.all(
                      color: happened ? color : AppTheme.textTertiary,
                      width: 2,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: AppTheme.border,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        LaunchStages.typeLabel(event.type),
                        style: TextStyle(
                          color:
                              happened ? color : AppTheme.textSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (!event.confirmed) ...[
                        const SizedBox(width: 7),
                        const UnconfirmedTag(),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    dateText,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (event.note != null && event.note!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      event.note!,
                      style: const TextStyle(
                        color: AppTheme.textTertiary,
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      SourceTag(source: event.source),
                      const SizedBox(width: 8),
                      Text(
                        happened ? '已发生' : '未发生',
                        style: const TextStyle(
                          color: AppTheme.textTertiary,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
