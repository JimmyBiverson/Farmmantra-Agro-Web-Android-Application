import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../providers/auth_provider.dart';

class DashboardAcknowledgement extends StatefulWidget {
  const DashboardAcknowledgement({
    super.key,
    required this.id,
    required this.revision,
    required this.onOpen,
    required this.builder,
  });

  final String id;
  final String revision;
  final VoidCallback onOpen;
  final Widget Function(bool acknowledged, VoidCallback open) builder;

  @override
  State<DashboardAcknowledgement> createState() =>
      _DashboardAcknowledgementState();
}

class _DashboardAcknowledgementState extends State<DashboardAcknowledgement> {
  String? _key;
  String? _acknowledgedRevision;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAccount();
  }

  @override
  void didUpdateWidget(DashboardAcknowledgement oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAccount();
  }

  void _syncAccount() {
    final user = context.read<AuthProvider?>()?.user?.id ?? 'local';
    final key = 'dashboard.alert.$user.${widget.id}';
    if (key == _key) return;
    _key = key;
    _acknowledgedRevision = null;
    unawaited(_readStoredRevision(key));
  }

  Future<void> _readStoredRevision(String key) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!mounted || key != _key || _acknowledgedRevision != null) return;
      setState(() => _acknowledgedRevision = preferences.getString(key));
    } catch (_) {
      // The acknowledgement can still be kept for this dashboard session.
    }
  }

  Future<void> _save(String key, String revision) async {
    try {
      final preferences = await SharedPreferences.getInstance();
      await preferences.setString(key, revision);
    } catch (_) {
      // A storage error must not prevent the user from opening the alert.
    }
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(_acknowledgedRevision == widget.revision, () {
        final key = _key;
        final revision = widget.revision;
        if (key != null && _acknowledgedRevision != revision) {
          setState(() => _acknowledgedRevision = revision);
          unawaited(_save(key, revision));
        }
        widget.onOpen();
      });
}

class DashboardCriticalIcon extends StatefulWidget {
  const DashboardCriticalIcon({super.key, required this.icon});

  final IconData icon;

  @override
  State<DashboardCriticalIcon> createState() => _DashboardCriticalIconState();
}

class _DashboardCriticalIconState extends State<DashboardCriticalIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1470),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pulse.stop();
      _pulse.value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Critical alert',
    child: SizedBox.square(
      dimension: 32,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: _pulse,
            builder: (context, _) {
              final phase = Curves.easeOut.transform(_pulse.value);
              return Transform.scale(
                scale: .85 + phase * .42,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(
                      0xffde493e,
                    ).withValues(alpha: .18 * (1 - phase)),
                    border: Border.all(
                      color: const Color(
                        0xffbe2d29,
                      ).withValues(alpha: .45 * (1 - phase)),
                    ),
                  ),
                  child: const SizedBox.square(dimension: 25),
                ),
              );
            },
          ),
          AnimatedBuilder(
            animation: _pulse,
            child: Icon(widget.icon, size: 21, color: const Color(0xffa32921)),
            builder: (context, icon) {
              final t = _pulse.value;
              final first = (t / .20).clamp(0.0, 1.0);
              final second = ((t - .23) / .17).clamp(0.0, 1.0);
              final beat =
                  .12 * math.sin(math.pi * first) +
                  .07 * math.sin(math.pi * second);
              return Transform.scale(scale: 1 + beat, child: icon);
            },
          ),
        ],
      ),
    ),
  );
}
