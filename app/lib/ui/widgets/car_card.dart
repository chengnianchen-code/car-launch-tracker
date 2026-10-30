import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';
import 'car_image.dart';
import 'tags.dart';

/// 卡片几何：首页钱包式层叠用。
/// 车图铺满整卡；顶部一条（车名+阶段徽标）是层叠时露出的部分，
/// 底部渐变叠品牌/批次与下一个节点。
const kCardTopBand = 84.0;
const kCardHeight = 200.0;
const kCardGap = 8.0;

/// 首页车辆卡片（Wallet 风格）。
class CarCard extends StatelessWidget {
  const CarCard({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = car.nextEvent;
    final batch = CarImagePlaceholder.miitBatch(car);
    final subLabel = batch ?? (car.brand?.isNotEmpty == true ? car.brand! : '');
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
            child: Stack(
              fit: StackFit.expand,
              children: [
                // 车图铺满整卡（无图时为渐变占位）
                Hero(
                  tag: 'car-image-${car.id}',
                  child: CarImage(car: car),
                ),
                // 顶部信息条：层叠时露出，能辨认车型
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: kCardTopBand,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xE6000000), Color(0x00000000)],
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              car.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                shadows: [
                                  Shadow(color: Colors.black54, blurRadius: 6),
                                ],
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
                // 底部渐变：品牌/批次 + 下一个节点
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  height: 60,
                  child: IgnorePointer(
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(14, 20, 14, 10),
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x00000000), Color(0xE6000000)],
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: Text(
                              subLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                                shadows: [
                                  Shadow(color: Colors.black54, blurRadius: 4),
                                ],
                              ),
                            ),
                          ),
                          if (next != null) _NextEventChip(event: next),
                        ],
                      ),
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
    final dateLabel = date == null ? '日期未定' : '${date.month}月${date.day}日';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
            color: AppTheme.accent.withValues(alpha: 0.4), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            dateLabel,
            style: const TextStyle(
              color: AppTheme.accent,
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 5),
          Text(
            LaunchStages.typeLabel(event.type),
            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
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
