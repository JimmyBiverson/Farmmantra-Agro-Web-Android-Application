import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:http/http.dart' as http;
import '../core/constants/api_endpoints.dart';
import '../core/enums/user_role.dart';
import '../core/exceptions/app_exception.dart';
import '../models/user.dart';
import '../services/api/api_service.dart';
import '../services/storage/local_storage_service.dart';
import '../services/notification_service.dart';

class AuthProvider extends ChangeNotifier {
  final ApiService _apiService;
  final LocalStorageService _storage;
  final Future<void>? _notificationsReady;

  AuthProvider({
    required ApiService apiService,
    required LocalStorageService storage,
    Future<void>? notificationsReady,
  }) : _apiService = apiService,
       _storage = storage,
       _notificationsReady = notificationsReady,
       _isInitialized = storage.getToken() == null;

  User? _user;
  String? _token;
  bool _isLoading = false;
  bool _isInitialized;
  bool _introPending = false;
  bool _canRetrySavedSession = false;
  String? _error;
  String? _accessSupportDetails;

  User? get user => _user;
  String? get token => _token;
  bool get isLoading => _isLoading;
  bool get isInitialized => _isInitialized;
  bool get isAuthenticated => _token != null && _user != null;
  bool get introPending => isAuthenticated && _introPending;
  bool get canRetrySavedSession => _canRetrySavedSession && !isAuthenticated;
  String? get error => _error;
  String? get accessSupportDetails => _accessSupportDetails;
  UserRole? get userRole => _user?.role;

  void _syncToken(String? token) {
    _token = token;
    _apiService.setToken(token);
  }

  void _syncRole(UserRole? role) {
    _apiService.setUserRole(role?.name);
  }

  void _enterAuthenticatedSession(User user) {
    _introPending = kIsWeb || defaultTargetPlatform == TargetPlatform.android;
    if (!_introPending) unawaited(_registerDevice(user.id));
  }

