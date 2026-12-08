import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:firebase_auth/firebase_auth.dart';

import '../models/errand_model.dart';
import '../models/hours_conversion.dart';
import '../models/student_model.dart';
import '../models/transaction_model.dart';
import '../utils/app_constants.dart';

class FirestoreService {
  FirestoreService._();
  static final FirestoreService instance = FirestoreService._();

  /// Tests can point the service at an in-memory database.
  @visibleForTesting
  static FirebaseFirestore? testDb;

  FirebaseFirestore get _db => testDb ?? FirebaseFirestore.instance;

  /// The database in use (the test fake in tests).
  FirebaseFirestore get db => _db;

  CollectionReference<Map<String, dynamic>> get _students =>
      _db.collection('students');
  CollectionReference<Map<String, dynamic>> get _errands =>
      _db.collection('errands');
  CollectionReference<Map<String, dynamic>> get _transactions =>
      _db.collection('transactions');

  List<ErrandModel> _toErrands(QuerySnapshot<Map<String, dynamic>> s) =>
      s.docs.map((d) => ErrandModel.fromMap(d.data())).toList();

  List<ErrandModel> _sorted(List<ErrandModel> l) =>
      l..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  // ---------- Errands (students) ----------

  Future<ErrandModel> createErrand({
    required String requesterId,
    required String category,
    required String details,
    required int itemCost,
    required String urgency,
    required int timeLimitMinutes,
    String title = '',
    String pickup = '',
    String dropoff = '',
    String instructions = '',
    int? spendLimit,
    int? reward,
    bool receiptRequired = false,
    int? deadlineAt,
  }) {
    final counterRef = _db.collection('counters').doc('errands');
    final errandRef = _errands.doc();
    final studentRef = _students.doc(requesterId);
    final pin = _newPin();

    return _db.runTransaction((tx) async {
      // One new errand per minute (also enforced by the rules), so a script
      // or a hijacked account cannot flood the approval queue.
      final studentSnap = await tx.get(studentRef);
      final last = studentSnap.data()?['lastPostAt'];
      if (last is Timestamp &&
          DateTime.now().difference(last.toDate()) < postCooldown) {
        throw StateError(
          'You just posted an errand. Please wait a minute before posting '
          'another one.',
        );
      }
      final snap = await tx.get(counterRef);
      final next = snap.exists
          ? ((snap.data()!['last'] as num).toInt() + 1)
          : 1001;
      tx.set(counterRef, {'last': next});

      final now = DateTime.now().millisecondsSinceEpoch;
      final errand = ErrandModel(
        id: errandRef.id,
        number: 'E$next',
        requesterId: requesterId,
        category: category,
        title: title,
        details: details,
        pickup: pickup,
        dropoff: dropoff,
        instructions: instructions,
        itemCost: itemCost,
        spendLimit: spendLimit ?? itemCost,
        serviceFee: reward ?? AppConstants.feeForUrgency(urgency),
        receiptRequired: receiptRequired,
        urgency: urgency,
        timeLimitMinutes: timeLimitMinutes,
        deadlineAt: deadlineAt ?? now + timeLimitMinutes * 60000,
        // Every request is reviewed by USG/OSA before runners can see it.
        status: AppConstants.statusPendingReview,
        createdAt: now,
      );
      tx.set(errandRef, errand.toMap());
      if (studentSnap.exists) {
        tx.update(studentRef, {'lastPostAt': FieldValue.serverTimestamp()});
      }
      // The hand-off PIN lives in a private doc: only the requester and
      // admins can read it, so runners cannot peek at it. It starts expired;
      // the requester generates a fresh, short-lived code at hand-off time.
      tx.set(errandRef.collection('private').doc('pin'), {
        'pin': pin,
        'expiresAt': Timestamp.fromMillisecondsSinceEpoch(now),
      });
      return errand;
    });
  }

  static const postCooldown = Duration(seconds: 60);

  static String _newPin() =>
      (100000 + Random.secure().nextInt(900000)).toString();

  Stream<ErrandModel?> watchErrand(String id) => _errands
      .doc(id)
      .snapshots()
      .map((d) => d.data() == null ? null : ErrandModel.fromMap(d.data()!));

  /// Returns a valid hand-off code, generating a new single-use PIN when the
  /// current one has expired. Legacy PINs (no expiry) are returned as-is.
  Future<({String pin, DateTime? expiresAt})> freshPin(
    String errandId, {
    bool forceNew = false,
  }) async {
    final ref = _errands.doc(errandId).collection('private').doc('pin');
    final d = (await ref.get()).data();
    final exp = (d?['expiresAt'] as Timestamp?)?.toDate();
    final pin = d?['pin'] as String?;
    if (!forceNew && pin != null && d != null && !d.containsKey('expiresAt')) {
      return (pin: pin, expiresAt: null);
    }
    if (!forceNew &&
        pin != null &&
        exp != null &&
        exp.isAfter(DateTime.now().add(const Duration(seconds: 20)))) {
      return (pin: pin, expiresAt: exp);
    }
    final next = _newPin();
    final expiresAt = DateTime.now().add(AppConstants.pinValidity);
    await ref.set({'pin': next, 'expiresAt': Timestamp.fromDate(expiresAt)});
    return (pin: next, expiresAt: expiresAt);
  }

  static String qrPayload(String errandId, String pin) =>
      '${AppConstants.qrPrefix}:$errandId:$pin';

  /// Parses a scanned QR payload. Returns null for foreign codes.
  static ({String errandId, String pin})? parseQr(String raw) {
    final parts = raw.trim().split(':');
    if (parts.length == 3 && parts[0] == AppConstants.qrPrefix) {
      return (errandId: parts[1], pin: parts[2]);
    }
    return null;
  }

  Stream<List<ErrandModel>> watchMyRequests(String uid) => _errands
      .where('requesterId', isEqualTo: uid)
      .snapshots()
      .map((s) => _sorted(_toErrands(s)));

  Stream<List<ErrandModel>> watchMyRuns(String uid) => _errands
      .where('runnerId', isEqualTo: uid)
      .snapshots()
      .map((s) => _sorted(_toErrands(s)));

  /// Open errands for the runner feed: urgency first, then nearest deadline.
  Stream<List<ErrandModel>> watchOpenErrands() => _errands
      .where('status', isEqualTo: AppConstants.statusPosted)
      .snapshots()
      .map((s) {
        final now = DateTime.now().millisecondsSinceEpoch;
        final list = _toErrands(s)
            .where((e) => e.isOpen && e.deadline > now)
            .toList();
        list.sort((a, b) {
          final u = urgencyRank(a.urgency).compareTo(urgencyRank(b.urgency));
          if (u != 0) return u;
          final t = a.deadline.compareTo(b.deadline);
          return t != 0 ? t : a.createdAt.compareTo(b.createdAt);
        });
        return list;
      });

  static int urgencyRank(String u) => u == AppConstants.urgencyVery
      ? 0
      : (u == AppConstants.urgencyNow ? 1 : 2);

