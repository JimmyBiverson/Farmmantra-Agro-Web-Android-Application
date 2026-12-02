import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

bool get usesAndroidTapVibration =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

void nonAndroidTapFeedback(Future<void> Function() feedback) {
  if (!usesAndroidTapVibration) unawaited(feedback());
}

class TapVibrationSettings extends ChangeNotifier {
  static const _key = 'farmmantra.android.tap_vibration';

  TapVibrationSettings(this._preferences)
    : _enabled = _preferences.getBool(_key) ?? true;

  final SharedPreferences _preferences;
  bool _enabled;

  bool get enabled => _enabled;

  Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled) return;
    _enabled = enabled;
    notifyListeners();
    await _preferences.setBool(_key, enabled);
  }
}

class AndroidTapVibration extends StatefulWidget {
  const AndroidTapVibration({
    super.key,
    required this.settings,
    required this.child,
  });

  final TapVibrationSettings settings;
  final Widget child;

  @override
  State<AndroidTapVibration> createState() => _AndroidTapVibrationState();
}

class _AndroidTapVibrationState extends State<AndroidTapVibration> {
  final _activeTaps = <int, PointerDownEvent>{};

  void _pointerDown(PointerDownEvent event) {
    if (!widget.settings.enabled || event.kind != PointerDeviceKind.touch) {
      return;
    }
    final result = HitTestResult();
    RendererBinding.instance.hitTestInView(
      result,
      event.position,
      event.viewId,
    );
    if (result.path.any(
      (entry) => switch (entry.target) {
        RenderSemanticsGestureHandler(onTap: final tap) => tap != null,
        RenderSemanticsAnnotations(properties: final properties) =>
          properties.onTap != null && properties.enabled != false,
        _ => false,
      },
    )) {
      _activeTaps[event.pointer] = event;
    }
  }

  void _pointerMove(PointerMoveEvent event) {
    final initial = _activeTaps[event.pointer];
    if (initial != null &&
        (event.position - initial.position).distance > kTouchSlop) {
      _activeTaps.remove(event.pointer);
    }
  }

  void _pointerUp(PointerUpEvent event) {
    final initial = _activeTaps.remove(event.pointer);
    if (initial == null ||
        !widget.settings.enabled ||
        event.timeStamp - initial.timeStamp >
            const Duration(milliseconds: 500)) {
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
  }

  @override
  Widget build(BuildContext context) {
    if (!usesAndroidTapVibration) return widget.child;
    return Listener(
      onPointerDown: _pointerDown,
      onPointerMove: _pointerMove,
      onPointerUp: _pointerUp,
      onPointerCancel: (event) => _activeTaps.remove(event.pointer),
      child: widget.child,
    );
  }
}
