import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/app_colors.dart';
import '../utils/app_constants.dart';

/// Where a tapped notification should take the user.
class PushTarget {
  final String type;

  /// The chat id for messages (same as the errand id), else the errand id.
  final String id;
  const PushTarget(this.type, this.id);
  bool get isChat => type == 'message';

  static PushTarget? fromData(Map<String, dynamic> data) {
    final type = '${data['type'] ?? ''}';
    final id = '${data['chatId'] ?? data['errandId'] ?? ''}';
    return id.isEmpty ? null : PushTarget(type, id);
  }
}

/// Phone push notifications (Firebase Cloud Messaging).
///
/// How a push gets to the other phone:
/// 1. The app saves a chat message (or an in-app notification) in Firestore.
/// 2. Only after that save succeeds, it asks the Netlify Function
///    ([AppConstants.pushEndpoint]) to push it, sending the record's id and
///    the user's Firebase ID token. Nothing else in the request is trusted.
/// 3. The function checks the sender, the chat membership and the
///    recipient's notification settings, then sends to the recipient's
///    devices (`students/{uid}/devices/{token}`).
///
/// When the app is in the background or closed, Android shows the push
/// itself. While the app is open, this class shows it, except for the chat
/// the user is looking at. Push is optional: every failure here is
/// swallowed and the in-app inbox keeps working.
// ignore_for_file: deprecated_member_use
class PushService {
  PushService._();
  static final PushService instance = PushService._();

  static const _messages = AndroidNotificationChannel(
    'messages',
    'Messages',
    description: 'Chat messages from your runner or requester',
    importance: Importance.high,
  );
  static const _errands = AndroidNotificationChannel(
    'errands',
    'Errand updates',
    description: 'Accepted, started, delivered, completed and admin decisions',
    importance: Importance.high,
  );

  /// Replaces the HTTP call in tests.
  @visibleForTesting
  static Future<void> Function(Map<String, String> body)? debugSend;

  FirebaseFirestore get _db => FirebaseFirestore.instance;
  final _local = FlutterLocalNotificationsPlugin();
  bool _localReady = false;
  String? _uid;
  String? _token;
  StreamSubscription<String>? _refreshSub;
  bool _listening = false;

  /// The chat currently on screen; its messages are not shown as
  /// notifications while the app is open.
  /// Chats open on screen, newest last (a chat can be opened on top of
  /// another one from a notification).
  final List<String> _openChats = [];

  final _opened = StreamController<PushTarget>.broadcast();
  PushTarget? _pendingOpen;

  /// Delivers taps on notifications. A tap that opened the app before
  /// anyone listened is delivered as soon as [onOpened] is called.
  StreamSubscription<PushTarget> onOpened(void Function(PushTarget) handle) {
    final sub = _opened.stream.listen(handle);
    final pending = _pendingOpen;
    _pendingOpen = null;
    if (pending != null) scheduleMicrotask(() => handle(pending));
    return sub;
  }

  void _emitOpened(PushTarget? t) {
    if (t == null) return;
    if (_opened.hasListener) {
      _opened.add(t);
    } else {
      _pendingOpen = t;
    }
  }

  // ------------------------------------------------------------ chat focus

  void enterChat(String chatId) {
    _openChats.add(chatId);
    // Clear this chat's notification: the user is reading it now.
    if (!kIsWeb && _localReady) {
      unawaited(_local.cancel(id: 0, tag: 'chat_$chatId').catchError((_) {}));
    }
  }

  void leaveChat(String chatId) {
    final i = _openChats.lastIndexOf(chatId);
    if (i >= 0) _openChats.removeAt(i);
  }

  /// The chat the user is looking at now, if any.
  String? get activeChatId => _openChats.isEmpty ? null : _openChats.last;

  /// True when this phone receives real pushes, so the in-app pop-up for
  /// the same event would be a duplicate.
  bool get handlesForeground =>
      !kIsWeb && _token != null && AppConstants.pushEndpoint.isNotEmpty;

  /// Whether a push that arrives while the app is open should be shown.
  @visibleForTesting
  static bool shouldShowInForeground({
    required String type,
    required String? chatId,
    required String? activeChatId,
  }) => !(type == 'message' && chatId != null && chatId == activeChatId);

  // --------------------------------------------------------- registration

