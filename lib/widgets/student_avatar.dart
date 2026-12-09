import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/firestore_service.dart';
import '../services/image_service.dart';
import '../utils/app_colors.dart';
import '../utils/ui.dart';
import 'avatar_editor.dart';
import 'common.dart';

/// Decoded photos, so rebuilds don't re-decode base64 every frame.
final Map<String, (String, Uint8List)> _decoded = {};

Uint8List _bytes(String uid, String b64) {
  final hit = _decoded[uid];
  if (hit != null && hit.$1 == b64) return hit.$2;
  final bytes = base64Decode(b64);
  _decoded[uid] = (b64, bytes);
  return bytes;
}

/// Circle showing the student's uploaded profile photo, or their initials
/// when they have not uploaded one yet.
class StudentAvatar extends StatefulWidget {
  final String uid;
  final String name;
  final double size;
  const StudentAvatar({
    super.key,
    required this.uid,
    required this.name,
    this.size = 56,
  });

  @override
  State<StudentAvatar> createState() => _StudentAvatarState();
}

class _StudentAvatarState extends State<StudentAvatar> {
  // Kept across rebuilds: avatars sit in lists that redraw often, and a new
  // stream on every build would re-subscribe to Firestore each time.
  late Stream<String?> _photo = FirestoreService.instance.watchAvatar(
    widget.uid,
  );

  @override
  void didUpdateWidget(StudentAvatar old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid) {
      _photo = FirestoreService.instance.watchAvatar(widget.uid);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
    stream: _photo,
    builder: (context, snap) {
      final uid = widget.uid;
      final name = widget.name;
      final size = widget.size;
      final b64 = snap.data;
      if (b64 == null || b64.isEmpty) return InitialsAvatar(name, size: size);
      return ClipOval(
        child: Image.memory(
          _bytes(uid, b64),
          width: size,
          height: size,
          // Decode at the size shown, not the stored 400x400: feeds show
          // many small avatars at once.
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          fit: BoxFit.cover,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => InitialsAvatar(name, size: size),
        ),
      );
    },
  );
}

/// Large avatar with a camera badge that opens the upload flow.
class EditableAvatar extends StatelessWidget {
  final String uid;
  final String name;
  final double size;
  const EditableAvatar({
    super.key,
    required this.uid,
    required this.name,
    this.size = 88,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Change profile photo',
    child: GestureDetector(
      onTap: () => showAvatarOptions(context, uid: uid, name: name),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          StudentAvatar(uid: uid, name: name, size: size),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              width: size * 0.36,
              height: size * 0.36,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 3),
              ),
              child: Icon(
                Icons.photo_camera_rounded,
                size: size * 0.18,
                color: AppColors.primaryDark,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Upload / take / remove profile photo.
Future<void> showAvatarOptions(
  BuildContext context, {
  required String uid,
  required String name,
}) async {
  final hasPhoto =
      (await FirestoreService.instance.watchAvatar(uid).first)?.isNotEmpty ??
      false;
  if (!context.mounted) return;
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (c) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'Profile photo',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const IconBadge(Icons.upload_rounded, size: 40),
              title: const Text(
                'Upload a photo',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Choose an image from your device'),
              onTap: () => Navigator.pop(c, 'upload'),
            ),
            if (!kIsWeb)
              ListTile(
                leading: const IconBadge(Icons.photo_camera_outlined, size: 40),
                title: const Text(
                  'Take a photo',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                onTap: () => Navigator.pop(c, 'camera'),
              ),
            if (hasPhoto)
              ListTile(
                leading: const IconBadge(
                  Icons.delete_outline_rounded,
                  size: 40,
                  color: AppColors.danger,
                ),
                title: const Text(
                  'Remove photo',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.danger,
                  ),
                ),
                onTap: () => Navigator.pop(c, 'remove'),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;

  if (choice == 'remove') {
    final ok = await confirmDialog(
      context,
      title: 'Remove profile photo?',
      message: 'Your initials will be shown instead.',
      confirm: 'Remove',
      danger: true,
    );
    if (!ok) return;
    try {
      await FirestoreService.instance.removeAvatar(uid);
      if (context.mounted) showMsg(context, 'Profile photo removed.');
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e));
    }
    return;
  }

  // Explicit start value (see HandoffScanner._verify: release web builds
  // can read an unassigned nullable local back as a stray value).
  var edited = '';
  try {
    final source = await ImageService.instance.pickAvatarSource(
      camera: choice == 'camera',
    );
    if (source == null || !context.mounted) return;
    // Let the user zoom / reposition and preview before anything is saved.
    edited = await showAvatarEditor(context, source) ?? '';
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
    return;
  }
  if (edited.isEmpty || !context.mounted) return;
  try {
    await FirestoreService.instance.setAvatar(uid, edited);
    if (context.mounted) showMsg(context, 'Profile photo updated.');
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}
