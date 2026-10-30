import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/categories.dart';
import '../theme.dart';
import 'car_image.dart';

/// 首页分类入口卡片：分类名 + 车辆数量 + 2–3 张小缩略图拼贴。
/// 大圆角、留白充足，点击进入分类列表页。
class CategoryCard extends StatelessWidget {
  const CategoryCard({
    super.key,
    required this.category,
    required this.count,
    required this.thumbCars,
    this.onTap,
  });

  final CarCategory category;
  final int count;

  /// 拼贴用的小缩略图车（取分类内排序靠前的有图车）。
  final List<Car> thumbCars;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      color: category.color.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(category.icon,
                        size: 16, color: category.color),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      category.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '$count 辆',
                    style: const TextStyle(
                        color: AppTheme.textSecondary, fontSize: 13),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.chevron_right,
                      size: 18, color: AppTheme.textTertiary),
                ],
              ),
              if (thumbCars.isNotEmpty) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    for (final car in thumbCars.take(3))
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: CarImage(car: car, height: 52),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
