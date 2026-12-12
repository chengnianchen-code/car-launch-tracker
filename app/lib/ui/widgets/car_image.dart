import 'package:flutter/material.dart';

import 'dart:typed_data';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../../repository/car_repository.dart';
import '../app_scope.dart';
import '../theme.dart';

/// 车图：有图加载图（local_image 优先于 image_url），
/// 失败或无图时显示优雅占位（品牌名首字 + 渐变）。
///
/// 普通车图用深色底 + contain 完整展示车身；工信部申报照片（images/miit/）
/// 一律 cover 铺满图位、略偏上对齐，不留黑边白边。圆角由调用方负责。
class CarImage extends StatelessWidget {
  const CarImage({
    super.key,
    required this.car,
    this.url,
    this.fit = BoxFit.contain,
    this.width,
    this.height,
    this.alignment = Alignment.center,
    this.forceMiitCover = true,
  });

  /// 工信部申报照片的对齐：略偏上，保住车顶，裁掉多余的地面。
  static const miitAlignment = Alignment(0, -0.15);

  final Car car;
  final Alignment alignment;

  /// 详情头图保留整车时关闭工信部申报图的卡片式铺满裁切。
  final bool forceMiitCover;

  /// 指定图片地址（如工信部 miit.photo_url）；null 时用 car 自身的图。
  final String? url;

  final BoxFit fit;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final original = url ?? car.localImage ?? car.imageUrl;
    var u = url ?? car.imageUrlFor(dataBaseUrl: scope.repository.imageBaseUrl);
    if (u != null && u.startsWith('images/')) {
      final base = scope.repository.imageBaseUrl;
      if (base != null) u = CarRepository.resolveRelativeUrl(base, u);
    }
    if (u == null || u.isEmpty) {
      return CarImagePlaceholder(
        car: car,
        width: this.width,
        height: this.height,
      );
    }
    final resolvedUrl = u;
    final miitPath = original?.startsWith('images/miit/') == true
        ? original
        : null;
    final assetPath = miitPath == null
        ? null
        : 'assets/miit/${miitPath.split('/').last}';
    final isMiit = miitPath != null || resolvedUrl.contains('/images/miit/');
    final fit = isMiit && forceMiitCover ? BoxFit.cover : this.fit;
    final alignment = isMiit ? miitAlignment : this.alignment;
    final width = this.width ?? (isMiit ? double.infinity : null);
    final height = this.height ?? (isMiit ? double.infinity : null);
    final pixelRatio = MediaQuery.devicePixelRatioOf(context);
    final cacheWidth = width != null && width.isFinite
        ? (width * pixelRatio).round().clamp(1, 4096).toInt()
        : 1200;
    final cacheHeight = height != null && height.isFinite
        ? (height * pixelRatio).round().clamp(1, 4096).toInt()
        : null;
    Widget networkImage() => Image(
      image: ResizeImage(
        scope.imageProviderFactory(resolvedUrl),
        width: cacheWidth,
        height: cacheHeight,
      ),
      fit: fit,
      alignment: alignment,
      width: width,
      height: height,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) =>
          CarImagePlaceholder(car: car, width: width, height: height),
    );
    if (assetPath != null) {
      return Container(
        width: width,
        height: height,
        color: context.colors.imageBg,
        child: Image.asset(
          assetPath,
          fit: fit,
          alignment: alignment,
          width: width,
          height: height,
          cacheWidth: cacheWidth,
          cacheHeight: cacheHeight,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => networkImage(),
        ),
      );
    }
    final relative = original?.startsWith('images/') ?? false;
    if (relative && scope.repository.imageBaseUrl != null) {
      final repo = scope.repository;
      Widget memory(Uint8List bytes) => Image.memory(
        bytes,
        fit: fit,
        alignment: alignment,
        width: width,
        height: height,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        gaplessPlayback: true,
      );
      final cached = repo.cachedImageBytes(resolvedUrl);
      if (cached != null) {
        return Container(
          width: width,
          height: height,
          color: context.colors.imageBg,
          child: memory(cached),
        );
      }
      return Container(
        width: width,
        height: height,
        color: context.colors.imageBg,
        child: FutureBuilder<Uint8List?>(
          future: repo.loadImageBytes(resolvedUrl),
          builder: (context, snap) => snap.data != null
              ? memory(snap.data!)
              : snap.connectionState == ConnectionState.done
              ? CarImagePlaceholder(car: car, width: width, height: height)
              : networkImage(),
        ),
      );
    }
    return Container(
      width: width,
      height: height,
      color: context.colors.imageBg,
      child: networkImage(),
    );
  }
}

/// 无图占位：渐变底 + 品牌名首字 + 型号。
/// 工信部批次信息由卡片/详情页自行展示（见 [miitBatch]）。
class CarImagePlaceholder extends StatelessWidget {
  const CarImagePlaceholder({
    super.key,
    required this.car,
    this.width,
    this.height,
    this.alignment = Alignment.center,
  });

  /// 工信部申报照片的对齐：略偏上，保住车顶，裁掉多余的地面。
  static const miitAlignment = Alignment(0, -0.15);

  final Car car;
  final Alignment alignment;
  final double? width;
  final double? height;

  /// 从工信部节点备注/原文里提取批次（如 "工信部第411批"）。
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
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: context.colors.placeholderGradient(seed),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final h = constraints.maxHeight;
          final tiny = h.isFinite && h < 50; // 日历/拼贴小缩略图：只放图标
          final small = h.isFinite && h < 90;
          return Center(
            child: tiny
                ? Icon(
                    Icons.directions_car_outlined,
                    size: 20,
                    color: context.colors.placeholderMuted,
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.directions_car_outlined,
                        size: small ? 24 : 34,
                        color: context.colors.placeholderMuted,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '暂无图片',
                        style: TextStyle(
                          color: context.colors.placeholderFg,
                          fontSize: small ? 10 : 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (!small) ...[
                        const SizedBox(height: 2),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            car.model,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: context.colors.placeholderMuted,
                              fontSize: 11,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          );
        },
      ),
    );
  }
}
