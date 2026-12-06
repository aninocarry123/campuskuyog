import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../services/attachment_service.dart';
import '../../services/report_saver.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';

String _err(Object e) => e is AttachmentException ? e.message : errText(e);

/// Opens the real device / browser file picker (Word first) and returns the
/// files that pass the local checks. Problems are shown, never hidden.
/// [room] = how many more files fit, [usedBytes] = size already attached.
Future<List<PickedAttachment>> pickAttachments(
  BuildContext context, {
  required int room,
  required int usedBytes,
}) async {
  if (room <= 0) {
    showMsg(
      context,
      'An errand can have up to ${AttachmentRules.maxFiles} files.',
    );
    return const [];
  }
  final List<PickedAttachment> files;
  try {
    final test = AttachmentPicker.debugPick;
    if (test != null) {
      files = await test();
    } else {
      final picked = await FilePicker.pickFiles(
        dialogTitle: 'Attach document',
        type: FileType.custom,
        allowedExtensions: AttachmentRules.extensions,
      );
      files = [
        for (final f in picked) PickedAttachment(f.name, await f.readAsBytes()),
      ];
    }
  } catch (e) {
    if (context.mounted) showMsg(context, 'Could not open the file picker.');
    return const [];
  }
  final ok = <PickedAttachment>[];
  final problems = <String>[];
  var total = usedBytes;
  for (final f in files) {
    if (ok.length >= room) {
      problems.add(
        '${f.name}: only ${AttachmentRules.maxFiles} files per errand.',
      );
      continue;
    }
    final bytes = f.bytes;
    final p = AttachmentRules.problem(f.name, bytes);
    if (p != null) {
      problems.add('${f.name}: $p');
    } else if (total + bytes.length > AttachmentRules.maxTotalBytes) {
      problems.add(
        '${f.name}: all files together can be up to '
        '${AttachmentRules.maxTotalBytes ~/ AttachmentRules.mb} MB.',
      );
    } else {
      total += bytes.length;
      ok.add(PickedAttachment(f.name, bytes));
    }
  }
  if (problems.isNotEmpty && context.mounted) {
    showMsg(context, problems.join('\n'));
  }
  return ok;
}

/// Test hook for the platform picker.
class AttachmentPicker {
  AttachmentPicker._();
  static Future<List<PickedAttachment>> Function()? debugPick;
}

IconData _icon(String ext) => switch (ext) {
  'doc' || 'docx' => Icons.description_rounded,
  'pdf' => Icons.picture_as_pdf_rounded,
  _ => Icons.image_rounded,
};

Color _color(String ext) => switch (ext) {
  'doc' || 'docx' => AppColors.info,
  'pdf' => AppColors.danger,
  _ => AppColors.purple,
};

/// One file row: icon or image preview, real name, type, size and status.
class AttachmentTile extends StatelessWidget {
  final String name;
  final String ext;
  final int size;
  final String status;
  final Widget? preview;
  final List<Widget> actions;
  const AttachmentTile({
    super.key,
    required this.name,
    required this.ext,
    required this.size,
    required this.status,
    this.preview,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox(
            width: 44,
            height: 44,
            child:
                preview ??
                Container(
                  color: _color(ext).withValues(alpha: 0.12),
                  child: Icon(_icon(ext), color: _color(ext)),
                ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13.5,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${AttachmentRules.typeLabel(ext)} · .$ext · '
                '${AttachmentRules.sizeLabel(size)} · $status',
                style: const TextStyle(
                  fontSize: 12,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
        ...actions,
      ],
    ),
  );
}

/// Post New Errand: files picked before submitting (not uploaded yet).
class AttachmentPickerSection extends StatelessWidget {
  final String category;
  final List<PickedAttachment> files;
  final ValueChanged<List<PickedAttachment>> onChanged;
  const AttachmentPickerSection({
    super.key,
    required this.category,
    required this.files,
    required this.onChanged,
  });

  int get _used => files.fold(0, (s, f) => s + f.size);

  Future<void> _add(BuildContext context) async {
    final more = await pickAttachments(
      context,
      room: AttachmentRules.maxFiles - files.length,
      usedBytes: _used,
    );
    if (more.isNotEmpty) onChanged([...files, ...more]);
  }

  Future<void> _replace(BuildContext context, int i) async {
    final f = await pickAttachments(
      context,
      room: 1,
      usedBytes: _used - files[i].size,
    );
    if (f.isEmpty) return;
    onChanged([...files]..[i] = f.first);
  }

  @override
  Widget build(BuildContext context) {
    final print = category == AppConstants.catPrint;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          print ? 'Document to print' : 'Documents (optional)',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          print
              ? 'Attach the Word (.docx / .doc) or PDF file the runner should '
                    'print. Images (JPG, PNG) are fine too.'
              : 'Attach a Word, PDF or photo of the document if it helps.',
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
        const SizedBox(height: 4),
        Text(
          'Up to ${AttachmentRules.maxFiles} files, '
          '${AttachmentRules.maxFileBytes ~/ AttachmentRules.mb} MB each. '
          'Only you, USG/OSA and the runner who accepts can open them.',
          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        for (final (i, f) in files.indexed)
          AttachmentTile(
            name: f.name,
            ext: f.ext,
            size: f.size,
            status: 'Ready to upload',
            preview: AttachmentRules.isImage(f.ext)
                ? Image.memory(f.bytes, fit: BoxFit.cover)
                : null,
            actions: [
              IconButton(
                tooltip: 'Replace',
                icon: const Icon(Icons.swap_horiz_rounded),
                onPressed: () => _replace(context, i),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.close_rounded),
                onPressed: () => onChanged([...files]..removeAt(i)),
              ),
            ],
          ),
        if (files.length < AttachmentRules.maxFiles)
          OutlinedButton.icon(
            onPressed: () => _add(context),
            icon: const Icon(Icons.attach_file_rounded),
            label: Text(files.isEmpty ? 'Attach document' : 'Attach another'),
          ),
      ],
    );
  }
}

