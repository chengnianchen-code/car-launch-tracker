import 'dart:convert';

import 'package:flutter/services.dart';

import 'car.dart';

/// 工信部批次车辆排序使用的品牌名次表。
class BrandRank {
  BrandRank._({
    required this.newForceOrder,
    required this.newForceBrands,
    required this.manufacturers,
  });

  final List<String> newForceOrder;
  final Map<String, List<String>> newForceBrands;
  final List<ManufacturerRank> manufacturers;

  static Future<BrandRank> load([AssetBundle? bundle]) async {
    final source = await (bundle ?? rootBundle)
        .loadString('assets/rank/brand_rank.json');
    return BrandRank.fromJson(jsonDecode(source) as Map<String, dynamic>);
  }

  factory BrandRank.fromJson(Map<String, dynamic> json) {
    final forceBrands = <String, List<String>>{};
    (json['new_force_brands'] as Map<String, dynamic>).forEach((key, value) {
      forceBrands[key] = (value as List).cast<String>();
    });
    final manufacturers = (json['manufacturers'] as List)
        .cast<Map<String, dynamic>>()
        .map(ManufacturerRank.fromJson)
        .toList();
    return BrandRank._(
      newForceOrder: (json['new_force_order'] as List).cast<String>(),
      newForceBrands: forceBrands,
      manufacturers: manufacturers,
    );
  }

  static String normalizeBrand(String brand) => brand
      .replaceAll(RegExp(r'[（(][^）)]*[）)]'), '')
      .replaceAll(RegExp(r'\s+'), '');

  /// 返回品牌组次序：新势力顺序优先，其余按厂商 rank，未知最后。
  int groupOrder(String? rawBrand) {
    final brand = normalizeBrand(rawBrand ?? '');
    if (brand.isEmpty) return 1 << 30;
    for (var i = 0; i < newForceOrder.length; i++) {
      final aliases = newForceBrands[newForceOrder[i]] ?? const [];
      if (_matches(brand, aliases)) return i;
    }
    for (final manufacturer in manufacturers) {
      if (_matches(brand, manufacturer.brands)) {
        return newForceOrder.length + manufacturer.rank;
      }
    }
    return 1 << 30;
  }

  int compareCars(Car a, Car b) {
    final brandA = a.miit?.brand ?? a.brand ?? '';
    final brandB = b.miit?.brand ?? b.brand ?? '';
    var result = groupOrder(brandA).compareTo(groupOrder(brandB));
    if (result != 0) return result;
    result = normalizeBrand(brandA).compareTo(normalizeBrand(brandB));
    if (result != 0) return result;
    result = a.name.compareTo(b.name);
    return result != 0 ? result : a.id.compareTo(b.id);
  }

  static bool _matches(String brand, List<String> aliases) {
    final normalizedAliases = aliases.map(normalizeBrand).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return normalizedAliases.any(
      (alias) => brand == alias || brand.startsWith(alias),
    );
  }
}

class ManufacturerRank {
  const ManufacturerRank(this.rank, this.brands);

  final int rank;
  final List<String> brands;

  factory ManufacturerRank.fromJson(Map<String, dynamic> json) => ManufacturerRank(
        json['rank'] as int,
        (json['brands'] as List).cast<String>(),
      );
}
