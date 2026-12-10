import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('服务器地址按发现、last_good、手填、默认回退并去重', () {
    expect(SettingsStore.candidateServers(
      lastGood: 'http://10.0.0.2:8787/cars.json', configured: 'http://10.0.0.3:8787/cars.json',
    ), [
      'http://MacBook-Air-3.local:8787', 'http://10.0.0.2:8787',
      'http://10.0.0.3:8787', 'http://192.168.29.120:8787',
    ]);
  });

  test('旧设置完整 cars.json URL 转换为服务器根地址', () async {
    SharedPreferences.setMockInitialValues({'data_url': 'http://10.0.0.8:8787/cars.json'});
    expect(await SettingsStore().dataUrl(), 'http://10.0.0.8:8787');
  });

  test('自动拉取仅在 Wi-Fi 或无法判断时触发', () {
    expect(CarRepository.shouldAutoFetch([ConnectivityResult.wifi]), isTrue);
    expect(CarRepository.shouldAutoFetch([]), isTrue);
    expect(CarRepository.shouldAutoFetch([ConnectivityResult.mobile]), isFalse);
    final now = DateTime(2026, 10, 31, 12);
    expect(CarRepository.shouldAutoRefreshAfterResume(now.subtract(const Duration(minutes: 6)), now), isTrue);
    expect(CarRepository.shouldAutoRefreshAfterResume(now.subtract(const Duration(minutes: 4)), now), isFalse);
  });

  test('status.json 有缺项时显示横幅，无文件或 missing 为零时隐藏', () {
    expect(CarRepository.shouldShowMiitBanner({'miit_pending': {'batch': 412, 'missing': 12}}), isTrue);
    expect(CarRepository.shouldShowMiitBanner(null), isFalse);
    expect(CarRepository.shouldShowMiitBanner({'miit_pending': {'batch': 412, 'missing': 0}}), isFalse);
  });

  test('相对图片和横幅链接拼接服务器根地址', () {
    expect(CarRepository.resolveRelativeUrl('http://10.0.0.2:8787', 'images/miit/a.jpg'), 'http://10.0.0.2:8787/images/miit/a.jpg');
    expect(CarRepository.resolveRelativeUrl('http://10.0.0.2:8787', '/miit/helper.html'), 'http://10.0.0.2:8787/miit/helper.html');
  });

  test('更新时间转手机本地时间格式', () {
    final formatted = CarRepository.formatGeneratedAt('2026-10-31T08:07:00+08:00');
    expect(formatted, matches(RegExp(r'^\d{1,2}月\d{1,2}日 \d{2}:\d{2}$')));
    expect(formatted, '10月31日 08:07');
    expect(CarRepository.formatGeneratedAt('bad'), isNull);
  });
}
