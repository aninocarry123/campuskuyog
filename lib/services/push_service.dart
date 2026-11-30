import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../utils/app_constants.dart';

/// Registers this device for push notifications (Firebase Cloud Messaging).
///
/// The device token is stored in `students/{uid}/devices/{token}`. The
/// Cloud Functions in `functions/` read those tokens to deliver pushes for
/// new notifications and new errands. Push is optional: every failure here
/// is swallowed and the in-app inbox keeps working.
///
/// Uses classic FCM registration tokens (getToken/onTokenRefresh), which the
/// Admin SDK's sendEachForMulticast supports, rather than the newer
/// FID-based register() API.
// ignore_for_file: deprecated_member_use
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  final _db = FirebaseFirestore.instance;
  String? _uid;
  String? _token;
  StreamSubscription<String>? _refreshSub;

  /// Errand ids from notifications the user tapped.
  final _opened = StreamController<String>.broadcast();
  Stream<String> get openedErrands => _opened.stream;
  bool _listening = false;

  Future<void> register(String uid) async {
    _uid = uid;
    if (kIsWeb && AppConstants.webPushVapidKey.isEmpty) return;
    try {
      final fm = FirebaseMessaging.instance;
      final perm = await fm.requestPermission();
      if (perm.authorizationStatus == AuthorizationStatus.denied) return;
      final token = await fm.getToken(
        vapidKey: kIsWeb ? AppConstants.webPushVapidKey : null,
      );
      if (token != null) await _save(token);
      _refreshSub ??= fm.onTokenRefresh.listen(_save);
      if (!_listening) {
        _listening = true;
        FirebaseMessaging.onMessageOpenedApp.listen(_onOpened);
        final initial = await fm.getInitialMessage();
        if (initial != null) _onOpened(initial);
      }
    } catch (e) {
      debugPrint('Push registration skipped: $e');
    }
  }

  void _onOpened(RemoteMessage m) {
    final id = m.data['errandId'];
    if (id is String && id.isNotEmpty) _opened.add(id);
  }

  Future<void> _save(String token) async {
    final uid = _uid;
    if (uid == null) return;
    _token = token;
    await _db
        .collection('students')
        .doc(uid)
        .collection('devices')
        .doc(token)
        .set({
          'token': token,
          'platform': kIsWeb ? 'web' : defaultTargetPlatform.name,
          'updatedAt': DateTime.now().millisecondsSinceEpoch,
        });
  }

  /// Call before signing out so this device stops receiving pushes.
  Future<void> unregister() async {
    final uid = _uid;
    final token = _token;
    await _refreshSub?.cancel();
    _refreshSub = null;
    _uid = null;
    _token = null;
    if (uid == null || token == null) return;
    try {
      await _db
          .collection('students')
          .doc(uid)
          .collection('devices')
          .doc(token)
          .delete();
      await FirebaseMessaging.instance.deleteToken();
    } catch (e) {
      debugPrint('Push unregister: $e');
    }
  }
}
