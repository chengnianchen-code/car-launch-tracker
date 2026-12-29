import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'repository/car_repository.dart';
import 'repository/settings_store.dart';

import 'package:flutter/services.dart';

import 'theme/theme_controller.dart';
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
class CarLaunchApp extends StatefulWidget {
  const CarLaunchApp({
    super.key,
    required this.repository,
    required this.settings,
    this.imageProviderFactory = defaultImageProviderFactory,
    this.urlLauncher = defaultUrlLauncher,
    this.networkStatusCheck = defaultNetworkStatusCheck,
    this.fontFamily,
    this.home,
  });

  final CarRepository repository;
  final SettingsStore settings;
  final ImageProviderFactory imageProviderFactory;
  final UrlLauncher urlLauncher;
  final NetworkStatusCheck networkStatusCheck;
  final String? fontFamily;
  final Widget? home;

  @override
  State<CarLaunchApp> createState() => _CarLaunchAppState();
}

class _CarLaunchAppState extends State<CarLaunchApp>
    with WidgetsBindingObserver {
  late final controller = ThemeController(widget.settings);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    controller.load();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) controller.reEvaluate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => AppScope(
        themeController: controller,
        repository: widget.repository,
        settings: widget.settings,
        imageProviderFactory: widget.imageProviderFactory,
        urlLauncher: widget.urlLauncher,
        networkStatusCheck: widget.networkStatusCheck,
        child: MaterialApp(
          title: '新车宣发',
          debugShowCheckedModeBanner: false,
          themeMode: controller.brightness == Brightness.light
              ? ThemeMode.light
              : ThemeMode.dark,
          themeAnimationDuration: Duration.zero,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: context.colors.overlay,
            child: child!,
          ),
          darkTheme: AppTheme.dark(fontFamily: widget.fontFamily),
          theme: AppTheme.light(fontFamily: widget.fontFamily),
          locale: const Locale('zh', 'CN'),
          supportedLocales: const [Locale('zh', 'CN')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: widget.home ?? const HomeScreen(),
        ),
      ),
    );
  }
}
