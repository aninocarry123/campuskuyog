import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:firebase_auth/firebase_auth.dart';

import '../models/errand_model.dart';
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

  Future<void> submitHours(String errandId) => _errands.doc(errandId).update({
    'status': AppConstants.statusHoursPending,
  });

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

  Future<void> approveHours(ErrandModel e, TransactionModel t) {
    final batch = _db.batch();
    batch.update(_errands.doc(e.id), {'status': AppConstants.statusApproved});
    batch.update(_students.doc(t.runnerId), {
      'serviceHours': FieldValue.increment(t.hoursEarned),
    });
    return batch.commit();
  }

  /// Rejecting refunds the requester's points.
  Future<void> rejectHours(ErrandModel e, TransactionModel t) {
    final batch = _db.batch();
    batch.update(_errands.doc(e.id), {'status': AppConstants.statusRejected});
    batch.update(_students.doc(t.requesterId), {
      'points': FieldValue.increment(t.pointsToRunner),
    });
    return batch.commit();
  }

  Future<void> editErrand(
    String id, {
    required String status,
    required String details,
  }) => _errands.doc(id).update({'status': status, 'details': details});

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

  /// The user's own recent account activity (newest first).
  Stream<List<Map<String, dynamic>>> watchMyActivity(String uid) => _db
      .collection('activity')
      .where('uid', isEqualTo: uid)
      .snapshots()
      .map(
        (s) => s.docs.map((d) => d.data()).toList()
          ..sort(
            (a, b) => ((b['at'] ?? 0) as num).compareTo((a['at'] ?? 0) as num),
          ),
      );

  /// Admin: everyone's account activity (newest first, most recent 500).
  Stream<List<Map<String, dynamic>>> watchAllActivity() => _db
      .collection('activity')
      .orderBy('at', descending: true)
      .limit(500)
      .snapshots()
      .map((s) => s.docs.map((d) => d.data()).toList());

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

  /// Removes another administrator's access (logged). The rules never let
  /// an admin revoke themselves, so at least one admin always remains.
  Future<void> revokeAdmin(
    String uid, {
    required String adminId,
    required String reason,
  }) {
    if (uid == adminId) {
      throw StateError('You cannot revoke your own access.');
    }
    final batch = _db.batch();
    batch.delete(_db.collection('admins').doc(uid));
    batch.set(
      _logs.doc(),
      adminLog(
        adminId: adminId,
        action: 'revoke_admin',
        targetType: 'admin',
        targetId: uid,
        reason: reason,
      ),
    );
    return batch.commit();
  }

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
