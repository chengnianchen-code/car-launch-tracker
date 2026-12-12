import 'package:flutter/material.dart';

import '../theme.dart';

/// 加载中灰色骨架屏组件（静态灰块，不循环动画——
/// 避免 widget 测试 pumpAndSettle 因无限动画挂起）。
///
/// 各页面加载期不显示 0/空白，而是形状与真实内容一致的骨架：
/// - 首页：[SkeletonCalendarCard] + [SkeletonCategoryRows]；
/// - 分类/批次车辆列表：[SkeletonCarList]；
/// - 工信部批次列表：[SkeletonBatchRows]。

/// 基础骨架块：圆角灰块（颜色用 surfaceHi，与卡片区分层次）。
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({super.key, this.width, this.height, this.radius = 12});

  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: context.colors.surfaceHi,
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

/// 首页加载骨架：日历卡片形状（标题条 + 日期网格 + 当天列表行）。
class SkeletonCalendarCard extends StatelessWidget {
  const SkeletonCalendarCard({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
        decoration: BoxDecoration(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(28),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SkeletonBox(width: 120, height: 20, radius: 10),
            const SizedBox(height: 16),
            const SkeletonBox(height: 200, radius: 16),
            const SizedBox(height: 18),
            for (var i = 0; i < 3; i++) ...[
              const SkeletonBox(height: 44, radius: 12),
              if (i != 2) const SizedBox(height: 8),
            ],
          ],
        ),
      ),
    );
  }
}

/// 首页加载骨架：三张分类入口卡形状（与 CategoryCard 同高 76、同圆角 22）。
class SkeletonCategoryRows extends StatelessWidget {
  const SkeletonCategoryRows({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++) ...[
            const SkeletonBox(height: 76, radius: 22),
            if (i != 2) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }
}

/// 列表页加载骨架：N 张展开车型卡片形状（16:9 图位 + 两行文字条）。
class SkeletonCarList extends StatelessWidget {
  const SkeletonCarList({super.key, this.count = 4});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 4, bottom: 24),
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: context.colors.surface,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const AspectRatio(
                    aspectRatio: 16 / 9,
                    child: SkeletonBox(radius: 0),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SkeletonBox(width: 170, height: 18, radius: 9),
                        const SizedBox(height: 10),
                        SkeletonBox(width: 300, height: 13, radius: 6.5),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// 工信部批次列表加载骨架：10 行批次行形状。
class SkeletonBatchRows extends StatelessWidget {
  const SkeletonBatchRows({super.key, this.count = 10});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      children: [
        for (var i = 0; i < count; i++)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: SkeletonBox(height: 64, radius: 20),
          ),
      ],
    );
  }
}
