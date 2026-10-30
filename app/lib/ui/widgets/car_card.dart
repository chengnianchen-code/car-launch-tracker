import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';
import 'car_image.dart';
import 'tags.dart';

/// 卡片几何：首页钱包式层叠用（露出的"顶部一条"= 整张图片区）。
const kCardImageHeight = 100.0;
const kCardBandHeight = 90.0;
const kCardHeight = kCardImageHeight + kCardBandHeight;
const kCardGap = 8.0;

/// 首页车辆卡片：大图 + 车名/品牌/阶段徽标 + 下一个节点日期。
class CarCard extends StatelessWidget {
  const CarCard({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = car.nextEvent;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        height: kCardHeight,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(22),
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.border),
          boxShadow: const [
            BoxShadow(
              color: Colors.black38,
              blurRadius: 14,
              offset: Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: kCardImageHeight,
                  width: double.infinity,
                  child: Hero(
                    tag: 'car-image-${car.id}',
                    child: CarImage(car: car),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                car.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: AppTheme.textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Row(
                                children: [
                                  if (car.brand != null &&
                                      car.brand!.isNotEmpty)
                                    Flexible(
                                      child: Text(
                                        car.brand!,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppTheme.textSecondary,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                    ),
                                  const SizedBox(width: 8),
                                  StageBadge(stage: car.stage, small: true),
                                ],
                              ),
                            ],
                          ),
                        ),
                        if (next != null) _NextEventChip(event: next),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NextEventChip extends StatelessWidget {
  const _NextEventChip({required this.event});

  final TimelineEvent event;

  @override
  Widget build(BuildContext context) {
    final date = event.date;
    final dateLabel = date == null
        ? '日期未定'
        : '${date.month}月${date.day}日';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: AppTheme.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
            color: AppTheme.accent.withValues(alpha: 0.3), width: 0.8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            '下一个节点',
            style: TextStyle(
              color: AppTheme.textTertiary,
              fontSize: 9.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            dateLabel,
            style: const TextStyle(
              color: AppTheme.accent,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            LaunchStages.typeLabel(event.type),
            style: const TextStyle(
              color: AppTheme.textSecondary,
              fontSize: 9.5,
            ),
          ),
        ],
      ),
    );
  }
}

/// 首页"当天发布"列表行。
class DayCarRow extends StatelessWidget {
  const DayCarRow({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final events = car.timeline.where((e) => e.date != null).toList();
    final types = events.map((e) => e.type).toSet();
    final dotColor = types.contains(LaunchStages.launchEvent)
        ? AppTheme.accent
        : (types.isEmpty ? AppTheme.textTertiary : AppTheme.blue);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
      child: Material(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppTheme.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration:
                      BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    car.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                StageBadge(stage: car.stage, small: true),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
