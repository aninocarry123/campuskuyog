import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../utils/app_colors.dart';

/// A row of digit boxes backed by one invisible text field.
///
/// Using a single field (rather than one per box) means typing moves to the
/// next box on its own, backspace moves back, and pasting a whole code
/// ("123456" or "123 456") fills every box at once. Only digits are kept.
class PinCodeField extends StatefulWidget {
  final TextEditingController controller;
  final FocusNode? focusNode;
  final int length;
  final bool enabled;
  final bool hasError;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const PinCodeField({
    super.key,
    required this.controller,
    this.focusNode,
    this.length = 6,
    this.enabled = true,
    this.hasError = false,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  State<PinCodeField> createState() => _PinCodeFieldState();
}

class _PinCodeFieldState extends State<PinCodeField> {
  FocusNode? _ownFocus;
  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_redraw);
    _focus.addListener(_redraw);
  }

  @override
  void didUpdateWidget(covariant PinCodeField old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_redraw);
      widget.controller.addListener(_redraw);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_redraw);
    _focus.removeListener(_redraw);
    _ownFocus?.dispose();
    super.dispose();
  }

  void _redraw() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    const gap = 8.0;
    final text = widget.controller.text;
    return LayoutBuilder(
      builder: (context, c) {
        final box = math.min(
          52.0,
          (c.maxWidth - gap * (widget.length - 1)) / widget.length,
        );
        final rowWidth = box * widget.length + gap * (widget.length - 1);
        return Center(
          child: SizedBox(
            width: rowWidth,
            height: box * 1.2,
            child: Stack(
              children: [
                Row(
                  children: [
                    for (var i = 0; i < widget.length; i++) ...[
                      if (i > 0) const SizedBox(width: gap),
                      _box(i, text, box),
                    ],
                  ],
                ),
                // The real input sits on top, invisible, so taps focus it
                // and long-press offers Paste.
                Positioned.fill(
                  child: Semantics(
                    label: '${widget.length}-digit PIN',
                    child: TextField(
                      controller: widget.controller,
                      focusNode: _focus,
                      enabled: widget.enabled,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const [AutofillHints.oneTimeCode],
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(widget.length),
                      ],
                      showCursor: false,
                      style: const TextStyle(
                        color: Colors.transparent,
                        fontSize: 1,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        disabledBorder: InputBorder.none,
                        filled: false,
                        counterText: '',
                        contentPadding: EdgeInsets.zero,
                      ),
                      onChanged: widget.onChanged,
                      onSubmitted: widget.onSubmitted,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _box(int i, String text, double size) {
    final filled = i < text.length;
    final active =
        _focus.hasFocus &&
        widget.enabled &&
        (i == text.length || (i == widget.length - 1 && filled));
    final Color border = widget.hasError
        ? AppColors.danger
        : active
        ? AppColors.primary
        : filled
        ? AppColors.primaryMid.withValues(alpha: 0.45)
        : AppColors.border;
    return Container(
      width: size,
      height: size * 1.2,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: widget.enabled ? Colors.white : AppColors.field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border, width: active ? 2 : 1.4),
      ),
      child: Text(
        filled ? text[i] : '',
        style: TextStyle(
          fontSize: size * 0.46,
          fontWeight: FontWeight.w800,
          color: AppColors.text,
        ),
      ),
    );
  }
}
