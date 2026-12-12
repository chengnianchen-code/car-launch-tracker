import 'package:flutter/material.dart';

import '../repository/settings_store.dart';
import '../app_version.dart';
import '../repository/car_repository.dart';
import '../models/update_status.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 设置页：数据源地址（局域网 serve.sh 服务）。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _urlCtrl = TextEditingController();
  bool _busy = false;
  String? _diagnosis;
  bool _loaded = false;
  bool _initialized = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _load();
    }
  }

  Future<void> _load() async {
    final settings = AppScope.of(context).settings;
    final url = await settings.dataUrl();
    if (!mounted) return;
    setState(() {
      _urlCtrl.text = url;
      _loaded = true;
    });
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty || !url.startsWith('http')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('地址应以 http:// 或 https:// 开头')),
      );
      return;
    }
    await AppScope.of(context).settings.setDataUrl(url);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已保存，返回首页下拉刷新生效')));
  }

  Future<void> _perform(
    Future<String> Function(CarRepository) operation, {
    bool diagnosis = false,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final message = await operation(AppScope.of(context).repository);
      if (!mounted) return;
      if (diagnosis) {
        setState(() => _diagnosis = message);
      } else {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final update = UpdateStatus.parse(
      AppScope.of(context).repository.status?['last_update'],
    );
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: _loaded
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  '服务器',
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    hintText: SettingsStore.defaultDataUrl,
                    helperText: '填写服务器地址，不需要填写 cars.json',
                    helperStyle: TextStyle(
                      color: context.colors.textTertiary,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  children: [
                    FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: context.colors.accent,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('保存'),
                    ),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => _perform(
                              (r) => r.checkServerHealth(_urlCtrl.text.trim()),
                              diagnosis: true,
                            ),
                      child: const Text('测试连接'),
                    ),
                    TextButton(
                      onPressed: () => setState(
                        () => _urlCtrl.text = SettingsStore.defaultDataUrl,
                      ),
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
                if (_diagnosis != null) Text(_diagnosis!),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: context.colors.surface,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '自动更新状态',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (update == null)
                        const Text('暂无更新记录')
                      else ...[
                        Text(update.label),
                        Text(
                          '完成时间  ${CarRepository.formatGeneratedAt(update.finishedAt) ?? "—"}',
                        ),
                        Text(
                          '数据生成  ${CarRepository.formatGeneratedAt(update.generatedAt) ?? "—"}',
                        ),
                        Text(
                          '车辆  ${update.previous ?? "—"} → ${update.total ?? "—"}，新增 ${update.added} 辆',
                        ),
                        Text(
                          update.failedSources.isEmpty
                              ? (update.failed ? '本次未取得异常来源清单' : '全部数据源正常')
                              : '异常来源  ${update.failedSources.join("、")}',
                        ),
                        if (update.names.isNotEmpty)
                          Text('新增车型  ${update.names.join("、")}'),
                        if (update.error != null) Text(update.error!),
                      ],
                      Wrap(
                        children: [
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _perform((r) async {
                                    final result = await r.load();
                                    return result.error ?? '已刷新 Mac 数据';
                                  }),
                            child: const Text('立即刷新数据'),
                          ),
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () =>
                                      _perform((r) => r.triggerRemoteUpdate()),
                            child: const Text('通知 Mac 立即抓取'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  '使用说明',
                  style: TextStyle(
                    color: context.colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '1. 在 Mac 上运行 ./serve.sh，会打印手机应填的地址\n'
                  '（形如 http://192.168.x.x:8787）；\n'
                  '2. 手机与 Mac 连同一个 Wi-Fi；\n'
                  '3. 拉不到远程数据时，使用缓存和内置快照中较新的一份；\n'
                  '4. 手动改过的字段和手动新增的车不会被刷新覆盖。',
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 13,
                    height: 1.7,
                  ),
                ),
                const SizedBox(height: 18),
                const Text('当前版本  $appVersionName (build $appBuildNumber)'),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
