import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/categories.dart';
import '../models/stage.dart';
import 'app_scope.dart';
import 'edit_screen.dart';
import 'theme.dart';
import 'motion/container_route.dart';
import 'widgets/car_image.dart';
import 'widgets/pressable_scale.dart';
import 'widgets/tags.dart';

/// 详情页（按分类分支，右上角半透明毛玻璃编辑按钮）：
/// - 已上市：大图 + 车名/能源/阶段 + 车辆基本参数（只显示有值的行）+
///   底部大圆角"查看官网"按钮（无时间线）；
/// - 待发布：大图 + 车名/能源/阶段 + 参数 + 宣发节奏时间线（保留）；
/// - 工信部：照片位 + 公告信息分组（有多少放多少）+ "查看公告原文"按钮。
class DetailScreen extends StatefulWidget {
  const DetailScreen({
    super.key,
    required this.car,
    this.miitBatches = const [],
  });

  final Car car;

  /// 工信部全部批次（"查看公告原文"按批次找 source_url）。
  final List<MiitBatch> miitBatches;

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
      ContainerRoute<bool>(
        context: context,
        builder: (_) => EditScreen(car: car),
      ),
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
    final cat = categoryOf(car)?.id;
    final routeAnimation = MotionRouteAnimation.maybeOf(context);
    final titleOpacity =
        routeAnimation?.drive(
          CurveTween(
            curve: const Interval(.22, .48, curve: Curves.easeInOutCubic),
          ),
        ) ??
        const AlwaysStoppedAnimation(1);
    final infoOpacity =
        routeAnimation?.drive(
          CurveTween(
            curve: const Interval(.34, .68, curve: Curves.easeInOutCubic),
          ),
        ) ??
        const AlwaysStoppedAnimation(1);
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 244,
            backgroundColor: context.colors.bg,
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
              background: Stack(
                fit: StackFit.expand,
                children: [
                  CarImage(
                    car: car,
                    url: cat == 'miit' ? car.miit?.photoUrl : null,
                    fit: BoxFit.contain,
                    forceMiitCover:
                        car.miit?.photoUrl?.startsWith('images/miit/') == true,
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: FadeTransition(
              opacity: titleOpacity,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: Text(
                        cat == 'miit'
                            ? (car.miit?.displayName(car) ?? car.name)
                            : car.name,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 23,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (cat == 'miit' &&
                        car.miit?.commonName?.trim().isNotEmpty == true &&
                        car.miit?.productName != null) ...[
                      const SizedBox(height: 3),
                      Text(
                        car.miit!.productName!,
                        style: TextStyle(
                          color: context.colors.textTertiary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        EnergyBadge(
                          energyType: car.energyType,
                          subType: car.energySubType,
                        ),
                        const SizedBox(width: 8),
                        StageBadge(stage: car.stage),
                        const Spacer(),
                        if (car.fieldSources['name']?.source == 'manual' ||
                            car.id.startsWith('manual-'))
                          const SourceTag(source: 'manual'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (cat == 'miit')
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: infoOpacity,
                child: _buildMiitInfo(car),
              ),
            )
          else
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: infoOpacity,
                child: _buildParams(car),
              ),
            ),
          if (cat == 'listed')
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: infoOpacity,
                child: _buildOfficialUrlButton(car),
              ),
            ),
          if (cat == 'pending')
            SliverToBoxAdapter(
              child: FadeTransition(
                opacity: infoOpacity,
                child: _buildTimeline(car, today),
              ),
            ),
          if (car.imageSource != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 8,
                ),
                child: Text(
                  '图片来源：${_imageSourceLabel(car.imageSource!['kind'] as String?)}',
                  style: TextStyle(
                    color: context.colors.textTertiary,
                    fontSize: 12,
                  ),
                ),
              ),
            ),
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
        style: TextStyle(
          color: context.colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  /// 详情页参数行定义：(标签, 值文本, 参数键)。
  /// 只显示有值的参数（拿不到的行不显示）；全缺显示"参数待公布"。
  List<(String, String, String?)> _paramRows(Car car) {
    final rows = <(String, String, String?)>[];
    void add(String label, String value, [String? key]) =>
        rows.add((label, value, key));
    if (car.hasDims) {
      add(
        '车身尺寸',
        '${car.lengthMm}×${car.widthMm}×${car.heightMm} mm',
        'length_mm',
      );
    }
    if (car.wheelbaseMm != null) {
      add('轴距', '${car.wheelbaseMm} mm', 'wheelbase_mm');
    }
    if (car.batteryKwh != null) {
      add('电池容量', '${car.batteryKwh} kWh', 'battery_kwh');
    }
    if (car.motorKw != null) {
      add('电机功率', '${car.motorKw} kW', 'motor_kw');
    }
    if (car.displacementL != null) {
      add('发动机排量', '${car.displacementL} L', 'displacement_l');
    }
    if (car.engineKw != null) {
      add('发动机功率', '${car.engineKw} kW', 'engine_kw');
    }
    if (car.energyDetail != null) {
      add('能源类型', car.energyDetail!, 'energy_detail');
    }
    if (car.priceText != null) add('指导价', car.priceText!, 'price_text');
    if (car.rangeKm != null) {
      add('续航 (CLTC)', '${car.rangeKm} km', 'range_km');
    }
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
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: rows.isEmpty
                ? Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      '参数待公布',
                      style: TextStyle(
                        color: context.colors.textTertiary,
                        fontSize: 13,
                      ),
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < rows.length; i++) ...[
                        _ParamRow(
                          label: rows[i].$1,
                          valueText: rows[i].$2,
                          param: rows[i].$3 == null
                              ? null
                              : car.params[rows[i].$3],
                        ),
                        if (i != rows.length - 1)
                          Divider(
                            height: 1,
                            indent: 14,
                            endIndent: 14,
                            color: context.colors.border,
                          ),
                      ],
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------ 官网按钮

  /// 已上市详情页底部：大圆角"查看官网"按钮。
  /// 无链接时置灰"官网链接待补充"；kind=brand 时按钮下小字
  /// "车型页暂缺，打开品牌官网"。
  Widget _buildOfficialUrlButton(Car car) {
    final url = car.officialUrl;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 0),
      child: Column(
        children: [
          _BigActionButton(
            label: url == null ? '官网链接待补充' : '查看官网',
            onTap: url == null
                ? null
                : () => AppScope.of(context).urlLauncher(Uri.parse(url)),
          ),
          if (url != null && car.officialUrlKind == 'brand')
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                '车型页暂缺，打开品牌官网',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 11.5,
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------ 工信部公告信息

  /// 工信部详情页：公告信息分组（有多少放多少）+ "查看公告原文"按钮。
  Widget _buildMiitInfo(Car car) {
    final miit = car.miit;
    final rows = <(String, String)>[];
    void add(String label, Object? v, [String? suffix]) {
      final s = v?.toString();
      if (s == null || s.isEmpty) return;
      rows.add((label, suffix == null ? s : '$s $suffix'));
    }

    add('产品型号', miit?.modelCode);
    if (miit?.commonName == null || miit!.commonName!.trim().isEmpty) {
      add('产品名称', miit?.productName);
    }
    add('商标', miit?.brand);
    add('生产企业', miit?.company);
    final batch = miitBatchNumber(car);
    if (batch != null) add('公告批次', '第$batch批');
    if (car.hasDims) {
      add('外形尺寸', '${car.lengthMm}×${car.widthMm}×${car.heightMm}');
    }
    add('轴距', car.wheelbaseMm);
    add(
      '整备质量',
      _miitParamValue(car, 'curb_weight_kg') ?? miit?.curbWeightKg,
      'kg',
    );
    add('电池', _miitParamValue(car, 'battery_kwh'), 'kWh');
    add('纯电续航', _miitParamValue(car, 'ev_range_km'), 'km');
    add('排量', _miitParamValue(car, 'displacement_l'), 'L');
    add('燃料类型', car.energyDetail);
    add('发动机型号', miit?.engineModel);
    add('电机型号', miit?.motorModel);

    final sourceUrl = _miitSourceUrl(car);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('公告信息'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Container(
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  _ParamRow(
                    label: rows[i].$1,
                    valueText: rows[i].$2,
                    param: _miitParamForLabel(car, rows[i].$1),
                  ),
                  if (i != rows.length - 1)
                    Divider(
                      height: 1,
                      indent: 14,
                      endIndent: 14,
                      color: context.colors.border,
                    ),
                ],
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 0),
          child: _BigActionButton(
            label: sourceUrl == null ? '公告原文链接待补充' : '查看公告原文',
            onTap: sourceUrl == null
                ? null
                : () => AppScope.of(context).urlLauncher(Uri.parse(sourceUrl)),
          ),
        ),
      ],
    );
  }

  /// 公告原文地址：优先该车 miit 节点自己的 source_url，
  /// 回退到 miit_batches 里对应批次的 source_url。
  String? _miitSourceUrl(Car car) {
    for (final e in car.timeline) {
      if (e.type == LaunchStages.miit &&
          e.sourceUrl != null &&
          e.sourceUrl!.isNotEmpty) {
        return e.sourceUrl;
      }
    }
    final batch = miitBatchNumber(car);
    for (final b in widget.miitBatches) {
      if (b.batch == batch && b.sourceUrl != null) return b.sourceUrl;
    }
    return null;
  }

  // ------------------------------------------------------------ 时间线

  Widget _buildTimeline(Car car, DateTime today) {
    final events = car.timeline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('宣发节奏'),
        if (events.isEmpty)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              '暂无时间线记录',
              style: TextStyle(
                color: context.colors.textTertiary,
                fontSize: 13,
              ),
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

Object? _miitParamValue(Car car, String key) {
  final value = car.params[key]?.value;
  if (value is num) {
    return value == value.roundToDouble()
        ? value.toInt().toString()
        : value.toString();
  }
  if (value is! List) return value;
  final numbers =
      value.map((v) => num.tryParse(v.toString())).whereType<num>().toList()
        ..sort();
  if (numbers.isEmpty) return null;
  String text(num n) =>
      n == n.roundToDouble() ? n.toInt().toString() : n.toString();
  return numbers.length == 1
      ? text(numbers.first)
      : '${text(numbers.first)}–${text(numbers.last)}';
}

CarParam? _miitParamForLabel(Car car, String label) {
  const keys = {
    '整备质量': 'curb_weight_kg',
    '电池': 'battery_kwh',
    '纯电续航': 'ev_range_km',
    '排量': 'displacement_l',
  };
  return keys[label] == null ? null : car.params[keys[label]];
}

/// 底部大圆角主按钮（查看官网 / 查看公告原文）；onTap 为 null 时置灰。
/// PressableScale 按压缩放（置灰时不缩放）。
class _BigActionButton extends StatelessWidget {
  const _BigActionButton({required this.label, this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return PressableScale(
      enabled: enabled,
      child: SizedBox(
        width: double.infinity,
        height: 52,
        child: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: enabled
                ? context.colors.accent
                : context.colors.surfaceHi,
            disabledBackgroundColor: context.colors.surfaceHi,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(26),
            ),
          ),
          onPressed: onTap,
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? Colors.white : context.colors.textTertiary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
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
      backgroundColor: context.colors.surface,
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
                style: TextStyle(
                  color: context.colors.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              _sourceLine(
                context,
                '来源',
                p == null ? '—' : _miitParamSourceLabel(p.source),
              ),
              _sourceLine(
                context,
                '抓取时间',
                p?.fetchedAt == null
                    ? '—'
                    : p!.fetchedAt!.replaceFirst('T', ' ').substring(0, 19),
              ),
              if (p?.sourceUrl != null)
                _sourceLine(context, '出处', p!.sourceUrl!, multiline: true),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sourceLine(
    BuildContext context,
    String label,
    String value, {
    bool multiline = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: TextStyle(
                color: context.colors.textTertiary,
                fontSize: 13,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              maxLines: multiline ? 3 : 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 13,
              ),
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
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 14,
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                color: context.colors.textPrimary,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (param != null) ...[
              const SizedBox(width: 6),
              Icon(
                Icons.info_outline,
                size: 14,
                color: context.colors.textTertiary,
              ),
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
          child: Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.black.withValues(alpha: 0.42),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.2),
                width: 0.7,
              ),
            ),
            child: Icon(icon, size: 19, color: Colors.white),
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
        ? context.colors.stageColor(event.type)
        : context.colors.textTertiary;
    final dateText =
        event.dateText ??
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
                      color: happened ? color : context.colors.textTertiary,
                      width: 2,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: context.colors.border,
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
                          color: happened
                              ? color
                              : context.colors.textSecondary,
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
                    style: TextStyle(
                      color: context.colors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (event.note != null && event.note!.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      event.note!,
                      style: TextStyle(
                        color: context.colors.textTertiary,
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
                        style: TextStyle(
                          color: context.colors.textTertiary,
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

String _imageSourceLabel(String? kind) => switch (kind) {
  'xchuxing_article' => '新出行车型文章',
  'autohome_series_png' ||
  'autohome_pic_library' ||
  'autohome_calendar' => '汽车之家车系图库',
  'miit_eidc' => '工信部',
  _ => '未知',
};

String _miitParamSourceLabel(String source) => source == 'miit_catalog'
    ? '工信部公告附件（车船税/购置税目录）'
    : LaunchStages.sourceName(source);
