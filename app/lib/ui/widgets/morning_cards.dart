import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/categories.dart';
import '../../models/stage.dart';
import '../../repository/car_repository.dart';
import '../motion/focal_rect.dart';
import '../theme.dart';
import 'car_image.dart';
import 'pressable_scale.dart';

class MorningCards extends StatelessWidget {
  const MorningCards({
    super.key,
    required this.result,
    required this.today,
    required this.onSettings,
    required this.onPending,
    required this.onRefresh,
    required this.onDetail,
  });
  final CarLoadResult result;
  final DateTime today;
  final VoidCallback? onRefresh;
  final VoidCallback onSettings, onPending;
  final ValueChanged<Car> onDetail;

  Widget action(
    BuildContext context,
    Widget child,
    VoidCallback tap, {
    double radius = 12,
  }) => PressableScale(
    child: MotionOrigin(
      borderRadius: radius,
      color: context.colors.surface,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: tap,
          child: child,
        ),
      ),
    ),
  );

  Widget pill(String text, Color color, {bool solid = false}) => Container(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
    decoration: BoxDecoration(
      color: solid ? color : color.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: solid ? Colors.white : color,
      ),
    ),
  );

  int daysTo(DateTime date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;

  @override
  Widget build(BuildContext context) {
    final update = result.update;
    final generated = DateTime.tryParse(result.generatedAt ?? '')?.toLocal();
    final age = generated == null ? null : today.difference(generated);
    final failed = update?.failed == true;
    final color = failed
        ? context.colors.accent
        : result.source == DataSource.remote &&
              age != null &&
              !age.isNegative &&
              age < const Duration(hours: 24) &&
              update?.state != 'partial'
        ? context.colors.green
        : context.colors.orange;
    final source = switch (result.source) {
      DataSource.remote => 'Mac 实时',
      DataSource.cache => '本地缓存',
      DataSource.snapshot => '内置快照',
    };
    final addedToday =
        !failed &&
        update != null &&
        update.added > 0 &&
        generated != null &&
        daysTo(generated) == 0;
    final items = upcomingWithin(result.cars, today, 14);
    final week = items.where((entry) => daysTo(entry.date) <= 7).length;
    final all = result.cars
        .where((c) => categoryOf(c, today)?.id == 'pending')
        .length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: context.colors.border.withValues(alpha: .45),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: action(
                        context,
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: color,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '数据更新于 ${CarRepository.formatGeneratedAt(result.generatedAt) ?? "—"} · $source',
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                        onSettings,
                      ),
                    ),
                    IconButton(
                      tooltip: '刷新数据',
                      onPressed: onRefresh,
                      icon: const Icon(Icons.refresh_rounded),
                      visualDensity: VisualDensity.compact,
                    ),
                  ],
                ),
                if (result.source != DataSource.remote)
                  Tooltip(
                    message: result.error ?? '自动刷新需要 Wi-Fi',
                    child: action(
                      context,
                      Text(
                        '未连上 Mac，点此检查服务器 IP 或点右上角刷新',
                        style: TextStyle(
                          fontSize: 12,
                          color: context.colors.orange,
                        ),
                      ),
                      onSettings,
                    ),
                  ),
                if (failed) const SizedBox(height: 6),
                if (failed)
                  action(
                    context,
                    Text(
                      '昨夜自动更新失败，当前显示上一版数据',
                      style: TextStyle(color: context.colors.accent),
                    ),
                    onSettings,
                  ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    pill(
                      addedToday
                          ? '今日新增 ${update.added} 辆'
                          : '收录共 ${result.cars.length} 辆',
                      addedToday
                          ? context.colors.green
                          : context.colors.textSecondary,
                    ),
                    action(
                      context,
                      pill(
                        '本周即将发布 $week 辆',
                        week > 0
                            ? context.colors.orange
                            : context.colors.textSecondary,
                      ),
                      onPending,
                    ),
                    if (update != null && update.failedSources.isNotEmpty)
                      action(
                        context,
                        pill(
                          '${update.failedSources.length} 个来源异常',
                          context.colors.orange,
                        ),
                        onSettings,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.colors.surface,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '即将发布',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            '未来 14 天',
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    action(
                      context,
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '全部 $all 辆',
                            style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right,
                            size: 16,
                            color: context.colors.textSecondary,
                          ),
                        ],
                      ),
                      onPending,
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Text(
                    '近期暂无明确排期，点日历或分类查看全部',
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 13,
                    ),
                  ),
                for (final item in items.take(5))
                  _row(
                    context,
                    item.car,
                    item.date,
                    addedToday && update.ids.contains(item.car.id),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Car car, DateTime date, bool added) {
    final n = daysTo(date);
    final event = car.timeline.where((e) => e.date == date).firstOrNull;
    final label = event?.eventKind != null
        ? LaunchStages.eventKindLabel(event!.eventKind!)
        : event == null
        ? '排期'
        : LaunchStages.typeLabel(event.type);
    return action(
      context,
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(
                width: 52,
                height: 36,
                child: ColoredBox(
                  color: context.colors.imageBg,
                  child: CarImage(car: car, width: 52, height: 36),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          car.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (added)
                        Text(
                          ' 新',
                          style: TextStyle(
                            fontSize: 11,
                            color: context.colors.green,
                          ),
                        ),
                    ],
                  ),
                  Text(
                    '$label · ${date.month}月${date.day}日',
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
            pill(
              n == 0
                  ? '今天'
                  : n == 1
                  ? '明天'
                  : '$n天后',
              n == 0
                  ? context.colors.accent
                  : n <= 3
                  ? context.colors.orange
                  : context.colors.textSecondary,
              solid: n == 0,
            ),
            Icon(
              Icons.chevron_right,
              size: 16,
              color: context.colors.textTertiary,
            ),
          ],
        ),
      ),
      () => onDetail(car),
    );
  }
}
