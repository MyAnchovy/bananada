import 'dart:async';

import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';

/// Shared presentation state for user authentication and profile identity.
class AuthViewModel extends ChangeNotifier {
  AuthViewModel({required this._authService}) {
    _userId = _authService.currentUserId;
    _userEmail = _authService.currentUserEmail;
    _authSubscription = _authService.onUserIdChanged.listen(_onAuthChanged);
    if (_userId != null) {
      unawaited(refreshProfile());
    }
  }

  final AuthService _authService;
  StreamSubscription<String?>? _authSubscription;

  String? _userId;
  String? _userEmail;
  UserProfile? _profile;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isDisposed = false;

  bool get isAvailable => _authService.isAvailable;
  bool get isSignedIn => _userId != null;
  String? get userId => _userId;
  String? get userEmail => _userEmail ?? _profile?.email;
  String? get accessToken => _authService.currentAccessToken;
  UserProfile? get profile => _profile;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;

  void _onAuthChanged(String? nextUserId) {
    if (_isDisposed) {
      return;
    }
    _userId = nextUserId;
    _userEmail = _authService.currentUserEmail;
    if (nextUserId == null) {
      _profile = null;
      _notifySafe();
    } else {
      _notifySafe();
      unawaited(refreshProfile());
    }
  }

  Future<void> refreshProfile() async {
    if (_userId == null) {
      _profile = null;
      _notifySafe();
      return;
    }
    final fetched = await _authService.fetchCurrentProfile();
    if (_isDisposed) {
      return;
    }
    _profile = fetched;
    _userEmail = _authService.currentUserEmail ?? fetched?.email;
    _notifySafe();
  }

  Future<bool> sendEmailOtp(String email) async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      await _authService.sendEmailOtp(email);
      return true;
    } on AuthServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<bool> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final fetched = await _authService.verifyEmailOtp(
        email: email,
        code: code,
      );
      if (_isDisposed) {
        return false;
      }
      _userId = _authService.currentUserId ?? fetched?.id;
      _userEmail = _authService.currentUserEmail ?? email.trim().toLowerCase();
      _profile = fetched;
      return true;
    } on AuthServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<bool> signInWithPassword({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final fetched = await _authService.signInWithPassword(
        email: email,
        password: password,
      );
      if (_isDisposed) {
        return false;
      }
      _userId = _authService.currentUserId ?? fetched?.id;
      _userEmail = _authService.currentUserEmail ?? email.trim().toLowerCase();
      _profile = fetched;
      return true;
    } on AuthServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<bool> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final fetched = await _authService.signUpWithPassword(
        email: email,
        password: password,
        displayName: displayName,
      );
      if (_isDisposed) {
        return false;
      }
      _userId = _authService.currentUserId ?? fetched?.id;
      _userEmail = _authService.currentUserEmail ?? email.trim().toLowerCase();
      _profile = fetched;
      return true;
    } on AuthServiceException catch (error) {
      _errorMessage = error.message;
      return false;
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<String?> updateDisplayName(String displayName) async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final updated = await _authService.updateDisplayName(displayName);
      if (!_isDisposed) {
        _profile = updated;
      }
      return null;
    } on AuthServiceException catch (error) {
      _errorMessage = error.message;
      return error.message;
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<void> signOut() async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      await _authService.signOut();
      if (!_isDisposed) {
        _userId = null;
        _userEmail = null;
        _profile = null;
      }
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  void clearError() {
    if (_errorMessage != null) {
      _errorMessage = null;
      _notifySafe();
    }
  }

  void _notifySafe() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    unawaited(_authSubscription?.cancel());
    super.dispose();
  }
}
