import 'package:flutter/material.dart';

import '../../app_clock.dart';
import '../../models/car.dart';
import '../../models/categories.dart';
import '../../models/stage.dart';
import '../app_scope.dart';
import '../theme.dart';
import 'car_image.dart';
import 'pressable_scale.dart';
import 'tags.dart';
import '../motion/focal_rect.dart';

/// 分类列表页的展开车型卡片（不层叠、完全展开），按分类展示：
/// - 待发布：车图 → 车名 + 能源徽标 → 参数精简行 → 发布会三类事件
///   （预售发布会/技术发布会/上市发布会，每条一行：日期 + 新闻标题，
///   点击浏览器打开 source_url；没有任何三类事件显示"发布会时间待公布"）；
/// - 已上市：车图 → 车名 + 能源徽标 + 阶段 → 参数精简行。
/// 车图统一深色底与宽向填充，收掉原图左右空白。
/// 交互：PressableScale 按压缩放；整张卡片作为 ContainerRoute 起点展开进详情页。
class CarListCard extends StatelessWidget {
  const CarListCard({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cat = categoryOf(car)?.id;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: PressableScale(
        child: MotionOrigin(
          borderRadius: 24,
          color: context.colors.surface,
          child: Material(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: RepaintBoundary(child: CarImage(car: car)),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _nameRow(context, cat),
                        const SizedBox(height: 8),
                        Text(
                          paramsSummary(car),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.textSecondary,
                            fontSize: 12.5,
                          ),
                        ),
                        if (cat == 'pending') _buildPendingEvents(context),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _nameRow(BuildContext context, String? cat) {
    return Row(
      children: [
        Expanded(
          child: Material(
            color: Colors.transparent,
            child: Text(
              car.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: context.colors.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        EnergyBadge(energyType: car.energyType, subType: car.energySubType),
        if (cat == 'listed') ...[
          const SizedBox(width: 8),
          StageBadge(stage: car.stage, small: true),
        ],
      ],
    );
  }

  /// 待发布卡片：下方核心信息只显示发布会三类事件。
  Widget _buildPendingEvents(BuildContext context) {
    final events = car.launchKindEvents;
    if (events.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text(
          '发布会时间待公布',
          style: TextStyle(color: context.colors.textTertiary, fontSize: 12.5),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [for (final e in events) _LaunchEventRow(event: e)],
      ),
    );
  }
}

/// 待发布卡片里的发布会事件行：日期（无具体日显示"X月"或"待定"）+
/// 新闻标题（单行省略），点击用浏览器打开 source_url。
class _LaunchEventRow extends StatelessWidget {
  const _LaunchEventRow({required this.event});

  final TimelineEvent event;

  static String dateLabel(TimelineEvent e, DateTime today) {
    final d = e.date;
    if (d != null) return '${d.month}月${d.day}日';
    final ym = parseYearMonthText(e.dateText ?? '', today);
    if (ym != null) return '${ym.$2}月';
    return '待定';
  }

  @override
  Widget build(BuildContext context) {
    final title = (event.title != null && event.title!.isNotEmpty)
        ? event.title!
        : (event.dateText ?? LaunchStages.typeLabel(event.type));
    final url = event.sourceUrl;
    return InkWell(
      onTap: url == null
          ? null
          : () => AppScope.of(context).urlLauncher(Uri.parse(url)),
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${LaunchStages.eventKindLabel(event.eventKind ?? '')} · '
              '${dateLabel(event, AppClock.now())}',
              style: TextStyle(
                color: context.colors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: url == null
                      ? context.colors.textTertiary
                      : context.colors.blue,
                  fontSize: 12,
                ),
              ),
            ),
            if (url != null) ...[
              const SizedBox(width: 4),
              Icon(
                Icons.open_in_new,
                size: 12,
                color: context.colors.textTertiary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 基本参数精简行：只显示有值的参数（尺寸 × 轴距 + 电池/电机/排量/功率/续航），
/// 全缺显示"参数待公布"（不再出现"— · 轴距— · …"）。
String paramsSummary(Car car) {
  final parts = <String>[];
  if (car.hasDims) {
    parts.add('${car.lengthMm}×${car.widthMm}×${car.heightMm}');
  }
  if (car.wheelbaseMm != null) parts.add('轴距${car.wheelbaseMm}');
  if (car.batteryKwh != null) parts.add('电池 ${car.batteryKwh}kWh');
  if (car.motorKw != null) parts.add('电机 ${car.motorKw}kW');
  if (car.displacementL != null) parts.add('排量 ${car.displacementL}L');
  if (car.engineKw != null) parts.add('功率 ${car.engineKw}kW');
  if (car.rangeKm != null) parts.add('续航 ${car.rangeKm}km');
  if (parts.isEmpty) return '参数待公布';
  return parts.join(' · ');
}
