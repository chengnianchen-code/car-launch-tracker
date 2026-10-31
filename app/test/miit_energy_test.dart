import 'package:flutter_test/flutter_test.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/ui/widgets/miit_car_card.dart';

Car _miitCar(String productName,
        {String energy = 'bev', String detail = '纯电动'}) =>
    Car.fromJson({
      'id': 'x',
      'brand': '问界',
      'model': 'SKE6522',
      'name': '问界 M8',
      'stage': 'miit',
      'timeline': [],
      'miit': {
        'batch': 410,
        'model_code': 'SKE6522',
        'product_name': productName,
        'brand': '问界',
        'company': '赛力斯汽车有限公司',
      },
      'params': {
        'energy_type': {'value': energy, 'source': 'miit'},
        'energy_detail': {'value': detail, 'source': 'miit'},
      },
    });

void main() {
  test('问界 M8 SKE6522：产品名称插电式增程 → 混动（增程），燃料类型一致', () {
    final car = _miitCar('插电式增程混合动力多用途乘用车');
    expect(car.energyType, 'hybrid');
    expect(car.energySubType, 'erev');
    expect(car.energyDetail, contains('增程'));
    final fuel = MiitCarCard.paramLines(car)
        .firstWhere((l) => l.$1 == '燃料类型')
        .$2;
    expect(fuel, isNot(contains('纯电')));
    expect(fuel, contains('增程'));
  });

  test('插电式混合动力 → 混动（插混）', () {
    final car = _miitCar('插电式混合动力多用途乘用车');
    expect(car.energyType, 'hybrid');
    expect(car.energySubType, 'phev');
    expect(car.energyDetail, '插电式混合动力');
  });

  test('纯电动产品名称不受影响', () {
    final car = _miitCar('纯电动多用途乘用车');
    expect(car.energyType, 'bev');
    expect(car.energyDetail, '纯电动');
  });
}
