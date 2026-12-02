import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/tap_vibration_settings.dart';

import '../../core/utils/formatters.dart';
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

List<DashboardSlice> dashboardPaymentSlices(Object? today, Object? month) {
  if (today == null || month == null) return const [];
  final paidToday = Formatters.toDouble(today);
  final paidEarlier = Formatters.toDouble(month) - paidToday;
  if (paidToday < 0 || paidEarlier < 0) return const [];
  return [
    DashboardSlice(
      label: 'Today',
      amount: paidToday,
      displayValue: Formatters.compactCurrency(paidToday),
      color: dashboardChartBlue,
    ),
    DashboardSlice(
      label: 'Earlier',
      amount: paidEarlier,
      displayValue: Formatters.compactCurrency(paidEarlier),
      color: dashboardChartGreen,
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
    this.footer,
  });

  final String title;
  final String value;
  final String actionLabel;
  final VoidCallback onTap;
  final List<DashboardSlice> segments;
  final bool showLegend;
  final bool legendBeside;
  final Widget? footer;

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
                      nonAndroidTapFeedback(HapticFeedback.selectionClick);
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

class DashboardChartPair extends StatelessWidget {
  const DashboardChartPair({
    super.key,
    required this.primary,
    required this.secondary,
  });

  final DashboardDonut primary;
  final DashboardDonut secondary;

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final paired = constraints.maxWidth >= 270 && scale <= 1.45;
        final width = paired
            ? (constraints.maxWidth - gap) / 2
            : constraints.maxWidth;
        final legendBeside = width - 18 >= 131 * scale;
        final charts = [
          SizedBox(
            width: width,
            child: _CompactChart(chart: primary, legendBeside: legendBeside),
          ),
          SizedBox(
            width: width,
            child: _CompactChart(
              chart: secondary,
              legendBeside: legendBeside,
              rotates: true,
            ),
          ),
        ];
        return paired
            ? IntrinsicHeight(
                child: Row(
                  spacing: gap,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: charts,
                ),
              )
            : Column(spacing: gap, children: charts);
      },
    );
  }
}

class _CompactChart extends StatefulWidget {
  const _CompactChart({
    required this.chart,
    required this.legendBeside,
    this.rotates = false,
  });

  final DashboardDonut chart;
  final bool legendBeside;
  final bool rotates;

  @override
  State<_CompactChart> createState() => _CompactChartState();
}

class _CompactChartState extends State<_CompactChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
  );
  bool _paused = false;

  bool get _canRotate =>
      widget.rotates &&
      widget.chart.segments.any((slice) => slice.amount > 0) &&
      !MediaQuery.disableAnimationsOf(context);

  void _syncRotation() {
    if (_canRotate && !_paused) {
      if (!_rotation.isAnimating) _rotation.repeat();
    } else if (_rotation.isAnimating) {
      _rotation.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRotation();
  }

  @override
  void didUpdateWidget(covariant _CompactChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRotation();
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final chart = widget.chart;
    final typography = Theme.of(context).textTheme;
    final heading = typography.titleSmall?.copyWith(
      color: dashboardForest,
      fontWeight: FontWeight.w800,
      height: 1.1,
    );
    final amount = typography.titleMedium?.copyWith(
      color: dashboardForest,
      fontWeight: FontWeight.w800,
    );
    final hasLegend = chart.showLegend && chart.segments.isNotEmpty;
    final ring = SizedBox.square(
      dimension: 76,
      child: CustomPaint(
        painter: _Ring(
          chart.segments,
          dashboardChartTrack,
          rotation: widget.rotates ? _rotation : null,
          thickness: .11,
        ),
        child: Center(
          child: Tooltip(
            message: chart.actionLabel,
            child: InkWell(
              onTap: () {
                nonAndroidTapFeedback(HapticFeedback.selectionClick);
                chart.onTap();
              },
              customBorder: const CircleBorder(),
              child: SizedBox.square(
                dimension: 59,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(chart.value, style: amount),
                        ),
                      ),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        color: dashboardChartGreen,
                        size: 14,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final legend = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        for (final slice in chart.segments) _CompactLegend(slice: slice),
      ],
    );

    return DashboardPanel(
      padding: const EdgeInsets.fromLTRB(9, 5, 9, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 5,
        children: [
          SizedBox(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 42),
              child: Row(
                children: [
                  Expanded(child: Text(chart.title, style: heading)),
                  if (_canRotate)
                    IconButton(
                      tooltip: _paused
                          ? 'Play chart rotation'
                          : 'Pause chart rotation',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 36,
                        height: 42,
                      ),
                      iconSize: 19,
                      color: dashboardForest,
                      icon: Icon(
                        _paused
                            ? Icons.play_circle_outline
                            : Icons.pause_circle_outline,
                      ),
                      onPressed: () {
                        setState(() => _paused = !_paused);
                        _syncRotation();
                      },
                    ),
                ],
              ),
            ),
          ),
          if (hasLegend && widget.legendBeside)
            Row(
              spacing: 6,
              children: [
                ring,
                Expanded(child: legend),
              ],
            )
          else
            Column(spacing: 7, children: [ring, if (hasLegend) legend]),
          if (chart.footer case final Widget footer) footer,
        ],
      ),
    );
  }
}

class _CompactLegend extends StatelessWidget {
  const _CompactLegend({required this.slice});

  final DashboardSlice slice;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: dashboardForest, height: 1.15);
    final label = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Icon(Icons.square_rounded, size: 7, color: slice.color),
        ),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: slice.label,
              children: [
                if (slice.displayValue case final String value)
                  TextSpan(
                    text: ' $value',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
              ],
            ),
            style: style,
          ),
        ),
      ],
    );
    return slice.onTap == null
        ? label
        : InkWell(
            onTap: slice.onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 28),
              child: Align(alignment: Alignment.centerLeft, child: label),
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
  _Ring(this.segments, this.track, {this.rotation, this.thickness = .088})
    : super(repaint: rotation);

  final List<DashboardSlice> segments;
  final Color track;
  final Animation<double>? rotation;
  final double thickness;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeWidth = size.shortestSide * thickness;
    final center = size.center(Offset.zero);
    final inset = rotation == null ? 0.0 : 3.0;
    final radius = (size.shortestSide - strokeWidth) / 2 - inset;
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
    var start = -math.pi / 2 + 2 * math.pi * (rotation?.value ?? 0);
    for (final slice in visible) {
      final sweep = 2 * math.pi * slice.amount / total;
      final gap = count == 1 ? 0.0 : math.min(0.045, sweep * 0.2);
      paint.color = slice.color;
      canvas.drawArc(bounds, start + gap / 2, sweep - gap, false, paint);
      start += sweep;
    }
    if (rotation != null) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius + strokeWidth / 2 + 1.5),
        -math.pi / 2 + 2 * math.pi * rotation!.value,
        math.pi / 7,
        false,
        Paint()
          ..color = const Color(0xff139986)
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Ring oldDelegate) =>
      oldDelegate.segments != segments ||
      oldDelegate.track != track ||
      oldDelegate.rotation != rotation ||
      oldDelegate.thickness != thickness;
}
