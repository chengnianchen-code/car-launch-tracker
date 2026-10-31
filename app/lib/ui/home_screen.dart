import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
import 'soft_page_route.dart';
import 'theme.dart';
import 'widgets/calendar.dart';
import 'widgets/category_card.dart';
import 'widgets/skeleton.dart';

/// 首页：苹果日历卡片（月视图 + 当天节点列表） + 三大分类入口。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  CarLoadResult? _result;
  DateTime? _selectedDate;
  bool _calendarGathering = false;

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

  /// 下拉刷新（iOS 风格 CupertinoSliverRefreshControl）回调：
  /// 刷新完成后轻震动反馈。
  Future<void> _refreshWithHaptic() async {
    await _refresh();
    if (!mounted) return;
    HapticFeedback.lightImpact();
  }

  void _openDetail(Car car, [Rect? focalRect]) {
    Navigator.of(context)
        .push(
          FocalPageRoute<void>(
            context: context,
            focalRect: focalRect,
            builder: (_) => DetailScreen(
              car: car,
              miitBatches: _result?.miitBatches ?? const [],
            ),
          ),
        )
        .then((_) => _refresh()); // 详情页编辑后回来自动刷新
  }

  void _openCategory(CarCategory category) {
    Navigator.of(context)
        .push(
          FocalPageRoute<void>(
            context: context,
            builder: (_) => CategoryScreen(category: category),
          ),
        )
        .then((_) => _refresh());
  }

  Future<void> _openCalendarCar(Car car, Rect? focalRect) async {
    setState(() {
      _calendarGathering = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 180));
    if (!mounted) return;
    setState(() => _calendarGathering = false);
    _openDetail(car, focalRect);
  }

  void _openEdit() async {
    final saved = await Navigator.of(context).push<bool>(
      FocalPageRoute<bool>(
        context: context,
        builder: (_) => const EditScreen(),
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  void _openSettings() {
    Navigator.of(context)
        .push(
          FocalPageRoute<void>(
            context: context,
            builder: (_) => const SettingsScreen(),
          ),
        )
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
    final pendingDates = <String>{};
    for (final car in cars) {
      if (categoryOf(car, today)?.id == 'pending') {
        final d = pendingDateFor(car, today);
        if (d != null) pendingDates.add(formatDate(d)!);
      }
    }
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
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          // iOS 风格下拉刷新（替代 RefreshIndicator），完成时轻震动
          CupertinoSliverRefreshControl(onRefresh: _refreshWithHaptic),
          SliverPadding(
            padding: const EdgeInsets.only(top: 4, bottom: 24),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                _buildStatusLine(result),
                const SizedBox(height: 10),
                if (loaded)
                  LaunchCalendarCard(
                    eventDates: eventDates,
                    pendingDates: pendingDates,
                    initialMonth: today,
                    selectedDate: selected,
                    today: today,
                    dayCars: dayCars,
                    onSelectDate: (d) => setState(() => _selectedDate = d),
                    onTapCar: _openDetail,
                    onTapCarAt: _openCalendarCar,
                    gathering: _calendarGathering,
                  )
                else
                  // 加载中：骨架日历卡（不显示 0/空白）
                  const SkeletonCalendarCard(),
                const SizedBox(height: 16),
                if (loaded)
                  _buildCategoryEntries(cars)
                else
                  // 加载中：骨架分类入口行
                  const SkeletonCategoryRows(),
              ]),
            ),
          ),
        ],
      ),
    );
  }

  /// 三大分类入口：三张等高的一行卡片（图标+名称+数量+重叠缩略图+箭头），
  /// 纵向排列。
  Widget _buildCategoryEntries(List<Car> cars) {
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
            _categoryRow(cat, byCategory[cat.id] ?? const []),
            if (cat.id != carCategories.last.id) const SizedBox(height: 12),
          ],
        ],
      ),
    );
  }

  Widget _categoryRow(CarCategory category, List<Car> cars) {
    final sorted = sortForCategory(cars, category);
    return CategoryCard(
      category: category,
      count: sorted.length,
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
