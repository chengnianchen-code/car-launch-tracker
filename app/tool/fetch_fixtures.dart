// 截图测试用图片 fixture 下载工具（dart:io，无外部依赖）。
//
// 从 assets/snapshot/cars.json 里选出截图测试实际会用到的车，把主图下载到
// test/fixtures/images/，并生成 url -> 文件名 映射 test/fixtures/images/map.json
// 供测试注入（test/screenshot_test.dart 里加载）。
//
// 选车规则与 screenshot_test.dart 保持一致（改动时两处要同步）：
// - 首页 topN：按"最近动态"排序（today 取快照中节点最密集月份里有发布会
//   的日子，默认 2026-10-12）最靠前的有图车；
// - 详情页候选：卖点关键词打分最高的前 3 台（test 里从 map 覆盖的车中
//   按同规则选分最高的一台）；
// - 当天列表：today 当天有节点的车。
//
// 用法: dart tool/fetch_fixtures.dart
import 'dart:convert';
import 'dart:io';

const snapshotPath = 'assets/snapshot/cars.json';
const outDir = 'test/fixtures/images';
const today = '2026-10-12'; // 2026-10 是有发布会的最密集月份
const topN = 12;

/// 与 scraper/SCHEMA.md 阶段规则 1 一致。
bool isHappened(String? date, String? dateText) {
  if (date != null) return date.compareTo(today) <= 0;
  return !(dateText ?? '').contains('将于');
}

