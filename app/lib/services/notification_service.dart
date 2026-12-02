import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_service.dart';
import '../core/refresh/auto_refresh_mixin.dart';
import '../models/notification.dart';
import '../providers/notification_provider.dart';
import '../screens/shared/notifications/notification_screen.dart';

const _notificationChannelId = 'farmmantra_workflow_alerts';
const _inboxChannelId = 'farmmantra_unread_inbox';
const _unreadBadgeKey = 'notification_unread_count';
const _ownerKey = 'notification_account_id';
const _openedKey = 'notification_app_opened_at';
const _deliveredKey = 'notification_recent_delivery_ids';
const _trayAlertId = 7341;
const _inboxAlertId = 7342;
const _cachedReminderId = 7343;

@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await NotificationService().showRemoteMessage(message, background: true);
}

class NotificationService with WidgetsBindingObserver {
  static final NotificationService _instance = NotificationService._internal();
  factory NotificationService() => _instance;
  NotificationService._internal();

  OverlayEntry? _overlayEntry;
  final GlobalKey<_NotificationHostState> _hostKey = GlobalKey();
  final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  ApiService? _apiService;
  FirebaseMessaging? _messaging;
  bool _initialized = false;
  bool _localReady = false;
  int _unreadCount = 0;
  String? _userId;
  String? _deviceToken;
  Map<String, dynamic>? _pendingTap;

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  bool get _native =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> init({ApiService? apiService}) async {
    if (_initialized) return;
    _apiService = apiService;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);
    if (!_native) return;
    final preferences = await SharedPreferences.getInstance();
    _unreadCount = preferences.getInt(_unreadBadgeKey) ?? 0;

