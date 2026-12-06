import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where a saved report went, for the success message.
enum SavedTo { browser, downloads, chosenFolder, cancelled }

/// Saves a file (CSV report or errand attachment) for the user:
/// * web: a normal browser download;
/// * Android: straight into the phone's Downloads folder (MediaStore, no
///   permission on Android 10+); on Android 9 and older, where that needs a
///   storage permission, the system "Save to" dialog instead;
/// * iOS / others: the system "Save to" dialog.
class ReportSaver {
  ReportSaver._();

  /// Tests replace this to avoid the platform plugin.
  @visibleForTesting
  static Future<SavedTo> Function(String name, Uint8List bytes)? debugSave;

  static Future<SavedTo> saveCsv(String name, Uint8List bytes) =>
      _save(name, bytes, 'csv', MimeType.csv, null);

  /// Saves a downloaded attachment under its original name and extension
  /// (e.g. "Chapter 1.docx"), byte for byte, the same way as [saveCsv].
  static Future<SavedTo> saveFile(
    String fileName,
    Uint8List bytes,
    String mime,
  ) {
    final dot = fileName.lastIndexOf('.');
    final base = dot > 0 ? fileName.substring(0, dot) : fileName;
    final ext = dot > 0 ? fileName.substring(dot + 1) : '';
    final test = debugSave;
    if (test != null) return test(fileName, bytes);
    return _save(base, bytes, ext, MimeType.custom, mime);
  }

  static Future<SavedTo> _save(
    String name,
    Uint8List bytes,
    String ext,
    MimeType type,
    String? custom,
  ) async {
    final test = debugSave;
    if (test != null) return test(name, bytes);
    final fs = FileSaver.instance;
    if (kIsWeb) {
      await fs.saveToDownloads(
        name: name,
        bytes: bytes,
        fileExtension: ext,
        mimeType: type,
        customMimeType: custom,
      );
      return SavedTo.browser;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await fs.saveToDownloads(
          name: name,
          bytes: bytes,
          fileExtension: ext,
          mimeType: type,
          customMimeType: custom,
        );
        return SavedTo.downloads;
      } on PlatformException catch (e) {
        if (e.code != 'PermissionDenied') rethrow;
      }
    }
    final path = await fs.saveAs(
      name: name,
      bytes: bytes,
      fileExtension: ext,
      mimeType: type,
      customMimeType: custom,
    );
    return path == null ? SavedTo.cancelled : SavedTo.chosenFolder;
  }
}
