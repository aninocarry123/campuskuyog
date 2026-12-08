import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../models/errand_model.dart';
import '../models/social_models.dart';

import 'dart:async';

import '../utils/app_constants.dart';
import 'firestore_service.dart';
import 'push_service.dart';

/// Notifications, messaging, ratings, reports and verification records.
///
/// Notifications are written by the acting client into the recipient's
/// in-app inbox. Once a message or notification is saved, [PushService]
/// asks the Netlify push function (netlify/) to send it to the other
/// person's phone.
class SocialService {
  SocialService._();
  static final SocialService instance = SocialService._();

  /// Tests can point the service at an in-memory database.
  @visibleForTesting
  static FirebaseFirestore? testDb;

  FirebaseFirestore get _db => testDb ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _notifs =>
      _db.collection('notifications');
  CollectionReference<Map<String, dynamic>> get _chats =>
      _db.collection('chats');
  CollectionReference<Map<String, dynamic>> get _ratings =>
      _db.collection('ratings');
  CollectionReference<Map<String, dynamic>> get _reports =>
      _db.collection('reports');

  int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---------------------------------------------------------- notifications

  /// Best effort: a failed notification never blocks the main action.
  Future<void> notify({
    required String toUid,
    required String fromUid,
    required String type,
    required String title,
    required String body,
    String? errandId,
    bool allowSelf = false, // a receipt for the student's own action
  }) async {
    if (toUid.isEmpty || (toUid == fromUid && !allowSelf)) return;
    try {
      final ref = _notifs.doc();
      await ref.set(
        AppNotification(
          id: ref.id,
          toUid: toUid,
          fromUid: fromUid,
          type: type,
          title: title,
          body: body,
          errandId: errandId,
          createdAt: _now,
        ).toMap(),
      );
      // Chat messages are pushed per message (see sendMessage).
      if (type != 'message') {
        unawaited(PushService.instance.pushNotification(ref.id));
      }
    } catch (_) {}
  }

