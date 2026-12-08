// A tap you can feel, for the taps that should be felt — and only once.
//
// Captures the platform channel's HapticFeedback.vibrate calls.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:projectfit/ui2/ui2.dart';

void main() {
  late List<String> calls;

  setUp(() {
    calls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (m) async {
      if (m.method == 'HapticFeedback.vibrate') calls.add('${m.arguments}');
      return null;
    });
  });

  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  Future<void> pumpShell(WidgetTester t) => t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.light),
        home: AppShell(
          builder: (c, d) => Center(child: Text(d.label)),
          onQuickAdd: () {},
        ),
      ));

  testWidgets('changing tab ticks once; re-tapping the current tab does not',
      (t) async {
    await pumpShell(t);
    await t.tap(find.byIcon(LucideIcons.moon));
    await t.pump();
    expect(calls, ['HapticFeedbackType.selectionClick']);
    await t.tap(find.byIcon(LucideIcons.moon));
    await t.pump();
    expect(calls, hasLength(1));
  });

  testWidgets('the quick-add + confirms with a firmer tap', (t) async {
    await pumpShell(t);
    await t.tap(find.bySemanticsLabel('Log or start something'));
    await t.pump();
    expect(calls, ['HapticFeedbackType.lightImpact']);
  });

  testWidgets('SubTabs tick on a change only', (t) async {
    var index = 0;
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: StatefulBuilder(
          builder: (c, set) => SubTabs(const ['One', 'Two'], index,
              (i) => set(() => index = i)),
        ),
      ),
    ));
    await t.tap(find.text('Two'));
    await t.pump();
    await t.tap(find.text('Two'));
    await t.pump();
    expect(calls, ['HapticFeedbackType.selectionClick']);
  });

  testWidgets('a plain Pressable is silent', (t) async {
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
          body: Pressable(onTap: () {}, child: const Text('tap'))),
    ));
    await t.tap(find.text('tap'));
    await t.pump();
    expect(calls, isEmpty);
  });
}