  Future<void> _initLocal() async {
    if (_localReady || kIsWeb) return;
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('ic_stat_campuskuyog'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (r) => _openPayload(r.payload),
    );
    final android = _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    await android?.createNotificationChannel(_messages);
    await android?.createNotificationChannel(_errands);
    _localReady = true;
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _openPayload(launch!.notificationResponse?.payload);
    }
  }

  void _openPayload(String? payload) {
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload);
      if (data is Map<String, dynamic>) _emitOpened(PushTarget.fromData(data));
    } catch (_) {}
  }

  Future<void> register(String uid) async {
    _uid = uid;
    if (kIsWeb && AppConstants.webPushVapidKey.isEmpty) return;
    try {
      await _initLocal();
      final fm = FirebaseMessaging.instance;
      final prefs = await SharedPreferences.getInstance();

      // A different account on this phone: get a fresh token so pushes
      // for the previous account (if it never logged out) stop arriving.
      final last = prefs.getString('push_uid');
      if (last != null && last != uid) {
        try {
          await fm.deleteToken();
        } catch (_) {}
      }
      await prefs.setString('push_uid', uid);

      // Ask once per install. After that the choice is the user's, in
      // the phone's settings; Android blocks repeated prompts anyway.
      if (!(prefs.getBool('push_permission_asked') ?? false)) {
        await prefs.setBool('push_permission_asked', true);
        await fm.requestPermission();
      }
      final settings = await fm.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.denied) return;

      final token = await fm.getToken(
        vapidKey: kIsWeb ? AppConstants.webPushVapidKey : null,
      );
      if (token != null) await _save(token);
      _refreshSub ??= fm.onTokenRefresh.listen(_save);
      if (!_listening) {
        _listening = true;
        FirebaseMessaging.onMessage.listen(_onForeground);
        FirebaseMessaging.onMessageOpenedApp.listen(
          (m) => _emitOpened(PushTarget.fromData(m.data)),
        );
        final initial = await fm.getInitialMessage();
        if (initial != null) _emitOpened(PushTarget.fromData(initial.data));
      }
    } catch (e) {
      debugPrint('Push registration skipped: $e');
    }
  }

  Future<void> _onForeground(RemoteMessage m) async {
    final n = m.notification;
    if (n == null || kIsWeb || !_localReady) return;
    final type = '${m.data['type'] ?? 'system'}';
    final chatId = m.data['chatId'] as String?;
    if (!shouldShowInForeground(
      type: type,
      chatId: chatId,
      activeChatId: activeChatId,
    )) {
      return;
    }
    final chat = type == 'message';
    final channel = chat ? _messages : _errands;
    try {
      await _local.show(
        id: 0,
        title: n.title,
        body: n.body,
        payload: jsonEncode(m.data),
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            channel.id,
            channel.name,
            channelDescription: channel.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: 'ic_stat_campuskuyog',
            color: AppColors.primary,
            // Same tag as the background push, so one chat = one notification.
            tag: chat ? 'chat_$chatId' : 'errand_${m.data['errandId']}',
            category: chat
                ? AndroidNotificationCategory.message
                : AndroidNotificationCategory.status,
          ),
        ),
      );
    } catch (e) {
      debugPrint('Foreground notification skipped: $e');
    }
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
    _openChats.clear();
    try {
      (await SharedPreferences.getInstance()).remove('push_uid');
      if (!kIsWeb && _localReady) await _local.cancelAll();
    } catch (_) {}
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

  // --------------------------------------------------------------- sending

  /// Asks the backend to push a saved chat message to the other person.
  Future<void> pushMessage(String chatId, String messageId) =>
      _send({'kind': 'message', 'chatId': chatId, 'messageId': messageId});

  /// Asks the backend to push a saved in-app notification.
  Future<void> pushNotification(String notificationId) =>
      _send({'kind': 'notification', 'id': notificationId});

  Future<void> _send(Map<String, String> body) async {
    final hook = debugSend;
    if (hook != null) return hook(body);
    if (AppConstants.pushEndpoint.isEmpty) return;
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) return;
      final idToken = await user.getIdToken();
      final res = await http
          .post(
            Uri.parse(AppConstants.pushEndpoint),
            headers: {
              'Authorization': 'Bearer $idToken',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        debugPrint('Push request ${body['kind']}: ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('Push request failed: $e');
    }
  }
}
