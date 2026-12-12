import 'package:flutter/material.dart';

import '../models/car.dart';
import '../models/categories.dart';
import 'app_scope.dart';
import 'detail_screen.dart';
import 'miit_batch_screen.dart';
import 'motion/container_route.dart';
import 'theme.dart';
import 'widgets/car_list_card.dart';
import 'widgets/entrance.dart';
import 'widgets/pressable_scale.dart';
import 'widgets/skeleton.dart';

/// 分类列表页：标题为分类名+数量；车型卡片完全展开、纵向列表；
/// 顶部有简单搜索框；排序按分类规则（见 lib/models/categories.dart）。
///
/// "工信部"分类特殊：先展示批次列表页（最近 5 批，大圆角行），
/// 点进某批才是该批车辆列表（见 MiitBatchScreen，CupertinoPageRoute
/// 平滑过渡）。
///
/// 动画：加载中显示骨架卡片；首屏卡片自下而上依次淡入（见 EntranceItem）。
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.category});

  final CarCategory category;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  final _searchCtrl = TextEditingController();
  List<Car> _all = const [];
  List<MiitBatch> _batches = const [];
  bool _loaded = false;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) {
      _loaded = true;
      _load();
    }
  }

  @override
  void didUpdateWidget(CategoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 同一 State 换分类（如测试里连续渲染不同分类）时重新载入
    if (oldWidget.category.id != widget.category.id) {
      _load();
    }
  }

  Future<void> _load() async {
    final repository = AppScope.of(context).repository;
    setState(() => _loading = true);
    final result = await repository.load(refreshFromRemote: false);
    if (!mounted) return;
    final inCategory = result.cars
        .where((c) => categoryOf(c)?.id == widget.category.id)
        .toList();
    setState(() {
      _loading = false;
      _batches = result.miitBatches;
      _all = sortForCategory(inCategory, widget.category);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openDetail(Car car) {
    Navigator.of(context)
        .push(
          ContainerRoute<void>(
            context: context,
            builder: (_) => DetailScreen(car: car, miitBatches: _batches),
          ),
        )
        .then((_) => _load());
  }

  /// 批次列表 → 该批车辆列表：iOS 平滑过渡（右滑返回手势）。
  void _openBatch(MiitBatch batch) {
    Navigator.of(context)
        .push(
          ContainerRoute<void>(
            context: context,
            builder: (_) =>
                MiitBatchScreen(batch: batch, miitBatches: _batches),
          ),
        )
        .then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    if (widget.category.id == 'miit') return _buildMiitBatches();
    final keyword = _searchCtrl.text.trim();
    final cars = keyword.isEmpty
        ? _all
        : _all
              .where(
                (c) =>
                    c.name.contains(keyword) ||
                    (c.brand ?? '').contains(keyword),
              )
              .toList();
    return Scaffold(
      appBar: AppBar(title: Text('${widget.category.name} · ${cars.length}辆')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索 ${widget.category.name} 里的车',
                prefixIcon: Icon(
                  Icons.search,
                  size: 19,
                  color: context.colors.textTertiary,
                ),
                isDense: true,
                suffixIcon: keyword.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        icon: Icon(
                          Icons.close,
                          size: 17,
                          color: context.colors.textTertiary,
                        ),
                        onPressed: () => setState(() => _searchCtrl.clear()),
                      ),
              ),
            ),
          ),
          Expanded(
            child: _loading
                // 加载中：骨架卡片，不显示 0/空白
                ? const SkeletonCarList()
                : cars.isEmpty
                ? Center(
                    child: Text(
                      keyword.isEmpty ? '该分类暂无车辆' : '没有匹配的车辆',
                      style: TextStyle(
                        color: context.colors.textTertiary,
                        fontSize: 13,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 4, bottom: 24),
                    itemCount: cars.length,
                    itemBuilder: (context, i) {
                      final car = cars[i];
                      // 首屏卡片自下而上依次淡入（前 8 张）
                      return EntranceItem(
                        index: i,
                        child: CarListCard(
                          car: car,
                          onTap: () => _openDetail(car),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  /// 工信部分类：批次列表页（最近 5 批，降序）。
  Widget _buildMiitBatches() {
    final batches = _batches.take(5).toList();
    return Scaffold(
      appBar: AppBar(title: Text('工信部 · ${batches.length}批')),
      body: _loading
          ? const SkeletonBatchRows()
          : batches.isEmpty
          ? Center(
              child: Text(
                '暂无工信部公告批次',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 13,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.fromLTRB(0, 8, 0, 24),
              itemCount: batches.length,
              itemBuilder: (context, i) {
                final b = batches[i];
                return EntranceItem(
                  index: i,
                  child: _MiitBatchRow(batch: b, onTap: () => _openBatch(b)),
                );
              },
            ),
    );
  }
}

/// 批次列表行：大圆角行"第411批 · 2026-10-16 · 32 款"；
/// truncated 的批次小字"仅显示前 40 款乘用车"。
class _MiitBatchRow extends StatelessWidget {
  const _MiitBatchRow({required this.batch, this.onTap});

  final MiitBatch batch;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final published = batch.publishedAt;
    final dateText = published != null
        ? formatDate(published)!
        : (batch.fetchedAt ?? '').substring(0, 10);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: PressableScale(
        child: Material(
          color: context.colors.surface,
          borderRadius: BorderRadius.circular(20),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(20),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: context.colors.gray.withValues(alpha: .2),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.assignment_outlined,
                      size: 17,
                      color: context.colors.gray,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '第${batch.batch}批 · $dateText · ${batch.count} 款',
                          style: TextStyle(
                            color: context.colors.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (batch.truncated) ...[
                          const SizedBox(height: 3),
                          Text(
                            '仅显示前 40 款乘用车',
                            style: TextStyle(
                              color: context.colors.textTertiary,
                              fontSize: 11.5,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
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
