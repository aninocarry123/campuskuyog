import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/widgets/idle_timeout.dart';

void main() {
  const limit = Duration(minutes: 30);

  Widget app(IdleTimeout w) => MaterialApp(home: Scaffold(body: w));

  IdleTimeout idle(List<int> calls, {DateTime Function()? now}) => IdleTimeout(
    timeout: limit,
    now: now ?? DateTime.now,
    onTimeout: () async => calls.add(1),
    child: const SizedBox.expand(child: Text('signed in')),
  );

  testWidgets('logs out after the limit with no activity', (t) async {
    final calls = <int>[];
    await t.pumpWidget(app(idle(calls)));
    await t.pump(limit - const Duration(seconds: 1));
    expect(calls, isEmpty);
    await t.pump(const Duration(seconds: 2));
    expect(calls, [1]);
    // Fires only once.
    await t.pump(limit * 2);
    expect(calls, [1]);
  });

  testWidgets('a tap restarts the countdown', (t) async {
    final calls = <int>[];
    await t.pumpWidget(app(idle(calls)));
    await t.pump(const Duration(minutes: 20));
    await t.tap(find.text('signed in'));
    await t.pump(const Duration(minutes: 20));
    expect(calls, isEmpty);
    await t.pump(const Duration(minutes: 11));
    expect(calls, [1]);
  });

  testWidgets('returning from the background after the limit logs out', (
    t,
  ) async {
    final calls = <int>[];
    var clock = DateTime(2026, 1, 1, 8);
    await t.pumpWidget(app(idle(calls, now: () => clock)));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(const Duration(hours: 1));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(calls, [1]);
  });

  testWidgets('returning from the background early keeps the session', (
    t,
  ) async {
    final calls = <int>[];
    var clock = DateTime(2026, 1, 1, 8);
    await t.pumpWidget(app(idle(calls, now: () => clock)));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    clock = clock.add(const Duration(minutes: 5));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    expect(calls, isEmpty);
  });
}
