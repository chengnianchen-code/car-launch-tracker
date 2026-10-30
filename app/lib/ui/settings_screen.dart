import 'package:flutter/material.dart';

import '../repository/settings_store.dart';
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: _loaded
          ? ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text(
                  '数据源地址',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlCtrl,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    hintText: 'http://192.168.29.119:8787/cars.json',
                    helperText: 'App 启动和下拉刷新时从这里拉取 cars.json',
                    helperStyle: TextStyle(
                      color: AppTheme.textTertiary,
                      fontSize: 11.5,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    FilledButton(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppTheme.accent,
                        foregroundColor: Colors.white,
                      ),
                      child: const Text('保存'),
                    ),
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: () => setState(
                        () => _urlCtrl.text = SettingsStore.defaultDataUrl,
                      ),
                      child: const Text('恢复默认'),
                    ),
                  ],
                ),
                const SizedBox(height: 28),
                const Text(
                  '使用说明',
                  style: TextStyle(
                    color: AppTheme.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  '1. 在 Mac 上运行 ./serve.sh，会打印手机应填的地址\n'
                  '（形如 http://192.168.x.x:8787/cars.json）；\n'
                  '2. 手机与 Mac 连同一个 Wi-Fi；\n'
                  '3. 拉不到远程数据时，自动用上次缓存；\n'
                  '    都没有时用 App 内置快照；\n'
                  '4. 手动改过的字段和手动新增的车不会被刷新覆盖。',
                  style: TextStyle(
                    color: AppTheme.textSecondary,
                    fontSize: 13,
                    height: 1.7,
                  ),
                ),
              ],
            )
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
