// 截图测试用图片 fixture 下载工具（dart:io，无外部依赖）。
//
// 从 assets/snapshot/cars.json 里选出截图测试实际会用到的车，把主图下载到
// test/fixtures/images/，并生成 url -> 文件名 映射 test/fixtures/images/map.json
// 供测试注入（test/screenshot_test.dart 里加载）。
//
// 选车规则与 screenshot_test.dart 的 fixture 覆盖断言保持一致（改动时两处要同步）：
// - 首页当天列表：today（2026-10-31，1 个节点）前 3 台；
// - 首页分类拼贴缩略图：三个分类各按分类规则排序后的前 3 台有图车；
// - 待发布列表首屏：排序后前 4 台（首屏可见前 2.5 张卡）；
// - 已上市列表：搜索词'通'命中的 3 台（恰好纯电/混动/燃油各一台）；
// - 详情用车：福特-锐界l（已上市+官网按钮）、大众-idera8x（待发布发布会事件）
//   （工信部详情车无图走占位，无需 fixture）。
//
// 用法: dart tool/fetch_fixtures.dart
import 'dart:convert';
import 'dart:io';

const snapshotPath = 'assets/snapshot/cars.json';
const outDir = 'test/fixtures/images';
const today = '2026-10-31'; // 与 screenshot_test.dart 注入的"今天"一致
const listedDetailCarId = '魏牌-高山8hev';
const pendingDetailCarId = '银河-星耀6';
const listedSearchKeyword = '通';

/// 与 scraper/SCHEMA.md 阶段规则 1 一致。
bool isHappened(String? date, String? dateText) {
  if (date != null) return date.compareTo(today) <= 0;
  return !(dateText ?? '').contains('将于');
}

Map<String, dynamic>? earliestFuture(Map<String, dynamic> car) {
  final futures = (car['timeline'] as List? ?? const [])
      .whereType<Map<String, dynamic>>()
      .where(
        (e) => !isHappened(e['date'] as String?, e['date_text'] as String?),
      )
      .toList();
  if (futures.isEmpty) return null;
  final dated = futures.where((e) => e['date'] != null).toList()
    ..sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
  return dated.isNotEmpty ? dated.first : futures.first;
}

String? latestListedDate(Map<String, dynamic> car) {
  String? latest;
  for (final e in car['timeline'] as List? ?? const <Object?>[]) {
    final m = e as Map<String, dynamic>;
    if (m['type'] != 'listed') continue;
    final d = m['date'] as String?;
    if (d != null && (latest == null || d.compareTo(latest) > 0)) latest = d;
  }
  return latest;
}

String? latestDate(Map<String, dynamic> car) {
  String? latest;
  for (final e in car['timeline'] as List? ?? const <Object?>[]) {
    final d = (e as Map<String, dynamic>)['date'] as String?;
    if (d != null && (latest == null || d.compareTo(latest) > 0)) latest = d;
  }
  return latest;
}

/// 与 lib/models/stage.dart 的 computeStage 一致（App 端按"今天"重算 stage）。
String? computeStage(Map<String, dynamic> car) {
  final timeline = (car['timeline'] as List? ?? const [])
      .cast<Map<String, dynamic>>();
  if (timeline.isEmpty) return car['stage'] as String?;
  const order = [
    'miit',
    'official_images',
    'teaser',
    'launch_event',
    'presale',
    'listed',
    'on_sale',
  ];
  final happened = timeline
      .where((e) => isHappened(e['date'] as String?, e['date_text'] as String?))
      .toList();
  if (happened.isNotEmpty) {
    var bestIdx = -1;
    String? best;
    for (final e in happened) {
      final i = order.indexOf(e['type'] as String);
      if (i > bestIdx) {
        bestIdx = i;
        best = e['type'] as String;
      }
    }
    return best;
  }
  final fut = earliestFuture(car);
  if (fut == null) return null;
  const pre = {
    'on_sale': 'listed',
    'listed': 'teaser',
    'presale': 'launch_event',
    'launch_event': 'teaser',
    'teaser': 'official_images',
    'official_images': 'miit',
  };
  return pre[fut['type']];
}

/// 与 lib/models/categories.dart 的 categoryOf 一致（stage 用重算后的值）。
String? categoryOf(Map<String, dynamic> car) {
  final stage = computeStage(car) ?? car['stage'] as String?;
  if (stage == null) {
    return car['specs'] != null ? 'miit' : 'pending';
  }
  if (stage == 'miit') return 'miit';
  if (stage == 'listed' || stage == 'on_sale') return 'listed';
  if (stage == 'official_images' ||
      stage == 'teaser' ||
      stage == 'launch_event' ||
      stage == 'presale') {
    return 'pending';
  }
  return null;
}

