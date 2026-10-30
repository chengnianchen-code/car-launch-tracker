/// 可注入的"今天"，便于测试固定日期（日历、阶段计算、排序都基于它）。
class AppClock {
  AppClock._();

  static DateTime Function() now = DateTime.now;
}
