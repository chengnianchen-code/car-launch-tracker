// 能源徽标测试（统一组件）：三种能源标识 + 待确认 + 旧 nev 映射。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_launch_tracker/ui/theme.dart';
import 'package:car_launch_tracker/ui/widgets/tags.dart';

Future<void> pumpBadge(
  WidgetTester tester,
  String? energyType, {
  String? subType,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: EnergyBadge(energyType: energyType, subType: subType),
      ),
    ),
  );
}

Color? _textColor(WidgetTester tester, String label) =>
    tester.widget<Text>(find.text(label)).style?.color;

void main() {
  testWidgets('纯电（bev）：绿色"纯电"，纯电细分不重复显示', (tester) async {
    await pumpBadge(tester, 'bev', subType: 'bev');
    expect(find.text('纯电'), findsOneWidget);
    expect(_textColor(tester, '纯电'), AppTheme.nevColor);
  });

  testWidgets('燃料电池（bev+fcev）：绿色"纯电" + 小字"燃料电池"', (tester) async {
    await pumpBadge(tester, 'bev', subType: 'fcev');
    expect(find.text('纯电'), findsOneWidget);
    expect(find.text('燃料电池'), findsOneWidget);
    expect(_textColor(tester, '纯电'), AppTheme.nevColor);
  });

  testWidgets('混动（hybrid+phev）：蓝色"混动" + 小字"插混"', (tester) async {
    await pumpBadge(tester, 'hybrid', subType: 'phev');
    expect(find.text('混动'), findsOneWidget);
    expect(find.text('插混'), findsOneWidget);
    expect(_textColor(tester, '混动'), AppTheme.hybridColor);
  });

  testWidgets('增程（hybrid+reev/erev）：小字"增程"', (tester) async {
    await pumpBadge(tester, 'hybrid', subType: 'reev');
    expect(find.text('增程'), findsOneWidget);
    await pumpBadge(tester, 'hybrid', subType: 'erev');
    expect(find.text('增程'), findsOneWidget);
  });

  testWidgets('燃油（ice）：红色"燃油"，无细分小字', (tester) async {
    await pumpBadge(tester, 'ice');
    expect(find.text('燃油'), findsOneWidget);
    expect(_textColor(tester, '燃油'), AppTheme.iceColor);
    expect(find.text('油电混合'), findsNothing);
  });

  testWidgets('油电混合（ice+hev）：蓝色"混动" + 小字"油电混动"', (tester) async {
    await pumpBadge(tester, 'ice', subType: 'hev');
    expect(find.text('混动'), findsOneWidget);
    expect(find.text('油电混动'), findsOneWidget);
    expect(_textColor(tester, '混动'), AppTheme.hybridColor);
  });

  testWidgets('未知（null）：灰色"待确认"', (tester) async {
    await pumpBadge(tester, null);
    expect(find.text('待确认'), findsOneWidget);
    expect(_textColor(tester, '待确认'), AppTheme.unknownEnergyColor);
  });

  testWidgets('旧 nev 映射：bev/phev → 纯电/混动；推不出 → 待确认', (tester) async {
    await pumpBadge(tester, 'nev', subType: 'bev');
    expect(find.text('纯电'), findsOneWidget);
    await pumpBadge(tester, 'nev', subType: 'fcev');
    expect(find.text('纯电'), findsOneWidget);
    await pumpBadge(tester, 'nev', subType: 'phev');
    expect(find.text('混动'), findsOneWidget);
    await pumpBadge(tester, 'nev', subType: 'reev');
    expect(find.text('混动'), findsOneWidget);
    await pumpBadge(tester, 'nev');
    expect(find.text('待确认'), findsOneWidget);
  });
}