  /// Transaction + security rules ensure only one runner can win, and that
  /// a runner has one running errand at a time: the runner's lock
  /// (`runnerActive/{uid}`) is written in the same transaction, and the
  /// rules refuse it while the errand it points at is still running. A lock
  /// whose errand ended any way at all (completed, cancelled, released,
  /// expired, deleted) never blocks.
  Future<void> acceptErrand(String errandId, String runnerId) {
    final ref = _errands.doc(errandId);
    final lockRef = _db.collection('runnerActive').doc(runnerId);
    return _db.runTransaction((tx) async {
      // Both reads go out together: one round trip instead of two.
      final reads = await Future.wait([tx.get(ref), tx.get(lockRef)]);
      final data = reads[0].data();
      final lock = reads[1].data();
      if (data == null ||
          data['runnerId'] != null ||
          data['status'] != AppConstants.statusPosted) {
        throw StateError('This errand was already taken by another runner.');
      }
      if (data['requesterId'] == runnerId) {
        throw StateError('You cannot accept your own errand.');
      }
      // A screen left open past the deadline must not accept it (the rules
      // refuse it as well).
      final e = ErrandModel.fromMap({...data, 'id': errandId});
      if (e.deadline <= DateTime.now().millisecondsSinceEpoch) {
        throw StateError(
          'This errand expired before anyone accepted it. It is no longer '
          'available.',
        );
      }
      final busyId = lock?['errandId'] as String?;
      if (busyId != null && busyId != errandId) {
        final busy = (await tx.get(_errands.doc(busyId))).data();
        if (busy != null &&
            busy['runnerId'] == runnerId &&
            AppConstants.runningStatuses.contains(busy['status'])) {
          throw StateError(
            'Finish or cancel ${busy['number'] ?? 'your current errand'} '
            'before accepting another.',
          );
        }
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      tx.update(ref, {
        'status': AppConstants.statusAccepted,
        'runnerId': runnerId,
        'acceptedAt': now,
      });
      tx.set(lockRef, {'errandId': errandId, 'at': now});
    });
  }

  /// How long the app waits for an accept before checking what happened.
  static const acceptWait = Duration(seconds: 20);

  /// [acceptErrand] with a time limit, so a slow or dropped connection never
  /// leaves the runner on a spinner. When the limit is hit the errand is read
  /// from the server: if it is already ours the accept went through,
  /// otherwise the runner is told plainly that nothing was accepted yet.
  Future<void> acceptErrandOrTimeout(
    String errandId,
    String runnerId, {
    Duration wait = acceptWait,
  }) async {
    try {
      await acceptErrand(errandId, runnerId).timeout(wait);
    } on TimeoutException {
      Map<String, dynamic>? now;
      try {
        now =
            (await _errands
                    .doc(errandId)
                    .get(const GetOptions(source: Source.server))
                    .timeout(const Duration(seconds: 10)))
                .data();
      } catch (_) {}
      if (now != null &&
          now['runnerId'] == runnerId &&
          now['status'] == AppConstants.statusAccepted) {
        return;
      }
      throw StateError(
        'The connection is too slow right now, so the errand was not '
        'accepted yet. Check your internet and try again.',
      );
    }
  }

  Future<void> startErrand(String errandId) => _errands.doc(errandId).update({
    'status': AppConstants.statusInProgress,
    'startedAt': DateTime.now().millisecondsSinceEpoch,
  });

  /// Stores a compressed receipt photo (base64) visible to the requester,
  /// runner and admins only.
  Future<void> uploadReceipt(
    String errandId,
    String runnerId,
    String base64Image,
  ) => _errands.doc(errandId).collection('receipt').doc('main').set({
    'image': base64Image,
    'runnerId': runnerId,
    'uploadedAt': DateTime.now().millisecondsSinceEpoch,
  });

  Future<String?> getReceipt(String errandId) async {
    final d = await _errands
        .doc(errandId)
        .collection('receipt')
        .doc('main')
        .get();
    return d.data()?['image'] as String?;
  }

  /// Runner records the purchase and heads to drop-off.
  Future<void> markAwaitingDelivery(ErrandModel e, int actualCost) {
    if (actualCost < 0) throw StateError('Enter a valid amount.');
    if (actualCost > e.spendLimit) {
      throw StateError(
        'Actual cost ₱$actualCost is above the approved limit '
        '₱${e.spendLimit}. Ask the requester to approve a higher limit.',
      );
    }
    if (e.receiptRequired && !e.hasReceipt) {
      throw StateError('Upload the receipt photo first.');
    }
    return _errands.doc(e.id).update({
      'status': AppConstants.statusAwaiting,
      'actualCost': actualCost,
      'deliveredAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> setHasReceipt(String errandId) =>
      _errands.doc(errandId).update({'hasReceipt': true});

  /// Requester explicitly authorizes a higher spending limit.
  Future<void> approveSpendLimit(String errandId, int newLimit) =>
      _errands.doc(errandId).update({'spendLimit': newLimit});

  /// Requester cancels while the errand is awaiting approval, still open or
  /// expired. The record is kept (status `cancelled`).
  Future<void> cancelErrand(String id, {String reason = '', String? by}) =>
      _errands.doc(id).update({
        'status': AppConstants.statusCancelled,
        'cancelReason': reason,
        'cancelledBy': ?by,
        if (by != null) 'cancelledAt': DateTime.now().millisecondsSinceEpoch,
      });

  // ------------------------------------------- leaving a running errand
  //
  // Every way out of an accepted errand ends in `cancelled` (the record and
  // its chat stay). The Firestore rules enforce who may do what; these
  // re-read the errand first so a stale screen gets a clear message.

  Future<ErrandModel> _fresh(Transaction tx, String id) async {
    final snap = await tx.get(_errands.doc(id));
    final data = snap.data();
    if (data == null) throw StateError('That errand no longer exists.');
    return ErrandModel.fromMap({...data, 'id': id});
  }

  static String _reason(String reason) {
    final r = reason.trim();
    if (r.isEmpty) throw StateError('Please give a short reason.');
    if (r.length > 300) {
      throw StateError('Keep the reason under 300 characters.');
    }
    return r;
  }

  static StateError _notRunning(ErrandModel e) => StateError(
    e.status == AppConstants.statusCancelled
        ? 'This errand was already cancelled.'
        : 'This errand is no longer in progress.',
  );

  /// Runner gives the errand up before buying anything. It becomes
  /// cancelled, the requester is told, and the runner can accept others.
  Future<void> releaseErrand(String id, String runnerUid, String reason) {
    final r = _reason(reason);
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (e.runnerId != runnerUid) {
        throw StateError('Only the assigned runner can release this errand.');
      }
      if (!e.isRunning) throw _notRunning(e);
      if (!e.canRunnerRelease) {
        throw StateError(
          'You already recorded a purchase. Ask the requester to cancel with '
          'you, or raise a dispute.',
        );
      }
      tx.update(_errands.doc(id), {
        'status': AppConstants.statusCancelled,
        'cancelReason': 'Runner released the errand: $r',
        'cancelledBy': runnerUid,
        'cancelledAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  /// Requester cancels an errand the runner left overdue, before anything
  /// was bought.
  Future<void> cancelOverdue(String id, String requesterUid, String reason) {
    final r = _reason(reason);
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (e.requesterId != requesterUid) {
        throw StateError('Only the requester can cancel this errand.');
      }
      if (!e.isRunning) throw _notRunning(e);
      if (!e.canRequesterCancelOverdue) {
        throw StateError(
          e.purchaseRecorded
              ? 'The runner already recorded a purchase. Request a '
                    'cancellation instead, or raise a dispute.'
              : 'You can cancel on your own '
                    '${AppConstants.overdueCancelGraceMinutes} minutes after '
                    'the deadline. Until then, request a cancellation.',
        );
      }
      tx.update(_errands.doc(id), {
        'status': AppConstants.statusCancelled,
        'cancelReason': 'Cancelled by requester (overdue): $r',
        'cancelledBy': requesterUid,
        'cancelledAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  /// Either party asks to cancel a running errand; the other must agree.
  Future<void> requestCancel(String id, String uid, String reason) {
    final r = _reason(reason);
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.involves(uid)) throw StateError('This is not your errand.');
      if (!e.isRunning) throw _notRunning(e);
      if (e.cancelRequestedBy != null) {
        throw StateError(
          e.cancelRequestedBy == uid
              ? 'You already asked to cancel. Waiting for a reply.'
              : 'The other person already asked to cancel. Answer their '
                    'request instead.',
        );
      }
      tx.update(_errands.doc(id), {
        'cancelRequestedBy': uid,
        'cancelRequestReason': r,
        'cancelRequestedAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  static const _noEscalation = {
    'cancelEscalatedAt': null,
    'cancelEscalation': null,
    'cancelEscalatedBy': null,
    'cancelAgreedBy': null,
  };

  static const _noRequest = {
    'cancelRequestedBy': null,
    'cancelRequestReason': '',
    'cancelRequestedAt': null,
  };

  /// The other party approves or declines; the one who asked can withdraw
  /// with [approve] false.
  ///
  /// Approving before anything was bought cancels the errand at once.
  /// Approving after money was spent cancels the delivery too (the runner
  /// is free at once); the expense is settled separately by USG/OSA
  /// ([CancelAnswer.cancelledExpensePending]). Once an unanswered case is
  /// with USG/OSA only the asker can still withdraw it.
  Future<CancelAnswer> answerCancel(
    String id,
    String uid, {
    required bool approve,
  }) {
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.involves(uid)) throw StateError('This is not your errand.');
      final by = e.cancelRequestedBy;
      if (by == null) {
        throw StateError(
          e.status == AppConstants.statusCancelled
              ? 'This errand was already cancelled.'
              : 'There is no cancellation request any more.',
        );
      }
      if (!e.isRunning) throw _notRunning(e);
      final ref = _errands.doc(id);
      if (!approve) {
        if (e.isEscalated && by != uid) {
          throw StateError(
            'USG/OSA is already reviewing this request. They will decide.',
          );
        }
        tx.update(ref, {..._noRequest, ..._noEscalation});
        return by == uid ? CancelAnswer.withdrawn : CancelAnswer.declined;
      }
      if (by == uid) {
        throw StateError('The other person has to approve your request.');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      if (e.purchaseRecorded) {
        if (e.cancelEscalatedAt != null) {
          throw StateError('USG/OSA is already reviewing this request.');
        }
        tx.update(ref, _agreedAfterPurchase(e, uid, now));
        return CancelAnswer.cancelledExpensePending;
      }
      tx.update(ref, {
        'status': AppConstants.statusCancelled,
        'cancelReason': 'Cancelled by agreement: ${e.cancelRequestReason}',
        'cancelledBy': uid,
        'cancelledAt': now,
      });
      return CancelAnswer.cancelled;
    });
  }

  /// Both agreed after money was spent: the delivery is cancelled now (the
  /// runner is free at once) and the expense waits for USG/OSA. The cost,
  /// receipt and reason stay on the record.
  static Map<String, dynamic> _agreedAfterPurchase(
    ErrandModel e,
    String uid,
    int now,
  ) => {
    'status': AppConstants.statusCancelled,
    'cancelReason': 'Cancelled by agreement: ${e.cancelRequestReason}',
    'cancelledBy': uid,
    'cancelledAt': now,
    'settlementStatus': 'pending',
    'settlementRequestedAt': now,
  };

  /// Finishes a cancellation both sides agreed to before this release
  /// (sent to USG/OSA while still running): same result as agreeing now.
  Future<void> finishAgreedCancel(String id, String uid) {
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.isRunning) throw _notRunning(e);
      if (!e.agreedAwaitingFinish ||
          !{e.cancelRequestedBy, e.cancelAgreedBy}.contains(uid)) {
        throw StateError('There is no agreed cancellation to finish.');
      }
      tx.update(
        _errands.doc(id),
        _agreedAfterPurchase(e, uid, DateTime.now().millisecondsSinceEpoch),
      );
    });
  }

  /// Admin records how money spent on a cancelled errand is settled
  /// ("Requester pays ₱100 in cash"), with an audit entry in the same
  /// write. The delivery stays cancelled; nothing is erased.
  Future<void> settleExpense(
    String id, {
    required String adminId,
    required String note,
  }) {
    final n = _reason(note);
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.settlementPending) {
        throw StateError(
          e.settlementStatus == 'settled'
              ? 'This expense was already settled.'
              : 'There is no expense waiting to be settled.',
        );
      }
      final log = _logs.doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: 'settle_expense',
          targetType: 'errand',
          targetId: id,
          reason: n,
        ),
      );
      tx.update(_errands.doc(id), {
        'settlementStatus': 'settled',
        'settledBy': adminId,
        'settledAt': DateTime.now().millisecondsSinceEpoch,
        'settlementNote': n,
        'settlementLogId': log.id,
      });
    });
  }

  /// Sends a cancellation request nobody answered within
  /// [AppConstants.cancelResponseMinutes] to USG/OSA. Either side may do it;
  /// the scheduled Netlify job does it for everyone as well.
  Future<void> escalateCancel(String id, String uid) {
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.involves(uid)) throw StateError('This is not your errand.');
      if (!e.isRunning) throw _notRunning(e);
      if (!e.hasCancelRequest) {
        throw StateError('There is no cancellation request any more.');
      }
      if (e.cancelEscalatedAt != null) {
        throw StateError('USG/OSA is already reviewing this request.');
      }
      if (!e.canEscalateCancel) {
        throw StateError(
          'The other side has until ${_hm(e.cancelReplyBy!)} to answer.',
        );
      }
      tx.update(_errands.doc(id), {
        'cancelEscalatedAt': DateTime.now().millisecondsSinceEpoch,
        'cancelEscalation': 'no_response',
        'cancelEscalatedBy': uid,
      });
    });
  }

  static String _hm(int ms) {
    final t = DateTime.fromMillisecondsSinceEpoch(ms);
    final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
    return '$h:${t.minute.toString().padLeft(2, '0')} '
        '${t.hour < 12 ? 'AM' : 'PM'}';
  }

  /// Admin settles a case sent to USG/OSA, with a note both students see
  /// and an audit entry written in the same transaction:
  ///
  /// * `cancelled`: the errand is cancelled; the runner is free and the
  ///   requester can repost. Settle any money spent as the note says.
  /// * `continue`: the request is closed and the errand goes on.
  /// * `completed`: marked completed; the requester is asked to pay.
  ///
  /// Nothing is deleted; receipts and costs stay on the record.
  Future<ErrandModel> resolveCancel(
    String id, {
    required String adminId,
    required String outcome,
    required String note,
  }) {
    if (!const {'cancelled', 'continue', 'completed'}.contains(outcome)) {
      throw ArgumentError.value(outcome, 'outcome');
    }
    final n = _reason(note);
    return _db.runTransaction((tx) async {
      final e = await _fresh(tx, id);
      if (!e.isRunning) throw _notRunning(e);
      if (!e.isEscalated) {
        throw StateError(
          e.hasCancelRequest
              ? 'This request was not sent to USG/OSA. The other side can '
                    'still answer it.'
              : 'There is no cancellation request any more.',
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final log = _logs.doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: 'resolve_cancel',
          targetType: 'errand',
          targetId: id,
          reason: '$outcome: $n',
        ),
      );
      tx.update(_errands.doc(id), {
        'cancelResolvedBy': adminId,
        'cancelResolvedAt': now,
        'cancelResolution': outcome,
        'cancelResolutionNote': n,
        'cancelResolutionLogId': log.id,
        ...switch (outcome) {
          'cancelled' => {
            'status': AppConstants.statusCancelled,
            'cancelReason': 'Cancelled by USG/OSA: $n',
            'cancelledBy': adminId,
            'cancelledAt': now,
          },
          'completed' => {
            'status': AppConstants.statusHandedOff,
            'completedAt': now,
          },
          _ => {..._noRequest, ..._noEscalation},
        },
      });
      return e;
    });
  }

  /// Removes a finished errand from this person's lists, or restores it.
  /// Only their own entry changes; the errand itself is untouched.
  Future<void> setHidden(String id, String uid, {required bool hidden}) =>
      _errands.doc(id).update({
        'hiddenBy': hidden
            ? FieldValue.arrayUnion([uid])
            : FieldValue.arrayRemove([uid]),
      });

  // ----------------------------------------------------------- expiry

  /// Marks an open errand nobody accepted in time as `expired`. Normally the
  /// scheduled Netlify job does this; the requester's app also does it when
  /// they open such an errand, so they never wait for the job.
  Future<void> markExpired(ErrandModel e) async {
    if (e.status != AppConstants.statusPosted || !e.isExpired) return;
    await _errands.doc(e.id).update({
      'status': AppConstants.statusExpired,
      'expiredAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  /// Reopens an expired errand to runners with a fresh time limit. Same
  /// errand, same ID; it was already approved, so no new review is needed.
  /// At most [AppConstants.maxRenewals] times; after that, repost it.
  Future<void> renewErrand(String errandId, {required int minutes}) {
    if (!AppConstants.timeLimits.contains(minutes)) {
      throw StateError('Choose one of the offered time limits.');
    }
    final ref = _errands.doc(errandId);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) throw StateError('That errand no longer exists.');
      final e = ErrandModel.fromMap({...data, 'id': errandId});
      if (!e.isExpired) {
        throw StateError(
          e.isOpen
              ? 'This errand is already open to runners.'
              : 'Only expired errands can be renewed.',
        );
      }
      if (e.repostedAs != null) {
        throw StateError('You already reposted this errand.');
      }
      if (e.renewCount >= AppConstants.maxRenewals) {
        throw StateError(
          'This errand was renewed ${AppConstants.maxRenewals} times. '
          'Repost it as a new errand instead.',
        );
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      tx.update(ref, {
        'status': AppConstants.statusPosted,
        'timeLimitMinutes': minutes,
        'renewedAt': now,
        'deadlineAt': now + minutes * 60000,
        'renewCount': e.renewCount + 1,
      });
    });
  }

  /// Links an expired or cancelled errand to the new errand it was
  /// reposted as, so it cannot be renewed or reposted again.
  Future<void> markReposted(String expiredId, String newErrandId) =>
      _errands.doc(expiredId).update({'repostedAs': newErrandId});

  static const int maxPinAttempts = 5;

  /// Hand-off confirmation. Each guess is first recorded as an immutable
  /// attempt (max 5 per errand, enforced by the rules); the status change is
  /// only accepted when that recorded guess matches the private, unexpired
  /// PIN. Returns nothing on success, throws with attempts left otherwise.
  Future<void> confirmHandoff(
    String errandId,
    String pin, {
    String? runnerUid,
  }) async {
    final code = pin.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      throw StateError('Enter the 6-digit code.');
    }
    final uid = runnerUid ?? FirebaseAuth.instance.currentUser!.uid;
    final attempts = _errands.doc(errandId).collection('attempts');
    final used = (await attempts.get()).docs.length;
    if (used >= maxPinAttempts) {
      throw StateError(
        'Too many wrong codes. Ask the requester to tap "Reset attempts" '
        'on their hand-off code.',
      );
    }
    final n = used + 1;
    try {
      await attempts.doc('$n').set({
        'pin': code,
        'runnerId': uid,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw StateError('Could not record this attempt. Please try again.');
      }
      rethrow;
    }
    try {
      await _errands.doc(errandId).update({
        'status': AppConstants.statusHandedOff,
        'pinAttempt': code,
        'attemptNo': n,
        'completedAt': DateTime.now().millisecondsSinceEpoch,
      });
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        final left = maxPinAttempts - n;
        throw StateError(
          'Invalid, expired or already used code. '
          '${left > 0 ? '$left attempt${left == 1 ? '' : 's'} left.' : 'No attempts left; ask the requester to reset.'}',
        );
      }
      rethrow;
    }
  }

  /// Number of PIN guesses recorded for an errand.
  Stream<int> watchPinAttempts(String errandId) => _errands
      .doc(errandId)
      .collection('attempts')
      .snapshots()
      .map((s) => s.docs.length);

  /// Requester (or admin) clears the guess history after a lock-out.
  Future<void> resetPinAttempts(String errandId) async {
    final docs =
        (await _errands.doc(errandId).collection('attempts').get()).docs;
    final batch = _db.batch();
    for (final d in docs) {
      batch.delete(d.reference);
    }
    await batch.commit();
  }

  Future<void> raiseDispute(String errandId, String reason) => _errands
      .doc(errandId)
      .update({'status': AppConstants.statusDisputed, 'disputeReason': reason});

  /// Admin closes a dispute by moving the errand to a final status.
  Future<void> resolveDispute(String errandId, String status) =>
      _errands.doc(errandId).update({'status': status});

  // ---------- Payment & hours ----------

  Future<void> recordPayment({
    required ErrandModel errand,
    required String itemPay,
    required String feePay,
  }) async {
    // Reimburse what the runner actually spent (never above the limit).
    final item = errand.actualCost ?? errand.itemCost;
    final pts =
        (itemPay == AppConstants.payPoints ? item : 0) +
        (feePay == AppConstants.payPoints ? errand.serviceFee : 0);

    final t = TransactionModel(
      id: errand.id,
      errandId: errand.id,
      requesterId: errand.requesterId,
      runnerId: errand.runnerId ?? '',
      itemCost: item,
      serviceFee: errand.serviceFee,
      itemPayMethod: itemPay,
      feePayMethod: feePay,
      pointsToRunner: pts,
      hoursEarned: pts / AppConstants.pointsPerHour,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );

    final batch = _db.batch();
    batch.set(_transactions.doc(errand.id), t.toMap());
    if (pts > 0) {
      batch.update(_students.doc(errand.requesterId), {
        'points': FieldValue.increment(-pts),
      });
    }
    batch.update(_errands.doc(errand.id), {
      'status': pts > 0
          ? AppConstants.statusPaid
          : AppConstants.statusFulfilled,
    });
    await batch.commit();
  }

  Stream<TransactionModel?> watchTransaction(String errandId) => _transactions
      .doc(errandId)
      .snapshots()
      .map(
        (d) => d.data() == null ? null : TransactionModel.fromMap(d.data()!),
      );

  Stream<Map<String, TransactionModel>> watchRunnerTransactions(String uid) =>
      _transactions
          .where('runnerId', isEqualTo: uid)
          .snapshots()
          .map(
            (s) => {
              for (final d in s.docs) d.id: TransactionModel.fromMap(d.data()),
            },
          );

  /// Payment records of errands the student requested (points they used).
  Stream<Map<String, TransactionModel>> watchRequesterTransactions(
    String uid,
  ) => _transactions
      .where('requesterId', isEqualTo: uid)
      .snapshots()
      .map(
        (s) => {
          for (final d in s.docs) d.id: TransactionModel.fromMap(d.data()),
        },
      );

  /// The errands behind a runner's payment records, read one by one.
  /// Archiving an errand removes its runner, so archived errands drop out
  /// of [watchMyRuns]; they can still be read by id (finished errands are
  /// visible to students). Errands that cannot be read are left out.
  Future<Map<String, ErrandModel>> errandsByIds(Iterable<String> ids) async {
    final out = <String, ErrandModel>{};
    await Future.wait(
      ids.map((id) async {
        try {
          final d = await _errands.doc(id).get();
          if (d.exists) out[id] = ErrandModel.fromMap(d.data()!);
        } catch (_) {}
      }),
    );
    return out;
  }

  /// Sends one errand's hours for USG/OSA validation.
  Future<String> submitHours(String errandId) => submitHoursBatch([errandId]);

  /// Sends several errands' hours for USG/OSA validation as one
  /// submission (they share its id). Only errands paid in points and not
  /// sent yet can be submitted; the rules refuse anything else, and the
  /// whole batch fails if any errand was already submitted, so nothing is
  /// ever sent twice. The points and hours are the payment records', which
  /// the rules checked when the requester paid. Returns the submission id.
  Future<String> submitHoursBatch(List<String> errandIds) async {
    if (errandIds.isEmpty) throw StateError('Nothing to submit.');
    if (errandIds.length > 400) {
      throw StateError('Too many errands at once. Submit them in parts.');
    }
    final id = _errands.doc().id;
    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = _db.batch();
    for (final e in errandIds) {
      batch.update(_errands.doc(e), {
        'status': AppConstants.statusHoursPending,
        'hoursSubmissionId': id,
        'hoursSubmittedAt': now,
      });
    }
    await batch.commit();
    return id;
  }

  // ---------- Profile ----------

  Future<void> updateStudent(String uid, Map<String, dynamic> data) =>
      _students.doc(uid).update(data);

  // ---------- Admin ----------

  Stream<List<StudentModel>> watchAllStudents() => _students.snapshots().map(
    (s) => s.docs.map((d) => StudentModel.fromMap(d.data())).toList(),
  );

  Stream<StudentModel?> watchStudentDoc(String uid) => _students
      .doc(uid)
      .snapshots()
      .map((d) => d.data() == null ? null : StudentModel.fromMap(d.data()!));

  Stream<List<ErrandModel>> watchAllErrands() =>
      _errands.snapshots().map((s) => _sorted(_toErrands(s)));

  Stream<List<TransactionModel>> watchAllTransactions() =>
      _transactions.snapshots().map(
        (s) => s.docs.map((d) => TransactionModel.fromMap(d.data())).toList(),
      );

  /// USG/OSA decides one errand's submitted hours, in one transaction
  /// with its audit entry. Approving adds the payment record's hours to the
  /// runner's official total; rejecting (remarks required) returns the
  /// points paid to the requester, the existing refund policy. Returns
  /// false if the errand was already decided (never decided twice).
  Future<bool> decideHours({
    required String errandId,
    required String adminId,
    required bool approve,
    String remarks = '',
  }) {
    final note = remarks.trim();
    if (!approve && note.isEmpty) {
      throw StateError('Give a reason for rejecting.');
    }
    final ref = _errands.doc(errandId);
    return _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data();
      if (data == null) throw StateError('Errand not found.');
      final e = ErrandModel.fromMap(data);
      if (e.status != AppConstants.statusHoursPending) return false;
      final tSnap = await tx.get(_transactions.doc(errandId));
      if (tSnap.data() == null) throw StateError('Payment record not found.');
      final t = TransactionModel.fromMap(tSnap.data()!);
      final now = DateTime.now().millisecondsSinceEpoch;
      final log = _db.collection('adminLogs').doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: approve ? 'approve_hours' : 'reject_hours',
          targetType: 'errand',
          targetId: errandId,
          reason: note,
        ),
      );
      tx.update(ref, {
        'status': approve
            ? AppConstants.statusApproved
            : AppConstants.statusRejected,
        'hoursReviewedBy': adminId,
        'hoursReviewedAt': now,
        'hoursRemarks': note,
        'hoursLogId': log.id,
      });
      if (approve) {
        tx.update(_students.doc(e.runnerId), {
          'serviceHours': FieldValue.increment(t.hoursEarned),
        });
      } else {
        tx.update(_students.doc(e.requesterId), {
          'points': FieldValue.increment(t.pointsToRunner),
        });
      }
      return true;
    });
  }

  /// USG/OSA confirms that the school finished processing one errand's
  /// approved hours ("settled"), in one transaction with its audit entry.
  /// Only approved hours, only once (the rules enforce the same); no hours
  /// or points move. Returns false if the errand was already settled.
  Future<bool> settleHours({
    required String errandId,
    required String adminId,
    String remark = '',
  }) {
    final note = remark.trim();
    if (note.length > 400) {
      throw StateError('Keep the remark under 400 characters.');
    }
    final ref = _errands.doc(errandId);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) throw StateError('Errand not found.');
      final e = ErrandModel.fromMap(data);
      if (e.hoursSettledAt != null) return false;
      if (e.status != AppConstants.statusApproved) {
        throw StateError('Only approved hours can be marked as settled.');
      }
      final log = _db.collection('adminLogs').doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: 'settle_hours',
          targetType: 'errand',
          targetId: errandId,
          reason: note,
        ),
      );
      tx.update(ref, {
        'hoursSettledBy': adminId,
        'hoursSettledAt': DateTime.now().millisecondsSinceEpoch,
        'hoursSettlementRemark': note,
        'hoursSettleLogId': log.id,
      });
      return true;
    });
  }

  /// Settles every approved errand of one submission (one transaction
  /// each; already settled errands are skipped, so a retry is safe).
  /// Returns how many errands this call settled.
  Future<int> settleSubmission({
    required List<String> errandIds,
    required String adminId,
    String remark = '',
  }) async {
    var n = 0;
    for (final id in errandIds) {
      if (await settleHours(errandId: id, adminId: adminId, remark: remark)) {
        n++;
      }
    }
    return n;
  }

  /// Decides every errand of one submission, one transaction each (the
  /// rules check each errand's hours or refund on its own). Errands
  /// already decided are skipped, so retrying after a lost connection is
  /// safe. Returns how many errands this call decided.
  Future<int> decideSubmission({
    required List<String> errandIds,
    required String adminId,
    required bool approve,
    String remarks = '',
  }) async {
    var n = 0;
    for (final id in errandIds) {
      if (await decideHours(
        errandId: id,
        adminId: adminId,
        approve: approve,
        remarks: remarks,
      )) {
        n++;
      }
    }
    return n;
  }

  // ---------- Points-to-hours conversion ----------

  CollectionReference<Map<String, dynamic>> get _conversions =>
      _db.collection(HoursConversion.collection);

  /// Adds the points a requester paid for one errand to the runner's
  /// earned balance, once (the errand is marked so it can never be credited
  /// again or submitted the old way). Only the runner can do it; the rules
  /// check the amount against the payment record. Returns false if there
  /// is nothing to credit.
  Future<bool> creditEarnedPoints({
    required String errandId,
    required String uid,
  }) {
    final ref = _errands.doc(errandId);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) return false;
      final e = ErrandModel.fromMap(data);
      if (e.status != AppConstants.statusPaid ||
          e.pointsCredited ||
          e.runnerId != uid) {
        return false;
      }
      final t = (await tx.get(_transactions.doc(errandId))).data();
      final pts = t == null ? 0 : TransactionModel.fromMap(t).pointsToRunner;
      if (pts <= 0) return false;
      tx.update(ref, {
        'pointsCredited': true,
        'pointsCreditedAt': DateTime.now().millisecondsSinceEpoch,
      });
      tx.update(_students.doc(uid), {
        'earnedPoints': FieldValue.increment(pts),
        'lastCreditedErrand': errandId,
      });
      return true;
    });
  }

  /// Credits every errand in [errandIds] (one transaction each; errands
  /// already credited are skipped). Returns how many were credited.
  Future<int> creditAllEarned(String uid, Iterable<String> errandIds) async {
    var n = 0;
    for (final id in errandIds) {
      if (await creditEarnedPoints(errandId: id, uid: uid)) n++;
    }
    return n;
  }

  /// Converts [points] of the runner's earned balance into community
  /// service hours (100 points = 30 minutes) and sends them to USG/OSA.
  /// In one transaction: the balance is read, checked and lowered, and a
  /// pending conversion record is created, so the same points can never
  /// be converted twice. Returns the conversion id.
  Future<String> convertPoints({required String uid, required int points}) {
    if (points <= 0) throw StateError('Enter the points to convert.');
    final ref = _conversions.doc();
    return _db.runTransaction((tx) async {
      final data = (await tx.get(_students.doc(uid))).data();
      if (data == null) throw StateError('Account not found.');
      final balance = StudentModel.fromMap(data).earnedPoints;
      if (points > balance) {
        throw StateError('You only have $balance earned points.');
      }
      tx.set(
        ref,
        HoursConversion.newDoc(
          id: ref.id,
          uid: uid,
          points: points,
          createdAt: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      tx.update(_students.doc(uid), {
        'earnedPoints': balance - points,
        'lastConversionId': ref.id,
      });
      return ref.id;
    });
  }

  /// The student's conversions, newest first.
  Stream<List<HoursConversion>> watchConversions(String uid) =>
      _conversions.where('uid', isEqualTo: uid).snapshots().map(_toConversions);

  /// Every conversion (USG/OSA).
  Stream<List<HoursConversion>> watchAllConversions() =>
      _conversions.snapshots().map(_toConversions);

  List<HoursConversion> _toConversions(QuerySnapshot<Map<String, dynamic>> s) =>
      s.docs.map((d) => HoursConversion.fromMap(d.data())).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// USG/OSA decides a pending conversion, once, with its audit entry in
  /// the same transaction. Approving adds its hours to the student's
  /// official total; rejecting (reason required) returns its points to the
  /// student's earned balance. Returns false if it was already decided.
  Future<bool> decideConversion({
    required String id,
    required String adminId,
    required bool approve,
    String remarks = '',
  }) {
    final note = remarks.trim();
    if (!approve && note.isEmpty) {
      throw StateError('Give a reason for rejecting.');
    }
    if (note.length > 400) {
      throw StateError('Keep the remarks under 400 characters.');
    }
    final ref = _conversions.doc(id);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) throw StateError('Conversion not found.');
      final c = HoursConversion.fromMap(data);
      if (c.state != 'pending') return false;
      final log = _db.collection('adminLogs').doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: approve ? 'approve_conversion' : 'reject_conversion',
          targetType: 'conversion',
          targetId: id,
          reason: note,
        ),
      );
      tx.update(ref, {
        'status': approve ? 'approved' : 'rejected',
        'reviewedBy': adminId,
        'reviewedAt': DateTime.now().millisecondsSinceEpoch,
        'remarks': note,
        'logId': log.id,
      });
      tx.update(
        _students.doc(c.uid),
        approve
            ? {'serviceHours': FieldValue.increment(c.hours)}
            : {'earnedPoints': FieldValue.increment(c.points)},
      );
      return true;
    });
  }

  /// USG/OSA marks an approved conversion as settled (official school
  /// processing finished), once, with its audit entry. Nothing else
  /// changes. Returns false if it was already settled.
  Future<bool> settleConversion({
    required String id,
    required String adminId,
    String remark = '',
  }) {
    final note = remark.trim();
    if (note.length > 400) {
      throw StateError('Keep the remark under 400 characters.');
    }
    final ref = _conversions.doc(id);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) throw StateError('Conversion not found.');
      final c = HoursConversion.fromMap(data);
      if (c.settledAt != null) return false;
      if (c.state != 'approved') {
        throw StateError('Only approved hours can be marked as settled.');
      }
      final log = _db.collection('adminLogs').doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: 'settle_conversion',
          targetType: 'conversion',
          targetId: id,
          reason: note,
        ),
      );
      tx.update(ref, {
        'settledBy': adminId,
        'settledAt': DateTime.now().millisecondsSinceEpoch,
        'settlementRemark': note,
        'settleLogId': log.id,
      });
      return true;
    });
  }

  Future<void> editErrand(
    String id, {
    required String status,
    required String details,
  }) => _errands.doc(id).update({'status': status, 'details': details});

  /// The requester changes their own errand before any runner takes it.
  /// The category stays the same (attachments depend on it). The errand goes
  /// back to USG/OSA review, so an approved errand leaves the runner feed
  /// until it is approved again. Checked again in a transaction, so an
  /// accept that lands first wins and the edit is refused.
  Future<void> editOwnErrand(
    String id, {
    required String requesterId,
    required String title,
    required String details,
    required String pickup,
    required String dropoff,
    required String instructions,
    required int itemCost,
    required int spendLimit,
    required int reward,
    required bool receiptRequired,
    required String urgency,
    required int timeLimitMinutes,
    required int deadlineAt,
  }) {
    final ref = _errands.doc(id);
    return _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      if (!snap.exists) throw StateError('This errand no longer exists.');
      final e = ErrandModel.fromMap(snap.data()!);
      if (e.requesterId != requesterId) {
        throw StateError('Only the requester can edit this errand.');
      }
      if (e.runnerId != null) {
        throw StateError(
          'A runner already accepted this errand, so it can no longer be '
          'edited. Chat with your runner instead.',
        );
      }
      if (e.editCount >= AppConstants.maxEdits) {
        throw StateError(
          'This errand was edited ${AppConstants.maxEdits} times. Cancel it '
          'and post a new one instead.',
        );
      }
      if (!e.canEdit) {
        throw StateError('This errand can no longer be edited.');
      }
      tx.update(ref, {
        'title': title,
        'details': details,
        'pickup': pickup,
        'dropoff': dropoff,
        'instructions': instructions,
        'itemCost': itemCost,
        'spendLimit': spendLimit,
        'serviceFee': reward,
        'receiptRequired': receiptRequired,
        'urgency': urgency,
        'timeLimitMinutes': timeLimitMinutes,
        'deadlineAt': deadlineAt,
        'status': AppConstants.statusPendingReview,
        'editedAt': DateTime.now().millisecondsSinceEpoch,
        'editCount': e.editCount + 1,
      });
    });
  }

  /// Only finished errands that are not archived yet can be archived (the
  /// rules enforce the same).
  static bool canArchive(ErrandModel e) =>
      !e.archived && AppConstants.finishedStatuses.contains(e.status);

  /// Archiving removes who requested and ran the errand and its free-text
  /// notes, and records when and by whom it was archived. Category, title,
  /// places, amounts, status and dates are kept for records. The payment
  /// record (transactions/{id}) is not touched, so recognition hours stay
  /// correct. Each archive also writes an audit entry.
  void _archiveInto(WriteBatch batch, String id, String adminId, int at) {
    batch.update(_errands.doc(id), {
      'archived': true,
      'archivedAt': at,
      'archivedBy': adminId,
      'details': '',
      'instructions': '',
      'requesterId': '',
      'runnerId': null,
    });
    batch.set(
      _logs.doc(),
      adminLog(
        adminId: adminId,
        action: 'archive_errand',
        targetType: 'errand',
        targetId: id,
      )..['at'] = at,
    );
  }

  Future<void> archiveErrand(ErrandModel e, {required String adminId}) {
    if (!canArchive(e)) {
      throw StateError(
        e.archived
            ? '${e.number} is already archived.'
            : 'Only finished errands can be archived.',
      );
    }
    final batch = _db.batch();
    _archiveInto(batch, e.id, adminId, DateTime.now().millisecondsSinceEpoch);
    return batch.commit();
  }

  /// Archives every eligible errand in [errands] and returns how many were
  /// archived. Ineligible or already archived ones are skipped. Batches stay
  /// under Firestore's 500-write limit (two writes per errand).
  Future<int> archiveMany(
    List<ErrandModel> errands, {
    required String adminId,
  }) async {
    final ids = {
      for (final e in errands)
        if (canArchive(e)) e.id,
    }.toList();
    final at = DateTime.now().millisecondsSinceEpoch;
    for (var i = 0; i < ids.length; i += 200) {
      final batch = _db.batch();
      for (final id in ids.skip(i).take(200)) {
        _archiveInto(batch, id, adminId, at);
      }
      await batch.commit();
    }
    return ids.length;
  }

  Future<void> deleteErrand(String id) {
    final batch = _db.batch();
    batch.delete(_errands.doc(id).collection('private').doc('pin'));
    batch.delete(_errands.doc(id).collection('receipt').doc('main'));
    batch.delete(_transactions.doc(id));
    batch.delete(_errands.doc(id));
    return batch.commit();
  }

  Future<void> requestPermission(String uid) =>
      _students.doc(uid).update({'permissionRequested': true});

  Future<void> eraseStudent(String uid) => _students.doc(uid).delete();

  /// Admin: approve / reject a student's verification. The uploaded ID
  /// image is deleted either way (data minimization).
  Future<void> setVerification(String uid, bool approved, {String note = ''}) {
    final batch = _db.batch();
    batch.update(_students.doc(uid), {
      'validationStatus': approved
          ? AppConstants.validationApproved
          : AppConstants.verifyRejected,
      'verificationNote': note,
    });
    batch.delete(_db.collection('verifications').doc(uid));
    return batch.commit();
  }

  /// Suspends or reinstates an account and records it in the audit log.
  Future<void> setSuspended(
    String uid,
    bool suspended, {
    required String adminId,
    String reason = '',
    String? reportId,
  }) {
    final batch = _db.batch();
    batch.update(_students.doc(uid), {
      'suspended': suspended,
      'suspensionReason': suspended ? reason : '',
    });
    batch.set(
      _logs.doc(),
      adminLog(
        adminId: adminId,
        action: suspended ? 'suspend_account' : 'reinstate_account',
        targetType: 'student',
        targetId: uid,
        reason: reason,
        reportId: reportId,
      ),
    );
    return batch.commit();
  }

  // ---------- Admin review & moderation ----------

  CollectionReference<Map<String, dynamic>> get _logs =>
      _db.collection('adminLogs');

  /// One immutable audit-log entry (`adminLogs`). The rules only accept an
  /// entry written by the admin it names.
  static Map<String, dynamic> adminLog({
    required String adminId,
    required String action,
    required String targetType,
    required String targetId,
    String reason = '',
    String? reportId,
  }) => {
    'adminId': adminId,
    'action': action,
    'targetType': targetType,
    'targetId': targetId,
    'reason': reason,
    'reportId': reportId,
    'at': DateTime.now().millisecondsSinceEpoch,
  };

  /// Records that an admin downloaded the errand report (it holds student
  /// details, so every export is accountable). Best effort.
  Future<void> logReportExport({
    required String adminId,
    required int rows,
  }) async {
    try {
      await _logs.doc().set(
        adminLog(
          adminId: adminId,
          action: 'export_errands',
          targetType: 'report',
          targetId: 'errands',
          reason: '$rows errands exported as CSV',
        ),
      );
    } catch (_) {}
  }

  Stream<List<Map<String, dynamic>>> watchAdminLogs() => _logs.snapshots().map(
    (s) => s.docs.map((d) => {'id': d.id, ...d.data()}).toList()
      ..sort(
        (a, b) => ((b['at'] ?? 0) as num).compareTo((a['at'] ?? 0) as num),
      ),
  );

  /// Shared approve / decline / remove transaction: checks the current
  /// status, writes the decision and its audit entry together (the rules
  /// require the entry named by `reviewLogId` to exist in the same write).
  Future<ErrandModel> _review(
    String errandId, {
    required String adminId,
    required String action,
    required Set<String> from,
    required Map<String, dynamic> Function(ErrandModel e, int now) update,
    String reason = '',
    String? reportId,
  }) {
    final ref = _errands.doc(errandId);
    return _db.runTransaction((tx) async {
      final data = (await tx.get(ref)).data();
      if (data == null) throw StateError('This errand no longer exists.');
      final e = ErrandModel.fromMap(data);
      if (!from.contains(e.status)) {
        throw StateError(
          '${e.number} is already ${statusWord(e.status)}. Refresh and try again.',
        );
      }
      if (e.isPendingReview && e.requesterId == adminId) {
        throw StateError('You cannot review an errand you posted yourself.');
      }
      final now = DateTime.now().millisecondsSinceEpoch;
      final log = _logs.doc();
      tx.set(
        log,
        adminLog(
          adminId: adminId,
          action: action,
          targetType: 'errand',
          targetId: errandId,
          reason: reason,
          reportId: reportId,
        ),
      );
      tx.update(ref, {
        ...update(e, now),
        'reviewedBy': adminId,
        'reviewedAt': now,
        'reviewLogId': log.id,
      });
      return e;
    });
  }

  static String statusWord(String s) => switch (s) {
    AppConstants.statusPendingReview => 'awaiting approval',
    AppConstants.statusPosted => 'approved',
    AppConstants.statusDeclined => 'declined',
    AppConstants.statusRemoved => 'removed',
    AppConstants.statusCancelled => 'cancelled',
    _ => 'in progress',
  };

  /// Admin approves a pending request: it becomes open to runners. If the
  /// review took longer than the requested time limit, the runner gets a
  /// fresh window instead of an already-expired errand.
  Future<ErrandModel> approveErrand(
    String errandId, {
    required String adminId,
  }) => _review(
    errandId,
    adminId: adminId,
    action: 'approve_errand',
    from: {AppConstants.statusPendingReview},
    update: (e, now) => {
      'status': AppConstants.statusPosted,
      'deadlineAt': e.deadline > now
          ? e.deadline
          : now + e.timeLimitMinutes * 60000,
    },
  );

  /// Admin declines a pending request with a reason shown to the requester.
  Future<ErrandModel> declineErrand(
    String errandId, {
    required String adminId,
    required String reason,
  }) {
    if (reason.trim().isEmpty) throw StateError('Give a reason for declining.');
    return _review(
      errandId,
      adminId: adminId,
      action: 'decline_errand',
      from: {AppConstants.statusPendingReview},
      reason: reason.trim(),
      update: (e, now) => {
        'status': AppConstants.statusDeclined,
        'reviewNote': reason.trim(),
      },
    );
  }

  /// Statuses an admin may take down after a report.
  static const removableStatuses = {
    AppConstants.statusPosted,
    AppConstants.statusAccepted,
    AppConstants.statusInProgress,
    AppConstants.statusAwaiting,
    AppConstants.statusDisputed,
  };

  /// Admin removes a live errand (e.g. a confirmed report). It disappears
  /// from the runner feed immediately.
  Future<ErrandModel> removeErrand(
    String errandId, {
    required String adminId,
    required String reason,
    String? reportId,
  }) {
    if (reason.trim().isEmpty) throw StateError('Give a reason for removing.');
    return _review(
      errandId,
      adminId: adminId,
      action: 'remove_errand',
      from: removableStatuses,
      reason: reason.trim(),
      reportId: reportId,
      update: (e, now) => {
        'status': AppConstants.statusRemoved,
        'reviewNote': reason.trim(),
      },
    );
  }

  // ---------- Account activity (security log) ----------

  static String get platformName => kIsWeb ? 'web' : defaultTargetPlatform.name;

  /// Records a sign-in, sign-out, password change or profile update for
  /// the signed-in user. Best effort: never blocks the action itself.
  Future<void> recordActivity(
    String uid,
    String type, {
    String role = 'student',
  }) async {
    try {
      await _db.collection('activity').add({
        'uid': uid,
        'type': type,
        'role': role,
        'platform': platformName,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  // ---------- Failed sign-ins ----------
  //
  // Written straight to Firestore by the login screen (the user is not
  // signed in). The email itself is never stored: only its SHA-256
  // fingerprint, so the account owner (whose email the rules hash from the
  // login token) and USG/OSA can match it, plus a masked hint such as
  // "st***@gmail.com". Never the password. Records cannot be changed or
  // deleted (firestore.rules, failedSignIns).

  /// Lower-case hex SHA-256 of the trimmed, lower-case email.
  static String emailHash(String email) =>
      sha256.convert(utf8.encode(email.trim().toLowerCase())).toString();

  /// "student@gmail.com" -> "st***@gmail.com".
  static String maskEmail(String email) {
    final e = email.trim().toLowerCase();
    final at = e.indexOf('@');
    if (at < 0) return '***';
    final user = e.substring(0, at);
    return '${user.length > 2 ? user.substring(0, 2) : user}***${e.substring(at)}';
  }

  static const failedReasons = {'wrong_password', 'disabled', 'too_many'};

  /// Best effort: never slows down or blocks the login screen.
  Future<void> recordFailedSignIn({
    required String email,
    required String reason,
    required String role,
    required String platform,
  }) async {
    try {
      await _db.collection('failedSignIns').add({
        'type': 'sign_in_failed',
        'emailHash': emailHash(email),
        'emailHint': maskEmail(email),
        'reason': failedReasons.contains(reason) ? reason : 'wrong_password',
        'role': role == 'admin' ? 'admin' : 'student',
        'platform': platform.length > 20 ? platform.substring(0, 20) : platform,
        'at': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _newestFirst(
    Iterable<Map<String, dynamic>> l,
  ) => l.toList()
    ..sort((a, b) => ((b['at'] ?? 0) as num).compareTo((a['at'] ?? 0) as num));

  /// Two live lists as one, re-emitted whenever either changes.
  static Stream<List<Map<String, dynamic>>> _merge(
    Stream<List<Map<String, dynamic>>> a,
    Stream<List<Map<String, dynamic>>> b,
  ) {
    late StreamController<List<Map<String, dynamic>>> c;
    List<Map<String, dynamic>>? la, lb;
    final subs = <StreamSubscription>[];
    void emit() {
      if (la != null && lb != null) c.add(_newestFirst([...la!, ...lb!]));
    }

    c = StreamController(
      onListen: () {
        subs.add(
          a.listen((v) {
            la = v;
            emit();
          }, onError: c.addError),
        );
        // A refused read of the failed sign-ins never hides the rest.
        subs.add(
          b.listen(
            (v) {
              lb = v;
              emit();
            },
            onError: (Object _) {
              lb = const [];
              emit();
            },
          ),
        );
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
      },
    );
    return c.stream;
  }

  /// The user's own recent account activity (newest first), including
  /// failed sign-ins on their email.
  Stream<List<Map<String, dynamic>>> watchMyActivity(String uid) {
    final mine = _db
        .collection('activity')
        .where('uid', isEqualTo: uid)
        .snapshots()
        .map((s) => s.docs.map((d) => d.data()).toList());
    String email = '';
    try {
      email = FirebaseAuth.instance.currentUser?.email ?? '';
    } catch (_) {} // Auth not set up (tests): own activity only.
    if (email.isEmpty) return mine.map(_newestFirst);
    return _merge(
      mine,
      _db
          .collection('failedSignIns')
          .where('emailHash', isEqualTo: emailHash(email))
          .snapshots()
          .map((s) => s.docs.map((d) => d.data()).toList()),
    );
  }

  /// Admin: everyone's account activity and failed sign-ins (newest
  /// first, most recent 500 of each).
  Stream<List<Map<String, dynamic>>> watchAllActivity() => _merge(
    _db
        .collection('activity')
        .orderBy('at', descending: true)
        .limit(500)
        .snapshots()
        .map((s) => s.docs.map((d) => d.data()).toList()),
    _db
        .collection('failedSignIns')
        .orderBy('at', descending: true)
        .limit(500)
        .snapshots()
        .map((s) => s.docs.map((d) => d.data()).toList()),
  );

  // ---------- Student ID roster ----------

  DocumentReference<Map<String, dynamic>> get _regConfig =>
      _db.collection('config').doc('registration');

  Stream<bool> watchRosterRequired() =>
      _regConfig.snapshots().map((d) => d.data()?['requireRoster'] == true);

  Future<bool> rosterRequired() async =>
      (await _regConfig.get()).data()?['requireRoster'] == true;

  /// Whether a Student ID may register right now.
  Future<bool> isEligible(String studentId) async {
    if (!await rosterRequired()) return true;
    return (await _db.collection('roster').doc(studentId.trim()).get()).exists;
  }

  Stream<int> watchRosterCount() =>
      _db.collection('roster').snapshots().map((s) => s.docs.length);

  /// Admin: turn the roster check on or off (logged).
  Future<void> setRosterRequired(bool on, {required String adminId}) {
    final batch = _db.batch();
    batch.set(_regConfig, {'requireRoster': on}, SetOptions(merge: true));
    batch.set(
      _logs.doc(),
      adminLog(
        adminId: adminId,
        action: on ? 'roster_required_on' : 'roster_required_off',
        targetType: 'config',
        targetId: 'registration',
      ),
    );
    return batch.commit();
  }

  /// Admin: adds Student IDs to the roster. Each line is
  /// `2024123456[, Full Name[, Program]]`. Returns how many were added and
  /// the lines that were not valid Student IDs.
  Future<({int added, List<String> invalid})> importRoster(
    String text, {
    required String adminId,
  }) async {
    final valid = <String, Map<String, dynamic>>{};
    final invalid = <String>[];
    for (final raw in text.split(RegExp(r'[\r\n]+'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final parts = line.split(RegExp(r'[,\t;]')).map((p) => p.trim()).toList();
      final id = parts.first;
      if (!RegExp(r'^\d{10}$').hasMatch(id)) {
        invalid.add(line);
        continue;
      }
      valid[id] = {
        'studentId': id,
        if (parts.length > 1 && parts[1].isNotEmpty) 'fullName': parts[1],
        if (parts.length > 2 && parts[2].isNotEmpty) 'program': parts[2],
        'addedAt': DateTime.now().millisecondsSinceEpoch,
      };
    }
    final ids = valid.keys.toList();
    for (var i = 0; i < ids.length; i += 400) {
      final batch = _db.batch();
      for (final id in ids.skip(i).take(400)) {
        batch.set(_db.collection('roster').doc(id), valid[id]!);
      }
      await batch.commit();
    }
    if (ids.isNotEmpty) {
      await _logs.add(
        adminLog(
          adminId: adminId,
          action: 'roster_import',
          targetType: 'config',
          targetId: 'roster',
          reason: '${ids.length} Student IDs',
        ),
      );
    }
    return (added: ids.length, invalid: invalid);
  }

  // ---------- Administrator access ----------

  Stream<List<Map<String, dynamic>>> watchAdmins() => _db
      .collection('admins')
      .snapshots()
      .map((s) => s.docs.map((d) => {'uid': d.id, ...d.data()}).toList());

  // ---------- Profile pictures ----------

  /// Profile photos live in `avatars/{uid}` (not the student doc) so that
  /// admin lists and feeds don't download every picture.
  Stream<String?> watchAvatar(String uid) => _db
      .collection('avatars')
      .doc(uid)
      .snapshots()
      .map((d) => d.data()?['image'] as String?);

  Future<void> setAvatar(String uid, String base64Image) =>
      _db.collection('avatars').doc(uid).set({
        'image': base64Image,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });

  Future<void> removeAvatar(String uid) =>
      _db.collection('avatars').doc(uid).delete();

  /// Student: availability / break for runner mode.
  Future<void> setAvailability(String uid, bool available) =>
      _students.doc(uid).update({
        'available': available,
        'breakUntil': available
            ? null
            : DateTime.now()
                  .add(AppConstants.breakLength)
                  .millisecondsSinceEpoch,
      });
}

/// What [FirestoreService.answerCancel] did.
enum CancelAnswer {
  cancelled,

  /// Delivery cancelled; the money already spent waits for USG/OSA.
  cancelledExpensePending,
  declined,
  withdrawn,
}
