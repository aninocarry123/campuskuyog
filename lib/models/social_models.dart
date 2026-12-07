/// Notification, chat, rating and report records.
library;

import 'package:cloud_firestore/cloud_firestore.dart';

class AppNotification {
  final String id;
  final String toUid;
  final String fromUid;
  final String type; // accepted | started | receipt | delivered | completed | message | dispute | verification | system
  final String title;
  final String body;
  final String? errandId;
  final bool read;
  final int createdAt;

  const AppNotification({
    required this.id,
    required this.toUid,
    required this.fromUid,
    required this.type,
    required this.title,
    required this.body,
    this.errandId,
    this.read = false,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'toUid': toUid,
    'fromUid': fromUid,
    'type': type,
    'title': title,
    'body': body,
    'errandId': errandId,
    'read': read,
    'createdAt': createdAt,
  };

  factory AppNotification.fromMap(Map<String, dynamic> m) => AppNotification(
    id: m['id'] ?? '',
    toUid: m['toUid'] ?? '',
    fromUid: m['fromUid'] ?? '',
    type: m['type'] ?? 'system',
    title: m['title'] ?? '',
    body: m['body'] ?? '',
    errandId: m['errandId'],
    read: m['read'] ?? false,
    createdAt: (m['createdAt'] ?? 0).toInt(),
  );
}

class ChatThread {
  final String id; // = errandId
  final List<String> participants;
  final String errandNumber;
  final String errandTitle;
  final String lastMessage;
  final String lastSender;
  final int lastAt;
  final Map<String, int> readAt;

  const ChatThread({
    required this.id,
    required this.participants,
    required this.errandNumber,
    required this.errandTitle,
    this.lastMessage = '',
    this.lastSender = '',
    this.lastAt = 0,
    this.readAt = const {},
  });

  bool unreadFor(String uid) =>
      lastSender.isNotEmpty && lastSender != uid && (readAt[uid] ?? 0) < lastAt;

  factory ChatThread.fromMap(String id, Map<String, dynamic> m) => ChatThread(
    id: id,
    participants: List<String>.from(m['participants'] ?? const []),
    errandNumber: m['errandNumber'] ?? '',
    errandTitle: m['errandTitle'] ?? '',
    lastMessage: m['lastMessage'] ?? '',
    lastSender: m['lastSender'] ?? '',
    lastAt: (m['lastAt'] ?? 0).toInt(),
    readAt: {
      for (final e in ((m['readAt'] as Map?) ?? {}).entries)
        '${e.key}': (e.value as num).toInt(),
    },
  );
}

class ChatMessage {
  final String id;
  final String senderId;
  final String text;

  /// When the sender's phone says it was sent (always present).
  final int createdAt;

  /// When the server received it (null for older messages and for a
  /// message that is still on its way).
  final int? sentAt;

  /// True while the message is saved on this phone only.
  final bool pending;

  const ChatMessage({
    required this.id,
    required this.senderId,
    required this.text,
    required this.createdAt,
    this.sentAt,
    this.pending = false,
  });

  /// The time used for ordering and display: the server's clock when
  /// known, so a phone with a wrong clock cannot reorder the chat.
  int get at => sentAt ?? createdAt;

  factory ChatMessage.fromMap(
    String id,
    Map<String, dynamic> m, {
    bool pending = false,
  }) {
    final s = m['sentAt'];
    return ChatMessage(
      id: id,
      senderId: m['senderId'] ?? '',
      text: m['text'] ?? '',
      createdAt: (m['createdAt'] ?? 0).toInt(),
      sentAt: s is Timestamp ? s.millisecondsSinceEpoch : null,
      pending: pending,
    );
  }

  /// Oldest first; ties keep the sender's order.
  static int compare(ChatMessage a, ChatMessage b) {
    final c = a.at.compareTo(b.at);
    if (c != 0) return c;
    final d = a.createdAt.compareTo(b.createdAt);
    return d != 0 ? d : a.id.compareTo(b.id);
  }
}

class RatingModel {
  final String id; // errandId_raterId
  final String errandId;
  final String raterId;
  final String rateeId;
  final String role; // role of the ratee: runner | requester
  final int stars;
  final String feedback;
  final int createdAt;

