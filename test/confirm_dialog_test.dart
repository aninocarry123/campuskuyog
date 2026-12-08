// The shared confirmation dialog must show any content, including
// KeyValueRow (which measures its width): the Accept errand dialog froze
// on a grey screen when it could not be drawn.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/utils/ui.dart';
import 'package:my_app/widgets/common.dart';

void main() {
  for (final size in [const Size(360, 640), const Size(1366, 768)]) {
    testWidgets('confirm dialog with key-value rows at $size', (t) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      bool? result;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => Scaffold(
              body: TextButton(
                onPressed: () async => result = await confirmDialog(
                  c,
                  title: 'Accept this errand?',
                  message: 'You are committing to complete it.',
                  confirm: 'Accept errand',
                  body: const Column(
                    children: [
                      KeyValueRow('Estimated item cost', '₱10'),
                      KeyValueRow('Your reward', '₱10', bold: true),
                    ],
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.text('Your reward'), findsOneWidget);
      await t.tap(find.text('Accept errand'));
      await t.pumpAndSettle();
      expect(result, isTrue);
    });
  }
}
