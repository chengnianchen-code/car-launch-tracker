import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../repository/car_repository.dart';
import '../repository/settings_store.dart';

/// 图片加载器工厂：UI 层统一从这里取 ImageProvider。
/// 真机用 NetworkImage；测试里注入本地 fixture 或占位实现。
typedef ImageProviderFactory = ImageProvider Function(String url);

/// 默认实现：网络图。
ImageProvider defaultImageProviderFactory(String url) => NetworkImage(url);

/// 打开外部链接的回调：真机用 url_launcher（外部浏览器）；
/// 测试里注入 fake 记录 URL，避免平台通道。
typedef UrlLauncher = Future<bool> Function(Uri uri);

/// 默认实现：系统外部浏览器打开（LaunchMode.externalApplication）。
Future<bool> defaultUrlLauncher(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

/// 应用级依赖容器（仓库、设置、图片工厂、外链启动器），向下传递。
class AppScope extends InheritedWidget {
  const AppScope({
    super.key,
    required this.repository,
    required this.settings,
    required this.imageProviderFactory,
    this.urlLauncher = defaultUrlLauncher,
    required super.child,
  });

  final CarRepository repository;
  final SettingsStore settings;
  final ImageProviderFactory imageProviderFactory;
  final UrlLauncher urlLauncher;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope not found in widget tree');
    return scope!;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      repository != oldWidget.repository ||
      settings != oldWidget.settings ||
      imageProviderFactory != oldWidget.imageProviderFactory ||
      urlLauncher != oldWidget.urlLauncher;
}
