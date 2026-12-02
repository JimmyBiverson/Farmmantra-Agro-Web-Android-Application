import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/tap_vibration_settings.dart';

import 'dashboard_alert.dart';

export 'dashboard_sort_strip.dart';

const dashboardCanvas = Color(0xfffaf8f3);
const dashboardForest = Color(0xff123e30);
const dashboardLime = Color(0xffe6f5e8);
const dashboardAmber = Color(0xffffeac0);
const _border = Color(0xffdce2d3);
const _muted = Color(0xff536359);

class DashboardScaffold extends StatelessWidget {
  const DashboardScaffold({super.key, required this.children, this.onRefresh});

  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, constraints) => ListView(
        padding: EdgeInsets.fromLTRB(
          constraints.maxWidth > 680 ? (constraints.maxWidth - 640) / 2 : 16,
          14,
          constraints.maxWidth > 680 ? (constraints.maxWidth - 640) / 2 : 16,
          24,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) const SizedBox(height: 9),
            children[i],
          ],
        ],
      ),
    );
    return ColoredBox(
      color: dashboardCanvas,
      child: SafeArea(
        top: false,
        bottom: false,
        child: DefaultTextStyle.merge(
          style: const TextStyle(color: dashboardForest),
          child: onRefresh == null
              ? content
              : RefreshIndicator(onRefresh: onRefresh!, child: content),
        ),
      ),
    );
  }
}

class DashboardGreeting extends StatelessWidget {
  const DashboardGreeting({
    super.key,
    required this.role,
    this.name,
    this.subtitle,
  });

  final String role;
  final String? name;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final hour = TimeOfDay.now().hour;
    final time = hour < 12 ? 'morning' : (hour < 17 ? 'afternoon' : 'evening');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: dashboardLime,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                role,
                style: const TextStyle(
                  color: dashboardForest,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        ),
        if (subtitle?.trim().isNotEmpty == true)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              subtitle!,
              style: const TextStyle(color: _muted, fontSize: 13),
            ),
          ),
        const SizedBox(height: 5),
        Text(
          name?.trim().isNotEmpty == true ? 'Good $time, $name' : 'Good $time',
          style: const TextStyle(
            color: dashboardForest,
            fontSize: 18,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}

class DashboardHero extends StatelessWidget {
  const DashboardHero({
    super.key,
    required this.label,
    this.value,
    this.subtitle,
    this.onTap,
    this.child,
  });

  final String label;
  final String? value;
  final String? subtitle;
  final VoidCallback? onTap;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Material(
    color: dashboardForest,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: CustomPaint(
      painter: const _FieldContours(),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (onTap != null)
                      const Icon(
                        Icons.arrow_outward,
                        color: dashboardLime,
                        size: 19,
                      ),
                  ],
                ),
                if (value != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    value!,
                    style: const TextStyle(
                      color: dashboardLime,
                      fontSize: 35,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                      letterSpacing: -.8,
                    ),
                  ),
                ],
                if (subtitle != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    subtitle!,
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                ],
                if (child != null) ...[const SizedBox(height: 14), child!],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _FieldContours extends CustomPainter {
  const _FieldContours();

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    final height = size.height;
    final line = Paint()
      ..color = const Color(0xffa3cf79).withValues(alpha: .23)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke;
    for (var row = 0; row < 9; row++) {
      final offset = row / 8;
      canvas.drawPath(
        Path()
          ..moveTo(width * (.28 + offset * .65), height)
          ..quadraticBezierTo(
            width * (.62 + offset * .2),
            height * (.60 - offset * .24),
            width,
            height * (.48 + offset * .46),
          ),
        line,
      );
    }
  }

  @override
  bool shouldRepaint(_FieldContours oldDelegate) => false;
}

class DashboardPanel extends StatelessWidget {
  const DashboardPanel({
    super.key,
    required this.child,
    this.color,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Material(
    color: color ?? Colors.white,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: _border),
      borderRadius: BorderRadius.circular(17),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap == null
          ? null
          : () {
              nonAndroidTapFeedback(HapticFeedback.selectionClick);
              onTap!();
            },
      child: Padding(padding: padding, child: child),
    ),
  );
}

