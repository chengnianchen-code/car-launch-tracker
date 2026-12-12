import 'package:flutter/material.dart';

import '../models/car.dart';
import '../models/brand_rank.dart';
import '../models/categories.dart';
import 'app_scope.dart';
import 'detail_screen.dart';
import 'motion/container_route.dart';
import 'theme.dart';
import 'widgets/entrance.dart';
import 'widgets/miit_car_card.dart';
import 'widgets/skeleton.dart';

/// 某一批工信部公告的车辆列表：标题"第X批 · N 款"，
/// 卡片 = 白底图位 + 名称（品牌+产品名称）+ 型号 + 生产企业 + 能源标识 +
/// 有值的公告参数行；点进该车的工信部详情页。
///
/// 动画：加载中显示骨架卡片；首屏卡片自下而上依次淡入（见 EntranceItem）。
class MiitBatchScreen extends StatefulWidget {
  const MiitBatchScreen({
    super.key,
    required this.batch,
    this.miitBatches = const [],
  });

  final MiitBatch batch;

  /// 全部批次（供详情页"查看公告原文"按批次找 source_url）。
  final List<MiitBatch> miitBatches;

  @override
  State<MiitBatchScreen> createState() => _MiitBatchScreenState();
}

class _MiitBatchScreenState extends State<MiitBatchScreen> {
  List<Car> _cars = const [];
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

  Future<void> _load() async {
    final repository = AppScope.of(context).repository;
    setState(() => _loading = true);
    final result = await repository.load(refreshFromRemote: false);
    if (!mounted) return;
    final inBatch = result.cars
        .where((c) => miitBatchNumber(c) == widget.batch.batch)
        .toList();
    BrandRank? brandRank;
    try {
      brandRank = await BrandRank.load();
    } catch (_) {
      // 资产不可用时沿用原来的名称顺序。
    }
    inBatch.sort((a, b) {
      if (brandRank != null) return brandRank.compareCars(a, b);
      final c = a.name.compareTo(b.name);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
    setState(() {
      _loading = false;
      _cars = inBatch;
    });
  }

  void _openDetail(Car car) {
    Navigator.of(context).push(
      ContainerRoute<void>(
        context: context,
        builder: (_) => DetailScreen(car: car, miitBatches: widget.miitBatches),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('第${widget.batch.batch}批 · ${_cars.length} 款'),
      ),
      body: _loading
          ? const SkeletonCarList()
          : _cars.isEmpty
          ? Center(
              child: Text(
                '该批次暂无车辆',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 13,
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(top: 8, bottom: 24),
              itemCount: _cars.length,
              itemBuilder: (context, i) {
                final car = _cars[i];
                // 首屏卡片自下而上依次淡入（前 8 张）
                return EntranceItem(
                  index: i,
                  child: MiitCarCard(car: car, onTap: () => _openDetail(car)),
                );
              },
            ),
    );
  }
}