int? miitBatch(Map<String, dynamic> car) {
  for (final e in car['timeline'] as List? ?? const <Object?>[]) {
    final m = e as Map<String, dynamic>;
    if (m['type'] != 'miit') continue;
    final match = RegExp(r'第(\d+)批')
        .firstMatch('${m['note'] ?? ''} ${m['date_text'] ?? ''}');
    if (match != null) return int.tryParse(match.group(1) ?? '');
  }
  return null;
}

/// 与 lib/models/categories.dart 的 sortForCategory 一致（按 id 分类排序）。
int compareCategory(
  String cat,
  Map<String, dynamic> a,
  Map<String, dynamic> b,
) {
  int byName() {
    final c = (a['name'] as String).compareTo(b['name'] as String);
    return c != 0 ? c : (a['id'] as String).compareTo(b['id'] as String);
  }

  switch (cat) {
    case 'pending':
      final fa = earliestFuture(a);
      final fb = earliestFuture(b);
      final da = fa?['date'] as String?;
      final db = fb?['date'] as String?;
      if ((da == null) != (db == null)) return da != null ? -1 : 1;
      if (da != null && db != null) {
        final c = da.compareTo(db);
        if (c != 0) return c;
      }
      return byName();
    case 'listed':
      final da = latestListedDate(a) ?? latestDate(a);
      final db = latestListedDate(b) ?? latestDate(b);
      if ((da == null) != (db == null)) return da != null ? -1 : 1;
      if (da != null && db != null) {
        final c = db.compareTo(da); // 降序
        if (c != 0) return c;
      }
      return byName();
    case 'miit':
      final ba = miitBatch(a);
      final bb = miitBatch(b);
      if ((ba == null) != (bb == null)) return ba != null ? -1 : 1;
      if (ba != null && bb != null) {
        final c = bb.compareTo(ba); // 批次降序
        if (c != 0) return c;
      }
      return byName();
  }
  return byName();
}

Future<void> main() async {
  final carsJson = jsonDecode(File(snapshotPath).readAsStringSync());
  final cars = (carsJson['cars'] as List).cast<Map<String, dynamic>>();

  final targets = <Map<String, dynamic>>[];
  void addIfImage(Map<String, dynamic> c) {
    final rawUrl = c['image_url'] as String?;
    final uri = rawUrl == null ? null : Uri.tryParse(rawUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) return;
    if (targets.any((t) => t['id'] == c['id'])) return;
    targets.add(c);
  }

  // 1. 当天列表前 3 台（screenshot_test 断言 carsOnDate(today).take(3)）
  final dayCars =
      cars
          .where(
            (c) => (c['timeline'] as List? ?? const []).any(
              (e) => (e as Map<String, dynamic>)['date'] == today,
            ),
          )
          .toList()
        ..sort((a, b) => (a['name'] as String).compareTo(b['name'] as String));
  for (final c in dayCars.take(3)) {
    addIfImage(c);
  }

  // 2. 首页分类拼贴缩略图：各分类排序后前 3 台有图车
  for (final cat in ['pending', 'listed', 'miit']) {
    final inCat = cars.where((c) => categoryOf(c) == cat).toList()
      ..sort((a, b) => compareCategory(cat, a, b));
    var added = 0;
    for (final c in inCat) {
      if (c['image_url'] != null) {
        addIfImage(c);
        added++;
        if (added >= 3) break;
      }
    }
  }

  // 3. 待发布列表首屏前 4 台
  {
    final inCat = cars.where((c) => categoryOf(c) == 'pending').toList()
      ..sort((a, b) => compareCategory('pending', a, b));
    for (final c in inCat.take(4)) {
      addIfImage(c);
    }
  }

  // 4. 已上市列表：搜索词命中的车（三种能源标识各一台）
  {
    final inCat = cars.where((c) => categoryOf(c) == 'listed').toList()
      ..sort((a, b) => compareCategory('listed', a, b));
    for (final c in inCat) {
      final name = c['name'] as String;
      final brand = c['brand'] as String? ?? '';
      if (name.contains(listedSearchKeyword) ||
          brand.contains(listedSearchKeyword)) {
        addIfImage(c);
      }
    }
  }

  // 5. 详情用车（已上市 + 待发布；工信部详情车无图走占位）
  for (final id in [listedDetailCarId, pendingDetailCarId]) {
    final c = cars.cast<Map<String, dynamic>?>().firstWhere(
      (c) => c!['id'] == id,
      orElse: () => null,
    );
    if (c == null) {
      stdout.writeln('WARN 详情截图用车缺失: $id');
      continue;
    }
    addIfImage(c);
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
    final ext = [
      '.png',
      '.jpg',
      '.jpeg',
      '.webp',
      '.gif',
    ].firstWhere((e) => path.endsWith(e), orElse: () => '.jpg');
    final fname = '$id$ext';
    final dest = File('$outDir/$fname');
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)',
      );
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('HTTP ${resp.statusCode}');
      }
      final bytes = await resp.fold<List<int>>(
        <int>[],
        (acc, chunk) => acc..addAll(chunk),
      );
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