class DashboardHeading extends StatelessWidget {
  const DashboardHeading(this.title, {super.key});

  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      title,
      style: const TextStyle(
        color: dashboardForest,
        fontSize: 17,
        fontWeight: FontWeight.w800,
      ),
    ),
  );
}

class DashboardMetric extends StatelessWidget {
  const DashboardMetric(
    this.label,
    this.value, {
    super.key,
    this.subtitle,
    this.icon,
  });

  final String label;
  final String value;
  final String? subtitle;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final metric = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            color: _muted,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          value,
          style: const TextStyle(
            color: dashboardForest,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        if (subtitle != null)
          Text(subtitle!, style: const TextStyle(color: _muted, fontSize: 12)),
      ],
    );
    return icon == null
        ? metric
        : Row(
            spacing: 8,
            children: [
              Icon(icon, size: 22, color: dashboardForest),
              Expanded(child: metric),
            ],
          );
  }
}

class DashboardProgress extends StatelessWidget {
  const DashboardProgress(this.label, this.fraction, {super.key, this.value});

  final String label;
  final double? fraction;
  final String? value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      DashboardMetric(
        label,
        value ?? (fraction == null ? '—' : '${(fraction! * 100).round()}%'),
      ),
      const SizedBox(height: 6),
      LinearProgressIndicator(
        value: (fraction ?? 0).clamp(0.0, 1.0),
        minHeight: 5,
        borderRadius: BorderRadius.circular(8),
        color: const Color(0xff27744d),
        backgroundColor: dashboardLime,
        semanticsLabel: label,
      ),
    ],
  );
}

class DashboardLink extends StatelessWidget {
  const DashboardLink({
    super.key,
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.value,
    this.urgent = false,
    this.alertId,
    this.alertVersion,
  });

  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final String? subtitle;
  final String? value;
  final bool urgent;
  final String? alertId;
  final String? alertVersion;

  @override
  Widget build(BuildContext context) {
    final id = alertId;
    if (urgent && id != null) {
      return DashboardAcknowledgement(
        id: id,
        revision: alertVersion ?? '$title/$subtitle/$value',
        onOpen: onTap,
        builder: (acknowledged, open) =>
            _panel(acknowledged: acknowledged, open: open, critical: true),
      );
    }
    return _panel(acknowledged: false, open: onTap, critical: false);
  }

  Widget _panel({
    required bool acknowledged,
    required VoidCallback open,
    required bool critical,
  }) => DashboardPanel(
    color: acknowledged
        ? dashboardLime
        : critical
        ? const Color(0xffffe9e7)
        : urgent
        ? dashboardAmber
        : null,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    onTap: open,
    child: Row(
      children: [
        if (acknowledged)
          const Icon(
            Icons.check_circle_outline,
            color: dashboardForest,
            size: 22,
            semanticLabel: 'Acknowledged',
          )
        else if (critical)
          const DashboardCriticalIcon(icon: Icons.warning_amber_rounded)
        else
          Icon(icon, color: dashboardForest, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: dashboardForest,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: const TextStyle(color: _muted, fontSize: 12),
                ),
            ],
          ),
        ),
        if (value != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 128),
            child: Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                value!,
                textAlign: TextAlign.end,
                style: const TextStyle(
                  color: dashboardForest,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
        const SizedBox(width: 4),
        const Icon(Icons.chevron_right, size: 18, color: dashboardForest),
      ],
    ),
  );
}

class DashboardAction {
  const DashboardAction(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

class DashboardActions extends StatelessWidget {
  const DashboardActions({super.key, required this.actions});

  final List<DashboardAction> actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final textScaler = MediaQuery.textScalerOf(context);
      final scale = textScaler.scale(14) / 14;
      final columns = (constraints.maxWidth / (102 * scale)).floor().clamp(
        1,
        actions.length.clamp(1, 5),
      );
      final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final action in actions)
            SizedBox(
              width: width,
              child: DashboardPanel(
                color: dashboardLime,
                onTap: action.onTap,
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: 24 + textScaler.scale(12) * 2,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(action.icon, size: 23, color: dashboardForest),
                      const SizedBox(height: 6),
                      Text(
                        action.label,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: dashboardForest,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
