import 'package:flutter/material.dart';

import '../../app_version.dart';
import '../../models/categories.dart';
import '../../repository/car_repository.dart';
import '../theme.dart';

extension DataStatus on CarLoadResult {
  String get sourceName => switch (source) {
    DataSource.remote => '在线最新',
    DataSource.cache => '本地缓存',
    DataSource.snapshot => '内置快照',
  };

  String statusAt(DateTime now) {
    if (update?.failed == true) return '更新失败';
    if (source != DataSource.remote) return '未连接';
    if (error != null ||
        update?.state == 'partial' ||
        (update?.failedSources.isNotEmpty ?? false)) {
      return '部分异常';
    }
    final checked = DateTime.tryParse(checkedAt ?? '');
    var generated = DateTime.tryParse(generatedAt ?? '');
    if (checked != null && (generated == null || checked.isAfter(generated))) {
      generated = checked;
    }
    if (generated == null ||
        generated.isAfter(now) ||
        now.difference(generated) >= const Duration(hours: 24)) {
      return '待更新';
    }
    return '已更新';
  }

  List<String> get problems => [
    ?error,
    if (source != DataSource.remote)
      '正在查看$sourceName · ${CarRepository.formatGeneratedAt(generatedAt) ?? "时间未知"}',
    if (update?.failed == true) '自动更新失败，当前显示上一版数据',
    if (update?.error case final String reason) reason,
    if (update?.failedSources.isNotEmpty == true)
      '异常来源：${update!.failedSources.join("、")}'
    else if (update?.state == 'partial')
      '部分来源异常，暂无来源明细',
  ];
}

Color statusColor(String label, AppColors colors) => switch (label) {
  '更新中' => colors.textSecondary,
  '更新失败' => colors.accent,
  '已更新' => colors.green,
  _ => colors.orange,
};

class DataOverview extends StatelessWidget {
  const DataOverview({super.key, required this.result, required this.now});
  final CarLoadResult result;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final generated = DateTime.tryParse(result.generatedAt ?? '')?.toLocal();
    final update = result.update;
    final week = upcomingWithin(result.cars, now, 7).length;
    final stats = [
      '收录共 ${result.cars.length} 辆',
      if (update != null &&
          !update.failed &&
          update.added > 0 &&
          generated != null &&
          DateUtils.isSameDay(generated, now))
        '今日新增 ${update.added} 辆',
      '本周即将发布 $week 辆',
      if (update?.failedSources.isNotEmpty == true)
        '${update!.failedSources.length} 个来源异常',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.circle,
              size: 8,
              color: statusColor(result.statusAt(now), c),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '数据更新于 ${CarRepository.formatGeneratedAt(result.generatedAt) ?? "—"} · ${result.sourceName}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final stat in stats)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surfaceMuted,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: Text(
                    stat,
                    style: TextStyle(fontSize: 12, color: c.textSecondary),
                  ),
                ),
              ),
          ],
        ),
        for (final reason in result.problems)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color:
                  (update?.failed == true && reason != result.error
                          ? c.accent
                          : c.orange)
                      .withValues(alpha: .12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(reason),
          ),
      ],
    );
  }
}

class DataVersion extends StatelessWidget {
  const DataVersion(this.result, {super.key});
  final CarLoadResult? result;

  @override
  Widget build(BuildContext context) {
    final version = result?.schemaVersion;
    return Center(
      child: DefaultTextStyle(
        style: TextStyle(
          color: context.colors.textSecondary,
          fontSize: 12,
          height: 1.6,
        ),
        child: Column(
          children: [
            const Text('当前版本 $appVersionName (build $appBuildNumber)'),
            Text(
              '数据版本 ${version == null ? "未标注" : "v$version"} · 生成于 ${CarRepository.formatGeneratedAt(result?.generatedAt) ?? "—"}',
            ),
            if (result?.checkedAt != null)
              Text(
                '最近巡检 ${CarRepository.formatGeneratedAt(result?.checkedAt)}',
              ),
          ],
        ),
      ),
    );
  }
}