/// Uploads [files] to [errandId] with per-file progress. Failed files can
/// be retried in place; nothing is re-created. Returns how many uploaded.
Future<int> showUploadDialog(
  BuildContext context,
  String errandId,
  List<PickedAttachment> files,
) async {
  final n = await showDialog<int>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UploadDialog(errandId: errandId, files: files),
  );
  return n ?? 0;
}

enum _Up { waiting, uploading, done, failed }

class _UploadDialog extends StatefulWidget {
  final String errandId;
  final List<PickedAttachment> files;
  const _UploadDialog({required this.errandId, required this.files});
  @override
  State<_UploadDialog> createState() => _UploadDialogState();
}

class _UploadDialogState extends State<_UploadDialog> {
  late final _state = List.filled(widget.files.length, _Up.waiting);
  late final _progress = List.filled(widget.files.length, 0.0);
  late final _error = List<String?>.filled(widget.files.length, null);
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    setState(() => _busy = true);
    for (var i = 0; i < widget.files.length; i++) {
      if (_state[i] == _Up.done) continue;
      setState(() {
        _state[i] = _Up.uploading;
        _progress[i] = 0;
        _error[i] = null;
      });
      try {
        await AttachmentService.instance.upload(
          widget.errandId,
          widget.files[i],
          onProgress: (p) {
            if (mounted) setState(() => _progress[i] = p);
          },
        );
        if (mounted) setState(() => _state[i] = _Up.done);
      } catch (e) {
        if (mounted) {
          setState(() {
            _state[i] = _Up.failed;
            _error[i] = _err(e);
          });
        }
      }
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (_state.every((s) => s == _Up.done)) {
      Navigator.pop(context, _state.length);
    }
  }

  int get _done => _state.where((s) => s == _Up.done).length;

  @override
  Widget build(BuildContext context) {
    final failed = _state.contains(_Up.failed);
    return PopScope(
      canPop: false,
      child: AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          failed && !_busy ? 'Some files did not upload' : 'Uploading files…',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (i, f) in widget.files.indexed) ...[
                  AttachmentTile(
                    name: f.name,
                    ext: f.ext,
                    size: f.size,
                    status: switch (_state[i]) {
                      _Up.waiting => 'Waiting',
                      _Up.uploading =>
                        'Uploading ${(_progress[i] * 100).round()}%',
                      _Up.done => 'Uploaded',
                      _Up.failed => 'Upload failed',
                    },
                    actions: [
                      if (_state[i] == _Up.done)
                        const Icon(
                          Icons.check_circle_rounded,
                          color: AppColors.success,
                        ),
                      if (_state[i] == _Up.failed)
                        const Icon(
                          Icons.error_rounded,
                          color: AppColors.danger,
                        ),
                    ],
                  ),
                  if (_state[i] == _Up.uploading)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: LinearProgressIndicator(value: _progress[i]),
                    ),
                  if (_error[i] != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        _error[i]!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 12.5,
                        ),
                      ),
                    ),
                ],
                if (failed && !_busy)
                  const Text(
                    'Your errand is saved. Retry now, or add the files later '
                    'from the errand page.',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          if (failed && !_busy) ...[
            TextButton(
              onPressed: () => Navigator.pop(context, _done),
              child: const Text('Later'),
            ),
            FilledButton(onPressed: _run, child: const Text('Retry')),
          ],
        ],
      ),
    );
  }
}

/// Errand page: the errand's files.
/// * requester: sees, downloads, adds and removes them (until the runner
///   starts);
/// * runner on the errand and USG/OSA: see and download them;
/// * other runners: only "N files attached", never names or contents.
class ErrandAttachmentsCard extends StatelessWidget {
  final ErrandModel errand;
  final String viewerUid;
  final bool isAdmin;
  const ErrandAttachmentsCard({
    super.key,
    required this.errand,
    required this.viewerUid,
    this.isAdmin = false,
  });