  Stream<List<AppNotification>> watchNotifications(String uid) => _notifs
      .where('toUid', isEqualTo: uid)
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => AppNotification.fromMap(d.data())).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  Future<void> markRead(String id) => _notifs.doc(id).update({'read': true});

  /// Marks every unread notification read, in batches of 500 (the most
  /// one Firestore batch may hold).
  Future<void> markAllRead(List<AppNotification> list) async {
    final unread = list.where((n) => !n.read).toList();
    for (var i = 0; i < unread.length; i += 500) {
      final batch = _db.batch();
      for (final n in unread.skip(i).take(500)) {
        batch.update(_notifs.doc(n.id), {'read': true});
      }
      await batch.commit();
    }
  }

  // ------------------------------------------------------------------ chat

  /// One conversation per errand between its requester and runner.
  Future<void> ensureChat(ErrandModel e) async {
    if (e.runnerId == null) return;
    final ref = _chats.doc(e.id);
    final snap = await ref.get();
    if (snap.exists) return;
    await ref.set({
      'participants': [e.requesterId, e.runnerId],
      'errandId': e.id,
      'errandNumber': e.number,
      'errandTitle': e.displayTitle,
      'lastMessage': '',
      'lastSender': '',
      'lastAt': _now,
      'readAt': <String, int>{},
    });
  }

  Future<ChatThread?> getChat(String chatId) async {
    final d = await _chats.doc(chatId).get();
    final data = d.data();
    return data == null ? null : ChatThread.fromMap(d.id, data);
  }

  Stream<List<ChatThread>> watchChats(String uid) => _chats
      .where('participants', arrayContains: uid)
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => ChatThread.fromMap(d.id, d.data())).toList()
              ..sort((a, b) => b.lastAt.compareTo(a.lastAt)),
      );

  /// The chat document itself (who has read up to when), live.
  Stream<ChatThread?> watchChat(String chatId) => _chats
      .doc(chatId)
      .snapshots()
      .map(
        (d) => d.data() == null ? null : ChatThread.fromMap(d.id, d.data()!),
      );

  /// The latest 200 messages, oldest first, live. Messages still on their
  /// way from this phone are included (marked pending), so a sent message
  /// shows at once, also offline.
  Stream<List<ChatMessage>> watchMessages(String chatId) => _chats
      .doc(chatId)
      .collection('messages')
      .orderBy('createdAt')
      .limitToLast(200)
      .snapshots(includeMetadataChanges: true)
      .map(
        (s) =>
            s.docs
                .map(
                  (d) => ChatMessage.fromMap(
                    d.id,
                    d.data(),
                    pending: d.metadata.hasPendingWrites,
                  ),
                )
                .toList()
              ..sort(ChatMessage.compare),
      );

  /// A new message id, made on the phone. Sending twice with the same id
  /// cannot create two messages.
  String newMessageId(String chatId) =>
      _chats.doc(chatId).collection('messages').doc().id;

  /// Saves a message and updates the chat preview in one write. The write
  /// starts before this returns, so the message shows at once; the future
  /// completes when the server has it (it fails if the server refuses it).
  /// [firstInBurst] and [errandNumber] come from the open chat screen;
  /// without them the chat is read first.
  Future<void> sendMessage({
    required String chatId,
    required String senderId,
    required String toUid,
    required String text,
    String? messageId,
    bool? firstInBurst,
    String? errandNumber,
  }) async {
    final t = text.trim();
    if (t.isEmpty) return;
    final now = _now;
    var number = errandNumber;
    var first = firstInBurst;
    if (first == null) {
      // Notify once per burst (when the other person spoke last or never).
      final prev = (await _chats.doc(chatId).get()).data();
      first = prev == null || prev['lastSender'] != senderId;
      number ??= prev?['errandNumber'] as String?;
    }
    final body = t.length > 1000 ? t.substring(0, 1000) : t;
    final batch = _db.batch();
    final msgRef = _chats.doc(chatId).collection('messages').doc(messageId);
    batch.set(msgRef, {
      'senderId': senderId,
      'text': body,
      'createdAt': now,
      'sentAt': FieldValue.serverTimestamp(),
    });
    batch.update(_chats.doc(chatId), {
      'lastMessage': t.length > 80 ? '${t.substring(0, 80)}…' : t,
      'lastSender': senderId,
      'lastAt': now,
      'readAt.$senderId': now,
    });
    await batch.commit();
    // Only a saved message is pushed (a failed commit throws above). Every
    // message is pushed; the phone shows one notification per chat.
    unawaited(PushService.instance.pushMessage(chatId, msgRef.id));
    if (first) {
      // Never reported as a send failure: the message is already saved.
      unawaited(
        notify(
          toUid: toUid,
          fromUid: senderId,
          type: 'message',
          title: 'New message · ${number ?? 'errand'}',
          body: t.length > 120 ? '${t.substring(0, 120)}…' : t,
          errandId: chatId,
        ),
      );
    }
  }

  /// Records that [uid] has read the chat. [seenUpTo] is the time of the
  /// newest message on screen: the mark never falls behind it, so a sender
  /// whose clock runs ahead cannot leave the chat looking unread.
  Future<void> markChatRead(String chatId, String uid, {int seenUpTo = 0}) {
    final now = _now;
    return _chats
        .doc(chatId)
        .update({'readAt.$uid': seenUpTo > now ? seenUpTo : now})
        .catchError((_) {});
  }

  // --------------------------------------------------------------- ratings

  static String ratingId(String errandId, String raterId) =>
      '${errandId}_$raterId';

  Future<void> submitRating({
    required ErrandModel errand,
    required String raterId,
    required int stars,
    required String feedback,
  }) {
    final rateeIsRunner = raterId == errand.requesterId;
    final rating = RatingModel(
      id: ratingId(errand.id, raterId),
      errandId: errand.id,
      raterId: raterId,
      rateeId: rateeIsRunner ? (errand.runnerId ?? '') : errand.requesterId,
      role: rateeIsRunner ? 'runner' : 'requester',
      stars: stars.clamp(1, 5),
      feedback: feedback.trim(),
      createdAt: _now,
    );
    // Rating + totals in one transaction; the rules only accept totals that
    // grow by exactly this rating.
    final statsRef = _db.collection('ratingStats').doc(rating.rateeId);
    return _db.runTransaction((tx) async {
      final cur = RatingStats.fromMap((await tx.get(statsRef)).data());
      tx.set(_ratings.doc(rating.id), rating.toMap());
      tx.set(statsRef, cur.plus(rating));
    });
  }

  Stream<RatingStats> watchRatingStats(String uid) => _db
      .collection('ratingStats')
      .doc(uid)
      .snapshots()
      .map((d) => RatingStats.fromMap(d.data()));

  Future<RatingModel?> getMyRating(String errandId, String raterId) async {
    final d = await _ratings.doc(ratingId(errandId, raterId)).get();
    return d.data() == null ? null : RatingModel.fromMap(d.data()!);
  }

  Stream<List<RatingModel>> watchRatingsFor(String uid) => _ratings
      .where('rateeId', isEqualTo: uid)
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => RatingModel.fromMap(d.data())).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  Stream<List<RatingModel>> watchAllRatings() => _ratings.snapshots().map(
    (s) =>
        s.docs.map((d) => RatingModel.fromMap(d.data())).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );

  // --------------------------------------------------------------- reports

  Future<void> submitReport({
    required String reporterId,
    required String reportedId,
    String? errandId,
    required String type,
    required String reason,
    required String details,
  }) {
    final ref = _reports.doc();
    return ref.set(
      ReportModel(
        id: ref.id,
        reporterId: reporterId,
        reportedId: reportedId,
        errandId: errandId,
        type: type,
        reason: reason,
        details: details.trim(),
        createdAt: _now,
      ).toMap(),
    );
  }

  /// Report id for an errand report: one per student per errand. The rules
  /// only allow creating it, so a second report from the same student is
  /// rejected by the server even if this client check is bypassed.
  static String errandReportId(String errandId, String uid) =>
      'errand_${errandId}_$uid';

  Future<bool> hasReportedErrand(String errandId, String uid) async {
    final mine = await _reports
        .where('reporterId', isEqualTo: uid)
        .where('errandId', isEqualTo: errandId)
        .get();
    return mine.docs.any(
      (d) => d.data()['type'] == AppConstants.reportTypeErrand,
    );
  }

  /// A student flags a suspicious / misleading errand for admin review.
  Future<void> submitErrandReport({
    required String reporterId,
    required ErrandModel errand,
    required String reason,
    required String details,
  }) async {
    if (errand.requesterId == reporterId) {
      throw StateError('You cannot report your own errand.');
    }
    if (!AppConstants.errandReportReasons.contains(reason)) {
      throw StateError('Choose a reason.');
    }
    if (await hasReportedErrand(errand.id, reporterId)) {
      throw StateError('You already reported this errand.');
    }
    final ref = _reports.doc(errandReportId(errand.id, reporterId));
    try {
      await ref.set(
        ReportModel(
          id: ref.id,
          reporterId: reporterId,
          reportedId: errand.requesterId,
          errandId: errand.id,
          type: AppConstants.reportTypeErrand,
          reason: reason,
          details: details.trim(),
          createdAt: _now,
        ).toMap(),
      );
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw StateError(
          'This report could not be sent. You may have reported this errand '
          'already.',
        );
      }
      rethrow;
    }
  }

  Stream<List<ReportModel>> watchMyReports(String uid) => _reports
      .where('reporterId', isEqualTo: uid)
      .snapshots()
      .map(
        (s) =>
            s.docs.map((d) => ReportModel.fromMap(d.data())).toList()
              ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
      );

  // ----------------------------------------------------------------- admin

  Stream<List<ReportModel>> watchAllReports() => _reports.snapshots().map(
    (s) =>
        s.docs.map((d) => ReportModel.fromMap(d.data())).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
  );

  /// Admin closes a report (resolved or dismissed) and logs the decision.
  Future<void> resolveReport(
    String id,
    String status,
    String resolution, {
    required String adminId,
    String actionTaken = '',
  }) {
    final batch = _db.batch();
    batch.update(_reports.doc(id), {
      'status': status,
      'resolution': resolution,
      'resolvedAt': _now,
      'reviewedBy': adminId,
      if (actionTaken.isNotEmpty) 'actionTaken': actionTaken,
    });
    batch.set(
      _db.collection('adminLogs').doc(),
      FirestoreService.adminLog(
        adminId: adminId,
        action: status == AppConstants.reportDismissed
            ? 'dismiss_report'
            : 'resolve_report',
        targetType: 'report',
        targetId: id,
        reason: resolution,
        reportId: id,
      ),
    );
    return batch.commit();
  }

  /// Admin picks a report up so other admins know it is being handled.
  Future<void> markReportUnderReview(String id, {required String adminId}) {
    final batch = _db.batch();
    batch.update(_reports.doc(id), {
      'status': AppConstants.reportUnderReview,
      'reviewedBy': adminId,
    });
    batch.set(
      _db.collection('adminLogs').doc(),
      FirestoreService.adminLog(
        adminId: adminId,
        action: 'review_report',
        targetType: 'report',
        targetId: id,
        reportId: id,
      ),
    );
    return batch.commit();
  }

  /// Pending ID submissions (admin only).
  Stream<List<Map<String, dynamic>>> watchVerifications() => _db
      .collection('verifications')
      .snapshots()
      .map(
        (s) => s.docs.map((d) => d.data()).toList()
          ..sort(
            (a, b) => ((a['submittedAt'] ?? 0) as num).compareTo(
              (b['submittedAt'] ?? 0) as num,
            ),
          ),
      );
}
