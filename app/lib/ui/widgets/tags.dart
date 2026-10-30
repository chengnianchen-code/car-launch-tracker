import 'package:flutter/material.dart';

import '../../models/stage.dart';
import '../theme.dart';

/// 阶段徽标（已上工信部 / 官图发布 / 预热中 / 发布会 / 预售中 / 已上市 / 已开售）。
class StageBadge extends StatelessWidget {
  const StageBadge({super.key, required this.stage, this.small = false});

  final String? stage;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final color = AppTheme.stageColor(stage);
    final label = stage == null ? '阶段未知' : LaunchStages.stageLabel(stage!);
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: small ? 6 : 8, vertical: small ? 1.5 : 2.5),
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
            ? AppTheme.accent.withValues(alpha: 0.14)
            : AppTheme.surfaceHi,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        LaunchStages.sourceName(source),
        style: TextStyle(
          color: manual ? AppTheme.accent : AppTheme.textSecondary,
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
        color: const Color(0xFFFFD60A).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
            color: const Color(0xFFFFD60A).withValues(alpha: 0.4),
            width: 0.8),
      ),
      child: const Text(
        '待确认',
        style: TextStyle(
          color: Color(0xFFFFD60A),
          fontSize: 10,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
