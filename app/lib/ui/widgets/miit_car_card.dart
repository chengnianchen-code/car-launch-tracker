import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../theme.dart';
import 'car_image.dart';
import 'pressable_scale.dart';
import 'tags.dart';
import '../motion/focal_rect.dart';

/// 工信部批次内车辆卡片：白底图位（photo_url 为 null 用占位图）→
/// 名称（品牌 + 产品名称）→ 型号 + 生产企业 + 能源标识 →
/// 有值的公告参数行（没有的行不显示）。
/// 交互：PressableScale 按压缩放；车图 Hero 共享元素进详情页。
class MiitCarCard extends StatelessWidget {
  const MiitCarCard({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

  /// 公告参数行（标签, 值）：只含有值的行。
  static List<(String, String)> paramLines(Car car) {
    final lines = <(String, String)>[];
    void add(String label, Object? v, [String? suffix]) {
      final s = v?.toString();
      if (s == null || s.isEmpty) return;
      lines.add((label, suffix == null ? s : '$s $suffix'));
    }

    if (car.hasDims) {
      add('外形尺寸', '${car.lengthMm}×${car.widthMm}×${car.heightMm}', 'mm');
    }
    add('轴距', car.wheelbaseMm, 'mm');
    add(
      '整备质量',
      _catalogValue(car, 'curb_weight_kg') ?? car.miit?.curbWeightKg,
      'kg',
    );
    add('电池', _catalogValue(car, 'battery_kwh'), 'kWh');
    add('纯电续航', _catalogValue(car, 'ev_range_km'), 'km');
    add('排量', _catalogValue(car, 'displacement_l'), 'L');
    if (car.energyDetail != null) add('燃料类型', car.energyDetail);
    add('发动机型号', car.miit?.engineModel);
    add('电机型号', car.miit?.motorModel);
    return lines;
  }

  /// 卡片名称：品牌 + 产品名称（如"红旗 插电式混合动力多用途乘用车"）。
  static String displayName(Car car) => car.miit?.displayName(car) ?? car.name;

  static Object? _catalogValue(Car car, String key) =>
      car.params[key]?.value is List
      ? _formatRange(car.params[key]!.value as List)
      : car.params[key]?.value is num
      ? _numberText(car.params[key]!.value as num)
      : car.params[key]?.value;

  static String? _formatRange(List values) {
    final numbers =
        values.map((v) => num.tryParse(v.toString())).whereType<num>().toList()
          ..sort();
    if (numbers.isEmpty) return null;
    return numbers.length == 1
        ? _numberText(numbers.first)
        : '${_numberText(numbers.first)}–${_numberText(numbers.last)}';
  }

  static String _numberText(num value) => value == value.roundToDouble()
      ? value.toInt().toString()
      : value.toString();

  @override
  Widget build(BuildContext context) {
    final miit = car.miit;
    final lines = paramLines(car);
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
                  // 白底图位：photo_url 为 null 用占位图（BoxFit.contain + 浅色底）
                  AspectRatio(
                    aspectRatio: 16 / 9,
                    child: RepaintBoundary(
                      child: CarImage(car: car, url: miit?.photoUrl),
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
                                displayName(car),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: context.colors.textPrimary,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            EnergyBadge(
                              energyType: car.energyType,
                              subType: car.energySubType,
                            ),
                          ],
                        ),
                        if (miit?.commonName?.trim().isNotEmpty == true &&
                            miit?.productName != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            miit!.productName!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.colors.textTertiary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text(
                          [
                            if (miit?.modelCode != null)
                              '型号 ${miit!.modelCode}',
                            if (miit?.company != null) miit!.company!,
                          ].join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                        for (final (label, value) in lines) ...[
                          const SizedBox(height: 6),
                          Text(
                            '$label $value',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 12.5,
                            ),
                          ),
                        ],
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
}