    await _initializeLocalNotifications();
    final launch = await _localNotifications.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp == true) {
      _onNotificationResponse(launch!.notificationResponse!);
    }
    try {
      final messaging = FirebaseMessaging.instance;
      _messaging = messaging;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: false,
        sound: false,
      );
      messaging.onTokenRefresh.listen((token) async {
        if (_userId != null) await _registerToken(token);
      });
      FirebaseMessaging.onMessage.listen(showRemoteMessage);
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _handleTap(message.data),
      );
      final initial = await messaging.getInitialMessage();
      if (initial != null) _handleTap(initial.data);
    } catch (error) {
      debugPrint('Push notifications unavailable: $error');
    }
  }

  Future<void> _initializeLocalNotifications() async {
    if (_localReady) return;
    const android = AndroidInitializationSettings('ic_status_notification');
    await _localNotifications.initialize(
      const InitializationSettings(android: android),
      onDidReceiveNotificationResponse: _onNotificationResponse,
    );
    final androidPlugin = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();

    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _notificationChannelId,
        'Farmmantra alerts',
        description: 'Important order, payment, and delivery alerts.',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        showBadge: true,
      ),
    );
    await androidPlugin?.createNotificationChannel(
      const AndroidNotificationChannel(
        _inboxChannelId,
        'Unread notifications',
        description: 'Shows the unread inbox count on the notification tray.',
        importance: Importance.low,
        playSound: false,
        showBadge: true,
      ),
    );
    _localReady = true;
  }

  Future<void> registerAuthenticatedDevice(String userId) async {
    if (!_initialized) return;
    final preferences = await SharedPreferences.getInstance();
    if (preferences.getString(_ownerKey) != userId && _localReady) {
      await setUnreadCount(0);
      await preferences.remove(_deliveredKey);
    }
    _userId = userId;
    await preferences.setString(_ownerKey, userId);
    unawaited(_acknowledgeOpen());
    if (!_native) return;

    unawaited(_registerForPush());
  }

  Future<void> _registerForPush() async {
    final userId = _userId;
    try {
      final allowed = await _localNotifications
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
      final token = allowed == false ? null : await _messaging?.getToken();
      if (token != null && _userId == userId) await _registerToken(token);
    } catch (error) {
      debugPrint('Push registration unavailable: $error');
    } finally {
      if (userId != null && _userId == userId) _refreshBadge();
    }
  }

  Future<void> _registerToken(String token) async {
    await _apiService?.updateDeviceToken(token);
    _deviceToken = token;
  }

  Future<void> clearAuthenticatedDevice() async {
    if (!_initialized) return;
    _userId = null;
    _pendingTap = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(_ownerKey);
    await preferences.remove(_openedKey);
    await preferences.remove(_deliveredKey);
    await setUnreadCount(0);
    final token = _deviceToken;
    _deviceToken = null;
    if (token != null) {
      try {
        await _apiService
            ?.removeDeviceToken(token)
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        // An expired session can still clear the local account binding.
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_cancelCachedReminder());
      unawaited(_acknowledgeOpen());
      _refreshBadge();
    } else if (state == AppLifecycleState.paused) {
      unawaited(_scheduleCachedReminder());
    }
  }

  Future<void> _acknowledgeOpen() async {
    if (_userId == null) return;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(
      _openedKey,
      DateTime.now().toUtc().toIso8601String(),
    );
    await acknowledgeReminder();
  }

  Future<void> acknowledgeReminder([String? id]) async {
    if (_userId == null) return;
    try {
      await _apiService?.acknowledgeNotificationReminders(id);
    } catch (_) {
      // The next foreground check can acknowledge again after reconnecting.
    }
  }

  void _refreshBadge() {
    final context = navigatorKey.currentContext;
    if (context != null && context.mounted && _userId != null) {
      unawaited(context.read<NotificationProvider?>()?.refreshUnreadCount());
    }
  }

  Future<bool> claimAlert(String id, {String? sentAt}) async {
    final preferences = await SharedPreferences.getInstance();
    final delivered = preferences.getStringList(_deliveredKey) ?? [];
    final key = sentAt == null ? id : '$id:$sentAt';
    if (delivered.contains(key)) return false;
    await preferences.setStringList(_deliveredKey, [
      ...delivered.skip(delivered.length > 49 ? delivered.length - 49 : 0),
      key,
    ]);
    return true;
  }

  Future<void> showRemoteMessage(
    RemoteMessage message, {
    bool background = false,
  }) async {
    if (!_native) return;
    if (message.data['type'] == 'business_data_changed') {
      if (!background &&
          _userId != null &&
          message.data['workspace_user_id']?.toString() == _userId) {
        BusinessDataRefresh.publish(message.data['area']?.toString());
      }
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    if (background) await preferences.reload();
    final userId = message.data['user_id']?.toString();
    if (userId == null || userId != preferences.getString(_ownerKey)) return;
    final notification = message.notification;
    final title = notification?.title ?? message.data['title']?.toString();
    final body =
        notification?.body ??
        (message.data['body'] ?? message.data['message'])?.toString();
    final id = message.data['notification_id']?.toString();
    if (title == null || body == null) return;
    final reminder = message.data['is_reminder'] == '1';
    final opened = DateTime.tryParse(preferences.getString(_openedKey) ?? '');
    final created = DateTime.tryParse(
      message.data['created_at']?.toString() ?? '',
    );
    if (reminder &&
        (!background ||
            (opened != null && created != null && !created.isAfter(opened)))) {
      if (!background) unawaited(acknowledgeReminder(id));
      return;
    }

    final suppliedCount = int.tryParse(
      message.data['unread_count']?.toString() ?? '',
    );
    final currentCount = preferences.getInt(_unreadBadgeKey) ?? 0;
    await _initializeLocalNotifications();
    if (id != null &&
        !await claimAlert(
          id,
          sentAt: reminder ? message.data['sent_at']?.toString() : null,
        )) {
      return;
    }
    final count = suppliedCount ?? currentCount + (reminder ? 0 : 1);
    _unreadCount = count < 0 ? 0 : count;
    await preferences.setInt(_unreadBadgeKey, _unreadCount);
    await _localNotifications.cancel(_inboxAlertId);
    await _cancelCachedReminder();
    await _localNotifications.show(
      _trayAlertId,
      title,
      body,
      NotificationDetails(
        android: AndroidNotificationDetails(
          _notificationChannelId,
          'Farmmantra alerts',
          channelDescription: 'Important order, payment, and delivery alerts.',
          importance: Importance.max,
          priority: Priority.max,
          playSound: true,
          enableVibration: true,
          fullScreenIntent: false,
          onlyAlertOnce: false,
          number: _unreadCount,
        ),
      ),
      payload: jsonEncode(message.data),
    );
    if (!background) {
      if (id != null) unawaited(acknowledgeReminder(id));
      _refreshBadge();
    }
  }

  Future<bool> showPolledAlert(NotificationItem alert, int count) async {
    if (!_native || !_localReady || _userId == null) return false;
    final android = _localNotifications
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (await android?.areNotificationsEnabled() == false) return false;
    await showRemoteMessage(
      RemoteMessage(
        data: {
          'user_id': _userId,
          'notification_id': alert.id,
          'title': alert.title,
          'body': alert.message,
          'unread_count': count.toString(),
        },
      ),
    );
    return true;
  }

  Future<void> setUnreadCount(int count) async {
    final previous = _unreadCount;
    _unreadCount = count < 0 ? 0 : count;
    if (!_native || !_localReady) return;
    try {
      await _updatePlatformBadge(previous, _unreadCount);
    } catch (error) {
      debugPrint(
        'Could not update the Android notification badge: ${error.runtimeType}',
      );
    }
  }

  Future<void> _updatePlatformBadge(int previous, int count) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setInt(_unreadBadgeKey, count);
    if (count == 0) {
      await _localNotifications.cancel(_trayAlertId);
      await _localNotifications.cancel(_inboxAlertId);
      await _cancelCachedReminder();
      return;
    }

    final userId = _userId;
    if (userId == null) return;
    final active = await _localNotifications.getActiveNotifications();
    if (_userId != userId || _unreadCount != count) return;
    if (previous == count &&
        active.any(
          (alert) => alert.id == _trayAlertId || alert.id == _inboxAlertId,
        )) {
      return;
    }
    await _localNotifications.cancel(_trayAlertId);
    if (_userId != userId || _unreadCount != count) return;
    await _localNotifications.show(
      _inboxAlertId,
      'Farmmantra notifications',
      _unreadText(count),
      NotificationDetails(
        android: AndroidNotificationDetails(
          _inboxChannelId,
          'Unread notifications',
          importance: Importance.low,
          priority: Priority.low,
          playSound: false,
          onlyAlertOnce: true,
          number: count,
        ),
      ),
      payload: jsonEncode({'user_id': userId}),
    );
  }

  static String _unreadText(int count) => count == 1
      ? 'You have one unread notification.'
      : 'You have $count unread notifications.';

  Future<void> _cancelCachedReminder() async {
    if (!_native || !_localReady) return;
    try {
      await _localNotifications.cancel(_cachedReminderId);
    } catch (error) {
      debugPrint('Could not clear Farmmantra reminder: ${error.runtimeType}');
    }
  }

  Future<void> _scheduleCachedReminder() async {
    final userId = _userId;
    final count = _unreadCount;
    if (!_native ||
        !_localReady ||
        _deviceToken != null ||
        userId == null ||
        count <= 0) {
      return;
    }
    try {
      await _localNotifications.periodicallyShowWithDuration(
        _cachedReminderId,
        'Farmmantra reminder',
        _unreadText(count),
        const Duration(minutes: 10),
        NotificationDetails(
          android: AndroidNotificationDetails(
            _notificationChannelId,
            'Farmmantra alerts',
            importance: Importance.high,
            priority: Priority.high,
            number: count,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        payload: jsonEncode({'user_id': userId}),
      );
      if (_userId != userId ||
          _deviceToken != null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        await _cancelCachedReminder();
      }
    } catch (error) {
      debugPrint(
        'Could not schedule Farmmantra reminder: ${error.runtimeType}',
      );
    }
  }

  void _onNotificationResponse(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      if (data is Map<String, dynamic>) _handleTap(data);
    } on FormatException {
      return;
    }
  }

  void _handleTap(Map<String, dynamic> data) {
    _pendingTap = data;
    openPendingNotification();
  }

  void openPendingNotification() {
    final navigator = navigatorKey.currentState;
    final data = _pendingTap;
    if (navigator == null || data == null || _userId == null) return;
    _pendingTap = null;
    if (data['user_id']?.toString() != _userId) return;
    navigator.push(
      MaterialPageRoute(
        builder: (_) => NotificationScreen(
          highlightedId: data['notification_id']?.toString(),
        ),
      ),
    );
  }

  /// Shows an animated banner notification at the top of the screen.
  void show({
    required BuildContext context,
    required String title,
    required String message,
    NotificationStyle style = NotificationStyle.info,
    Duration duration = const Duration(seconds: 4),
    VoidCallback? onTap,
  }) {
    _playHaptic(style);

    final entry = _NotificationEntry(
      title: title,
      message: message,
      style: style,
      duration: duration,
      onTap: onTap,
    );

    // Insert or update the overlay
    if (_overlayEntry == null) {
      _overlayEntry = OverlayEntry(
        builder: (_) => _NotificationHost(key: _hostKey),
      );
      Overlay.of(context).insert(_overlayEntry!);
    }

    _hostKey.currentState?.addNotification(entry);
  }

  void _playHaptic(NotificationStyle style) {
    SystemSound.play(SystemSoundType.alert);
    switch (style) {
      case NotificationStyle.success:
        HapticFeedback.lightImpact();
        Future.delayed(
          const Duration(milliseconds: 120),
          () => HapticFeedback.lightImpact(),
        );
        break;
      case NotificationStyle.error:
        HapticFeedback.heavyImpact();
        break;
      default:
        HapticFeedback.selectionClick();
    }
  }
}

