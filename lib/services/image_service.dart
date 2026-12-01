import 'dart:convert';
import 'dart:typed_data';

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

  /// Raw photo for the profile-photo editor. It is kept at a good resolution
  /// (not stored as-is): the editor crops and compresses it before saving.
  Future<Uint8List?> pickAvatarSource({required bool camera}) async {
    final file = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 90,
    );
    if (file == null) return null;
    final bytes = await file.readAsBytes();
    if (bytes.length > 15 * 1024 * 1024) {
      throw StateError('That photo is too large. Please choose a smaller one.');
    }
    return bytes;
  }
}
