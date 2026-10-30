import 'package:flutter/material.dart';

import '../models/car.dart';
import '../models/categories.dart';
import 'app_scope.dart';
import 'detail_screen.dart';
import 'theme.dart';
import 'widgets/car_list_card.dart';

/// 分类列表页：标题为分类名+数量；车型卡片完全展开、纵向列表；
/// 顶部有简单搜索框；排序按分类规则（见 lib/models/categories.dart）。
class CategoryScreen extends StatefulWidget {
  const CategoryScreen({super.key, required this.category});

  final CarCategory category;

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  final _searchCtrl = TextEditingController();
  List<Car> _all = const [];
  bool _loaded = false;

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
    final result = await repository.load(refreshFromRemote: false);
    if (!mounted) return;
    final inCategory = result.cars
        .where((c) => categoryOf(c)?.id == widget.category.id)
        .toList();
    setState(() {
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
        .push(MaterialPageRoute<void>(
          builder: (_) => DetailScreen(car: car),
        ))
        .then((_) => _load());
  }

  @override
  Widget build(BuildContext context) {
    final keyword = _searchCtrl.text.trim();
    final cars = keyword.isEmpty
        ? _all
        : _all
            .where((c) =>
                c.name.contains(keyword) ||
                (c.brand ?? '').contains(keyword))
            .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.category.name} · ${cars.length}辆'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: '搜索 ${widget.category.name} 里的车',
                prefixIcon: const Icon(Icons.search,
                    size: 19, color: AppTheme.textTertiary),
                isDense: true,
                suffixIcon: keyword.isEmpty
                    ? null
                    : IconButton(
                        tooltip: '清空',
                        icon: const Icon(Icons.close,
                            size: 17, color: AppTheme.textTertiary),
                        onPressed: () =>
                            setState(() => _searchCtrl.clear()),
                      ),
              ),
            ),
          ),
          Expanded(
            child: cars.isEmpty
                ? Center(
                    child: Text(
                      keyword.isEmpty ? '该分类暂无车辆' : '没有匹配的车辆',
                      style: const TextStyle(
                          color: AppTheme.textTertiary, fontSize: 13),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 4, bottom: 24),
                    itemCount: cars.length,
                    itemBuilder: (context, i) {
                      final car = cars[i];
                      return CarListCard(
                        car: car,
                        onTap: () => _openDetail(car),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
