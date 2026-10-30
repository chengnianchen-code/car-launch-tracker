import 'car.dart';

/// 宣发流程节点类型枚举（scraper/SCHEMA.md），与 data/cars.json 的字符串一致。
/// 顺序即宣发流程顺序，用于"最靠后节点"比较。
class LaunchStages {
  LaunchStages._();

  static const miit = 'miit'; // 工信部申报/公告
  static const officialImages = 'official_images'; // 官图/曝光/谍照
  static const teaser = 'teaser'; // 预热
  static const launchEvent = 'launch_event'; // 发布/发布会/首发/亮相
  static const presale = 'presale'; // 预售/预订/盲订
  static const listed = 'listed'; // 上市
  static const onSale = 'on_sale'; // 开售/交付

  /// 宣发流程顺序（枚举序 = 流程先后）。
  static const order = [
    miit,
    officialImages,
    teaser,
    launchEvent,
    presale,
    listed,
    onSale,
  ];

  static int indexOf(String type) {
    final i = order.indexOf(type);
    return i >= 0 ? i : order.length;
  }

  /// 节点类型中文名。
  static String typeLabel(String type) => switch (type) {
        miit => '工信部申报/公告',
        officialImages => '官图/曝光',
        teaser => '预热',
        launchEvent => '发布会',
        presale => '预售',
        listed => '上市',
        onSale => '开售/交付',
        _ => type,
      };

  /// 阶段徽标中文名。
  static String stageLabel(String type) => switch (type) {
        miit => '已上工信部',
        officialImages => '官图发布',
        teaser => '预热中',
        launchEvent => '发布会',
        presale => '预售中',
        listed => '已上市',
        onSale => '已开售',
        _ => type,
      };

  /// 来源 id → 中文名。
  static String sourceName(String id) => switch (id) {
        'miit' => '工信部',
        'autohome' => '汽车之家',
        'dongchedi' => '懂车帝',
        'manual' => '手动',
        _ => id,
      };
}

/// 节点是否已发生（scraper/SCHEMA.md 阶段规则 1）：
/// - date <= 今天；
/// - 或 date=null 且 date_text 不含"将于"（"X上市"是完成态，"将于11月上市"是未来意图）。
bool isHappened(TimelineEvent e, DateTime today) {
  final date = e.date;
  if (date != null) return !date.isAfter(today);
  final dt = e.dateText ?? '';
  return !dt.contains('将于');
}

/// 按阶段规则计算 stage（scraper/SCHEMA.md"阶段规则"）。
///
/// 1. 存在已发生节点 → 其中流程最靠后的类型；
/// 2. 全部未发生 → 取日期最早的未来节点（date=null 的未来节点排最后）的前一合理状态；
/// 3. 无节点 → null。
String? computeStage(List<TimelineEvent> timeline, DateTime today) {
  if (timeline.isEmpty) return null;
  final happened =
      timeline.where((e) => isHappened(e, today)).toList(growable: false);
  if (happened.isNotEmpty) {
    happened.sort((a, b) =>
        LaunchStages.indexOf(a.type).compareTo(LaunchStages.indexOf(b.type)));
    return happened.last.type;
  }
  final future = _earliestFuture(timeline, today);
  if (future == null) return null;
  return _preStage(future.type);
}

/// 未来的前一合理状态（PRE_STAGE）。
String? _preStage(String type) => switch (type) {
      LaunchStages.onSale => LaunchStages.listed,
      LaunchStages.listed => LaunchStages.teaser,
      LaunchStages.presale => LaunchStages.launchEvent,
      LaunchStages.launchEvent => LaunchStages.teaser,
      LaunchStages.teaser => LaunchStages.officialImages,
      LaunchStages.officialImages => LaunchStages.miit,
      _ => null,
    };

/// 日期最早的未来节点（date=null 的未来节点排最后）；没有则 null。
TimelineEvent? _earliestFuture(List<TimelineEvent> timeline, DateTime today) {
  final futures = timeline
      .where((e) => !isHappened(e, today))
      .toList(growable: false);
  if (futures.isEmpty) return null;
  final dated =
      futures.where((e) => e.date != null).toList(growable: false);
  if (dated.isEmpty) return futures.first;
  dated.sort((a, b) => a.date!.compareTo(b.date!));
  return dated.first;
}

