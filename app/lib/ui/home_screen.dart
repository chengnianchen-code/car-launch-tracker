import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/stage.dart';
import '../repository/car_repository.dart';
import 'app_scope.dart';
import 'detail_screen.dart';
import 'edit_screen.dart';
import 'settings_screen.dart';
import 'theme.dart';
import 'widgets/calendar.dart';
import 'widgets/car_card.dart';

/// 首页：发布日历（可切月、点日期看当天车） + 最近动态卡片（钱包式层叠）+ 筛选。
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  CarLoadResult? _result;
  bool _loading = false;
  CarFilter _filter = CarFilter.all;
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
          builder: (_) => DetailScreen(car: car),
        ))
        .then((_) => _refresh()); // 详情页编辑后回来自动刷新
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
    final selected = _selectedDate;
    final marks = buildCalendarMarks(cars);
    final sorted = sortByRecentActivity(
        cars.where(_filter.matches).toList(), today);
    final dayCars = selected == null ? const <Car>[] : carsOnDate(cars, selected);

    return Scaffold(
      appBar: AppBar(
        title: const Text('新车宣发'),
        actions: [
          IconButton(
            tooltip: '设置',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined, size: 22),
          ),
          IconButton(
            tooltip: '新增车辆',
            onPressed: _openEdit,
            icon: const Icon(Icons.add_circle_outline, size: 24),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        color: AppTheme.accent,
        backgroundColor: AppTheme.surfaceHi,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics()),
          slivers: [
            SliverToBoxAdapter(
              child: LaunchCalendar(
                marks: marks,
                initialMonth: today,
                selectedDate: selected ?? today,
                today: today,
                onSelectDate: (d) =>
                    setState(() => _selectedDate = d),
              ),
            ),
            if (selected != null)
              SliverToBoxAdapter(child: _buildDaySection(selected, dayCars)),
            SliverToBoxAdapter(child: _buildFilterBar()),
            SliverToBoxAdapter(child: _buildStatusLine(result)),
            if (result == null && _loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (sorted.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Text(
                    '没有符合筛选的车辆',
                    style: TextStyle(color: AppTheme.textSecondary),
                  ),
                ),
              )
            else ...[
              // 第一张完整展示，其余只露出顶部图片一条（钱包式层叠）
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: CarCard(
                    car: sorted.first,
                    onTap: () => _openDetail(sorted.first),
                  ),
                ),
              ),
              SliverFixedExtentList(
                itemExtent: kCardTopBand,
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final car = sorted[index + 1];
                    // 每项只占顶部信息条的高度；卡片以完整高度布局、
                    // 顶部对齐后裁掉下半部分（钱包式层叠，露出的条
                    // 上有车名+阶段徽标，可辨认车型）。
                    return ClipRect(
                      child: OverflowBox(
                        alignment: Alignment.topCenter,
                        maxHeight: kCardHeight,
                        child: SizedBox(
                          height: kCardHeight,
                          width: double.infinity,
                          child: CarCard(
                            car: car,
                            onTap: () => _openDetail(car),
                          ),
                        ),
                      ),
                    );
                  },
                  childCount: sorted.length - 1,
                ),
              ),
              const SliverToBoxAdapter(child: SizedBox(height: 16)),
            ],
          ],
        ),
      ),
    );
  }

  /// 日历下方：当天发布的车辆列表。
  Widget _buildDaySection(DateTime selected, List<Car> dayCars) {
    const maxShow = 12;
    final shown = dayCars.take(maxShow).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 12, 6),
            child: Row(
              children: [
                Text(
                  '${formatDateCn(selected)} · 当天发布',
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (dayCars.isNotEmpty)
                  Text(
                    '（${dayCars.length}辆）',
                    style: const TextStyle(
                        color: AppTheme.textTertiary, fontSize: 12),
                  ),
                const Spacer(),
                InkWell(
                  onTap: () => setState(() => _selectedDate = null),
                  borderRadius: BorderRadius.circular(999),
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.close,
                        size: 15, color: AppTheme.textTertiary),
                  ),
                ),
              ],
            ),
          ),
          if (dayCars.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                '当天暂无发布节点',
                style: TextStyle(color: AppTheme.textTertiary, fontSize: 12),
              ),
            )
          else
            for (final car in shown)
              DayCarRow(car: car, onTap: () => _openDetail(car)),
          if (dayCars.length > maxShow)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 2),
              child: Text(
                '还有 ${dayCars.length - maxShow} 辆…',
                style:
                    const TextStyle(color: AppTheme.textTertiary, fontSize: 11.5),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        children: [
          for (final f in CarFilter.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(f.label),
                selected: _filter == f,
                showCheckmark: false,
                onSelected: (_) => setState(() => _filter = f),
              ),
            ),
        ],
      ),
    );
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
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 10),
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
