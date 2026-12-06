import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../utils/app_constants.dart';
import 'firestore_service.dart';

/// Rules for errand attachments. The server (netlify/lib/attachments-core.js)
/// enforces the same limits and checks again; these only give quick,
/// friendly feedback before anything is sent.
class AttachmentRules {
  AttachmentRules._();

  static const int mb = 1024 * 1024;
  static const int maxFileBytes = 10 * mb;
  static const int maxFiles = 5;
  static const int maxTotalBytes = 25 * mb;

  static const Map<String, String> mimeByExt = {
    'doc': 'application/msword',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'pdf': 'application/pdf',
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
  };

  /// Word and PDF first: they are what printing errands need.
  static const List<String> extensions = [
    'docx',
    'doc',
    'pdf',
    'jpg',
    'jpeg',
    'png',
  ];

  /// Canteen orders take no files.
  static bool allowedFor(String category) =>
      category == AppConstants.catPrint || category == AppConstants.catDocs;

  static String extOf(String name) {
    final i = name.lastIndexOf('.');
    return i > 0 ? name.substring(i + 1).toLowerCase() : '';
  }

  static bool isImage(String ext) =>
      ext == 'jpg' || ext == 'jpeg' || ext == 'png';

  static String typeLabel(String ext) => switch (ext) {
    'doc' || 'docx' => 'Word',
    'pdf' => 'PDF',
    'jpg' || 'jpeg' => 'JPEG image',
    'png' => 'PNG image',
    _ => ext.toUpperCase(),
  };

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < mb) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }

  static bool _starts(Uint8List b, List<int> sig) =>
      b.length >= sig.length &&
      List.generate(sig.length, (i) => b[i] == sig[i]).every((x) => x);

  /// Why this file cannot be attached, or null when it looks fine.
  static String? problem(String name, Uint8List bytes) {
    final ext = extOf(name);
    if (!mimeByExt.containsKey(ext)) {
      return ext == 'docm' || ext == 'dotm'
          ? 'Word files with macros are not allowed. Save it as a normal .docx.'
          : 'Only Word (.doc, .docx), PDF, JPG and PNG files can be attached.';
    }
    if (bytes.isEmpty) return 'This file is empty.';
    if (bytes.length > maxFileBytes) {
      return 'Files can be up to ${maxFileBytes ~/ mb} MB each.';
    }
    final ok = switch (ext) {
      'docx' => _starts(bytes, [0x50, 0x4b, 0x03, 0x04]),
      'doc' => _starts(bytes, [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]),
      'pdf' => _starts(bytes, utf8.encode('%PDF-')),
      'png' => _starts(bytes, [0x89, 0x50, 0x4e, 0x47]),
      _ => _starts(bytes, [0xff, 0xd8, 0xff]),
    };
    return ok ? null : 'This file is damaged or is not really a $ext file.';
  }
}

/// A file the requester picked, not uploaded yet.
class PickedAttachment {
  final String name;
  final Uint8List bytes;
  PickedAttachment(this.name, this.bytes);
  String get ext => AttachmentRules.extOf(name);
  int get size => bytes.length;
}

/// An uploaded, server-verified attachment
/// (errands/{errandId}/attachments/{id}).
class AttachmentModel {
  final String id;
  final String errandId;
  final String name;
  final String ext;
  final String mime;
  final int size;
  final String sha256;
  final int chunks;
  final String uploadedBy;
  final int uploadedAt;
  final String status;

  const AttachmentModel({
    required this.id,
    required this.errandId,
    required this.name,
    required this.ext,
    required this.mime,
    required this.size,
    required this.sha256,
    required this.chunks,
    required this.uploadedBy,
    required this.uploadedAt,
    this.status = 'ready',
  });

  factory AttachmentModel.fromMap(Map<String, dynamic> m) => AttachmentModel(
    id: m['id'] as String? ?? '',
    errandId: m['errandId'] as String? ?? '',
    name: m['name'] as String? ?? 'file',
    ext: m['ext'] as String? ?? '',
    mime: m['mime'] as String? ?? 'application/octet-stream',
    size: (m['size'] as num?)?.toInt() ?? 0,
    sha256: m['sha256'] as String? ?? '',
    chunks: (m['chunks'] as num?)?.toInt() ?? 1,
    uploadedBy: m['uploadedBy'] as String? ?? '',
    uploadedAt: (m['uploadedAt'] as num?)?.toInt() ?? 0,
    status: m['status'] as String? ?? 'ready',
  );
}

/// A failure with a message that can be shown as is.
class AttachmentException implements Exception {
  final String message;
  final int? status;
  AttachmentException(this.message, [this.status]);
  @override
  String toString() => message;
}

/// Uploads, lists, downloads and removes errand attachments through the
/// attachments Netlify Function. Every call sends the user's Firebase ID
/// token; the server decides who may do what.
class AttachmentService {
  AttachmentService._();
  static final instance = AttachmentService._();

  @visibleForTesting
  static http.Client? testClient;
  @visibleForTesting
  static Future<String?> Function()? testToken;

  http.Client get _client => testClient ?? _shared;
  static final http.Client _shared = http.Client();