  bool get _isRequester => errand.requesterId == viewerUid;
  bool get _canSee => _isRequester || errand.runnerId == viewerUid || isAdmin;
  bool get _editable =>
      _isRequester &&
      AttachmentRules.allowedFor(errand.category) &&
      const {
        AppConstants.statusPendingReview,
        AppConstants.statusPosted,
        AppConstants.statusAccepted,
      }.contains(errand.status);

  @override
  Widget build(BuildContext context) {
    if (!_canSee) {
      if (errand.attachmentCount == 0) return const SizedBox.shrink();
      final n = errand.attachmentCount;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InfoBox.text(
          '$n file${n == 1 ? '' : 's'} attached. The runner who accepts '
          'this errand can download ${n == 1 ? 'it' : 'them'}.',
          icon: Icons.attach_file_rounded,
        ),
      );
    }
    if (!_editable && errand.attachmentCount == 0) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<List<AttachmentModel>>(
      stream: AttachmentService.instance.watch(errand.id),
      builder: (context, snap) {
        final list = snap.data ?? const <AttachmentModel>[];
        if (!_editable && list.isEmpty && snap.hasData) {
          return const SizedBox.shrink();
        }
        final used = list.fold<int>(0, (s, a) => s + a.size);
        return CardBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.attach_file_rounded,
                    size: 20,
                    color: AppColors.primary,
                  ),
                  SizedBox(width: 6),
                  Text(
                    'Attachments',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (snap.hasError)
                Text(
                  _err(snap.error!),
                  style: const TextStyle(color: AppColors.danger),
                )
              else if (!snap.hasData)
                const LinearProgressIndicator()
              else if (list.isEmpty)
                const Text(
                  'No files attached yet.',
                  style: TextStyle(color: AppColors.textMuted),
                ),
              for (final a in list) _AttachmentRow(a: a, canRemove: _editable),
              if (_editable && list.length < AttachmentRules.maxFiles) ...[
                const SizedBox(height: 4),
                OutlinedButton.icon(
                  icon: const Icon(Icons.attach_file_rounded),
                  label: const Text('Attach document'),
                  onPressed: () async {
                    final files = await pickAttachments(
                      context,
                      room: AttachmentRules.maxFiles - list.length,
                      usedBytes: used,
                    );
                    if (files.isEmpty || !context.mounted) return;
                    final n = await showUploadDialog(context, errand.id, files);
                    if (n > 0 && context.mounted) {
                      showMsg(context, '$n file${n == 1 ? '' : 's'} uploaded.');
                    }
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _AttachmentRow extends StatefulWidget {
  final AttachmentModel a;
  final bool canRemove;
  const _AttachmentRow({required this.a, required this.canRemove});
  @override
  State<_AttachmentRow> createState() => _AttachmentRowState();
}

class _AttachmentRowState extends State<_AttachmentRow> {
  double? _progress;
  bool _removing = false;

  Future<void> _download() async {
    final a = widget.a;
    setState(() => _progress = 0);
    try {
      final bytes = await AttachmentService.instance.download(
        a,
        onProgress: (p) {
          if (mounted) setState(() => _progress = p);
        },
      );
      final to = await ReportSaver.saveFile(a.name, bytes, a.mime);
      if (!mounted) return;
      showMsg(context, switch (to) {
        SavedTo.browser => 'Downloaded ${a.name}.',
        SavedTo.downloads =>
          'Saved ${a.name} to Downloads. Open it with Word or another '
              'document app to print.',
        SavedTo.chosenFolder => 'Saved ${a.name}.',
        SavedTo.cancelled => 'Download cancelled.',
      });
    } catch (e) {
      if (mounted) showMsg(context, 'Download failed: ${_err(e)}');
    } finally {
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _remove() async {
    final ok = await confirmDialog(
      context,
      title: 'Remove ${widget.a.name}?',
      message: 'The runner will no longer be able to download it.',
      confirm: 'Remove',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _removing = true);
    try {
      await AttachmentService.instance.remove(widget.a.errandId, widget.a.id);
    } catch (e) {
      if (mounted) showMsg(context, _err(e));
    } finally {
      if (mounted) setState(() => _removing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.a;
    final busy = _progress != null;
    return Column(
      children: [
        AttachmentTile(
          name: a.name,
          ext: a.ext,
          size: a.size,
          status: busy
              ? 'Downloading ${(_progress! * 100).round()}%'
              : 'Uploaded',
          actions: [
            IconButton(
              tooltip: 'Download document',
              onPressed: busy || _removing ? null : _download,
              icon: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    )
                  : const Icon(
                      Icons.download_rounded,
                      color: AppColors.primary,
                    ),
            ),
            if (widget.canRemove)
              IconButton(
                tooltip: 'Remove',
                onPressed: busy || _removing ? null : _remove,
                icon: const Icon(Icons.delete_outline_rounded),
              ),
          ],
        ),
      ],
    );
  }
}
