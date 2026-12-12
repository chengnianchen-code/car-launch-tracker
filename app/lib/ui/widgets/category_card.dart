import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/categories.dart';
import '../theme.dart';
import 'car_image.dart';
import 'pressable_scale.dart';

/// 首页分类入口卡片：一行 = 图标 + 分类名 + 数量 + 右侧 2–3 张重叠小圆角
/// 车图缩略图（无图分类用占位缩略图）+ 箭头。
/// 数量为 null 时（加载中）显示"…"，不显示"0 辆"。
/// 交互：PressableScale 按压缩放。
class CategoryCard extends StatelessWidget {
  const CategoryCard({
    super.key,
    required this.category,
    required this.count,
    required this.thumbCars,
    this.onTap,
  });

  final CarCategory category;

  /// 车辆数量；null = 加载中。
  final int? count;

  /// 重叠缩略图用车（排序靠前的有图车；无图分类传无图车用占位图）。
  final List<Car> thumbCars;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final iconColor = switch (category.id) {
      'pending' => context.colors.orange,
      'listed' => context.colors.green,
      _ => context.colors.gray,
    };
    return PressableScale(
      child: Material(
        color: context.colors.surface,
        borderRadius: BorderRadius.circular(22),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(22),
          child: SizedBox(
            height: 76,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: iconColor.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(category.icon, size: 16, color: iconColor),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.colors.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    count == null ? '…' : '$count 辆',
                    style: TextStyle(
                      color: count == null
                          ? context.colors.textTertiary
                          : context.colors.textSecondary,
                      fontSize: 13,
                      fontWeight: count == null
                          ? FontWeight.w400
                          : FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _ThumbStack(cars: thumbCars.take(3).toList()),
                  const SizedBox(width: 6),
                  Icon(
                    Icons.chevron_right,
                    size: 18,
                    color: context.colors.textTertiary,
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

/// 2–3 张重叠的小圆角车图缩略图（44x44，右侧叠放）。
class _ThumbStack extends StatelessWidget {
  const _ThumbStack({required this.cars});

  final List<Car> cars;

  static const _thumbSize = 44.0;
  static const _overlap = 30.0;

  @override
  Widget build(BuildContext context) {
    if (cars.isEmpty) {
      return const SizedBox(width: _thumbSize, height: _thumbSize);
    }
    return SizedBox(
      width: _thumbSize + (cars.length - 1) * _overlap,
      height: _thumbSize,
      child: Stack(
        children: [
          for (var i = 0; i < cars.length; i++)
            Positioned(
              left: i * _overlap,
              top: 0,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: context.colors.surface, width: 2),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: CarImage(
                    car: cars[i],
                    width: _thumbSize - 4,
                    height: _thumbSize - 4,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
