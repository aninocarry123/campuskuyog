import 'dart:convert';

import 'package:image_picker/image_picker.dart';

/// Picks and compresses a photo (receipt or student ID) into base64 so it
/// can be stored in a Firestore document (< 1 MB). This avoids needing a
/// Firebase Storage bucket; switch to Storage if higher resolution is needed.
class ImageService {
  ImageService._();
  static final ImageService instance = ImageService._();

  final ImagePicker _picker = ImagePicker();

  static const int maxBytes = 700 * 1024;

  Future<String?> pick({
    required bool camera,
    double maxWidth = 1000,
    double maxHeight = 1400,
    int quality = 60,
    int limitBytes = maxBytes,
    bool frontCamera = false,
  }) async {
    final file = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: frontCamera
          ? CameraDevice.front
          : CameraDevice.rear,
      maxWidth: maxWidth,
      maxHeight: maxHeight,
      imageQuality: quality,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > limitBytes) {
      throw StateError(
        'That photo is too large (${bytes.length ~/ 1024} KB). '
        'Try again with a closer, simpler shot.',
      );
    }
    return base64Encode(bytes);
  }

  /// Small square-ish photo for profile pictures (~30-80 KB).
  Future<String?> pickAvatar({required bool camera}) => pick(
    camera: camera,
    maxWidth: 480,
    maxHeight: 480,
    quality: 70,
    limitBytes: 200 * 1024,
    frontCamera: true,
  );
}
