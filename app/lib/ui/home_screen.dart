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
  bool _loading = false;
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
    setState(() => _loading = true);
    final result = await repository.load();
    if (!mounted) return;
    setState(() {
      _result = result;
      _loading = false;
    });
  }

  void _openDetail(Car car) {
    Navigator.of(context)
        .push(MaterialPageRoute<void>(
          builder: (_) => DetailScreen(
            car: car,
            miitBatches: _result?.miitBatches ?? const [],
          ),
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
    final loaded = result != null;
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
              loading: !loaded && _loading,
              onSelectDate: (d) => setState(() => _selectedDate = d),
              onTapCar: _openDetail,
            ),
            const SizedBox(height: 16),
            _buildCategoryEntries(cars, loaded),
          ],
        ),
      ),
    );
  }

  /// 三大分类入口：三张等高的一行卡片（图标+名称+数量+重叠缩略图+箭头），
  /// 纵向排列。加载中数量显示"…"，不显示"0 辆"。
  Widget _buildCategoryEntries(List<Car> cars, bool loaded) {
    final byCategory = <String, List<Car>>{};
    for (final car in cars) {
      final cat = categoryOf(car);
      if (cat != null) {
        byCategory.putIfAbsent(cat.id, () => []).add(car);
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          for (final cat in carCategories) ...[
            _categoryRow(cat, byCategory[cat.id] ?? const [], loaded),
            if (cat.id != carCategories.last.id) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _categoryRow(CarCategory category, List<Car> cars, bool loaded) {
    final sorted = sortForCategory(cars, category);
    return CategoryCard(
      category: category,
      count: loaded ? sorted.length : null,
      thumbCars: _thumbCars(sorted),
      onTap: () => _openCategory(category),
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
