import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';
import 'car_image.dart';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 首页日历卡片（苹果日历卡片式）：
/// 一张大圆角卡片，含 月份标题+切月按钮、星期行、无边框日期网格、
/// 底部"当天节点"车辆列表（缩略图 + 车名 + 节点类型）。
///
/// 视觉：今天 = Apple 红 #FF3B30 实心圆 + 白字；有事件的日期下方一个小圆点；
/// 选中日期 = 深灰圆底。
class LaunchCalendarCard extends StatefulWidget {
  const LaunchCalendarCard({
    super.key,
    required this.eventDates,
    required this.initialMonth,
    required this.selectedDate,
    required this.today,
    required this.dayCars,
    required this.onSelectDate,
    required this.onTapCar,
    this.loading = false,
  });

  /// date('YYYY-MM-DD') 集合（有节点的日期）。
  final Set<String> eventDates;

  /// 初始显示的月份（取当月）。
  final DateTime initialMonth;

  final DateTime selectedDate;
  final DateTime today;

  /// 选中日期当天有节点的车（按车名排序，首页传入）。
  final List<Car> dayCars;

  final ValueChanged<DateTime> onSelectDate;
  final ValueChanged<Car> onTapCar;

  /// 数据加载中：当天列表区显示"加载中…"而不是"当天没有新车节点"。
  final bool loading;

  @override
  State<LaunchCalendarCard> createState() => _LaunchCalendarCardState();
}

class _LaunchCalendarCardState extends State<LaunchCalendarCard> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
  }

  void _changeMonth(int delta) {
    setState(() {
      _month = DateTime(_month.year, _month.month + delta);
    });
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
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: _buildGrid(),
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
                          date: day,
                          hasEvent: widget.eventDates
                              .contains(formatDate(day)),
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
                    color: AppTheme.textTertiary, fontSize: 12),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (widget.loading)
          const Text(
            '加载中…',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
          )
        else if (dayCars.isEmpty)
          const Text(
            '当天没有新车节点',
            style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
          )
        else
          for (final car in dayCars.take(maxShow))
            DayCarTile(car: car, onTap: () => widget.onTapCar(car)),
        if (dayCars.length > maxShow)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '还有 ${dayCars.length - maxShow} 辆…',
              style:
                  const TextStyle(color: AppTheme.textTertiary, fontSize: 11.5),
            ),
          ),
      ],
    );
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
              style:
                  const TextStyle(color: AppTheme.textTertiary, fontSize: 11),
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.hasEvent,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime date;
  final bool hasEvent;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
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
      onTap: onTap,
      customBorder: const CircleBorder(),
      child: SizedBox(
        height: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: circleColor,
              ),
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight:
                      isToday || isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ),
            const SizedBox(height: 2),
            SizedBox(
              height: 5,
              child: hasEvent
                  ? Container(
                      key: const Key('cal-event-dot'),
                      width: 4.5,
                      height: 4.5,
                      decoration: const BoxDecoration(
                        color: AppTheme.textTertiary,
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
  const DayCarTile({super.key, required this.car, this.onTap});

  final Car car;
  final VoidCallback? onTap;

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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: CarImage(car: car, width: 40, height: 40),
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
                  color: AppTheme.textSecondary, fontSize: 12),
            ),
            const SizedBox(width: 2),
            const Icon(Icons.chevron_right,
                size: 16, color: AppTheme.textTertiary),
          ],
        ),
      ),
    );
  }
}
