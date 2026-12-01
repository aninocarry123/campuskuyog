import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:my_app/widgets/avatar_editor.dart';

/// A tall (portrait) test photo, the case that used to get cut off.
Uint8List _portraitPng() {
  final p = img.Image(width: 300, height: 600);
  img.fill(p, color: img.ColorRgb8(30, 120, 200));
  return Uint8List.fromList(img.encodePng(p));
}

void main() {
  for (final size in const [Size(360, 640), Size(1366, 768)]) {
    testWidgets('editor zooms, saves a 400x400 JPEG at $size', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      String? result = 'unset';
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async =>
                    result = await showAvatarEditor(context, _portraitPng()),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.runAsync(() async {
        await tester.tap(find.text('open'));
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(find.text('Crop profile photo'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);

      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
      await tester.drag(find.byType(CustomPaint).first, const Offset(0, 40));
      await tester.pump();
      await tester.tap(find.text('Reset crop'));
      await tester.pump();

      await tester.runAsync(() async {
        await tester.tap(find.text('Save'));
        await Future<void>.delayed(const Duration(seconds: 1));
      });
      await tester.pumpAndSettle();

      expect(result, isNotNull);
      expect(result!.length, lessThan(280000));
      final decoded = img.decodeJpg(base64Decode(result!))!;
      expect(decoded.width, 400);
      expect(decoded.height, 400);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cancel returns null', (tester) async {
    String? result = 'unset';
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await showAvatarEditor(context, _portraitPng()),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.tap(find.text('open'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Cancel'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('Crop profile photo'), findsNothing);
    expect(result, isNull);
  });
}
