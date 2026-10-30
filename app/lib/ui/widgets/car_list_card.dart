import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';
import 'car_image.dart';
import 'tags.dart';

/// 分类列表页的展开车型卡片（不层叠、完全展开）：
/// 16:9 车图（圆角裁切）→ 车名 + 能源徽标 + 阶段 →
/// 下一个节点一行小字 → 基本参数精简行。
class CarListCard extends StatelessWidget {
  const CarListCard({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final next = car.nextEvent;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
      child: Material(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Hero(
                  tag: 'car-image-${car.id}',
                  child: CarImage(car: car),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            car.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 16.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        EnergyBadge(
                            energyType: car.energyType,
                            subType: car.energySubType),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        StageBadge(stage: car.stage, small: true),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _nextEventLine(next),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      paramsSummary(car),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textSecondary,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static String _nextEventLine(TimelineEvent? next) {
    if (next == null) return '暂无下一个节点';
    final date = next.date;
    final dateLabel =
        date == null ? '日期未定' : '${date.month}月${date.day}日';
    return '下一个节点 · $dateLabel ${LaunchStages.typeLabel(next.type)}';
  }
}

/// 基本参数精简行：尺寸（4780×1895×1460 · 轴距2850）+
/// 能源相关（电池 77kWh · 电机 200kW / 排量 1.5L · 功率 115kW）。
/// 拿不到的显示"—"。规则：
/// - 燃油（非混动）：排量/功率；
/// - 新能源：电池/电机；
/// - 插混/增程/油电混合：优先 电池·电机，其次 排量·功率，各取有的；
/// - 能源未知：四者取有的。
String paramsSummary(Car car) {
  final dims = car.hasDims
      ? '${car.lengthMm}×${car.widthMm}×${car.heightMm}'
      : '—';
  final wheel = car.wheelbaseMm != null ? '轴距${car.wheelbaseMm}' : '轴距—';
  final battery =
      car.batteryKwh != null ? '电池 ${car.batteryKwh}kWh' : null;
  final motor = car.motorKw != null ? '电机 ${car.motorKw}kW' : null;
  final disp =
      car.displacementL != null ? '排量 ${car.displacementL}L' : null;
  final engine = car.engineKw != null ? '功率 ${car.engineKw}kW' : null;

  final powertrain = <String>[];
  final et = car.energyType;
  if (et == 'nev') {
    powertrain.addAll([battery, motor].whereType<String>());
    if (powertrain.isEmpty) {
      powertrain.addAll([disp, engine].whereType<String>());
    }
  } else if (et == 'ice' && !car.isHybridPowertrain) {
    powertrain.addAll([disp, engine].whereType<String>());
  } else {
    // 插混/增程/HEV/未知：四者都取有的
    powertrain.addAll([battery, motor, disp, engine].whereType<String>());
  }
  final powerText = powertrain.isEmpty ? '电池/电机/排量/功率 —'
      : powertrain.join(' · ');
  return '$dims · $wheel · $powerText';
}