enum NotificationStyle { info, success, warning, error, order }

class _NotificationEntry {
  final String title;
  final String message;
  final NotificationStyle style;
  final Duration duration;
  final VoidCallback? onTap;

  _NotificationEntry({
    required this.title,
    required this.message,
    required this.style,
    required this.duration,
    this.onTap,
  });
}

class _NotificationHost extends StatefulWidget {
  const _NotificationHost({super.key});

  @override
  State<_NotificationHost> createState() => _NotificationHostState();
}

class _NotificationHostState extends State<_NotificationHost> {
  final List<_NotificationEntry> _active = [];

  void addNotification(_NotificationEntry entry) {
    if (!mounted) return;
    setState(() {
      _active.add(entry);
    });
    Future.delayed(entry.duration, () => _remove(entry));
  }

  void _remove(_NotificationEntry entry) {
    if (!mounted) return;
    setState(() {
      _active.remove(entry);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: MediaQuery.of(context).padding.top + 8,
      left: 12,
      right: 12,
      child: Column(
        children: _active
            .map(
              (e) => _NotificationBanner(entry: e, onDismiss: () => _remove(e)),
            )
            .toList(),
      ),
    );
  }
}

class _NotificationBanner extends StatefulWidget {
  final _NotificationEntry entry;
  final VoidCallback onDismiss;

