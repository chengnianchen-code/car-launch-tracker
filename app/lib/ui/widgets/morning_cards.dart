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
    required this.onPending,
    required this.onDetail,
  });
  final CarLoadResult result;
  final DateTime today;
  final VoidCallback onPending;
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
    final addedToday =
        update?.failed != true &&
        update != null &&
        update.added > 0 &&
        generated != null &&
        daysTo(generated) == 0;
    final items = upcomingWithin(result.cars, today, 14);
    final all = result.cars
        .where((c) => categoryOf(c, today)?.id == 'pending')
        .length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
      child: Container(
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
