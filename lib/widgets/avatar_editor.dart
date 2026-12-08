import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;

import '../utils/app_colors.dart';

/// Opens the profile-photo editor for [bytes]. The user can drag, zoom and
/// preview the circular crop. Returns the final photo as base64 JPEG, or
/// null when cancelled.
Future<String?> showAvatarEditor(BuildContext context, Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  final image = (await codec.getNextFrame()).image;
  if (!context.mounted) return null;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AvatarEditorDialog(image: image),
  );
}

/// Side of the saved square photo, in pixels.
const int _outputSize = 400;

/// Firestore rule limit for `avatars/{uid}.image` (base64 characters).
const int _maxBase64 = 270000;

class _AvatarEditorDialog extends StatefulWidget {
  final ui.Image image;
  const _AvatarEditorDialog({required this.image});

  @override
  State<_AvatarEditorDialog> createState() => _AvatarEditorDialogState();
}

class _AvatarEditorDialogState extends State<_AvatarEditorDialog> {
  /// Viewport side in logical pixels (set by the layout).
  double _view = 280;

  /// Screen pixels per image pixel, at viewport size [_view].
  double _scale = 1;

  /// Image centre relative to the viewport centre, at viewport size [_view].
  Offset _offset = Offset.zero;

  bool _ready = false;
  bool _saving = false;

  double _baseScale = 1;

  double get _w => widget.image.width.toDouble();
  double get _h => widget.image.height.toDouble();

  /// Photo fills the square.
  double get _fillScale => _view / math.min(_w, _h);

  /// Never zoom out past "fill": the crop circle is always fully covered.
  double get _minScale => _fillScale;
  double get _maxScale => _fillScale * 5;

  /// Zoom as 0..1 for the slider (log scale feels more natural).
  double get _zoomT =>
      (math.log(_scale / _minScale) / math.log(_maxScale / _minScale)).clamp(
        0.0,
        1.0,
      );

  @override
  void dispose() {
    widget.image.dispose();
    super.dispose();
  }

  void _layout(double view) {
    if (_ready && view == _view) return;
    final ratio = _ready ? view / _view : 1.0;
    _view = view;
    if (!_ready) {
      // Start by filling the circle, centred; user can zoom out to see all.
      _scale = _fillScale;
      _offset = Offset.zero;
      _ready = true;
    } else {
      _scale *= ratio;
      _offset *= ratio;
    }
  }

  Offset _clamp(Offset o, double scale) {
    // Big side: keep the photo covering the frame. Small side: keep it inside.
    final bx = (_w * scale - _view).abs() / 2;
    final by = (_h * scale - _view).abs() / 2;
    return Offset(o.dx.clamp(-bx, bx), o.dy.clamp(-by, by));
  }

  /// Zooms to [newScale] keeping the point [focal] (relative to the viewport
  /// centre) fixed under the finger / cursor.
  void _zoomTo(double newScale, {Offset focal = Offset.zero}) {
    final s = newScale.clamp(_minScale, _maxScale);
    final o = focal - (focal - _offset) * (s / _scale);
    setState(() {
      _scale = s;
      _offset = _clamp(o, s);
    });
  }

  void _zoomBy(double factor) => _zoomTo(_scale * factor);

  void _setZoomT(double t) =>
      _zoomTo(_minScale * math.pow(_maxScale / _minScale, t));