  const RatingModel({
    required this.id,
    required this.errandId,
    required this.raterId,
    required this.rateeId,
    required this.role,
    required this.stars,
    required this.feedback,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
    'id': id,
    'errandId': errandId,
    'raterId': raterId,
    'rateeId': rateeId,
    'role': role,
    'stars': stars,
    'feedback': feedback,
    'createdAt': createdAt,
  };

  factory RatingModel.fromMap(Map<String, dynamic> m) => RatingModel(
    id: m['id'] ?? '',
    errandId: m['errandId'] ?? '',
    raterId: m['raterId'] ?? '',
    rateeId: m['rateeId'] ?? '',
    role: m['role'] ?? 'runner',
    stars: (m['stars'] ?? 0).toInt(),
    feedback: m['feedback'] ?? '',
    createdAt: (m['createdAt'] ?? 0).toInt(),
  );
}

class ReportModel {
  final String id;
  final String reporterId;
  final String reportedId;
  final String? errandId;
  final String type; // report | dispute | errand
  final String reason;
  final String details;
  final String status; // open | under_review | resolved | dismissed
  final String resolution;
  final int createdAt;
  final int? resolvedAt;

  /// Admin who last handled the report, and what they did.
  final String? reviewedBy;
  final String actionTaken;

  const ReportModel({
    required this.id,
    required this.reporterId,
    required this.reportedId,
    this.errandId,
    required this.type,
    required this.reason,
    required this.details,
    this.status = 'open',
    this.resolution = '',
    required this.createdAt,
    this.resolvedAt,
    this.reviewedBy,
    this.actionTaken = '',
  });

  bool get isOpen => status == 'open';

  bool get isUnderReview => status == 'under_review';

  /// Still waiting for an admin decision.
  bool get needsAction => isOpen || isUnderReview;

  bool get isErrandReport => type == 'errand';

  Map<String, dynamic> toMap() => {
    'id': id,
    'reporterId': reporterId,
    'reportedId': reportedId,
    'errandId': errandId,
    'type': type,
    'reason': reason,
    'details': details,
    'status': status,
    'resolution': resolution,
    'createdAt': createdAt,
    'resolvedAt': resolvedAt,
  };

  factory ReportModel.fromMap(Map<String, dynamic> m) => ReportModel(
    id: m['id'] ?? '',
    reporterId: m['reporterId'] ?? '',
    reportedId: m['reportedId'] ?? '',
    errandId: m['errandId'],
    type: m['type'] ?? 'report',
    reason: m['reason'] ?? '',
    details: m['details'] ?? '',
    status: m['status'] ?? 'open',
    resolution: m['resolution'] ?? '',
    createdAt: (m['createdAt'] ?? 0).toInt(),
    resolvedAt: (m['resolvedAt'] as num?)?.toInt(),
    reviewedBy: m['reviewedBy'],
    actionTaken: m['actionTaken'] ?? '',
  );
}

/// Average rating summary for a user.
class RatingSummary {
  final double average;
  final int count;
  const RatingSummary(this.average, this.count);

  static RatingSummary of(List<RatingModel> list) {
    if (list.isEmpty) return const RatingSummary(0, 0);
    final sum = list.fold<int>(0, (a, r) => a + r.stars);
    return RatingSummary(sum / list.length, list.length);
  }

  String get label => count == 0 ? '—' : average.toStringAsFixed(1);
}

/// Server-verified rating totals (`ratingStats/{uid}`).
class RatingStats {
  final int sum;
  final int count;
  final int runnerSum;
  final int runnerCount;
  final int requesterSum;
  final int requesterCount;

  const RatingStats({
    this.sum = 0,
    this.count = 0,
    this.runnerSum = 0,
    this.runnerCount = 0,
    this.requesterSum = 0,
    this.requesterCount = 0,
  });

  static const empty = RatingStats();

  RatingSummary get all => RatingSummary(count == 0 ? 0 : sum / count, count);
  RatingSummary get asRunner => RatingSummary(
    runnerCount == 0 ? 0 : runnerSum / runnerCount,
    runnerCount,
  );
  RatingSummary get asRequester => RatingSummary(
    requesterCount == 0 ? 0 : requesterSum / requesterCount,
    requesterCount,
  );

  /// Totals after adding one rating (must match the security rules).
  Map<String, dynamic> plus(RatingModel r) {
    final runner = r.role == 'runner';
    return {
      'sum': sum + r.stars,
      'count': count + 1,
      'runnerSum': runnerSum + (runner ? r.stars : 0),
      'runnerCount': runnerCount + (runner ? 1 : 0),
      'requesterSum': requesterSum + (runner ? 0 : r.stars),
      'requesterCount': requesterCount + (runner ? 0 : 1),
      'lastRatingId': r.id,
    };
  }

  factory RatingStats.fromMap(Map<String, dynamic>? m) {
    if (m == null) return empty;
    int v(String k) => ((m[k] ?? 0) as num).toInt();
    return RatingStats(
      sum: v('sum'),
      count: v('count'),
      runnerSum: v('runnerSum'),
      runnerCount: v('runnerCount'),
      requesterSum: v('requesterSum'),
      requesterCount: v('requesterCount'),
    );
  }
}
