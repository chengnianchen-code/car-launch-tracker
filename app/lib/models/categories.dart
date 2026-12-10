import 'package:flutter/material.dart';

import 'car.dart';
import '../app_clock.dart';
import 'stage.dart';

/// 首页分类定义（配置驱动：以后增删分类、调整 stage 归属只改这里）。
///
/// 当前三类：
/// - 工信部：stage == miit；以及 stage 为 null 且只有工信部来源的条目
///   （specs != null 即工信部准入条目，媒体车没有 specs）。
/// - 待发布：official_images / teaser / launch_event / presale；
///   以及 stage 为 null 的非工信部车（无节点信息，视为还没发布——
///   隐藏会让人找不到，归入"待发布"，README 有说明）。
/// - 已上市：listed / on_sale。
class CarCategory {
  const CarCategory({
    required this.id,
    required this.name,
    required this.stages,
    required this.icon,
    required this.color,
  });

  final String id;
  final String name;

  /// 该分类包含的 stage 集合（stage 为 null 的特殊规则见 [categoryOf]）。
  final Set<String> stages;
  final IconData icon;
  final Color color;
}

/// 分类配置列表（首页按此顺序展示）。
const carCategories = <CarCategory>[
  CarCategory(
    id: 'pending',
    name: '待发布',
    stages: {
      LaunchStages.officialImages,
      LaunchStages.teaser,
      LaunchStages.launchEvent,
      LaunchStages.presale,
    },
    icon: Icons.schedule,
    color: Color(0xFFFF9F0A), // iOS orange
  ),
  CarCategory(
    id: 'listed',
    name: '已上市',
    stages: {LaunchStages.listed, LaunchStages.onSale},
    icon: Icons.check_circle_outline,
    color: Color(0xFF30D158), // iOS green
  ),
  CarCategory(
    id: 'miit',
    name: '工信部',
    stages: {LaunchStages.miit},
    icon: Icons.assignment_outlined,
    color: Color(0xFF8E8E93), // iOS gray
  ),
];

CarCategory? categoryById(String id) {
  for (final c in carCategories) {
    if (c.id == id) return c;
  }
  return null;
}

/// 工信部专用条目：specs/miit 只由工信部来源写入（SCHEMA.md）。
bool _isMiitEntry(Car car) => car.specs != null || car.miit != null;

/// 车辆所属分类。stage 为 null 时：工信部条目 → 工信部，其余 → 待发布。
DateTime? pendingDateFor(Car car, [DateTime? now]) {
  final today = now ?? AppClock.now();
  if (car.pendingDate != null) {
    final d = DateTime.tryParse(car.pendingDate!);
    if (d == null ||
        !DateTime(d.year, d.month, d.day).isAfter(
          DateTime(today.year, today.month, today.day),
        )) {
      return null;
    }
    return d;
  }
  final allowed = {'official_images','teaser','launch_event','presale','listed'};
  final dates = car.timeline.where((e) => allowed.contains(e.type) && e.date != null &&
      DateTime(e.date!.year,e.date!.month,e.date!.day).isAfter(DateTime(today.year,today.month,today.day))).map((e)=>e.date!).toList()..sort();
  return dates.isEmpty ? null : dates.first;
}

CarCategory? categoryOf(Car car, [DateTime? now]) {
  if (car.verificationStatus != null && car.verificationStatus != 'verified') return null;
  final stage = car.stage;
  if (stage == 'listed' || stage == 'on_sale') return categoryById('listed');
  if (stage == 'miit' || (stage == null && _isMiitEntry(car))) return categoryById('miit');
  if (pendingDateFor(car, now) != null) return categoryById('pending');
  return null;
}

/// 工信部批次号：优先 car.miit.batch（v4），
/// 旧数据回退到从 miit 节点备注/原文提取"第411批"；没有则 null。
int? miitBatchNumber(Car car) {
  final batch = car.miit?.batch;
  if (batch != null) return batch;
  for (final e in car.timeline) {
    if (e.type != LaunchStages.miit) continue;
    final m = RegExp(r'第(\d+)批')
        .firstMatch('${e.note ?? ''} ${e.dateText ?? ''}');
    if (m != null) return int.tryParse(m.group(1) ?? '');
  }
  return null;
}

/// 分类内排序：
/// - 待发布：按下一个节点日期升序（无日期排最后），再按车名；
/// - 已上市：按上市（listed）日期降序（无 listed 节点用最近节点日期），再按车名；
/// - 工信部：按批次号降序，再按车名。
List<Car> sortForCategory(List<Car> cars, CarCategory category) {
  final list = [...cars];
  DateTime? latestDate(Car c) {
    DateTime? latest;
    for (final e in c.timeline) {
      if (e.type == LaunchStages.listed &&
          e.date != null &&
          (latest == null || e.date!.isAfter(latest))) {
        latest = e.date;
      }
    }
    return latest ?? latestEventDate(c);
  }

  int byName(Car a, Car b) {
    final c = a.name.compareTo(b.name);
    return c != 0 ? c : a.id.compareTo(b.id);
  }

  switch (category.id) {
    case 'pending':
      list.sort((a, b) {
        final da = pendingDateFor(a);
        final db = pendingDateFor(b);
        if ((da == null) != (db == null)) return da != null ? -1 : 1;
        if (da != null && db != null) {
          final c = da.compareTo(db);
          if (c != 0) return c;
        }
        return byName(a, b);
      });
    case 'listed':
      list.sort((a, b) {
        final da = latestDate(a);
        final db = latestDate(b);
        if ((da == null) != (db == null)) return da != null ? -1 : 1;
        if (da != null && db != null) {
          final c = db.compareTo(da); // 降序
          if (c != 0) return c;
        }
        return byName(a, b);
      });
    case 'miit':
      list.sort((a, b) {
        final ba = miitBatchNumber(a);
        final bb = miitBatchNumber(b);
        if ((ba == null) != (bb == null)) return ba != null ? -1 : 1;
        if (ba != null && bb != null) {
          final c = bb.compareTo(ba); // 批次降序
          if (c != 0) return c;
        }
        return byName(a, b);
      });
  }
  return list;
}

/// 当天的已核实排期仍可在晨读中查看，分类页沿用严格晚于今天的规则。
List<({Car car, DateTime date})> upcomingWithin(
  List<Car> cars,
  DateTime now,
  int days,
) {
  final start = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + days);
  final yesterday = DateTime(now.year, now.month, now.day - 1);
  final items = <({Car car, DateTime date})>[];
  for (final car in cars) {
    if (car.verificationStatus != 'verified' || _isMiitEntry(car)) continue;
    final date = pendingDateFor(car, yesterday);
    if (date == null || date.isBefore(start) || date.isAfter(end)) continue;
    // 手机会在排期当天重算 stage。昨日缓存里的明确排期仍应显示「今天」。
    final dueToday = date == start && car.pendingDate == formatDate(start);
    if (dueToday || categoryOf(car, yesterday)?.id == 'pending') {
      items.add((car: car, date: date));
    }
  }
  return items..sort((a, b) {
    final order = a.date.compareTo(b.date);
    return order == 0 ? a.car.name.compareTo(b.car.name) : order;
  });
}
