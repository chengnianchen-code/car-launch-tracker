import 'package:flutter/material.dart';

import '../repository/settings_store.dart';
import '../repository/car_repository.dart';
import '../app_clock.dart';
import '../theme/sun_calculator.dart';
import '../theme/theme_controller.dart';
import 'widgets/data_status.dart';
import 'app_scope.dart';
import 'theme.dart';

/// 设置页：公网主备源与自定义地址。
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
    if (!SettingsStore.isValidServer(url)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('地址应以 http:// 或 https:// 开头')),
      );
      return;
    }
    await AppScope.of(context).settings.setDataUrl(url);
    if (!mounted) return;
    setState(() {
      _diagnosis = null;
      _urlCtrl.text = SettingsStore.normalizeServer(url);
    });
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已保存，返回首页自动刷新')));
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
                  _group('数据源设置', [
                    TextField(
                      controller: _urlCtrl,
                      focusNode: _focus,
                      keyboardType: TextInputType.url,
                      decoration: InputDecoration(
                        hintText: SettingsStore.defaultDataUrl,
                        labelText: '自定义数据源地址',
                        helperText: '支持根地址或完整的 cars.json 链接',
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
                              : () => _perform((r) async {
                                  final value = _urlCtrl.text.trim();
                                  if (await AppScope.of(context)
                                          .networkStatusCheck() ==
                                      false) {
                                    return '连接失败：当前无网络连接';
                                  }
                                  return r.checkServerHealth(value);
                                }, diagnosis: true),
                          child: const Text('测试连接'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () {
                                  _urlCtrl.text = SettingsStore.defaultDataUrl;
                                  _save();
                                },
                          child: const Text('恢复默认'),
                        ),
                      ],
                    ),
                    if (_diagnosis != null) Text(_diagnosis!),
                  ], key: _serverKey),
                  _group('使用说明', [
                    Text(
                      '1. 启动时自动从公网更新，支持 Wi-Fi 和移动网络。距上次成功更新超过 5 分钟，回到前台会再次刷新。\n'
                      '2. 断网或更新失败时，显示本地缓存与内置快照中较新的一份。\n'
                      '3. 保存自定义地址后会优先尝试该地址。点“恢复默认”即可切回公网主备源。\n'
                      '4. 手动编辑的字段和新增车辆会保留。',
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
                            child: const Text('数据源设置'),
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
                          if (update.failedSources.isEmpty &&
                              update.state != 'partial')
                            Text(update.failed ? '本次未取得异常来源清单' : '全部数据源正常'),
                          if (update.names.isNotEmpty)
                            Text('新增车型  ${update.names.join("、")}'),
                        ],
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: _busy
                                  ? null
                                  : () => _perform((r) async {
                                      final online = await AppScope.of(context)
                                          .networkStatusCheck();
                                      final result = await r.load(
                                        hasNetwork: online,
                                      );
                                      if (mounted) {
                                        setState(() => _result = result);
                                      }
                                      return result.problems.isEmpty
                                          ? '已刷新在线数据'
                                          : result.problems.join(' · ');
                                    }),
                              child: const Text('立即刷新数据'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  DataVersion(_result),
                ],
              ),
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
