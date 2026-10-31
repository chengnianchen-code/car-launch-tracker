import 'package:flutter/material.dart';
import '../models/car.dart';
import 'detail_screen.dart';
import 'motion/container_route.dart';

class DayListScreen extends StatelessWidget {
  const DayListScreen({super.key, required this.date, required this.cars});
  final DateTime date;
  final List<Car> cars;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text('${date.month}月${date.day}日 · ${cars.length}辆')),
    body: ListView.builder(
      itemCount: cars.length,
      itemBuilder: (context, index) => ListTile(
        title: Text(cars[index].name),
        subtitle: Text(cars[index].brand ?? ''),
        leading: const Icon(Icons.directions_car_outlined),
        onTap: () => Navigator.of(context).push(ContainerRoute<void>(
          context: context,
          builder: (_) => DetailScreen(car: cars[index]),
        )),
      ),
    ),
  );
}
