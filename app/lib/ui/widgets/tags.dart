import 'package:flutter/material.dart';

import '../../models/car.dart';
import '../../models/stage.dart';
import '../theme.dart';

/// 阶段徽标（已上工信部 / 官图发布 / 预热中 / 发布会 / 预售中 / 已上市 / 已开售）。
class StageBadge extends StatelessWidget {
  const StageBadge({super.key, required this.stage, this.small = false});

  final String? stage;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.stageColor(stage);
    final label = stage == null ? '阶段未知' : LaunchStages.stageLabel(stage!);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: small ? 6 : 8,
        vertical: small ? 1.5 : 2.5,
      ),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.45), width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: small ? 9.5 : 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// 能源徽标（统一组件，卡片/详情页通用）：
/// - 纯电（bev，含燃料电池）= 绿，小字"燃料电池"（fcev）；
/// - 混动（hybrid）= 蓝，小字"插混"（phev）/"增程"（reev/erev）；
/// - 燃油（ice）= 红；混动统一蓝色；
/// - 未知（null，含旧 nev 推不出）= 灰"待确认"。
class EnergyBadge extends StatelessWidget {
  const EnergyBadge({super.key, required this.energyType, this.subType});

  /// 能源三分类；旧版 `nev` 在组件内部按 sub_type 归一化。
  final String? energyType;
  final String? subType;

  @override
  Widget build(BuildContext context) {
    final kind = normalizeEnergyType(energyType, subType);
    final (color, label) = switch (kind) {
      'bev' => (context.colors.nevColor, '纯电'),
      'hybrid' => (context.colors.hybridColor, '混动'),
      'ice' => (context.colors.iceColor, '燃油'),
      _ => (context.colors.unknownEnergyColor, '待确认'),
    };
    // 细分小字：与主标签重复的不显示
    final subLabel = switch (subType) {
      'fcev' => '燃料电池',
      'phev' => '插混',
      'reev' || 'erev' => '增程',
      'hev' => '油电混动',
      'mhev' => '轻混',
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5), width: 0.8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          if (subLabel != null) ...[
            const SizedBox(width: 4),
            Text(
              subLabel,
              style: TextStyle(
                color: color.withValues(alpha: 0.85),
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 来源标签（工信部 / 汽车之家 / 懂车帝 / 手动）。
class SourceTag extends StatelessWidget {
  const SourceTag({super.key, required this.source});

  final String source;

  @override
  Widget build(BuildContext context) {
    final manual = source == 'manual';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: manual
            ? context.colors.accent.withValues(alpha: 0.14)
            : context.colors.surfaceHi,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        LaunchStages.sourceName(source),
        style: TextStyle(
          color: manual ? context.colors.accent : context.colors.textSecondary,
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

/// "待确认"标签（日期为推测/未确认）。
class UnconfirmedTag extends StatelessWidget {
  const UnconfirmedTag({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: context.colors.yellow.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: context.colors.yellow.withValues(alpha: 0.4),
          width: 0.8,
        ),
      ),
      child: Text(
        '待确认',
        style: TextStyle(
          color: context.colors.yellow,
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
