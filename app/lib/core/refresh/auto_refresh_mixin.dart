import 'dart:async';
import 'package:flutter/widgets.dart';

enum BusinessDataArea { orders, payments, stock }

class BusinessDataRefresh {
  static final _changes = StreamController<BusinessDataArea>.broadcast();

  static Stream<BusinessDataArea> get changes => _changes.stream;

  static void publish(String? areaName) {
    for (final area in BusinessDataArea.values) {
      if (area.name == areaName) _changes.add(area);
    }
  }
}

/// Keeps app data fresh by silently re-fetching on a fixed interval and
/// whenever the app returns to the foreground.
///
/// The shell owns the data lifecycle, so it mixes this in, starts polling in
/// [initState] and implements [onAutoRefresh] with silent provider refreshes.
mixin AutoRefreshMixin<T extends StatefulWidget> on State<T> {
  /// How often background data is refreshed (seconds).
  static const Duration refreshInterval = Duration(seconds: 30);

  Timer? _autoRefreshTimer;
  Timer? _changeTimer;
  _LifecycleObserver? _lifecycleObserver;
  StreamSubscription<BusinessDataArea>? _changes;

  Set<BusinessDataArea> get autoRefreshAreas => const {
    BusinessDataArea.orders,
    BusinessDataArea.payments,
    BusinessDataArea.stock,
  };

  /// Start periodic polling and observe app lifecycle. Call from [initState].
  void startAutoRefresh() {
    if (_lifecycleObserver != null) return;
    _lifecycleObserver = _LifecycleObserver(onAutoRefresh);
    WidgetsBinding.instance.addObserver(_lifecycleObserver!);
    _autoRefreshTimer = Timer.periodic(refreshInterval, (_) {
      if (mounted &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        onAutoRefresh();
      }
    });
    _changes = BusinessDataRefresh.changes.listen((area) {
      if (!autoRefreshAreas.contains(area)) return;
      _changeTimer?.cancel();
      _changeTimer = Timer(const Duration(milliseconds: 200), () {
        if (mounted &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          onAutoRefresh();
        }
      });
    });
  }

  @override
  void dispose() {
    _autoRefreshTimer?.cancel();
    _autoRefreshTimer = null;
    _changeTimer?.cancel();
    _changes?.cancel();
    final observer = _lifecycleObserver;
    if (observer != null) WidgetsBinding.instance.removeObserver(observer);
    _lifecycleObserver = null;
    super.dispose();
  }

  /// Silently re-fetch the data owned by this shell.
  void onAutoRefresh();
}

class _LifecycleObserver with WidgetsBindingObserver {
  _LifecycleObserver(this.onResumed);

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}