Map<String, dynamic>? earliestFuture(Map<String, dynamic> car) {
  final futures = (car['timeline'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .where((e) => !isHappened(e['date'] as String?, e['date_text'] as String?))
      .toList();
  if (futures.isEmpty) return null;
  final dated = futures
      .where((e) => e['date'] != null)
      .toList()
    ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
  return dated.isNotEmpty ? dated.first : futures.first;
}

String? latestDate(Map<String, dynamic> car) {
  String? latest;
  for (final e in car['timeline'] as List? ?? const <Object?>[]) {
    final d = (e as Map<String, dynamic>)['date'] as String?;
    if (d != null && (latest == null || d.compareTo(latest) > 0)) latest = d;
  }
  return latest;
}

String _invert(String d) =>
    '${9999 - int.parse(d.substring(0, 4))}-'
    '${99 - int.parse(d.substring(5, 7))}-'
    '${99 - int.parse(d.substring(8, 10))}';

List<Object?> _sortKey(Map<String, dynamic> car) {
  final fut = earliestFuture(car);
  if (fut != null) {
    final d = fut['date'] as String?;
    return [0, d == null ? 1 : 0, d ?? '9999-99-99', car['name']];
  }
  final last = latestDate(car);
  return [1, 0, last == null ? '9999-99-99' : _invert(last), car['name']];
}

int _compare(List<Object?> a, List<Object?> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    final x = a[i], y = b[i];
    if (x is String && y is String) {
      final c = x.compareTo(y);
      if (c != 0) return c;
    } else if (x is int && y is int) {
      final c = x.compareTo(y);
      if (c != 0) return c;
    }
  }
  return 0;
}

/// 详情页截图候选打分（与 screenshot_test.dart 的 pickDetailCar 同步）：
/// 亮点越像卖点（续航/价格/动力/智驾…）分越高，含"预扣款/现款"等
/// 非卖点噪音条目的扣分；需要 有图 + 时间线≥2 + 亮点≥2。
const _sellingCategories = <List<String>>[
  ['续航'],
  ['价格', '售价', '预售', '预订价'],
  ['动力', '插混', '混动', '纯电', '双电机', '电机', '马力', '最大功率'],
  ['智驾', '辅助驾驶', '激光雷达', '智能驾驶'],
  ['油耗'],
  ['轴距'],
];
const _noiseKeywords = ['预扣款', '现款', '配置或迎来升级', '细节升级'];

int detailScore(Map<String, dynamic> car) {
  final timeline = car['timeline'] as List? ?? const [];
  final highlights = car['highlights'] as List? ?? const [];
  if (car['image_url'] == null ||
      timeline.length < 2 ||
      highlights.length < 2) {
    return -1;
  }
  var score = 0;
  for (final h in highlights.cast<Map<String, dynamic>>()) {
    final text = '${h['title'] ?? ''} ${h['detail'] ?? ''}';
    for (final cat in _sellingCategories) {
      if (cat.any((k) => text.contains(k))) {
        score += 20; // 每命中一个类别
        break;
      }
    }
    for (final cat in _sellingCategories) {
      score += cat.where((k) => text.contains(k)).length * 10;
    }
    if (h['detail'] != null && (h['detail'] as String).isNotEmpty) score += 5;
    for (final k in _noiseKeywords) {
      if (text.contains(k)) score -= 25;
    }
  }
  if (timeline.any((e) => !((e as Map<String, dynamic>)['confirmed'] as bool? ?? false))) {
    score += 10; // 含"待确认"节点更利于展示
  }
  final types = timeline
      .map((e) => (e as Map<String, dynamic>)['type'] as String)
      .toSet();
  score += types.length * 2 + timeline.length;
  return score;
}

Future<void> main() async {
  final carsJson = jsonDecode(File(snapshotPath).readAsStringSync());
  final cars = (carsJson['cars'] as List).cast<Map<String, dynamic>>();
  final ordered = [...cars]..sort((a, b) => _compare(_sortKey(a), _sortKey(b)));

  // 1. 首页 topN 有图车
  final targets = <Map<String, dynamic>>[];
  for (final c in ordered) {
    if (targets.length >= topN) break;
    if (c['image_url'] != null) targets.add(c);
  }

  // 2. 详情页候选 top3（与测试的 pickDetailCar 同规则）
  final scored = <(int, Map<String, dynamic>)>[
    for (final c in cars)
      if (detailScore(c) >= 0) (detailScore(c), c),
  ]..sort((a, b) => b.$1.compareTo(a.$1));
  stdout.writeln('详情页候选:');
  for (final (s, c) in scored.take(5)) {
    stdout.writeln('  score=$s ${c['name']}');
  }
  for (final (_, c) in scored.take(3)) {
    if (!targets.contains(c)) targets.add(c);
  }

  // 3. today 当天列表的车
  for (final c in cars) {
    final onToday = (c['timeline'] as List? ?? const []).any((e) =>
        (e as Map<String, dynamic>)['date'] == today);
    if (onToday && c['image_url'] != null && !targets.contains(c)) {
      targets.add(c);
    }
  }

  final dir = Directory(outDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
  final mapping = <String, String>{};
  var ok = 0;
  for (final c in targets) {
    final url = c['image_url'] as String;
    final id = (c['id'] as String).replaceAll('/', '_');
    final path = url.split('?').first.toLowerCase();
    final ext = ['.png', '.jpg', '.jpeg', '.webp', '.gif']
        .firstWhere((e) => path.endsWith(e), orElse: () => '.jpg');
    final fname = '$id$ext';
    final dest = File('$outDir/$fname');
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent',
          'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      final bytes = await resp.fold<List<int>>(
          <int>[], (acc, chunk) => acc..addAll(chunk));
      if (bytes.length < 1000) {
        throw HttpException('图片过小: ${bytes.length} bytes');
      }
      dest.writeAsBytesSync(bytes);
      mapping[url] = fname;
      ok++;
      stdout.writeln('OK   ${id.padRight(30)} ${bytes.length}B');
    } catch (e) {
      stdout.writeln('FAIL ${id.padRight(30)} $e');
    }
  }
  client.close();

  File('$outDir/map.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(mapping));
  stdout.writeln('\n下载成功 $ok/${targets.length}，映射写入 $outDir/map.json');
  if (ok < targets.length) exitCode = 1;
}
