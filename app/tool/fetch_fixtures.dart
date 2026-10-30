// 截图测试用图片 fixture 下载工具（dart:io，无外部依赖）。
//
// 从 assets/snapshot/cars.json 里按首页"最近动态"排序（today 取快照中
// 节点最密集月份里有发布会的日子）选出最靠前的若干台有图车，加上
// 详情页/当天列表用车，把主图下载到 test/fixtures/images/，
// 并生成 url -> 文件名 映射 test/fixtures/images/map.json 供测试注入。
//
// 用法: dart tool/fetch_fixtures.dart
import 'dart:convert';
import 'dart:io';

const snapshotPath = 'assets/snapshot/cars.json';
const outDir = 'test/fixtures/images';
const today = '2026-10-12'; // 2026-10 是有发布会的最密集月份
const topN = 10;
const extraIds = ['比亚迪-秦max', 'smart-精灵2'];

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

Future<void> main() async {
  final carsJson = jsonDecode(File(snapshotPath).readAsStringSync());
  final cars = (carsJson['cars'] as List).cast<Map<String, dynamic>>();
  final byId = {for (final c in cars) c['id'] as String: c};
  final ordered = [...cars]..sort((a, b) => _compare(_sortKey(a), _sortKey(b)));

  final targets = <Map<String, dynamic>>[];
  for (final c in ordered) {
    if (targets.length >= topN) break;
    if (c['image_url'] != null) targets.add(c);
  }
  for (final id in extraIds) {
    final c = byId[id];
    if (c != null && c['image_url'] != null && !targets.contains(c)) {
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
      stdout.writeln('OK   ${id.padRight(28)} ${bytes.length}B');
    } catch (e) {
      stdout.writeln('FAIL ${id.padRight(28)} $e');
    }
  }
  client.close();

  File('$outDir/map.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(mapping));
  stdout.writeln('\n下载成功 $ok/${targets.length}，映射写入 $outDir/map.json');
  if (ok < targets.length) exitCode = 1;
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