/// 最近的未来节点（App 端从时间线重算，规则同 scraper 的 next_event）。
TimelineEvent? computeNextEvent(List<TimelineEvent> timeline, DateTime today) =>
    _earliestFuture(timeline, today);

/// 最近一次节点日期（无日期节点忽略）；没有则 null。
DateTime? latestEventDate(Car car) {
  DateTime? latest;
  for (final e in car.timeline) {
    final d = e.date;
    if (d == null) continue;
    if (latest == null || d.isAfter(latest)) latest = d;
  }
  return latest;
}

/// 首页"最近动态"排序：
/// 1. 有未来节点的车在前，按最近未来节点日期升序（date=null 的未来节点排在日期确定之后）；
/// 2. 无未来节点的车按最近节点日期倒序；
/// 3. 同名（或不可比）按车名稳定排序。
List<Car> sortByRecentActivity(List<Car> cars, DateTime today) {
  final list = [...cars];
  list.sort((a, b) {
    final na = a.nextEvent;
    final nb = b.nextEvent;
    if (na != null || nb != null) {
      if (na == null) return 1;
      if (nb == null) return -1;
      final da = na.date;
      final db = nb.date;
      if ((da == null) != (db == null)) return da != null ? -1 : 1;
      if (da != null && db != null) {
        final c = da.compareTo(db);
        if (c != 0) return c;
      }
      return _byName(a, b);
    }
    final la = latestEventDate(a);
    final lb = latestEventDate(b);
    if (la != null || lb != null) {
      if (la == null) return 1;
      if (lb == null) return -1;
      final c = lb.compareTo(la);
      if (c != 0) return c;
    }
    return _byName(a, b);
  });
  return list;
}

int _byName(Car a, Car b) {
  final c = a.name.compareTo(b.name);
  if (c != 0) return c;
  return a.id.compareTo(b.id);
}

/// 首页卡片筛选。
enum CarFilter {
  all('全部'),
  upcoming('即将发布'),
  presale('预售中'),
  listed('已上市'),
  miit('工信部');

  const CarFilter(this.label);

  final String label;

  bool matches(Car car) => switch (this) {
        all => true,
        upcoming =>
          car.stage == LaunchStages.officialImages ||
              car.stage == LaunchStages.teaser ||
              car.stage == LaunchStages.launchEvent,
        presale => car.stage == LaunchStages.presale,
        listed =>
          car.stage == LaunchStages.listed || car.stage == LaunchStages.onSale,
        miit => car.stage == LaunchStages.miit,
      };
}

/// 日历某天的标记类型。
class DayMarks {
  DayMarks({this.launch = false, this.other = false});

  /// 发布会（launch_event）主色点。
  bool launch;

  /// 预售/上市/开售 次要色点。
  bool other;

  bool get isEmpty => !launch && !other;
}

/// 汇总所有车的日历标记：date → 标记。
/// 只标 launch_event（主色）与 presale/listed/on_sale（次色）；
/// 其他类型与 date=null 的节点不进日历（不产生条目）。
Map<String, DayMarks> buildCalendarMarks(Iterable<Car> cars) {
  final marks = <String, DayMarks>{};
  for (final car in cars) {
    for (final e in car.timeline) {
      final d = e.date;
      if (d == null) continue;
      if (e.type == LaunchStages.launchEvent) {
        marks.putIfAbsent(formatDate(d)!, DayMarks.new).launch = true;
      } else if (e.type == LaunchStages.presale ||
          e.type == LaunchStages.listed ||
          e.type == LaunchStages.onSale) {
        marks.putIfAbsent(formatDate(d)!, DayMarks.new).other = true;
      }
    }
  }
  return marks;
}

/// 某天有宣发节点（任意类型，含工信部）的车，按车名排序。
List<Car> carsOnDate(Iterable<Car> cars, DateTime date) {
  final result = <Car>[];
  for (final car in cars) {
    final hit = car.timeline.any((e) {
      final d = e.date;
      return d != null &&
          d.year == date.year &&
          d.month == date.month &&
          d.day == date.day;
    });
    if (hit) result.add(car);
  }
  result.sort((a, b) => _byName(a, b));
  return result;
}