  Future<String> _token() async {
    final t = testToken != null
        ? await testToken!()
        : await FirebaseAuth.instance.currentUser?.getIdToken();
    if (t == null) throw AttachmentException('Please log in again.', 401);
    return t;
  }

  Future<Map<String, dynamic>> _call(
    Map<String, dynamic> body, {
    int tries = 3,
  }) async {
    Object? last;
    for (var attempt = 1; attempt <= tries; attempt++) {
      try {
        final res = await _client
            .post(
              Uri.parse(AppConstants.attachmentsEndpoint),
              headers: {
                'Authorization': 'Bearer ${await _token()}',
                'Content-Type': 'application/json',
              },
              body: jsonEncode(body),
            )
            .timeout(const Duration(seconds: 60));
        Map<String, dynamic> json;
        try {
          json = jsonDecode(res.body) as Map<String, dynamic>;
        } catch (_) {
          json = const {};
        }
        if (res.statusCode == 200) return json;
        final msg =
            json['error'] as String? ?? 'Server error ${res.statusCode}';
        // Only network-type failures are retried; a refusal is final.
        if (res.statusCode < 500) {
          throw AttachmentException(msg, res.statusCode);
        }
        last = AttachmentException(msg, res.statusCode);
      } on AttachmentException {
        rethrow;
      } catch (e) {
        last = e;
      }
      if (attempt < tries) {
        await Future<void>.delayed(Duration(milliseconds: 600 * attempt));
      }
    }
    if (last is AttachmentException) throw last;
    throw AttachmentException(
      'Could not reach the server. Check your internet and try again.',
    );
  }

  /// Uploads [file] for [errandId]. Reports progress 0..1. Returns only once
  /// the server has stored and verified the whole file. On failure nothing
  /// is left behind and the same call can simply be made again.
  Future<AttachmentModel> upload(
    String errandId,
    PickedAttachment file, {
    void Function(double)? onProgress,
  }) async {
    final local = AttachmentRules.problem(file.name, file.bytes);
    if (local != null) throw AttachmentException(local);
    final hash = sha256.convert(file.bytes).toString();
    final s = await _call({
      'action': 'start',
      'errandId': errandId,
      'name': file.name,
      'size': file.size,
      'sha256': hash,
    }, tries: 2);
    final id = s['attachmentId'] as String;
    final chunkBytes = (s['chunkBytes'] as num).toInt();
    final chunks = (s['chunks'] as num).toInt();
    try {
      for (var i = 0; i < chunks; i++) {
        final end = ((i + 1) * chunkBytes).clamp(0, file.size);
        await _call({
          'action': 'chunk',
          'errandId': errandId,
          'attachmentId': id,
          'index': i,
          'data': base64Encode(file.bytes.sublist(i * chunkBytes, end)),
        });
        onProgress?.call((i + 1) / (chunks + 1));
      }
      final f = await _call({
        'action': 'finish',
        'errandId': errandId,
        'attachmentId': id,
      }, tries: 1);
      onProgress?.call(1);
      return AttachmentModel.fromMap(
        (f['attachment'] as Map).cast<String, dynamic>(),
      );
    } catch (_) {
      // Drop the half-finished upload (the server also sweeps them).
      unawaited(
        _call({
          'action': 'remove',
          'errandId': errandId,
          'attachmentId': id,
        }, tries: 1).then((_) {}, onError: (_) {}),
      );
      rethrow;
    }
  }

  /// Downloads the original file, checks it is byte-for-byte the one that
  /// was uploaded, and returns its bytes.
  Future<Uint8List> download(
    AttachmentModel a, {
    void Function(double)? onProgress,
  }) async {
    final parts = BytesBuilder(copy: false);
    var chunks = a.chunks;
    for (var i = 0; i < chunks; i++) {
      final r = await _call({
        'action': 'download',
        'errandId': a.errandId,
        'attachmentId': a.id,
        'index': i,
      });
      chunks = (r['chunks'] as num).toInt();
      parts.add(base64Decode(r['data'] as String));
      onProgress?.call((i + 1) / chunks);
    }
    final bytes = parts.takeBytes();
    if (bytes.length != a.size ||
        sha256.convert(bytes).toString() != a.sha256) {
      throw AttachmentException(
        'The download was incomplete. Please try again.',
      );
    }
    return bytes;
  }

  Future<void> remove(String errandId, String attachmentId) => _call({
    'action': 'remove',
    'errandId': errandId,
    'attachmentId': attachmentId,
  }, tries: 2);

  /// Attachments of an errand, oldest first. Readable by the requester, the
  /// runner on the errand and admins (firestore.rules).
  Stream<List<AttachmentModel>> watch(String errandId) => FirestoreService
      .instance
      .db
      .collection('errands')
      .doc(errandId)
      .collection('attachments')
      .snapshots()
      .map(
        (q) =>
            q.docs
                .map((d) => AttachmentModel.fromMap({...d.data(), 'id': d.id}))
                .where((a) => a.status == 'ready')
                .toList()
              ..sort((a, b) => a.uploadedAt.compareTo(b.uploadedAt)),
      );
}
