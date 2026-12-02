import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../../services/tap_vibration_settings.dart';

class DashboardSortStrip extends StatelessWidget {
  const DashboardSortStrip({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    return Row(
      spacing: 8,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.swap_vert_rounded, size: 17),
          label: const Text('Sort'),
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 9),
            minimumSize: const Size(60, 40),
          ),
          onPressed: () async {
            final choice = await showModalBottomSheet<String>(
              context: context,
              builder: (context) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  children: [
                    for (final option in options)
                      ListTile(
                        title: Text(option),
                        selected: option == selected,
                        trailing: option == selected
                            ? const Icon(Icons.check_rounded)
                            : null,
                        onTap: () => Navigator.pop(context, option),
                      ),
                  ],
                ),
              ),
            );
            if (choice != null && context.mounted) onSelected(choice);
          },
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textStyle = Theme.of(
                context,
              ).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700);
              var widest = 0.0;
              for (final option in options) {
                final painter = TextPainter(
                  text: TextSpan(text: option, style: textStyle),
                  maxLines: 1,
                  textScaler: MediaQuery.textScalerOf(context),
                  textDirection: Directionality.of(context),
                )..layout();
                if (painter.width > widest) widest = painter.width;
                painter.dispose();
              }
              final extent = (widest + 28).clamp(
                68.0,
                (constraints.maxWidth * .86).clamp(68.0, 240.0),
              );
              final loops =
                  options.length > 1 &&
                  extent * options.length > constraints.maxWidth;
              return _SortRail(
                key: ValueKey((extent, options.join('|'), loops)),
                options: options,
                selected: selected,
                onSelected: onSelected,
                extent: extent,
                loops: loops,
              );
            },
          ),
        ),
      ],
    );
  }
}

class _SortRail extends StatefulWidget {
  const _SortRail({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    required this.extent,
    required this.loops,
  });

  final List<String> options;
  final String selected;
  final ValueChanged<String> onSelected;
  final double extent;
  final bool loops;

  @override
  State<_SortRail> createState() => _SortRailState();
}

class _SortRailState extends State<_SortRail>
    with SingleTickerProviderStateMixin {
  static const _copies = 64;
  double get _cycle => widget.extent * widget.options.length;
  double get _middle => _cycle * (_copies ~/ 2);

  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: widget.loops ? _middle : 0,
  );
  late final Ticker _ticker = createTicker(_step);
  Duration? _previous;
  int _pointers = 0;
  bool _hovering = false;
  bool _focused = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final move = widget.loops && !MediaQuery.disableAnimationsOf(context);
    if (move && !_ticker.isActive) {
      _previous = null;
      _ticker.start();
    } else if (!move && _ticker.isActive) {
      _ticker.stop();
    }
  }

  void _step(Duration elapsed) {
    final previous = _previous;
    _previous = elapsed;
    if (previous == null ||
        !_scroll.hasClients ||
        _pointers > 0 ||
        _hovering ||
        _focused ||
        _scroll.position.isScrollingNotifier.value ||
        !_scroll.position.hasContentDimensions) {
      return;
    }
    final seconds = (elapsed - previous).inMicroseconds / 1000000;
    final phase = (_scroll.offset + seconds.clamp(0.0, .05) * 16) % _cycle;
    _scroll.jumpTo(_middle + phase);
  }

  @override
  void dispose() {
    _ticker.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final list = SizedBox(
      height: 44,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        controller: _scroll,
        itemExtent: widget.extent,
        itemCount: widget.options.length * (widget.loops ? _copies : 1),
        itemBuilder: (context, index) {
          final option = widget.options[index % widget.options.length];
          final selected = option == widget.selected;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 3),
            child: Semantics(
              selected: selected,
              button: true,
              child: Material(
                color: selected ? colors.primary : colors.surface,
                shape: StadiumBorder(
                  side: BorderSide(
                    color: selected ? colors.primary : colors.outlineVariant,
                  ),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () {
                    nonAndroidTapFeedback(HapticFeedback.selectionClick);
                    widget.onSelected(option);
                  },
                  child: Center(
                    child: Text(
                      option,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: selected ? colors.onPrimary : colors.onSurface,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    if (!widget.loops) return list;
    return Focus(
      canRequestFocus: false,
      onFocusChange: (focused) => _focused = focused,
      child: MouseRegion(
        onEnter: (_) => _hovering = true,
        onExit: (_) => _hovering = false,
        child: Listener(
          onPointerDown: (_) => _pointers++,
          onPointerUp: (_) => _pointers--,
          onPointerCancel: (_) => _pointers--,
          child: NotificationListener<ScrollEndNotification>(
            onNotification: (_) {
              if (_scroll.hasClients &&
                  (_scroll.offset < _cycle ||
                      _scroll.offset >
                          _scroll.position.maxScrollExtent - _cycle)) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted && _scroll.hasClients) {
                    _scroll.jumpTo(_middle + _scroll.offset % _cycle);
                  }
                });
              }
              return false;
            },
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (bounds) => const LinearGradient(
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0, .055, .945, 1],
              ).createShader(bounds),
              child: list,
            ),
          ),
        ),
      ),
    );
  }
}
