import 'package:flutter/material.dart';

import '../repository/settings_store.dart';
import '../app_version.dart';
import '../repository/car_repository.dart';
import '../app_clock.dart';
import '../theme/sun_calculator.dart';
import '../theme/theme_controller.dart';
import 'widgets/data_status.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 设置页：数据源地址（局域网 serve.sh 服务）。
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    this.initialResult,
    this.scrollToDataStatus = false,
  });
  final CarLoadResult? initialResult;
  final bool scrollToDataStatus;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _serverKey = GlobalKey();
  final _dataKey = GlobalKey();
  final _focus = FocusNode();
  CarLoadResult? _result;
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
      _result =
          widget.initialResult ?? AppScope.of(context).repository.lastResult;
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
    if (widget.scrollToDataStatus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final target = _dataKey.currentContext;
        if (target != null) Scrollable.ensureVisible(target);
      });
    }
  }

  @override
  void dispose() {
    _focus.dispose();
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

  Widget _group(String title, List<Widget> children, {Key? key}) => Container(
    key: key,
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: context.colors.surface,
      borderRadius: BorderRadius.circular(22),
      boxShadow: [?context.colors.cardShadow],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final update = _result?.update;
    final controller = AppScope.of(context).themeController!;
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: _loaded
          ? SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _group('外观', [
                    ListenableBuilder(
                      listenable: controller,
                      builder: (context, _) {
                        final times = sunTimes(
                          beijingDateOf(controller.clock()),
                        );
                        final schedule =
                            '${formatBeijingHm(times.sunriseUtc)} 日出 / ${formatBeijingHm(times.sunsetUtc)} 日落';
                        final light = controller.brightness == Brightness.light;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SegmentedButton<AppThemeMode>(
                              showSelectedIcon: false,
                              segments: const [
                                ButtonSegment(
                                  value: AppThemeMode.auto,
                                  label: Text('自动'),
                                ),
                                ButtonSegment(
                                  value: AppThemeMode.light,
                                  label: Text('浅色'),
                                ),
                                ButtonSegment(
                                  value: AppThemeMode.dark,
                                  label: Text('深色'),
                                ),
                              ],
                              selected: {controller.mode},
                              onSelectionChanged: (v) =>
                                  controller.setMode(v.single),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              controller.mode == AppThemeMode.auto
                                  ? '按北京日出日落自动切换 · 今日 $schedule\n当前生效：${light ? "浅色（白天）" : "深色（夜间）"}'
                                  : '当前已手动固定为${light ? "浅色" : "深色"}（优先于自动切换） · 今日北京 $schedule',
                              style: TextStyle(
                                color: context.colors.textSecondary,
                                height: 1.5,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ]),
                  _group('服务器', [
                    TextField(
                      controller: _urlCtrl,
                      focusNode: _focus,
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
                                  (r) =>
                                      r.checkServerHealth(_urlCtrl.text.trim()),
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
                  ], key: _serverKey),
                  _group('使用说明', [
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
                  ]),
                  Container(
                    key: _dataKey,
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: context.colors.surface,
                      borderRadius: BorderRadius.circular(22),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          '数据与更新状态',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 10),
                        if (_result case final result?) ...[
                          DataOverview(result: result, now: AppClock.now()),
                          TextButton(
                            onPressed: () {
                              Scrollable.ensureVisible(
                                _serverKey.currentContext!,
                                duration: const Duration(milliseconds: 300),
                              );
                              _focus.requestFocus();
                            },
                            child: const Text('检查服务器 IP'),
                          ),
                        ],
                        const Divider(),
                        const Text(
                          '自动更新状态',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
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
                        ],
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _perform((r) async {
                                      final result = await r.load();
                                      if (mounted) {
                                        setState(() => _result = result);
                                      }
                                      return result.problems.isEmpty
                                          ? '已刷新 Mac 数据'
                                          : result.problems.join(' · ');
                                    }),
                              child: const Text('立即刷新数据'),
                            ),
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _perform(
                                      (r) => r.triggerRemoteUpdate(),
                                    ),
                              child: const Text('通知 Mac 立即抓取'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  const SizedBox(height: 18),
                  Text(
                    '当前版本  $appVersionName (build $appBuildNumber)',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: context.colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
