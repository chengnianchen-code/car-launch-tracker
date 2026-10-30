import 'package:flutter/material.dart';

import '../../models/stage.dart';
import '../theme.dart';

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// 月历：可左右切月（箭头/滑动），有发布会/预售/上市节点的日期带彩色小点。
/// 发布会（launch_event）主色点，presale/listed/on_sale 次色点。
class LaunchCalendar extends StatefulWidget {
  const LaunchCalendar({
    super.key,
    required this.marks,
    required this.initialMonth,
    required this.selectedDate,
    required this.today,
    required this.onSelectDate,
  });

  /// date('YYYY-MM-DD') → 标记。
  final Map<String, DayMarks> marks;

  /// 初始显示的月份（取当月）。
  final DateTime initialMonth;

  final DateTime selectedDate;
  final DateTime today;
  final ValueChanged<DateTime> onSelectDate;

  @override
  State<LaunchCalendar> createState() => _LaunchCalendarState();
}

class _LaunchCalendarState extends State<LaunchCalendar> {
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
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -260) {
          _changeMonth(1);
        } else if (v > 260) {
          _changeMonth(-1);
        }
      },
      child: Column(
        children: [
          // 月份标题 + 切月箭头
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
            child: Row(
              children: [
                IconButton(
                  onPressed: () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left,
                      color: AppTheme.textSecondary, size: 22),
                  visualDensity: VisualDensity.compact,
                ),
                Expanded(
                  child: Text(
                    '${_month.year}年${_month.month}月',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => _changeMonth(1),
                  icon: const Icon(Icons.chevron_right,
                      color: AppTheme.textSecondary, size: 22),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
          // 星期表头
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final w in ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppTheme.textTertiary, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          // 日期网格
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(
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
                                  marks:
                                      widget.marks[day.toIso8601String().substring(0, 10)],
                                  isToday: _sameDay(day, widget.today),
                                  isSelected:
                                      _sameDay(day, widget.selectedDate),
                                  onTap: () => widget.onSelectDate(day),
                                ),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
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

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.date,
    required this.marks,
    required this.isToday,
    required this.isSelected,
    required this.onTap,
  });

  final DateTime date;
  final DayMarks? marks;
  final bool isToday;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        height: 44,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isSelected ? AppTheme.accent : Colors.transparent,
                border: isToday && !isSelected
                    ? Border.all(color: AppTheme.accent, width: 1.2)
                    : null,
              ),
              child: Text(
                '${date.day}',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: isToday || isSelected
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: isSelected
                      ? Colors.black
                      : isToday
                          ? AppTheme.accent
                          : AppTheme.textPrimary,
                ),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              height: 4,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (marks?.launch ?? false)
                    Container(
                      width: 4,
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: const BoxDecoration(
                          color: AppTheme.accent, shape: BoxShape.circle),
                    ),
                  if (marks?.other ?? false)
                    Container(
                      width: 4,
                      height: 4,
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      decoration: const BoxDecoration(
                          color: AppTheme.blue, shape: BoxShape.circle),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
