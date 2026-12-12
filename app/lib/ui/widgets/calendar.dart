import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../app_scope.dart';
import '../motion/focal_rect.dart';
import '../theme.dart';
import 'car_image.dart';
import 'pressable_scale.dart';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 首页日历卡片（苹果日历卡片式）：
/// 一张大圆角卡片，含 月份标题+切月按钮、星期行、无边框日期网格、
/// 底部"当天节点"车辆列表（缩略图 + 车名 + 节点类型）。
///
/// 视觉：今天 = Apple 红 #FF3B30 实心圆 + 白字；有事件的日期下方一个小圆点；
/// 选中日期 = 深灰圆底。
///
/// 动画：左右滑动或点箭头切月时月份网格横向滑动过渡；
/// 选中日期变化时选中圆底轻微弹跳（1→1.15→1）。
class LaunchCalendarCard extends StatefulWidget {
  const LaunchCalendarCard({
    super.key,
    required this.eventDates,
    this.pendingDates = const {},
    required this.initialMonth,
    required this.selectedDate,
    required this.today,
    required this.dayCars,
    required this.onSelectDate,
    required this.onTapCar,
    this.onTapCarAt,
  });

  /// date('YYYY-MM-DD') 集合（有节点的日期）。
  final Set<String> eventDates;
  final Set<String> pendingDates;

  /// 初始显示的月份（取当月）。
  final DateTime initialMonth;

  final DateTime selectedDate;
  final DateTime today;

  /// 选中日期当天有节点的车（按车名排序，首页传入）。
  final List<Car> dayCars;

  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<Car> onTapCar;
  final Future<void> Function(Car car, Rect? rect)? onTapCarAt;

  @override
  State<LaunchCalendarCard> createState() => _LaunchCalendarCardState();
}

