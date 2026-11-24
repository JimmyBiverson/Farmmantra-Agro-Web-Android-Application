import 'package:farmmantra/models/notification.dart';
import 'package:farmmantra/providers/notification_provider.dart';
import 'package:farmmantra/services/api/mock_api_service.dart';
import 'package:farmmantra/services/notification_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NotificationApi extends MockApiService {
  int unread = 73;

  @override
  Future<List<NotificationItem>> getNotifications({bool? unreadOnly}) async => [
    NotificationItem(
      id: 'delivery-alert',
      title: 'Delivery arrived',
      message: 'Accept the order.',
      type: 'delivery',
      isRead: false,
      createdAt: DateTime.utc(2026, 11, 24),
    ),
  ];

  @override
  Future<int> getUnreadNotificationCount() async => unread;

  @override
  Future<void> markNotificationRead(String id) async {
    unread--;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the unread badge includes alerts outside the loaded history', () async {
    final provider = NotificationProvider(apiService: _NotificationApi());
    addTearDown(provider.dispose);

    await provider.loadNotifications();
    expect(provider.notifications, hasLength(1));
    expect(provider.unreadCount, 73);
    await provider.markAsRead('delivery-alert');
    expect(provider.unreadCount, 72);
  });

  test(
    'an alert is shown once, while distinct reminder times can alert again',
    () async {
      final service = NotificationService();
      expect(await service.claimAlert('delivery-alert'), isTrue);
      expect(await service.claimAlert('delivery-alert'), isFalse);
      expect(
        await service.claimAlert(
          'delivery-alert',
          sentAt: '2026-11-24T08:10:00Z',
        ),
        isTrue,
      );
      expect(
        await service.claimAlert(
          'delivery-alert',
          sentAt: '2026-11-24T08:10:00Z',
        ),
        isFalse,
      );
      expect(
        await service.claimAlert(
          'delivery-alert',
          sentAt: '2026-11-24T08:20:00Z',
        ),
        isTrue,
      );
    },
  );
}
