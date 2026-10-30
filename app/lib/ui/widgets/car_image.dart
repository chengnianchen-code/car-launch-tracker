import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../app_scope.dart';
import '../theme.dart';

/// 车图：有图加载图（local_image 优先于 image_url），
/// 失败或无图时显示优雅占位（品牌名首字 + 渐变）。
class CarImage extends StatelessWidget {
  const CarImage({
    super.key,
    required this.car,
    this.fit = BoxFit.cover,
    this.width,
    this.height,
  });

  final Car car;
  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final url = car.imageUrlFor(dataBaseUrl: scope.repository.imageBaseUrl);
    if (url == null || url.isEmpty) {
      return CarImagePlaceholder(car: car, width: width, height: height);
    }
    return Image(
      image: scope.imageProviderFactory(url),
      fit: fit,
      width: width,
      height: height,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          CarImagePlaceholder(car: car, width: width, height: height),
      loadingBuilder: (context, child, progress) {
        // 加载中显示静态底色（不用转圈动画，避免滚动时满屏 spinner）
        if (progress == null) return child;
        return Container(width: width, height: height, color: AppTheme.surface);
      },
    );
  }
}

/// 无图占位：渐变底 + 品牌名首字 + 型号（工信部条目带批次角标）。
class CarImagePlaceholder extends StatelessWidget {
  const CarImagePlaceholder({super.key, required this.car, this.width, this.height});

  final Car car;
  final double? width;
  final double? height;

  /// 从工信部节点备注/原文里提取批次（如 "第411批"）。
  static String? miitBatch(Car car) {
    for (final e in car.timeline) {
      if (e.type != LaunchStages.miit) continue;
      final m = RegExp(r'第(\d+)批')
          .firstMatch('${e.note ?? ''} ${e.dateText ?? ''}');
      if (m != null) return '工信部第${m.group(1)}批';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final seed = car.brand ?? car.model;
    final batch = miitBatch(car);
    final first = (seed.isNotEmpty ? seed : car.name).characters.first;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: AppTheme.placeholderGradient(seed),
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  first,
                  style: const TextStyle(
                    color: Colors.white54,
                    fontSize: 34,
                    fontWeight: FontWeight.w700,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  car.model,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
              ],
            ),
          ),
          if (batch != null)
            Positioned(
              left: 10,
              bottom: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  batch,
                  style: const TextStyle(
                      color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
