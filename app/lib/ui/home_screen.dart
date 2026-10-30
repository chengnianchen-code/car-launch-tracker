import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/categories.dart';
import '../models/stage.dart';
import '../repository/car_repository.dart';
import 'app_scope.dart';
import 'category_screen.dart';
import 'detail_screen.dart';
import 'edit_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets/calendar.dart';
import 'widgets/category_card.dart';

/// 首页：苹果日历卡片（月视图 + 当天节点列表） + 三大分类入口。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  CarLoadResult? _result;
  DateTime? _selectedDate;

  DateTime get _today => AppClock.now();
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
    _selectedDate = _today;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // AppScope 等 InheritedWidget 只能在 didChangeDependencies 之后访问
    if (!_initialized) {
      _initialized = true;
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final repository = AppScope.of(context).repository;
    final result = await repository.load();
    if (!mounted) return;
    setState(() => _result = result);
  }

  void _openDetail(Car car) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => DetailScreen(car: car),
        ))
        .then((_) => _refresh()); // 详情页编辑后回来自动刷新
  }

  void _openCategory(CarCategory category) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => CategoryScreen(category: category),
        ))
        .then((_) => _refresh());
  }

  void _openEdit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => const EditScreen()),
    );
    if (saved == true && mounted) _refresh();
  }

  void _openSettings() {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => const SettingsScreen(),
        ))
        .then((_) => _refresh());
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final cars = result?.cars ?? const <Car>[];
    final today = _today;
    final selected = _selectedDate ?? today;
    final eventDates = buildCalendarEventDates(cars);
    final dayCars = carsOnDate(cars, selected);

    return Scaffold(
      appBar: AppBar(
        title: const Text('新车宣发'),
        actions: [
          IconButton(
            tooltip: '新增车辆',
            onPressed: _openEdit,
            icon: const Icon(Icons.add_circle_outline, size: 24),
          ),
          IconButton(
            tooltip: '设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, size: 22),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppTheme.accent,
        backgroundColor: AppTheme.surfaceHi,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          padding: const EdgeInsets.only(top: 4, bottom: 24),
          children: [
            _buildStatusLine(result),
            const SizedBox(height: 10),
            LaunchCalendarCard(
              eventDates: eventDates,
              initialMonth: today,
              selectedDate: selected,
              today: today,
              dayCars: dayCars,
              onSelectDate: (d) => setState(() => _selectedDate = d),
              onTapCar: _openDetail,
            ),
            const SizedBox(height: 18),
            _buildCategoryEntries(cars),
          ],
        ),
      ),
    );
  }

  /// 三大分类入口：待发布 + 已上市 并排，工信部 通栏（2+1 布局）。
  Widget _buildCategoryEntries(List<Car> cars) {
    final byCategory = <String, List<Car>>{};
    for (final car in cars) {
      final cat = categoryOf(car);
      if (cat != null) {
        byCategory.putIfAbsent(cat.id, () => []).add(car);
      }
    }
    final pending = categoryById('pending')!;
    final listed = categoryById('listed')!;
    final miit = categoryById('miit')!;
    final pendingCars =
        sortForCategory(byCategory[pending.id] ?? const [], pending);
    final listedCars =
        sortForCategory(byCategory[listed.id] ?? const [], listed);
    final miitCars = sortForCategory(byCategory[miit.id] ?? const [], miit);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _fixedHeightCategory(
                  category: pending,
                  cars: pendingCars,
                  height: 128,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _fixedHeightCategory(
                  category: listed,
                  cars: listedCars,
                  height: 128,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          CategoryCard(
            category: miit,
            count: miitCars.length,
            thumbCars: _thumbCars(miitCars),
            onTap: () => _openCategory(miit),
          ),
        ],
      ),
    );
  }

  Widget _fixedHeightCategory({
    required CarCategory category,
    required List<Car> cars,
    required double height,
  }) {
    return SizedBox(
      height: height,
      child: CategoryCard(
        category: category,
        count: cars.length,
        thumbCars: _thumbCars(cars),
        onTap: () => _openCategory(category),
      ),
    );
  }

  /// 拼贴缩略图：分类内排序靠前的有图车（最多 3 张）；
  /// 无图分类（工信部）用无图车的占位缩略图补满，保持三张卡视觉一致。
  List<Car> _thumbCars(List<Car> sorted) {
    final result = <Car>[];
    for (final car in sorted) {
      if (car.imageUrl != null) result.add(car);
      if (result.length >= 3) break;
    }
    for (final car in sorted) {
      if (result.length >= 3) break;
      if (car.imageUrl == null) result.add(car);
    }
    return result;
  }

  Widget _buildStatusLine(CarLoadResult? result) {
    if (result == null) return const SizedBox.shrink();
    final n = result.cars.length;
    final sourceText = switch (result.source) {
      DataSource.remote => '已连接数据源',
      DataSource.cache => '数据源不可用，显示上次缓存',
      DataSource.snapshot => '数据源不可用，显示内置快照',
    };
    final generated = result.generatedAt;
    final timeText = generated != null && generated.length >= 16
        ? generated.substring(11, 16)
        : null;
    final error = result.error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
      child: Text(
        [
          '$sourceText · 共 $n 辆',
          if (timeText != null) '数据时间 $timeText',
          if (result.source != DataSource.remote && error != null)
            _truncate(error, 44),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppTheme.textTertiary, fontSize: 11.5),
      ),
    );
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
