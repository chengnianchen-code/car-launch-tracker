import 'dart:convert';
import 'dart:io';

/// 历史日历回归使用固定输入，发版快照独立更新。
String octoberSnapshot() => utf8.decode(
  gzip.decode(File('test/fixtures/october_snapshot.json.gz').readAsBytesSync()),
);