class _LaunchCalendarCardState extends State<LaunchCalendarCard>
    with SingleTickerProviderStateMixin {
  final Map<String, GlobalKey> _dayCellKeys = {};
  final Map<String, GlobalKey> _dayCarRowKeys = {};
  final Map<String, Offset> _expansionOffsets = {};
  final List<GlobalKey> _thumbKeys = [];
  Rect? _expansionOrigin;
  late DateTime _month;
  late final AnimationController _rowsController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  /// 本次切月方向（-1 上月 / +1 下月），决定滑动进入方向。
  int _slideDir = 1;
  DateTime? _expandedDate;
  DateTime? _queuedDate;
  List<Car> _visibleCars = const [];

  Future<void> _tapDayCar(Car car, int index) async {
    final callback = widget.onTapCarAt;
    if (callback == null) {
      widget.onTapCar(car);
      return;
    }
    await callback(car, null); // 起点由 PressableScale 记录的车图 MotionOrigin 决定
  }

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    _visibleCars = widget.dayCars;
  }

  @override
  void dispose() {
    _rowsController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant LaunchCalendarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dayCars != widget.dayCars) {
      if (_queuedDate == null) _visibleCars = widget.dayCars;
      WidgetsBinding.instance.addPostFrameCallback((_) => _precacheDayCars());
    }
  }

  Future<void> _selectDay(DateTime day, Rect? sourceRect) async {
    final key = formatDate(day)!;
    final hasCars =
        widget.eventDates.contains(key) && widget.dayCars.isNotEmpty;
    final isSameExpanded =
        _expandedDate != null && _sameDay(_expandedDate!, day);
    if (!hasCars || isSameExpanded) {
      widget.onSelectDate(day);
      if (_expandedDate == null) return;
      _queuedDate = null;
      await _rowsController.reverse(from: 1);
      if (!mounted || _queuedDate != null) return;
      setState(() {
        _expandedDate = null;
        _visibleCars = const [];
        _expansionOrigin = null;
        _expansionOffsets.clear();
      });
      return;
    }

    widget.onSelectDate(day);
    if (_expandedDate != null) {
      _queuedDate = day;
      await _rowsController.reverse(from: 1);
      if (!mounted || _queuedDate != day) return;
      setState(() {
        _expandedDate = day;
        _visibleCars = widget.dayCars;
        _expansionOrigin = sourceRect;
        _expansionOffsets.clear();
        _queuedDate = null;
      });
    } else {
      setState(() {
        _expandedDate = day;
        _visibleCars = widget.dayCars;
        _expansionOrigin = sourceRect;
        _expansionOffsets.clear();
      });
    }
    _rowsController.forward(from: 0);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measureExpansionTargets();
    });
  }

  void _precacheDayCars() {
    if (!mounted || _expandedDate == null) return;
    final scope = AppScope.of(context);
    for (final car in _visibleCars) {
      final localMiit = car.localImage ?? car.imageUrl;
      final ImageProvider provider;
      if (localMiit != null && localMiit.startsWith('images/miit/')) {
        provider = AssetImage('assets/miit/${localMiit.split('/').last}');
      } else {
        final url = car.imageUrlFor(dataBaseUrl: scope.repository.imageBaseUrl);
        if (url == null || url.isEmpty) continue;
        provider = scope.imageProviderFactory(url);
      }
      final pixelSize = (40 * MediaQuery.devicePixelRatioOf(context))
          .round()
          .clamp(1, 512)
          .toInt();
      precacheImage(
        ResizeImage(provider, width: pixelSize, height: pixelSize),
        context,
        onError: (_, _) {},
      ).ignore();
    }
  }

  void _changeMonth(int delta) {
    setState(() {
      _slideDir = delta.sign;
      _month = DateTime(_month.year, _month.month + delta);
      _expandedDate = null;
      _expansionOrigin = null;
      _expansionOffsets.clear();
    });
  }

  GlobalKey _rowKeyFor(Car car) =>
      _dayCarRowKeys.putIfAbsent(car.id, GlobalKey.new);

  void _measureExpansionTargets() {
    final origin = _expansionOrigin;
    if (!mounted || origin == null) return;
    final offsets = <String, Offset>{};
    for (final car in widget.dayCars) {
      final targetContext = _rowKeyFor(car).currentContext;
      if (targetContext == null) continue;
      final target = focalRectOf(targetContext);
      if (target != null) offsets[car.id] = origin.center - target.center;
    }
    if (offsets.isNotEmpty && mounted) {
      setState(
        () => _expansionOffsets
          ..clear()
          ..addAll(offsets),
      );
    }
  }

  void _onSwipe(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    // 左滑 → 下月，右滑 → 上月（速度不足时不切，避免误触）
    if (v < -250) {
      _changeMonth(1);
    } else if (v > 250) {
      _changeMonth(-1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final dayCars = _visibleCars;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _expandedDate == null
          ? null
          : () => setState(() => _expandedDate = null),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Container(
          decoration: BoxDecoration(
            color: context.colors.surface,
            borderRadius: BorderRadius.circular(28),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                child: _buildHeader(),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 10),
                child: _WeekdayRow(),
              ),
              // 月份网格：左右滑动（横向手势）或点箭头切月，横向滑动过渡
              GestureDetector(
                onHorizontalDragEnd: _onSwipe,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 400),
                    switchInCurve: Curves.easeInOutCubic,
                    switchOutCurve: Curves.easeInOutCubic,
                    transitionBuilder: (child, animation) {
                      final offset = Tween<Offset>(
                        begin: Offset(_slideDir * 0.25, 0),
                        end: Offset.zero,
                      ).animate(animation);
                      return FadeTransition(
                        opacity: animation,
                        child: SlideTransition(position: offset, child: child),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey('${_month.year}-${_month.month}'),
                      child: _buildGrid(),
                    ),
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeInOutCubic,
                alignment: Alignment.topCenter,
                child: _expandedDate == null || dayCars.isEmpty
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        children: [
                          Padding(
                            padding: EdgeInsets.symmetric(horizontal: 16),
                            child: Divider(
                              height: 22,
                              color: context.colors.border,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                            child: _buildDayList(dayCars),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Expanded(
          child: Text(
            '${_month.year}年${_month.month}月',
            style: TextStyle(
              color: context.colors.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        _MonthArrow(icon: Icons.chevron_left, onTap: () => _changeMonth(-1)),
        _MonthArrow(icon: Icons.chevron_right, onTap: () => _changeMonth(1)),
      ],
    );
  }

  Widget _buildGrid() {
    return Column(
      children: [
        for (final week in _weeks())
          Row(
            children: [
              for (final day in week)
                Expanded(
                  child: day == null
                      ? const SizedBox(height: 44)
                      : KeyedSubtree(
                          key: ValueKey('calendar-day-${formatDate(day)}'),
                          child: RepaintBoundary(
                            child: _DayCell(
                              key: _dayCellKeys.putIfAbsent(
                                formatDate(day)!,
                                GlobalKey.new,
                              ),
                              date: day,
                              hasEvent: widget.eventDates.contains(
                                formatDate(day),
                              ),
                              isPending: widget.pendingDates.contains(
                                formatDate(day),
                              ),
                              isToday: _sameDay(day, widget.today),
                              isSelected: _sameDay(day, widget.selectedDate),
                              onTap: () {
                                final key = formatDate(day)!;
                                final sourceContext =
                                    _dayCellKeys[key]!.currentContext;
                                final sourceRect = sourceContext == null
                                    ? null
                                    : focalRectOf(sourceContext);
                                _selectDay(day, sourceRect);
                              },
                            ),
                          ),
                        ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildDayList(List<Car> dayCars) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatDateCn(_expandedDate ?? widget.selectedDate)} · 当天节点',
                style: TextStyle(
                  color: context.colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (dayCars.isNotEmpty)
              Text(
                '${dayCars.length}辆',
                style: TextStyle(
                  color: context.colors.textTertiary,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (dayCars.isEmpty)
          Text(
            '当天没有待发布车型',
            style: TextStyle(color: context.colors.textTertiary, fontSize: 13),
          )
        else
          for (var index = 0; index < dayCars.length; index++)
            AnimatedBuilder(
              key: ValueKey('calendar-expanded-${dayCars[index].id}'),
              animation: _rowsController,
              child: RepaintBoundary(
                child: DayCarTile(
                  key: _rowKeyFor(dayCars[index]),
                  car: dayCars[index],
                  thumbKey: _thumbKeys.length > index
                      ? _thumbKeys[index]
                      : _newThumbKey(index),
                  onTap: widget.onTapCarAt == null
                      ? () => widget.onTapCar(dayCars[index])
                      : null,
                  onTapAt: widget.onTapCarAt == null
                      ? null
                      : (_) => _tapDayCar(dayCars[index], index),
                ),
              ),
              builder: (context, child) {
                final start = (index * .045).clamp(0.0, .72);
                final row = CurvedAnimation(
                  parent: _rowsController,
                  curve: Interval(start, 1, curve: Curves.easeInOutCubic),
                );
                return ClipRect(
                  child: Align(
                    alignment: Alignment.topCenter,
                    heightFactor: row.value,
                    child: FadeTransition(opacity: row, child: child),
                  ),
                );
              },
            ),
      ],
    );
  }

  GlobalKey _newThumbKey(int index) {
    while (_thumbKeys.length <= index) {
      _thumbKeys.add(GlobalKey());
    }
    return _thumbKeys[index];
  }

  /// 生成当月 6 行 × 7 列的日期矩阵（null 为空位）。
  List<List<DateTime?>> _weeks() {
    final first = DateTime(_month.year, _month.month, 1);
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    final leading = first.weekday - 1; // 周一开头
    final cells = <DateTime?>[];
    for (var i = 0; i < leading; i++) {
      cells.add(null);
    }
    for (var d = 1; d <= daysInMonth; d++) {
      cells.add(DateTime(_month.year, _month.month, d));
    }
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final weeks = <List<DateTime?>>[];
    for (var i = 0; i < cells.length; i += 7) {
      weeks.add(cells.sublist(i, i + 7));
    }
    return weeks;
  }
}

class _MonthArrow extends StatelessWidget {
  const _MonthArrow({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 36,
      height: 32,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Icon(icon, color: context.colors.textSecondary, size: 20),
      ),
    );
  }
}

class _WeekdayRow extends StatelessWidget {
  const _WeekdayRow();

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final w in ['一', '二', '三', '四', '五', '六', '日'])
          Expanded(
            child: Text(
              w,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: context.colors.textTertiary,
                fontSize: 11,
              ),
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatefulWidget {
  const _DayCell({
    super.key,
    required this.date,
    required this.hasEvent,
    required this.isPending,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime date;
  final bool hasEvent;
  final bool isPending;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_DayCell> createState() => _DayCellState();
}

class _DayCellState extends State<_DayCell>
    with SingleTickerProviderStateMixin {
  /// 选中弹跳：选中状态由 false → true 时播 1→1.15→1。
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.15,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 50,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.15,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeInOutCubic)),
      weight: 50,
    ),
  ]).animate(_bounce);

  @override
  void didUpdateWidget(_DayCell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isSelected && widget.isSelected) {
      _bounce.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isToday = widget.isToday;
    final isSelected = widget.isSelected;
    // 今天：红色实心圆 + 白字；选中：深灰圆底；其余透明。
    final Color? circleColor;
    final Color textColor;
    if (isToday) {
      circleColor = context.colors.accent;
      textColor = Colors.white;
    } else if (isSelected) {
      circleColor = context.colors.surfaceHi;
      textColor = context.colors.textPrimary;
    } else {
      circleColor = null;
      textColor = context.colors.textPrimary;
    }
    return InkWell(
      onTap: widget.onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        height: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            ScaleTransition(
              scale: _scale,
              child: Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: circleColor,
                ),
                child: Text(
                  '${widget.date.day}',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: isToday || isSelected
                        ? FontWeight.w700
                        : FontWeight.w500,
                    color: textColor,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 5,
              child: widget.hasEvent
                  ? Container(
                      key: const Key('cal-event-dot'),
                      width: 4.5,
                      height: 4.5,
                      decoration: BoxDecoration(
                        color: widget.isPending
                            ? context.colors.orange
                            : context.colors.textTertiary,
                        shape: BoxShape.circle,
                      ),
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// 日历卡片底部的"当天节点"车辆行：缩略图 + 车名 + 节点类型。
class DayCarTile extends StatelessWidget {
  const DayCarTile({
    super.key,
    required this.car,
    required this.thumbKey,
    this.onTap,
    this.onTapAt,
  });

  final Car car;
  final GlobalKey thumbKey;
  final VoidCallback? onTap;
  final ValueChanged<Rect?>? onTapAt;

  @override
  Widget build(BuildContext context) {
    // 该车在选中日期的节点类型（去重、按流程顺序展示）。
    final types = <String>{};
    for (final e in car.timeline) {
      types.add(e.type);
    }
    final labels = [
      for (final t in LaunchStages.order)
        if (types.contains(t)) LaunchStages.typeLabel(t),
    ].join(' · ');
    return PressableScale(
      child: InkWell(
        onTap: onTapAt == null ? onTap : () => onTapAt!(null),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              ClipRRect(
                key: thumbKey,
                borderRadius: BorderRadius.circular(10),
                child: MotionOrigin(
                  borderRadius: 10,
                  child: RepaintBoundary(
                    key: ValueKey('calendar-thumb-opacity-${car.id}'),
                    child: CarImage(car: car, width: 40, height: 40),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  car.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                labels,
                style: TextStyle(
                  color: context.colors.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.chevron_right,
                size: 16,
                color: context.colors.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
