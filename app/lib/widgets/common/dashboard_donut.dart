import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'dashboard_ui.dart';

const dashboardChartGreen = Color(0xFF247754);
const dashboardChartBlue = Color(0xFF22658F);
const dashboardChartGold = Color(0xFFAD6B16);
const dashboardChartTrack = Color(0xFFD9E5DC);

List<DashboardSlice> dashboardRatioSlices(
  double? fraction, {
  required String filled,
  required String remaining,
}) {
  if (fraction == null || !fraction.isFinite) return const [];
  final progress = fraction.clamp(0.0, 1.0);
  return [
    DashboardSlice(
      label: filled,
      amount: progress.toDouble(),
      color: dashboardChartGreen,
    ),
    DashboardSlice(
      label: remaining,
      amount: 1 - progress,
      color: dashboardChartTrack,
    ),
  ];
}

class DashboardSlice {
  const DashboardSlice({
    required this.label,
    required this.amount,
    required this.color,
    this.displayValue,
    this.onTap,
  });

  final String label;
  final double amount;
  final Color color;
  final String? displayValue;
  final VoidCallback? onTap;
}

class DashboardDonut extends StatelessWidget {
  const DashboardDonut({
    super.key,
    required this.title,
    required this.value,
    required this.actionLabel,
    required this.onTap,
    required this.segments,
    this.showLegend = true,
    this.legendBeside = false,
  });

  final String title;
  final String value;
  final String actionLabel;
  final VoidCallback onTap;
  final List<DashboardSlice> segments;
  final bool showLegend;
  final bool legendBeside;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ring = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 208),
        child: AspectRatio(
          aspectRatio: 1,
          child: CustomPaint(
            painter: _Ring(segments, colors.outlineVariant),
            child: Center(
              child: FractionallySizedBox(
                widthFactor: 0.77,
                child: Semantics(
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(40),
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onTap();
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 12,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              value,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                          ),
                          const SizedBox(height: 3),
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.primary,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 5,
                              ),
                              child: Text(
                                actionLabel,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: colors.onPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final legend = [
      for (final segment in segments) _LegendItem(segment: segment),
    ];
    return DashboardPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DashboardHeading(title),
          const SizedBox(height: 10),
          if (!showLegend || legend.isEmpty)
            ring
          else
            LayoutBuilder(
              builder: (context, constraints) {
                final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
                if (legendBeside && constraints.maxWidth >= 316 * scale) {
                  return Row(
                    spacing: 12,
                    children: [
                      Expanded(flex: 3, child: ring),
                      Expanded(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 8,
                          children: legend,
                        ),
                      ),
                    ],
                  );
                }

                return Column(
                  spacing: 8,
                  children: [
                    ring,
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 14,
                      runSpacing: 6,
                      children: legend,
                    ),
                  ],
                );
              },
            ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.segment});

  final DashboardSlice segment;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.bodySmall;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 9, color: segment.color),
        const SizedBox(width: 5),
        Flexible(child: Text(segment.label, style: text)),
        if (segment.displayValue case final String value) ...[
          const SizedBox(width: 5),
          Text(value, style: text?.copyWith(fontWeight: FontWeight.w800)),
        ],
      ],
    );
    return segment.onTap == null
        ? content
        : TextButton(onPressed: segment.onTap, child: content);
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.segments, this.track);

  final List<DashboardSlice> segments;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.shortestSide * 0.088;
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    final paint = Paint()
      ..color = track
      ..strokeWidth = strokeWidth
      ..style = PaintingStyle.stroke;
    canvas.drawCircle(center, radius, paint);

    final visible = segments.where(
      (slice) => slice.amount.isFinite && slice.amount > 0,
    );
    final total = visible.fold(0.0, (sum, slice) => sum + slice.amount);
    if (total == 0) return;

    final count = visible.length;
    var start = -math.pi / 2;
    for (final slice in visible) {
      final sweep = 2 * math.pi * slice.amount / total;
      final gap = count == 1 ? 0.0 : math.min(0.045, sweep * 0.2);
      paint.color = slice.color;
      canvas.drawArc(bounds, start + gap / 2, sweep - gap, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _Ring oldDelegate) =>
      oldDelegate.segments != segments || oldDelegate.track != track;
}
