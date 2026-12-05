import 'package:file_saver/file_saver.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Where a saved report went, for the success message.
enum SavedTo { browser, downloads, chosenFolder, cancelled }

/// Saves a CSV file for the user:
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

  static Future<SavedTo> saveCsv(String name, Uint8List bytes) async {
    final test = debugSave;
    if (test != null) return test(name, bytes);
    final fs = FileSaver.instance;
    if (kIsWeb) {
      await fs.saveToDownloads(
        name: name,
        bytes: bytes,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
      return SavedTo.browser;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        await fs.saveToDownloads(
          name: name,
          bytes: bytes,
          fileExtension: 'csv',
          mimeType: MimeType.csv,
        );
        return SavedTo.downloads;
      } on PlatformException catch (e) {
        if (e.code != 'PermissionDenied') rethrow;
      }
    }
    final path = await fs.saveAs(
      name: name,
      bytes: bytes,
      fileExtension: 'csv',
      mimeType: MimeType.csv,
    );
    return path == null ? SavedTo.cancelled : SavedTo.chosenFolder;
  }
}
