import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../models/student_model.dart';
import '../../services/auth_service.dart';
import '../../services/image_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';

class VerificationScreen extends StatelessWidget {
  const VerificationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uid = AuthService.instance.currentUser!.uid;
    return AppShell(
      title: 'Student verification',
      showBack: true,
      body: StreamBuilder<StudentModel?>(
        stream: AuthService.instance.watchStudent(uid),
        builder: (context, snap) {
          if (snap.hasError) return ErrorState(snap.error!);
          final s = snap.data;
          if (s == null) return const Loading();
          return _Body(student: s);
        },
      ),
    );
  }
}

class _Body extends StatefulWidget {
  final StudentModel student;
  const _Body({required this.student});
  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  String? _image;
  bool _loading = false;
  bool _emailOk = AuthService.instance.currentUser?.emailVerified ?? false;
  bool _checking = false;
  bool _resending = false;

  @override
  void initState() {
    super.initState();
    // Catch a link opened since the last sign-in without a button press.
    if (!_emailOk) _checkEmail(quiet: true);
  }

  Future<void> _checkEmail({bool quiet = false}) async {
    setState(() => _checking = true);
    try {
      final ok = await AuthService.instance.refreshEmailVerified();
      if (!mounted) return;
      setState(() => _emailOk = ok);
      if (!quiet) {
        showMsg(
          context,
          ok
              ? 'Email confirmed. You can now upload your student ID.'
              : 'Not confirmed yet. Open the link in the email, then tap '
                    'this again.',
        );
      }
    } catch (e) {
      if (mounted && !quiet) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _resend() async {
    setState(() => _resending = true);
    try {
      await AuthService.instance.resendEmailVerification();
      if (mounted) {
        showMsg(
          context,
          'Link sent to ${widget.student.email}. Check your spam folder too.',
        );
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  Future<void> _pick(bool camera) async {
    try {
      final img = await ImageService.instance.pick(camera: camera);
      if (img != null && mounted) setState(() => _image = img);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    }
  }

  Future<void> _submit() async {
    if (_image == null) {
      showMsg(context, 'Add a photo of your student ID first.');
      return;
    }
    setState(() => _loading = true);
    try {
      await AuthService.instance.submitVerification(
        student: widget.student,
        base64Image: _image!,
      );
      if (mounted) {
        setState(() => _image = null);
        showMsg(context, 'Submitted. USG/OSA will review your ID soon.');
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final status = s.validationStatus;
    final canSubmit =
        status == AppConstants.verifyUnsubmitted ||
        status == AppConstants.verifyRejected;

    final (IconData icon, String title, String body) = switch (status) {
      AppConstants.validationApproved => (
        Icons.verified_rounded,
        'You are verified',
        'You can post and accept errands.',
      ),
      AppConstants.verifyPending => (
        Icons.hourglass_top_rounded,
        'Under review',
        'USG/OSA is checking your ID. This usually takes less than a day.',
      ),
      AppConstants.verifyRejected => (
        Icons.cancel_rounded,
        'Verification rejected',
        s.verificationNote.isEmpty
            ? 'Please upload a clearer photo of your current student ID.'
            : s.verificationNote,
      ),
      _ => (
        Icons.badge_outlined,
        'Verify your student ID',
        'Only verified students can post or accept errands.',
      ),
    };

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        CardBox(
          padding: const EdgeInsets.all(22),
          child: Column(
            children: [
              IconBadge(icon, color: verificationColor(status), size: 64),
              const SizedBox(height: 14),
              Text(
                title,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                body,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textMuted, height: 1.4),
              ),
              const SizedBox(height: 12),
              VerifiedBadge(status),
            ],
          ),
        ),
        const SectionLabel('Your submitted details'),
        CardBox(
          child: Column(
            children: [
              KeyValueRow('Name', s.fullName),
              KeyValueRow('Student ID', s.studentId),
              KeyValueRow('Course', s.program.isEmpty ? '—' : s.program),
              KeyValueRow(
                'Year level',
                s.yearLevel.isEmpty ? '—' : s.yearLevel,
              ),
            ],
          ),
        ),
        if (canSubmit && !_emailOk) ...[
          const SectionLabel('Step 1: Confirm your email'),
          CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.mark_email_unread_outlined,
                  size: 40,
                  color: AppColors.textMuted,
                ),
                const SizedBox(height: 10),
                Text(
                  'We sent a confirmation link to ${s.email}. Open it, then '
                  'come back and tap "I\'ve confirmed it". This makes sure '
                  'the account belongs to you before USG/OSA checks your ID.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                CustomButton(
                  label: 'I\'ve confirmed it',
                  icon: Icons.check_circle_outline,
                  isLoading: _checking,
                  onPressed: _checkEmail,
                ),
                const SizedBox(height: 10),
                CustomButton(
                  label: 'Resend email',
                  icon: Icons.refresh_rounded,
                  outlined: true,
                  isLoading: _resending,
                  onPressed: _resend,
                ),
              ],
            ),
          ),
        ],
        if (canSubmit && _emailOk) ...[
          const SectionLabel('Upload your student ID'),
          CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AspectRatio(
                  aspectRatio: 1.6,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppColors.field,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.border),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: _image == null
                        ? const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.add_a_photo_outlined,
                                size: 40,
                                color: AppColors.textMuted,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Front of your current student ID',
                                style: TextStyle(color: AppColors.textMuted),
                              ),
                            ],
                          )
                        : Image.memory(
                            base64Decode(_image!),
                            fit: BoxFit.cover,
                          ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    if (!kIsWeb) ...[
                      Expanded(
                        child: CustomButton(
                          label: 'Camera',
                          icon: Icons.photo_camera_outlined,
                          outlined: true,
                          onPressed: () => _pick(true),
                        ),
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: CustomButton(
                        label: kIsWeb ? 'Choose photo' : 'Gallery',
                        icon: Icons.photo_library_outlined,
                        outlined: true,
                        onPressed: () => _pick(false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                CustomButton(
                  label: 'Submit for verification',
                  icon: Icons.verified_user_outlined,
                  isLoading: _loading,
                  onPressed: _submit,
                ),
              ],
            ),
          ),
        ],
        InfoBox.text(
          'Privacy: only USG/OSA administrators can see your ID photo, and it '
          'is deleted as soon as they approve or reject it. Cover anything '
          'not needed (e.g. signature, address) before taking the photo.',
          icon: Icons.privacy_tip_outlined,
        ),
      ],
    );
  }
}
