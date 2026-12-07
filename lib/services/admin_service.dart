import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../utils/app_constants.dart';

/// An administrator as the Super Admin sees it.
class AdminInfo {
  final String uid, fullName, email, office, role, status;
  final int createdAt;
  const AdminInfo({
    required this.uid,
    required this.fullName,
    required this.email,
    required this.office,
    required this.role,
    required this.status,
    required this.createdAt,
  });
  bool get isSuper => role == AdminService.superAdmin;
  bool get active => status == 'active';
  factory AdminInfo.fromMap(Map<String, dynamic> m) => AdminInfo(
    uid: '${m['uid']}',
    fullName: '${m['fullName'] ?? ''}',
    email: '${m['email'] ?? ''}',
    office: '${m['office'] ?? ''}',
    role: '${m['role'] ?? AdminService.admin}',
    status: '${m['status'] ?? 'active'}',
    createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
  );
}

/// An invitation (never includes its code).
class AdminInvitation {
  final String id, email, role, office, state, createdByName;
  final int createdAt, expiresAt;
  final int? usedAt;
  const AdminInvitation({
    required this.id,
    required this.email,
    required this.role,
    required this.office,
    required this.state,
    required this.createdByName,
    required this.createdAt,
    required this.expiresAt,
    this.usedAt,
  });
  factory AdminInvitation.fromMap(Map<String, dynamic> m) => AdminInvitation(
    id: '${m['invitationId']}',
    email: '${m['email'] ?? ''}',
    role: '${m['role'] ?? AdminService.admin}',
    office: '${m['office'] ?? ''}',
    state: '${m['state'] ?? 'pending'}',
    createdByName: '${m['createdByName'] ?? ''}',
    createdAt: (m['createdAt'] as num?)?.toInt() ?? 0,
    expiresAt: (m['expiresAt'] as num?)?.toInt() ?? 0,
    usedAt: (m['usedAt'] as num?)?.toInt(),
  );
}

/// The invitation just created, with its access code. The code is shown to
/// the Super Admin once and never again.
class NewInvitation {
  final String id, code, email, role, office;
  final int expiresAt;
  const NewInvitation({
    required this.id,
    required this.code,
    required this.email,
    required this.role,
    required this.office,
    required this.expiresAt,
  });
}

/// Calls the admin server function (netlify/functions/admin.mjs). Every
/// role decision is made there; this class only sends requests.
class AdminService {
  AdminService._();
  static final AdminService instance = AdminService._();

  static const superAdmin = 'super_admin';
  static const admin = 'admin';

  /// Replaced in tests.
  Future<http.Response> Function(
    Uri url,
    Map<String, String> headers,
    String body,
  )?
  postOverride;

  Future<Map<String, dynamic>> _call(
    String action,
    Map<String, dynamic> body, {
    bool signedIn = true,
  }) async {
    final headers = {'Content-Type': 'application/json'};
    if (signedIn) {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) throw StateError('Please log in again.');
      headers['Authorization'] = 'Bearer ${await user.getIdToken()}';
    }
    final payload = jsonEncode({'action': action, ...body});
    final url = Uri.parse(AppConstants.adminEndpoint);
    final http.Response res;
    try {
      res =
          await (postOverride?.call(url, headers, payload) ??
                  http.post(url, headers: headers, body: payload))
              .timeout(const Duration(seconds: 25));
    } catch (_) {
      throw StateError('You appear to be offline. Check your connection.');
    }
    Map<String, dynamic> json = const {};
    try {
      json = (jsonDecode(res.body) as Map).cast<String, dynamic>();
    } catch (_) {}
    if (res.statusCode == 200) return json;
    throw StateError('${json['error'] ?? 'Something went wrong. Try again.'}');
  }

  /// Registers an invited administrator with their access code. The
  /// account is created on the server; log in afterwards.
  Future<void> redeem({
    required String fullName,
    required String email,
    required String password,
    required String code,
  }) => _call('redeem', {
    'fullName': fullName.trim(),
    'email': email.trim(),
    'password': password,
    'code': code.trim(),
  }, signedIn: false);

  /// Tells the server a login failed, so the account owner and USG/OSA can
  /// see password-guessing attempts. Never sends the password. Best effort:
  /// any error is ignored so the login screen is never slowed or blocked.
  Future<void> reportFailedSignIn({
    required String email,
    required String reason,
    required String role,
    required String platform,
  }) async {
    try {
      await _call('signInFailed', {
        'email': email.trim(),
        'reason': reason,
        'role': role,
        'platform': platform,
      }, signedIn: false);
    } catch (_) {}
  }

  /// One-time Super Admin setup with the server secret.
  Future<void> bootstrap(String secret) async {
    await _call('bootstrap', {'secret': secret.trim()});
    // Pick up the new role claim straight away.
    await FirebaseAuth.instance.currentUser?.getIdToken(true);
  }

  Future<NewInvitation> invite({
    required String email,
    required String role,
    required String office,
  }) async {
    final j = await _call('invite', {
      'email': email.trim(),
      'role': role,
      'office': office,
    });
    return NewInvitation(
      id: '${j['invitationId']}',
      code: '${j['code']}',
      email: '${j['email']}',
      role: '${j['role']}',
      office: '${j['office']}',
      expiresAt: (j['expiresAt'] as num).toInt(),
    );
  }

  Future<({List<AdminInfo> admins, List<AdminInvitation> invitations})>
  list() async {
    final j = await _call('list', const {});
    return (
      admins: [
        for (final m in (j['admins'] as List? ?? const []))
          AdminInfo.fromMap((m as Map).cast<String, dynamic>()),
      ],
      invitations: [
        for (final m in (j['invitations'] as List? ?? const []))
          AdminInvitation.fromMap((m as Map).cast<String, dynamic>()),
      ],
    );
  }

  Future<void> revoke(String invitationId) =>
      _call('revoke', {'invitationId': invitationId});

  Future<void> setStatus(String uid, {required bool active}) => _call(
    'setStatus',
    {'uid': uid, 'status': active ? 'active' : 'inactive'},
  );
}
