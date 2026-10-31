import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';
import '../motion/motion_spec.dart';
import 'car_image.dart';
import 'pressable_scale.dart';
import '../motion/focal_rect.dart';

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
  final List<GlobalKey> _thumbKeys = [];
  final Set<int> _hiddenThumbs = {};
  OverlayEntry? _gatherEntry;
  late final AnimationController _gatherController = AnimationController(
    vsync: this,
    duration: MotionSpec.gather,
  );
  late DateTime _month;

  /// 本次切月方向（-1 上月 / +1 下月），决定滑动进入方向。
  int _slideDir = 1;

  @override
  void dispose() {
    _gatherEntry?.remove();
    _gatherController.dispose();
    super.dispose();
  }

  Rect? _rectForKey(GlobalKey key) {
    final context = key.currentContext;
    return context == null ? null : focalRectOf(context);
  }

  Future<void> _tapDayCar(Car car, int index) async {
    final callback = widget.onTapCarAt;
    if (callback == null) {
      widget.onTapCar(car);
      return;
    }
    final target = _rectForKey(_thumbKeys[index]);
    if (widget.dayCars.length <= 1 ||
        MediaQuery.disableAnimationsOf(context) ||
        target == null) {
      await callback(car, target);
      return;
    }
    final sources = <Rect>[];
    for (var i = 0; i < widget.dayCars.take(3).length; i++) {
      final rect = _rectForKey(_thumbKeys[i]);
      if (rect != null) sources.add(rect);
    }
    if (sources.length <= 1) {
      await callback(car, target);
      return;
    }
    setState(
      () => _hiddenThumbs.addAll(List.generate(sources.length, (i) => i)),
    );
    _gatherController.value = 0;
    _gatherEntry = OverlayEntry(
      builder: (_) => _GatherOverlay(
        cars: widget.dayCars.take(sources.length).toList(),
        sources: sources,
        target: target,
        selectedIndex: index,
        animation: _gatherController,
      ),
    );
    Overlay.of(context).insert(_gatherEntry!);
    // Start navigation from the gather controller's completion notification.
    // This keeps the collapsed overlay and hidden source thumbnails in place
    // while the route enters and while its reverse transition runs.
    final navigated = Completer<void>();
    void onGatherStatus(AnimationStatus status) {
      if (status != AnimationStatus.completed) return;
      _gatherController.removeStatusListener(onGatherStatus);
      callback(car, target).then(navigated.complete, onError: navigated.completeError);
    }

    _gatherController.addStatusListener(onGatherStatus);
    _gatherController.forward();
    await navigated.future;
    if (!mounted) return;
    await _gatherController.reverse();
    _gatherEntry?.remove();
    _gatherEntry = null;
    if (mounted) setState(_hiddenThumbs.clear);
  }

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
  }

  void _changeMonth(int delta) {
    setState(() {
      _slideDir = delta.sign;
      _month = DateTime(_month.year, _month.month + delta);
    });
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
    final dayCars = widget.dayCars;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          color: AppTheme.surface,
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
                  duration: const Duration(milliseconds: 250),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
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
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Divider(height: 22, color: AppTheme.border),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
              child: _buildDayList(dayCars),
            ),
          ],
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
            style: const TextStyle(
              color: AppTheme.textPrimary,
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
                      : _DayCell(
                          key: _dayCellKeys.putIfAbsent(
                            formatDate(day)!,
                            GlobalKey.new,
                          ),
                          date: day,
                          hasEvent: widget.eventDates.contains(formatDate(day)),
                          isPending: widget.pendingDates.contains(
                            formatDate(day),
                          ),
                          isToday: _sameDay(day, widget.today),
                          isSelected: _sameDay(day, widget.selectedDate),
                          onTap: () => widget.onSelectDate(day),
                        ),
                ),
            ],
          ),
      ],
    );
  }

  Widget _buildDayList(List<Car> dayCars) {
    const maxShow = 3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${formatDateCn(widget.selectedDate)} · 当天节点',
                style: const TextStyle(
                  color: AppTheme.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (dayCars.isNotEmpty)
              Text(
                '${dayCars.length}辆',
                style: const TextStyle(
                  color: AppTheme.textTertiary,
                  fontSize: 12,
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (dayCars.isEmpty)
          const Text(
            '当天没有新车节点',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
          )
        else
          for (var index = 0; index < dayCars.take(maxShow).length; index++)
            DayCarTile(
              key: ValueKey('day-car-${dayCars[index].id}'),
              car: dayCars[index],
              thumbKey: _thumbKeys.length > index
                  ? _thumbKeys[index]
                  : _newThumbKey(index),
              hideThumb: _hiddenThumbs.contains(index),
              onTap: widget.onTapCarAt == null
                  ? () => widget.onTapCar(dayCars[index])
                  : null,
              onTapAt: widget.onTapCarAt == null
                  ? null
                  : (_) => _tapDayCar(dayCars[index], index),
            ),
        if (dayCars.length > maxShow)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '还有 ${dayCars.length - maxShow} 辆…',
              style: const TextStyle(
                color: AppTheme.textTertiary,
                fontSize: 11.5,
              ),
            ),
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
        child: Icon(icon, color: AppTheme.textSecondary, size: 20),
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
              style: const TextStyle(
                color: AppTheme.textTertiary,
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
    duration: const Duration(milliseconds: 320),
  );

  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 1.15,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 50,
    ),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.15,
        end: 1.0,
      ).chain(CurveTween(curve: Curves.easeIn)),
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
      circleColor = AppTheme.accent;
      textColor = Colors.white;
    } else if (isSelected) {
      circleColor = AppTheme.surfaceHi;
      textColor = AppTheme.textPrimary;
    } else {
      circleColor = null;
      textColor = AppTheme.textPrimary;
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
                            ? const Color(0xFFFF9F0A)
                            : AppTheme.textTertiary,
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
    this.hideThumb = false,
    this.onTap,
    this.onTapAt,
  });

  final Car car;
  final GlobalKey thumbKey;
  final bool hideThumb;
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
        onTap: onTapAt == null ? onTap : () => onTapAt!(focalRectOf(context)),
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              ClipRRect(
                key: thumbKey,
                borderRadius: BorderRadius.circular(10),
                child: Opacity(
                  key: ValueKey('calendar-thumb-opacity-${car.id}'),
                  opacity: hideThumb ? 0 : 1,
                  child: RepaintBoundary(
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
                  style: const TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                labels,
                style: const TextStyle(
                  color: AppTheme.textSecondary,
                  fontSize: 12,
                ),
              ),
              const SizedBox(width: 2),
              const Icon(
                Icons.chevron_right,
                size: 16,
                color: AppTheme.textTertiary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GatherOverlay extends StatelessWidget {
  const _GatherOverlay({
    required this.cars,
    required this.sources,
    required this.target,
    required this.selectedIndex,
    required this.animation,
  });
  final List<Car> cars;
  final List<Rect> sources;
  final Rect target;
  final int selectedIndex;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) => Positioned.fill(
    child: IgnorePointer(
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) {
          final t = CurvedAnimation(
            parent: animation,
            curve: MotionSpec.gatherCurve,
          ).value;
          final order = [
            for (var i = 0; i < cars.length; i++)
              if (i != selectedIndex) i,
            selectedIndex,
          ];
          return Stack(
            children: [
              for (final i in order)
                Positioned.fromRect(
                  rect: Rect.lerp(
                    sources[i],
                    target.translate(
                      i == selectedIndex ? 0 : (i - selectedIndex) * 3.0 * t,
                      i == selectedIndex ? 0 : (i - selectedIndex) * 2.0 * t,
                    ),
                    t,
                  )!,
                  child: Opacity(
                    opacity: i == selectedIndex ? 1 : 1 - t,
                    child: Transform.scale(
                      scale: 1 - 0.12 * t,
                      child: RepaintBoundary(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: CarImage(car: cars[i], width: 40, height: 40),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}