  Future<void> _registerDevice(String userId) async {
    try {
      await _notificationsReady;
      if (!isAuthenticated || _user?.id != userId) return;
      await NotificationService().registerAuthenticatedDevice(userId);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (isAuthenticated && _user?.id == userId && !introPending) {
          NotificationService().openPendingNotification();
        }
      });
    } catch (error) {
      debugPrint('Device notification setup unavailable: $error');
    }
  }

  void completeIntro() {
    final user = _user;
    if (!introPending || user == null) return;
    _introPending = false;
    notifyListeners();
    unawaited(_registerDevice(user.id));
  }

  Future<void> initialize() async {
    if (_isInitialized) return;
    try {
      await _restoreSavedSession();
    } finally {
      _isInitialized = true;
      notifyListeners();
    }
  }

  Future<void> retrySavedSession() async {
    if (!canRetrySavedSession || _isLoading) return;
    _isLoading = true;
    notifyListeners();
    try {
      await _restoreSavedSession();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  Future<void> _restoreSavedSession() async {
    final savedToken = _storage.getToken();
    if (savedToken == null) return;
    final startedAt = DateTime.now();
    _error = null;
    _accessSupportDetails = null;
    _canRetrySavedSession = false;
    _syncToken(savedToken);

    try {
      final user = await _apiService.getProfile();
      _user = user;
      _syncRole(user.role);
      _enterAuthenticatedSession(user);
    } catch (error) {
      _user = null;
      _syncToken(null);
      _syncRole(null);
      _introPending = false;
      if (error is AuthException && error.statusCode == 401) {
        _error = error.message;
        await NotificationService().clearAuthenticatedDevice();
        await _storage.clearAuthData();
        return;
      }

      // Preserve the token for another server verification without using
      // cached account data to grant access.
      _canRetrySavedSession = true;
      _error = error is ServerException || error is NetworkException
          ? (error as AppException).message
          : 'Farmmantra could not verify your saved session. Try reconnecting.';
      _recordAccessFailure(error, ApiEndpoints.me, startedAt);
    }
  }

  Future<bool> login(String email, String password) async {
    if (_isLoading) return false;
    final startedAt = DateTime.now();
    _isLoading = true;
    _error = null;
    _accessSupportDetails = null;
    notifyListeners();

    try {
      final response = await _apiService.login(email, password);
      final token = response['token'] as String;
      final userData = response['user'];
      if (userData is! Map<String, dynamic>) {
        throw const ServerException(
          message: 'Farmmantra returned an incomplete account response.',
          code: 'INCOMPLETE_LOGIN',
        );
      }
      final user = User.fromJson(userData);
      if (user.id.isEmpty) {
        throw const ServerException(
          message: 'Farmmantra returned an incomplete account response.',
          code: 'INCOMPLETE_LOGIN',
        );
      }

      await _storage.saveToken(token);
      if (response['refresh_token'] != null) {
        await _storage.saveRefreshToken(response['refresh_token']);
      }
      await _storage.saveUser(userData);
      _syncToken(token);
      _user = user;
      _syncRole(user.role);
      _canRetrySavedSession = false;
      _enterAuthenticatedSession(user);

      _isLoading = false;
      notifyListeners();
      return isAuthenticated;
    } on AuthException catch (e) {
      _error = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } on AppException catch (e) {
      _error = e.message;
      _recordAccessFailure(e, ApiEndpoints.login, startedAt);
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      debugPrint('AuthProvider.login failed with ${e.runtimeType}');
      _error = _mapLoginError(e);
      _recordAccessFailure(e, ApiEndpoints.login, startedAt);
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  void _recordAccessFailure(Object error, String path, DateTime startedAt) {
    final String category;
    final int? status;
    if (error is ServerException || error is NetworkException) {
      final failure = error as AppException;
      category = failure.code ?? 'ACCESS_ERROR';
      status = failure.statusCode;
    } else if (error is http.ClientException || error is TimeoutException) {
      category = error is TimeoutException
          ? 'REQUEST_TIMEOUT'
          : 'CONNECTION_FAILED';
      status = null;
    } else {
      return;
    }

    final endpoint = Uri.tryParse('${ApiEndpoints.baseUrl}$path');
    _accessSupportDetails = [
      'Farmmantra app access',
      'UTC ${startedAt.toUtc().toIso8601String()}',
      if (endpoint != null && endpoint.hasAuthority)
        '${endpoint.host}${endpoint.path}',
      [category, if (status != null) 'HTTP $status'].join(' · '),
    ].join('\n');
  }

  /// Map unexpected exceptions to a useful, user-facing message.
  String _mapLoginError(Object error) {
    final lower = error.toString().toLowerCase();

    if (error is http.ClientException ||
        lower.contains('socketexception') ||
        lower.contains('connection refused') ||
        lower.contains('connection reset') ||
        lower.contains('connection closed')) {
      return 'Cannot connect to server. Check your network and ensure the server is running.';
    }
    if (lower.contains('timeout') || lower.contains('timed out')) {
      return 'Connection timed out. The server may be unreachable.';
    }
    if (error is FormatException) {
      return 'The server returned an unexpected response. Please try again.';
    }
    return 'Farmmantra could not finish signing in. Please try again.';
  }

  Future<void> logout() async {
    await NotificationService().clearAuthenticatedDevice();
    try {
      await _apiService.logout();
    } catch (_) {
      // Continue with local logout even if API call fails
    }

    _user = null;
    _introPending = false;
    _canRetrySavedSession = false;
    _syncToken(null);
    _syncRole(null);
    _error = null;
    _accessSupportDetails = null;
    await _storage.clearAuthData();
    notifyListeners();
  }

  /// Called after the franchise accepts the terms & conditions.
  void markTermsAccepted() {
    final current = _user;
    if (current == null) return;
    _user = current.copyWith(needsTermsAcceptance: false);
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    try {
      _user = await _apiService.getProfile();
      notifyListeners();
    } catch (e) {
      // Silently fail - profile will refresh on next app open
    }
  }

  Future<bool> updateProfile(Map<String, dynamic> data) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _apiService.updateProfile(data);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _error = errorMessageOf(e, 'Failed to update profile');
      notifyListeners();
      return false;
    }
  }

  Future<bool> uploadAvatar(List<int> bytes, String fileName) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      _user = await _apiService.uploadAvatar(bytes, fileName);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _error = errorMessageOf(e, 'Failed to upload avatar');
      notifyListeners();
      return false;
    }
  }

  Future<bool> changePassword(
    String currentPassword,
    String newPassword,
  ) async {
    _isLoading = true;
    _error = null;
    notifyListeners();
    try {
      await _apiService.changePassword(currentPassword, newPassword);
      _isLoading = false;
      notifyListeners();
      return true;
    } catch (e) {
      _isLoading = false;
      _error = errorMessageOf(e, 'Failed to change password');
      notifyListeners();
      return false;
    }
  }

  Future<void> registerDeviceToken(String token) async {
    try {
      await _apiService.updateDeviceToken(token);
    } catch (_) {
      // Silently ignore registration failures
    }
  }

  void clearError() {
    _error = null;
    _accessSupportDetails = null;
    notifyListeners();
  }

  bool hasRole(UserRole role) => _user?.role == role;
}
