// 数据解析（真实快照，schema v4）与阶段/排序/日历逻辑测试。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/stage.dart';

Future<CarsData> loadSnapshot() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final json = await rootBundle.loadString('assets/snapshot/cars.json');
  return CarsData.parse(json);
}

TimelineEvent ev(
  String type, {
  String? date,
  String? dateText,
  bool confirmed = true,
  String? eventKind,
  String? title,
}) {
  return TimelineEvent(
    type: type,
    date: parseDate(date),
    dateText: dateText,
    confirmed: confirmed,
    source: 'autohome',
    eventKind: eventKind,
    title: title,
  );
}

Car car(String id, List<TimelineEvent> timeline) => Car(
      id: id,
      brand: '测试',
      model: id,
      name: id,
      timeline: timeline,
    );

void main() {
  final today = DateTime(2026, 10, 30);

  group('数据解析（真实快照，schema v4）', () {
    test('快照结构完整、数据量合理（v4：miit_batches + miit 字段）', () async {
      final data = await loadSnapshot();
      expect(data.schemaVersion, 4);
      expect(data.generatedAt, isNotNull);
      expect(data.sources.length, greaterThanOrEqualTo(2));
      expect(data.sources.map((s) => s.id), containsAll(['miit', 'autohome']));
      expect(data.cars.length, greaterThan(200)); // 数据量会变化，只断言下限
      expect(data.cars.every((c) => c.id.isNotEmpty), isTrue);
      expect(data.cars.every((c) => c.name.isNotEmpty), isTrue);
      // 工信部最近 10 批，按批次号降序
      expect(data.miitBatches, hasLength(10));
      expect(data.miitBatches.first.batch, greaterThan(400));
      final batches = data.miitBatches.map((b) => b.batch).toList();
      final sorted = [...batches]..sort((a, b) => (b ?? 0).compareTo(a ?? 0));
      expect(batches, sorted);
      expect(data.miitBatches.first.sourceUrl, startsWith('http'));
    });

    test('抽查一台插混车：字段齐全 + 能源三分类 hybrid + params', () async {
      final data = await loadSnapshot();
      final qin = data.cars.where((c) => c.id == '比亚迪-秦max').toList();
      expect(qin, hasLength(1));
      final c = qin.single;
      expect(c.brand, '比亚迪');
      expect(c.model, '秦MAX');
      expect(c.name, '比亚迪 秦MAX');
      expect(c.imageUrl, startsWith('http'));
      expect(c.stage, 'listed');
      expect(c.timeline.length, greaterThanOrEqualTo(3));
      // 未确认节点存在（详情页"待确认"标签的数据基础）
      expect(c.timeline.any((t) => !t.confirmed), isTrue);
      // 来源追溯
      expect(c.fieldSources['name']?.source, 'autohome');
      // 插混：能源三分类 hybrid（v4；旧数据是 nev+phev）+ 尺寸 + 四项都齐
      expect(c.energyType, 'hybrid');
      expect(c.energySubType, 'phev');
      expect(c.energyDetail, '插电式混合动力');
      expect(c.hasDims, isTrue);
      expect(c.wheelbaseMm, greaterThan(0));
      expect(c.batteryKwh, isNotNull);
      expect(c.motorKw, isNotNull);
      expect(c.displacementL, isNotNull);
      expect(c.engineKw, isNotNull);
      // 参数来源记录
      expect(c.params['length_mm']?.source, 'autohome_params');
      expect(c.params['length_mm']?.fetchedAt, isNotNull);
      expect(c.params['length_mm']?.sourceUrl, contains('autohome'));
    });

    test('抽查一台纯电车：bev，无排量/发动机参数（字段整体省略）', () async {
      final data = await loadSnapshot();
      final tt = data.cars.where((c) => c.id == '吉利银河-tt').toList();
      expect(tt, hasLength(1));
      final c = tt.single;
      expect(c.energyType, 'bev');
      expect(c.batteryKwh, isNotNull);
      expect(c.motorKw, isNotNull);
      expect(c.displacementL, isNull);
      expect(c.engineKw, isNull);
      expect(c.rangeKm, greaterThan(0));
    });

    test('抽查一台燃油车：ice，无电池/电机参数', () async {
      final data = await loadSnapshot();
      final rj = data.cars.where((c) => c.id == '福特-锐界l').toList();
      expect(rj, hasLength(1));
      final c = rj.single;
      expect(c.energyType, 'ice');
      expect(c.displacementL, isNotNull);
      expect(c.engineKw, isNotNull);
      expect(c.batteryKwh, isNull);
      expect(c.motorKw, isNull);
    });

    test('抽查一台已上市车：有官网链接（official_url, kind=brand）', () async {
      final data = await loadSnapshot();
      final withUrl = data.cars
          .where((c) => c.officialUrl != null)
          .toList();
      expect(withUrl, isNotEmpty);
      final c = withUrl.first;
      expect(c.officialUrl, startsWith('http'));
      expect(c.officialUrlKind, anyOf('model', 'brand'));
      expect(c.params['official_url']?.source, isNotNull);
    });

    test('抽查一台工信部车：miit 字段 + 批次 + 无图', () async {
      final data = await loadSnapshot();
      final miitCars = data.cars.where((c) => c.stage == 'miit').toList();
      expect(miitCars, isNotEmpty);
      final c = miitCars.first;
      expect(c.imageUrl, isNull);
      expect(c.images, isEmpty);
      expect(c.specs, isNotNull);
      expect(c.specs!.company, isNotNull);
      // v4：car.miit 申报信息齐全
      expect(c.miit, isNotNull);
      expect(c.miit!.batch, isNotNull);
      expect(c.miit!.modelCode, isNotEmpty);
      expect(c.miit!.productName, isNotEmpty);
      expect(c.miit!.brand, isNotEmpty);
      expect(c.miit!.company, isNotEmpty);
      expect(c.miit!.photoUrl, anyOf(isNull, startsWith('images/miit/'))); // 公告 doc 无照片（如实留空）
      final miitEvent = c.timeline.firstWhere((t) => t.type == 'miit');
      expect('${miitEvent.note ?? ''} ${miitEvent.dateText ?? ''}',
          contains('批'));
      expect(miitEvent.sourceUrl, isNotEmpty); // 公告原文链接
    });

    test('抽查一台待发布车：发布会三类 event_kind + title', () async {
      final data = await loadSnapshot();
      final pending = data.cars
          .where((c) => c.launchKindEvents.isNotEmpty)
          .toList();
      expect(pending, isNotEmpty);
      final c = pending.first;
      final kinds = c.launchKindEvents.map((e) => e.eventKind).toSet();
      expect(
        kinds.every(
            {'presale_event', 'tech_event', 'launch_event_conf'}.contains),
        isTrue,
      );
      // 排序：预售 → 技术 → 上市
      final order = ['presale_event', 'tech_event', 'launch_event_conf'];
      final positions = c.launchKindEvents
          .map((e) => order.indexOf(e.eventKind!))
          .toList();
      expect(positions, [...positions]..sort());
    });

    test('旧版 schema（无 params/miit_batches）也能读', () {
      final c = Car.fromJson(const {
        'id': 'x',
        'name': '老数据车',
        'model': '老数据车',
        'timeline': <Object>[],
      });
      expect(c.params, isEmpty);
      expect(c.energyType, isNull);
      expect(c.hasDims, isFalse);
      expect(c.miit, isNull);
      expect(CarsData.fromJson(const {'cars': <Object>[]}).miitBatches,
          isEmpty);
    });

    test('旧版 nev 能源类型按 sub_type 映射（v2/v3 兼容）', () {
      String? et(String? raw, String? sub) {
        final c = Car.fromJson({
          'id': 'x',
          'name': 'x',
          'model': 'x',
          'params': {
            'energy_type': {'value': raw, 'sub_type': sub},
          },
        });
        return c.energyType;
      }

      expect(et('nev', 'bev'), 'bev');
      expect(et('nev', 'fcev'), 'bev');
      expect(et('nev', 'phev'), 'hybrid');
      expect(et('nev', 'reev'), 'hybrid');
      expect(et('nev', 'erev'), 'hybrid');
      expect(et('nev', null), isNull); // 推不出 → 待确认
      expect(et('nev', 'hev'), 'hybrid');
      // v4 原样通过
      expect(et('bev', null), 'bev');
      expect(et('hybrid', 'phev'), 'hybrid');
      expect(et('ice', 'hev'), 'hybrid');
      expect(et(null, null), isNull);
    });
  });

  group('isHappened（阶段规则 1 + 1b 月份已过）', () {
    test('date <= 今天 → 已发生', () {
      expect(isHappened(ev('listed', date: '2026-10-30'), today), isTrue);
      expect(isHappened(ev('listed', date: '2026-10-31'), today), isFalse);
      expect(isHappened(ev('listed', date: '2026-11-01'), today), isFalse);
    });

    test('date=null：date_text 含"将于"→ 未来；否则已发生', () {
      expect(isHappened(ev('listed', dateText: '将于11月上市'), today), isFalse);
      expect(isHappened(ev('listed', dateText: '11月上市'), today), isTrue);
      expect(isHappened(ev('presale', dateText: '预售'), today), isTrue);
    });

    test('月份已过修正：将于X月 且该月已完全过去 → 已发生（银河TT 场景）', () {
      final oct31 = DateTime(2026, 10, 31);
      // 银河TT："2026年09月 · 将于9月上市"，9 月已完全过去
      expect(
        isHappened(
            ev('listed', dateText: '2026年09月 · 将于9月上市', confirmed: false),
            oct31),
        isTrue,
      );
      // 同一天：将于10月上市 → 10 月还没完全过去（月末=今天，非"已过去"）
      expect(
        isHappened(ev('listed', dateText: '将于10月上市'), oct31),
        isFalse,
      );
      expect(
        isHappened(ev('listed', dateText: '将于10月上市'),
            DateTime(2026, 11, 1)),
        isTrue,
      );
    });

    test('月份已过：年缺失按今天所在年推断；明年/去年补正', () {
      // 今天 2026-10-30："将于3月上市" → 2026-03 已过去
      expect(
        isHappened(ev('listed', dateText: '将于3月上市'), today),
        isTrue,
      );
      // "将于明年3月上市" → 2027-03 未到
      expect(
        isHappened(ev('listed', dateText: '将于明年3月上市'), today),
        isFalse,
      );
      // "将于去年12月上市" → 2025-12 已过去
      expect(
        isHappened(ev('listed', dateText: '将于去年12月上市'), today),
        isTrue,
      );
      // 解析不出年月的"将于"文本仍是未来
      expect(
        isHappened(ev('listed', dateText: '将于近期上市'), today),
        isFalse,
      );
    });
  });

  group('computeStage（SCHEMA 阶段规则）', () {
    test('规则1：取已发生节点中流程最靠后的', () {
      expect(
        computeStage([
          ev('miit', date: '2026-01-01'),
          ev('listed', date: '2026-08-20'),
        ], today),
        'listed',
      );
      expect(
        computeStage([
          ev('launch_event', date: '2026-10-12'),
          ev('presale', dateText: '预售'),
        ], today),
        'presale',
      );
    });

    test('规则1b：月份已过 → 已上市（银河TT 场景端到端）', () {
      // 银河TT 时间线：listed/presale 都是 2026-09 月模糊日期
      final tt = [
        ev('listed', dateText: '2026年09月 · 将于9月上市', confirmed: false),
        ev('presale', dateText: '2026年09月 · 预售', confirmed: false),
      ];
      // 10 月 31 日：9 月已完全过去 → 两个节点都算已发生 → stage=listed
      expect(computeStage(tt, DateTime(2026, 10, 31)), 'listed');
      // 9 月 15 日：listed 的 9 月还没过去（未来），presale"预售"是完成态已发生
      // → stage=presale
      expect(computeStage(tt, DateTime(2026, 9, 15)), 'presale');
    });

    test('规则2：全部未发生 → 最早未来节点的前一状态', () {
      // 未来上市 → 预热中
      expect(
        computeStage([ev('listed', date: '2026-11-01')], today),
        'teaser',
      );
      // 未来预售 → 发布会
      expect(
        computeStage([ev('presale', date: '2026-12-01')], today),
        'launch_event',
      );
      // 未来发布会 → 预热中
      expect(
        computeStage([ev('launch_event', date: '2026-11-20')], today),
        'teaser',
      );
      // 未来开售 → 已上市
      expect(
        computeStage([ev('on_sale', date: '2027-01-01')], today),
        'listed',
      );
      // 未来官图 → 已上工信部
      expect(
        computeStage([ev('official_images', date: '2026-11-02')], today),
        'miit',
      );
      // 多个未来节点：取日期最早的；date=null 的未来节点排最后
      expect(
        computeStage([
          ev('listed', dateText: '将于12月上市'),
          ev('presale', date: '2026-11-10'),
        ], today),
        'launch_event', // 最早未来 = presale(11-10)
      );
    });

    test('规则3：无节点 → null', () {
      expect(computeStage([], today), isNull);
    });
  });

  group('computeNextEvent', () {
    test('返回日期最早的未来节点；date=null 的未来节点排最后', () {
      final next = computeNextEvent([
        ev('presale', date: '2026-12-01'),
        ev('listed', dateText: '将于11月上市'),
        ev('launch_event', date: '2026-11-20'),
      ], today);
      expect(next?.type, 'launch_event');
      expect(next?.date, DateTime(2026, 11, 20));
    });

    test('只有 date=null 的未来节点 → 返回它', () {
      final next = computeNextEvent(
          [ev('listed', dateText: '将于11月上市')], today);
      expect(next?.type, 'listed');
      expect(next?.date, isNull);
    });

    test('无未来节点 → null', () {
      expect(
        computeNextEvent([ev('listed', date: '2026-08-20')], today),
        isNull,
      );
    });

    test('已过去的节点不出现在 next 中（today 设为某日后重算）', () {
      final t = DateTime(2026, 10, 31);
      // 过去节点（上市 10-20、预售 10-25）+ 未来节点（开售 11-15）
      final next = computeNextEvent([
        ev('listed', date: '2026-10-20'),
        ev('presale', date: '2026-10-25'),
        ev('on_sale', date: '2026-11-15'),
      ], t);
      expect(next?.type, 'on_sale');
      expect(next?.date, DateTime(2026, 11, 15));
      // 全是过去节点 → null（列表页显示"暂无下一个节点"）
      expect(
        computeNextEvent([
          ev('listed', date: '2026-10-20'),
          ev('on_sale', date: '2026-10-28'),
        ], t),
        isNull,
      );
      // 月份已过的"将于"节点也不是未来节点
      expect(
        computeNextEvent(
            [ev('listed', dateText: '2026年09月 · 将于9月上市')], t),
        isNull,
      );
    });
  });

  group('sortByRecentActivity（最近动态排序）', () {
    test('有未来节点的在前，按未来日期升序', () {
      final a = car('a', [ev('listed', date: '2026-11-20')]);
      final b = car('b', [ev('listed', date: '2026-11-05')]);
      final c = car('c', [ev('listed', date: '2026-01-01')]); // 纯过去
      final sorted =
          sortByRecentActivity([c, a, b].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });

    test('date=null 的未来节点排在日期确定之后', () {
      final a = car('a', [ev('listed', date: '2026-11-05')]);
      final b = car('b', [ev('listed', dateText: '将于12月上市')]);
      final sorted =
          sortByRecentActivity([b, a].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['a', 'b']);
    });

    test('无未来节点：按最近节点日期倒序', () {
      final a = car('a', [ev('listed', date: '2026-09-10')]);
      final b = car('b', [ev('listed', date: '2026-10-20')]);
      final c = car('c', [ev('miit', date: '2026-08-01')]);
      final sorted =
          sortByRecentActivity([a, b, c].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });
  });

  group('buildCalendarEventDates / carsOnDate', () {
    test('任何类型、有具体日期的节点都标点；date=null 不标', () {
      final cars = [
        car('a', [
          ev('launch_event', date: '2026-10-12'),
          ev('miit', date: '2026-10-16'),
          ev('teaser', dateText: '将于11月预热'),
        ]),
        car('b', [ev('listed', date: '2026-10-12')]),
      ];
      final dates = buildCalendarEventDates(cars);
      expect(dates, contains('2026-10-12'));
      expect(dates, contains('2026-10-16')); // miit 也标
      expect(dates, hasLength(2));
    });

    test('carsOnDate 按日期取车并排序', () {
      final cars = [
        car('b', [ev('listed', date: '2026-10-12')]),
        car('a', [ev('presale', date: '2026-10-12')]),
        car('c', [ev('listed', date: '2026-10-13')]),
      ];
      final on12 = carsOnDate(cars, DateTime(2026, 10, 12));
      expect(on12.map((x) => x.id).toList(), ['a', 'b']);
    });
  });
}

/// 仓库合并后 nextEvent 已算好；测试里手动算一遍等价逻辑。
Car Function(Car) _withNextEvent(DateTime today) {
  return (c) => c.copyWith(
        nextEvent: computeNextEvent(c.timeline, today),
        clearNextEvent: computeNextEvent(c.timeline, today) == null,
      );
}
