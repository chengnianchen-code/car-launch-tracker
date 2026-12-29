import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('保留完整路径、去掉文件名与多余的斜杠', () {
    for (final base in SettingsStore.defaultPublicServers) {
      for (final suffix in [
        '/',
        '/cars.json',
        '//status.json///',
        '/cars.json?x=1',
      ]) {
        expect(SettingsStore.normalizeServer('$base$suffix'), base);
      }
      expect(
        CarRepository.resolveRelativeUrl(base, '/images/miit/a.jpg'),
        '$base/images/miit/a.jpg',
      );
    }
    expect(SettingsStore.isValidServer('httpx://broken'), isFalse);
    expect(SettingsStore.isLan('https://cdn.jsdelivr.net'), isFalse);
    expect(SettingsStore.isLan('http://10.1.1.9:8787'), isTrue);
  });

  test('自定义地址优先，默认模式只记住公网源，按顺序去重', () {
    const custom = 'http://10.0.0.3:8787';
    const backups = SettingsStore.defaultPublicServers;
    expect(SettingsStore.candidateServers(lastGood: custom), backups);
    expect(SettingsStore.candidateServers(lastGood: backups[1]), [
      backups[1],
      backups.first,
      ...backups.skip(2),
    ]);
    expect(
      SettingsStore.candidateServers(customUrl: custom, lastGood: backups.last),
      [custom, backups.last, ...backups.take(3)],
    );
    expect(
      SettingsStore.candidateServers(
        customUrl: custom,
        lastGood: '$custom/cars.json',
      ),
      [custom, ...backups],
    );
  });

  test('升级只清理一次旧默认地址，允许手动切回', () async {
    for (final host in [
      '192.168.29.120',
      '192.168.29.119',
      'MacBook-Air-3.local',
    ]) {
      final url = 'http://$host:8787';
      SharedPreferences.setMockInitialValues({
        'data_url': '$url/cars.json',
        'last_good': url,
      });
      final settings = SettingsStore();
      expect(await settings.dataUrl(), SettingsStore.defaultDataUrl);
      expect(await settings.lastGood(), isNull);
      await settings.setDataUrl(url);
      expect(await SettingsStore().dataUrl(), url.toLowerCase());
    }
  });

  test('旧设置完整 cars.json URL 转换为服务器根地址', () async {
    SharedPreferences.setMockInitialValues({
      'data_url': 'http://10.0.0.8:8787/cars.json',
    });
    expect(await SettingsStore().dataUrl(), 'http://10.0.0.8:8787');
  });

  test('只有明确无网时跳过请求', () {
    expect(CarRepository.shouldAutoFetch([ConnectivityResult.wifi]), isTrue);
    expect(CarRepository.shouldAutoFetch([]), isTrue);
    expect(CarRepository.shouldAutoFetch([ConnectivityResult.mobile]), isTrue);
    expect(
      CarRepository.shouldAutoFetch([ConnectivityResult.ethernet]),
      isTrue,
    );
    expect(CarRepository.shouldAutoFetch([ConnectivityResult.none]), isFalse);
    final now = DateTime(2026, 10, 31, 12);
    expect(
      CarRepository.shouldAutoRefreshAfterResume(
        now.subtract(const Duration(minutes: 6)),
        now,
      ),
      isTrue,
    );
    expect(
      CarRepository.shouldAutoRefreshAfterResume(
        now.subtract(const Duration(minutes: 4)),
        now,
      ),
      isFalse,
    );
  });

  test('status.json 有缺项时显示横幅，无文件或 missing 为零时隐藏', () {
    expect(
      CarRepository.shouldShowMiitBanner({
        'miit_pending': {
          'batch': 412,
          'missing': 12,
          'helper_path': 'miit/helper.html',
        },
      }),
      isTrue,
    );
    expect(
      CarRepository.shouldShowMiitBanner({
        'miit_pending': {'batch': 412, 'missing': 12, 'helper_path': null},
      }),
      isFalse,
    );
    expect(CarRepository.shouldShowMiitBanner(null), isFalse);
    expect(
      CarRepository.shouldShowMiitBanner({
        'miit_pending': {'batch': 412, 'missing': 0},
      }),
      isFalse,
    );
  });

  test('相对图片和横幅链接拼接服务器根地址', () {
    expect(
      CarRepository.resolveRelativeUrl(
        'http://10.0.0.2:8787',
        'images/miit/a.jpg',
      ),
      'http://10.0.0.2:8787/images/miit/a.jpg',
    );
    expect(
      CarRepository.resolveRelativeUrl(
        'http://10.0.0.2:8787',
        '/miit/helper.html',
      ),
      'http://10.0.0.2:8787/miit/helper.html',
    );
  });

  test('更新时间转手机本地时间格式', () {
    final formatted = CarRepository.formatGeneratedAt(
      '2026-10-31T08:07:00+08:00',
    );
    expect(formatted, matches(RegExp(r'^\d{1,2}月\d{1,2}日 \d{2}:\d{2}$')));
    expect(formatted, '10月31日 08:07');
    expect(CarRepository.formatGeneratedAt('bad'), isNull);
  });
}