  const _NotificationBanner({required this.entry, required this.onDismiss});

  @override
  State<_NotificationBanner> createState() => _NotificationBannerState();
}

class _NotificationBannerState extends State<_NotificationBanner>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<Offset> _slide;
  late Animation<double> _fade;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _slide = Tween<Offset>(
      begin: const Offset(0, -1.2),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));
    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color get _backgroundColor {
    switch (widget.entry.style) {
      case NotificationStyle.success:
        return const Color(0xFF1B5E20);
      case NotificationStyle.error:
        return const Color(0xFFC62828);
      case NotificationStyle.warning:
        return const Color(0xFFE65100);
      case NotificationStyle.order:
        return const Color(0xFF0D47A1);
      default:
        return const Color(0xFF212121);
    }
  }

  IconData get _icon {
    switch (widget.entry.style) {
      case NotificationStyle.success:
        return Icons.check_circle_rounded;
      case NotificationStyle.error:
        return Icons.error_rounded;
      case NotificationStyle.warning:
        return Icons.warning_rounded;
      case NotificationStyle.order:
        return Icons.shopping_bag_rounded;
      default:
        return Icons.notifications_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SlideTransition(
        position: _slide,
        child: FadeTransition(
          opacity: _fade,
          child: Material(
            elevation: 8,
            borderRadius: BorderRadius.circular(14),
            shadowColor: _backgroundColor.withAlpha(80),
            child: InkWell(
              onTap: () {
                widget.entry.onTap?.call();
                widget.onDismiss();
              },
              borderRadius: BorderRadius.circular(14),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  color: _backgroundColor,
                  borderRadius: BorderRadius.circular(14),
                  gradient: LinearGradient(
                    colors: [_backgroundColor, _backgroundColor.withAlpha(220)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withAlpha(35),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(_icon, color: Colors.white, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.entry.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            widget.entry.message,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: Colors.white.withAlpha(210),
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: widget.onDismiss,
                      child: Icon(
                        Icons.close_rounded,
                        color: Colors.white.withAlpha(160),
                        size: 18,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A convenient global helper for showing notifications from anywhere in the app.
class AppNotify {
  static final NotificationService _svc = NotificationService();

  static void success(
    BuildContext context,
    String title,
    String message, {
    VoidCallback? onTap,
  }) => _svc.show(
    context: context,
    title: title,
    message: message,
    style: NotificationStyle.success,
    onTap: onTap,
  );

  static void error(BuildContext context, String title, String message) =>
      _svc.show(
        context: context,
        title: title,
        message: message,
        style: NotificationStyle.error,
        duration: const Duration(seconds: 6),
      );

  static void warning(BuildContext context, String title, String message) =>
      _svc.show(
        context: context,
        title: title,
        message: message,
        style: NotificationStyle.warning,
      );

  static void orderUpdate(
    BuildContext context,
    String message, {
    VoidCallback? onTap,
  }) => _svc.show(
    context: context,
    title: '📦 Order Update',
    message: message,
    style: NotificationStyle.order,
    onTap: onTap,
  );

  static void info(BuildContext context, String title, String message) =>
      _svc.show(context: context, title: title, message: message);
}