  Offset _centred(Offset local) => local - Offset(_view / 2, _view / 2);

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final b64 = await _render();
      if (mounted) Navigator.pop(context, b64);
    } catch (_) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not process this photo. Try another photo or a smaller '
              'one.',
            ),
          ),
        );
      }
    }
  }

  Future<String> _render() async {
    const size = _outputSize;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    _CropPainter(
      image: widget.image,
      scale: _scale,
      offset: _offset,
      view: _view,
    ).paint(canvas, const Size(size + 0.0, size + 0.0));
    final rendered = await recorder.endRecording().toImage(size, size);
    final data = await rendered.toByteData(format: ui.ImageByteFormat.rawRgba);
    rendered.dispose();
    final pic = img.Image.fromBytes(
      width: size,
      height: size,
      bytes: data!.buffer,
      numChannels: 4,
    );
    for (var q = 88; ; q -= 12) {
      final b64 = base64Encode(img.encodeJpg(pic, quality: q));
      if (b64.length < _maxBase64 || q <= 40) return b64;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keep the frame small enough on short screens that Save stays in view.
    final maxView = math.min(320.0, MediaQuery.sizeOf(context).height * 0.38);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Crop profile photo',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Drag to choose what goes inside the circle. Zoom in '
                      'to crop tighter.',
                      style: TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 16),
                    LayoutBuilder(
                      builder: (context, c) {
                        _layout(math.min(c.maxWidth, maxView));
                        return Center(child: _viewport());
                      },
                    ),
                    const SizedBox(height: 8),
                    _zoomControls(),
                    Center(
                      child: TextButton.icon(
                        onPressed: _saving
                            ? null
                            : () => setState(() {
                                _scale = _fillScale;
                                _offset = Offset.zero;
                              }),
                        icon: const Icon(Icons.restart_alt_rounded, size: 18),
                        label: const Text('Reset crop'),
                      ),
                    ),
                    const SizedBox(height: 4),
                    _previewRow(),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: _saving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Text('Save'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _viewport() => Listener(
    onPointerSignal: (e) {
      if (e is PointerScrollEvent && !_saving) {
        _zoomTo(
          _scale * math.exp(-e.scrollDelta.dy / 400),
          focal: _centred(e.localPosition),
        );
      }
    },
    child: GestureDetector(
      onScaleStart: (_) => _baseScale = _scale,
      onScaleUpdate: _saving
          ? null
          : (d) {
              final focal = _centred(d.localFocalPoint);
              // Pan first, then zoom around the current finger position.
              final panned = _offset + d.focalPointDelta;
              final s = (_baseScale * d.scale).clamp(_minScale, _maxScale);
              final o = focal - (focal - panned) * (s / _scale);
              setState(() {
                _scale = s;
                _offset = _clamp(o, s);
              });
            },
      onDoubleTap: () =>
          _zoomTo(_scale < _fillScale * 1.5 ? _fillScale * 2 : _fillScale),
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: SizedBox(
          width: _view,
          height: _view,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  painter: _CropPainter(
                    image: widget.image,
                    scale: _scale,
                    offset: _offset,
                    view: _view,
                  ),
                ),
                const IgnorePointer(
                  child: CustomPaint(painter: _CircleMaskPainter()),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _zoomControls() => Row(
    children: [
      IconButton(
        tooltip: 'Zoom out',
        onPressed: _saving || _scale <= _minScale + 1e-6
            ? null
            : () => _zoomBy(1 / 1.2),
        icon: const Icon(Icons.zoom_out_rounded),
      ),
      Expanded(
        child: Slider(
          value: _zoomT,
          onChanged: _saving ? null : _setZoomT,
          activeColor: AppColors.primary,
        ),
      ),
      IconButton(
        tooltip: 'Zoom in',
        onPressed: _saving || _scale >= _maxScale - 1e-6
            ? null
            : () => _zoomBy(1.2),
        icon: const Icon(Icons.zoom_in_rounded),
      ),
    ],
  );

  Widget _previewRow() => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.field,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        const Expanded(
          child: Text(
            'Preview',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        for (final s in const [72.0, 44.0, 32.0]) ...[
          const SizedBox(width: 12),
          ClipOval(
            child: SizedBox(
              width: s,
              height: s,
              child: CustomPaint(
                painter: _CropPainter(
                  image: widget.image,
                  scale: _scale,
                  offset: _offset,
                  view: _view,
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// Paints the photo as positioned in the editor, scaled to any target size,
/// so the editor, the previews and the saved file all match exactly.
class _CropPainter extends CustomPainter {
  final ui.Image image;
  final double scale;
  final Offset offset;
  final double view;
  const _CropPainter({
    required this.image,
    required this.scale,
    required this.offset,
    required this.view,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / view;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final dst = Rect.fromCenter(
      center: size.center(Offset.zero) + offset * k,
      width: image.width * scale * k,
      height: image.height * scale * k,
    );
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    canvas.drawImageRect(
      image,
      src,
      dst,
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.scale != scale ||
      old.offset != offset ||
      old.view != view ||
      old.image != image;
}

/// Dims everything outside the circle and outlines it.
class _CircleMaskPainter extends CustomPainter {
  const _CircleMaskPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: c, radius: r));
    canvas.drawPath(outside, Paint()..color = Colors.black.withAlpha(120));
    canvas.drawCircle(
      c,
      r - 1,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white,
    );
  }

  @override
  bool shouldRepaint(_CircleMaskPainter old) => false;
}
