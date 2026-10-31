import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'repository/car_repository.dart';
import 'repository/settings_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = SettingsStore();
  final repository = CarRepository(settings: settings);
  runApp(CarLaunchApp(settings: settings, repository: repository));
}

/// App 根组件。[fontFamily]、[imageProviderFactory]、[home]
/// 供测试注入（截图测试注入中文字体与本地图片）。
class CarLaunchApp extends StatelessWidget {
  const CarLaunchApp({
    super.key,
    required this.repository,
    required this.settings,
    this.imageProviderFactory = defaultImageProviderFactory,
    this.urlLauncher = defaultUrlLauncher,
    this.wifiStatusCheck = defaultWifiStatusCheck,
    this.fontFamily,
    this.home,
  });

  final CarRepository repository;
  final SettingsStore settings;
  final ImageProviderFactory imageProviderFactory;
  final UrlLauncher urlLauncher;
  final WifiStatusCheck wifiStatusCheck;
  final String? fontFamily;
  final Widget? home;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      repository: repository,
      settings: settings,
      imageProviderFactory: imageProviderFactory,
      urlLauncher: urlLauncher,
      wifiStatusCheck: wifiStatusCheck,
      child: MaterialApp(
        title: '新车宣发',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.dark(fontFamily: fontFamily),
        locale: const Locale('zh', 'CN'),
        supportedLocales: const [Locale('zh', 'CN')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home ?? const HomeScreen(),
      ),
    );
  }
}
