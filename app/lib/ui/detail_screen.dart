import 'package:flutter/material.dart';

import '../app_clock.dart';
import '../models/car.dart';
import '../models/stage.dart';
import 'app_scope.dart';
import 'edit_screen.dart';
import 'theme.dart';
import 'widgets/car_image.dart';
import 'widgets/tags.dart';

/// 详情页：大图（Hero）+ 车名/品牌/阶段 + 功能亮点 + 宣发时间线。
class DetailScreen extends StatefulWidget {
  const DetailScreen({super.key, required this.car});

  final Car car;

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  Car? _car;

  @override
  void initState() {
    super.initState();
    _car = widget.car;
  }

  /// 编辑保存后重新从仓库取该车（合并手动修改后的最新状态）。
  Future<void> _reload() async {
    final repository = AppScope.of(context).repository;
    final result = await repository.load(refreshFromRemote: false);
    if (!mounted) return;
    Car? found;
    for (final c in result.cars) {
      if (c.id == widget.car.id) {
        found = c;
        break;
      }
    }
    if (found != null) setState(() => _car = found);
  }

  Future<void> _openEdit() async {
    final car = _car;
    if (car == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(builder: (_) => EditScreen(car: car)),
    );
    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final car = _car;
    if (car == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final today = AppClock.now();
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 244,
            backgroundColor: AppTheme.bg,
            actions: [
              IconButton(
                tooltip: '编辑',
                onPressed: _openEdit,
                icon: const Icon(Icons.edit_outlined, size: 21),
              ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Hero(
                tag: 'car-image-${car.id}',
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CarImage(car: car),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xB30B0C0E)],
                          stops: [0.55, 1],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    car.name,
                    style: const TextStyle(
                      color: AppTheme.textPrimary,
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      StageBadge(stage: car.stage),
                      if (car.brand != null && car.brand!.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Text(
                          car.brand!,
                          style: const TextStyle(
                              color: AppTheme.textSecondary, fontSize: 13.5),
                        ),
                      ],
                      const Spacer(),
                      if (car.fieldSources['name']?.source == 'manual' ||
                          car.id.startsWith('manual-'))
                        const SourceTag(source: 'manual'),
                    ],
                  ),
                  if (car.specs != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      [
                        if (car.specs!.company != null) car.specs!.company!,
                        if (car.specs!.vehicleType != null)
                          car.specs!.vehicleType!,
                        if (CarImagePlaceholder.miitBatch(car) != null)
                          CarImagePlaceholder.miitBatch(car)!,
                      ].join(' · '),
                      style: const TextStyle(
                          color: AppTheme.textTertiary, fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(child: _buildHighlights(car)),
          SliverToBoxAdapter(child: _buildTimeline(car, today)),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 10),
      child: Text(
        title,
        style: const TextStyle(
          color: AppTheme.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  Widget _buildHighlights(Car car) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('功能亮点'),
        if (car.highlights.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              '暂无亮点记录',
              style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
            ),
          )
        else
          for (final h in car.highlights)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            h.title,
                            style: const TextStyle(
                              color: AppTheme.textPrimary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (h.detail != null && h.detail!.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              h.detail!,
                              style: const TextStyle(
                                color: AppTheme.textSecondary,
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    SourceTag(source: h.source),
                  ],
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildTimeline(Car car, DateTime today) {
    final events = car.timeline;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionHeader('宣发时间线'),
        if (events.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 18),
            child: Text(
              '暂无时间线记录',
              style: TextStyle(color: AppTheme.textTertiary, fontSize: 13),
            ),
          )
        else
          for (var i = 0; i < events.length; i++)
            _TimelineRow(
              event: events[i],
              happened: isHappened(events[i], today),
              isLast: i == events.length - 1,
            ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  const _TimelineRow({
    required this.event,
    required this.happened,
    required this.isLast,
  });

  final TimelineEvent event;
  final bool happened;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = happened
        ? AppTheme.stageColor(event.type)
        : AppTheme.textTertiary;
    final dateText = event.dateText ??
        (event.date != null ? formatDateCn(event.date!) : '日期未定');
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 44,
            child: Column(
              children: [
                const SizedBox(height: 2),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: happened ? color : Colors.transparent,
                    border: Border.all(
                      color: happened ? color : AppTheme.textTertiary,
                      width: 2,
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      color: AppTheme.border,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(right: 16, bottom: 10),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          LaunchStages.typeLabel(event.type),
                          style: TextStyle(
                            color: happened
                                ? color
                                : AppTheme.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (!event.confirmed) ...[
                          const SizedBox(width: 7),
                          const UnconfirmedTag(),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      dateText,
                      style: const TextStyle(
                        color: AppTheme.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    if (event.note != null && event.note!.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        event.note!,
                        style: const TextStyle(
                          color: AppTheme.textTertiary,
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        SourceTag(source: event.source),
                        const SizedBox(width: 8),
                        Text(
                          happened ? '已发生' : '未发生',
                          style: const TextStyle(
                            color: AppTheme.textTertiary,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
