import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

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
import 'motion/container_route.dart';
import 'theme.dart';
import 'widgets/calendar.dart';
import 'widgets/car_list_card.dart';
import 'widgets/category_card.dart';
import 'widgets/skeleton.dart';

/// 首页：苹果日历卡片（月视图 + 当天节点列表） + 三大分类入口。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  CarLoadResult? _result;
  DateTime? _selectedDate;

  DateTime get _today => AppClock.now();
  bool _initialized = false;
  DateTime? _lastAutoFetch;
  int? _closedMiitBatch;
  final TextEditingController _searchController = TextEditingController();
  bool _searchOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedDate = _today;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    setState(() => _searchOpen = !_searchOpen);
    if (!_searchOpen) _searchController.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        CarRepository.shouldAutoRefreshAfterResume(
          _lastAutoFetch,
          DateTime.now(),
        )) {
      _autoRefresh();
    }
  }

  Future<void> _autoRefresh() async {
    final wifi = await AppScope.of(context).wifiStatusCheck();
    if (wifi == false) return;
    await _refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // AppScope 等 InheritedWidget 只能在 didChangeDependencies 之后访问
    if (!_initialized) {
      _initialized = true;
      AppScope.of(context).settings.closedMiitBatch().then((v) {
        if (mounted) setState(() => _closedMiitBatch = v);
      });
      _autoRefresh();
    }
  }

  Future<void> _refresh() async {
    final repository = AppScope.of(context).repository;
    final result = await repository.load();
    if (!mounted) return;
    if (result.source == DataSource.remote) _lastAutoFetch = DateTime.now();
    setState(() => _result = result);
  }

  /// 下拉刷新（iOS 风格 CupertinoSliverRefreshControl）回调：
  /// 刷新完成后轻震动反馈。
  Future<void> _refreshWithHaptic() async {
    await _refresh();
    if (!mounted) return;
    HapticFeedback.lightImpact();
  }

  Future<void> _openDetail(Car car, [Rect? focalRect]) async {
    await Navigator.of(context).push(
      ContainerRoute<void>(
        context: context,
        startRect: focalRect,
        builder: (_) => DetailScreen(
          car: car,
          miitBatches: _result?.miitBatches ?? const [],
        ),
      ),
    );
    if (mounted) await _refresh(); // 详情页编辑后回来自动刷新
  }

  void _openCategory(CarCategory category) {
    Navigator.of(context)
        .push(
          ContainerRoute<void>(
            context: context,
            builder: (_) => CategoryScreen(category: category),
          ),
        )
        .then((_) => _refresh());
  }

  Future<void> _openCalendarCar(Car car, Rect? focalRect) async {
    await _openDetail(car, focalRect);
  }

  void _openEdit() async {
    final saved = await Navigator.of(context).push<bool>(
      ContainerRoute<bool>(
        context: context,
        builder: (_) => const EditScreen(),
      ),
    );
    if (saved == true && mounted) _refresh();
  }

  void _openSettings() {
    Navigator.of(context)
        .push(
          ContainerRoute<void>(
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
    final selectedDay = DateTime(selected.year, selected.month, selected.day);
    final todayDay = DateTime(today.year, today.month, today.day);
    final dayCars = selectedDay.isBefore(todayDay)
        ? const <Car>[]
        : carsOnDate(cars, selected);

    return Scaffold(
      appBar: AppBar(
        title: const Text('新车宣发'),
        actions: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 400),
            curve: Curves.easeInOutCubic,
            width: _searchOpen ? MediaQuery.sizeOf(context).width - 176 : 94,
            height: 42,
            margin: const EdgeInsets.symmetric(vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.surface,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppTheme.border),
            ),
            child: _searchOpen
                ? Row(
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(left: 13),
                        child: Icon(
                          Icons.search,
                          size: 19,
                          color: AppTheme.textTertiary,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          key: const Key('home-search-field'),
                          controller: _searchController,
                          autofocus: true,
                          onChanged: (_) => setState(() {}),
                          textInputAction: TextInputAction.search,
                          decoration: InputDecoration(
                            hintText: '车型、品牌或工信部型号',
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(horizontal: 9),
                            suffixIcon: _searchController.text.isEmpty
                                ? null
                                : IconButton(
                                    key: const Key('home-search-clear'),
                                    tooltip: '清空搜索',
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() {});
                                    },
                                    icon: const Icon(Icons.close, size: 17),
                                  ),
                          ),
                          style: const TextStyle(
                            color: AppTheme.textPrimary,
                            fontSize: 14,
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed: _toggleSearch,
                        style: TextButton.styleFrom(
                          minimumSize: const Size(54, 40),
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                        ),
                        child: const Text('取消'),
                      ),
                    ],
                  )
                : InkWell(
                    key: const Key('home-search-button'),
                    borderRadius: BorderRadius.circular(24),
                    onTap: _toggleSearch,
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.search, size: 19),
                        SizedBox(width: 6),
                        Text('搜索', style: TextStyle(fontSize: 14)),
                      ],
                    ),
                  ),
          ),
          if (!_searchOpen) ...[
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
              delegate: SliverChildListDelegate(
                _searchOpen
                    ? _buildSearchResults(cars)
                    : [
                        _buildStatusLine(result),
                        _buildMiitBanner(result),
                        const SizedBox(height: 10),
                        if (loaded)
                          LaunchCalendarCard(
                            eventDates: eventDates,
                            pendingDates: pendingDates,
                            initialMonth: today,
                            selectedDate: selected,
                            today: today,
                            dayCars: dayCars,
                            onSelectDate: (d) =>
                                setState(() => _selectedDate = d),
                            onTapCar: _openDetail,
                            onTapCarAt: _openCalendarCar,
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
                      ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildSearchResults(List<Car> cars) {
    final q = _searchController.text.trim().toLowerCase();
    final matches = q.isEmpty
        ? <Car>[]
        : cars
              .where(
                (car) => [
                  car.name,
                  car.model,
                  car.brand ?? '',
                  car.miit?.modelCode ?? '',
                ].any((value) => value.toLowerCase().contains(q)),
              )
              .toList();
    final grouped = <CarCategory, List<Car>>{};
    for (final car in matches) {
      final category = categoryOf(car, _today);
      if (category != null) grouped.putIfAbsent(category, () => []).add(car);
    }
    if (q.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Text('输入车型名、品牌或工信部型号', textAlign: TextAlign.center),
        ),
      ];
    }
    if (grouped.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.all(24),
          child: Text('没有找到匹配车型', textAlign: TextAlign.center),
        ),
      ];
    }
    return [
      for (final category in carCategories)
        if (grouped[category]?.isNotEmpty == true) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Text(
              '${category.name} · ${grouped[category]!.length}',
              style: const TextStyle(
                color: AppTheme.textSecondary,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final car in sortForCategory(grouped[category]!, category))
            CarListCard(
              key: ValueKey('search-${car.id}'),
              car: car,
              onTap: () => _openDetail(car),
            ),
        ],
    ];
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
      DataSource.remote => 'Mac 实时',
      DataSource.cache => '本地缓存',
      DataSource.snapshot => '内置快照',
    };
    final generated = result.generatedAt;
    final timeText = CarRepository.formatGeneratedAt(generated);
    final error = result.error;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 0),
      child: Text(
        [
          if (timeText != null) '数据更新于 $timeText',
          sourceText,
          '共 $n 辆',
          if (result.source != DataSource.remote && error != null)
            _truncate(error, 44),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppTheme.textTertiary, fontSize: 11.5),
      ),
    );
  }

  Widget _buildMiitBanner(CarLoadResult? result) {
    final pending = result?.miitPending;
    final batch = pending?['batch'];
    final missing = pending?['missing'];
    final helper = pending?['helper_path'];
    if (!CarRepository.shouldShowMiitBanner({'miit_pending': pending}) ||
        batch is! num ||
        missing is! num ||
        _closedMiitBatch == batch.toInt()) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: const Color(0xFF292929),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: helper is String
                    ? () {
                        final base = AppScope.of(context)
                            .repository
                            .imageBaseUrl;
                        if (base != null) {
                          launchUrl(
                            Uri.parse(
                              CarRepository.resolveRelativeUrl(base, helper),
                            ),
                            mode: LaunchMode.externalApplication,
                          );
                        }
                      }
                    : null,
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    miitBannerText(pending!),
                    style: const TextStyle(
                      color: AppTheme.textSecondary,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: '关闭提示',
              onPressed: () async {
                await AppScope.of(context).settings
                    .setClosedMiitBatch(batch.toInt());
                if (mounted) setState(() => _closedMiitBatch = batch.toInt());
              },
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
      ),
    );
  }

  /// 工信部提示条文案：讲清楚有几张照片、为什么缺、补不补都行。
  static String miitBannerText(Map<String, dynamic> pending) {
    final batch = (pending['batch'] as num).toInt();
    final missing = (pending['missing'] as num).toInt();
    final have = pending['photos_have'];
    final total = pending['photos_total'];
    final photos = have is num && total is num
        ? '工信部照片目前 ${have.toInt()}/${total.toInt()} 款有图（公告文件不带照片）。'
        : '';
    return '$photos第$batch批还有 $missing 款缺照片/参数：工信部查询网站要人工拖滑块，'
        'App 不会自动跳过。想补就点这里按步骤操作（可选，网站可能拦截，缺的先显示占位图）';
  }

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
