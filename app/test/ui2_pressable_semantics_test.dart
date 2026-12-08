// What a control SAYS about its state, not only what it shows.
//
// A disabled Pressable used to expose nothing (no button, no enabled flag), so
// a WeekStrip day with no data was a faint number a screen reader read as
// plain text; the primary-source radio group did not announce which option was
// chosen. These pin the semantics, with synthetic fixtures only.

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ui2/profile/profile.dart' show SetRow;
import 'package:projectfit/ui2/screens/week_strip.dart';
import 'package:projectfit/ui2/ui2.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

Widget _app(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  testWidgets('a disabled-look Pressable is a button that is not enabled',
      (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_app(const Pressable(
      semanticLabel: 'Nothing here',
      disabledLook: true,
      child: Text('3'),
    )));
    final node = t.getSemantics(find.bySemanticsLabel(RegExp('^Nothing here')));
    expect(node.hasFlag(SemanticsFlag.isButton), isTrue);
    expect(node.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
    expect(node.hasFlag(SemanticsFlag.isEnabled), isFalse);
    // …and it LOOKS disabled, not only sounds it.
    expect(
        t.widget<Opacity>(find.descendant(
            of: find.byType(Pressable), matching: find.byType(Opacity))).opacity,
        closeTo(.38, 1e-9));
    h.dispose();
  });

  testWidgets('an enabled Pressable says it is enabled', (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_app(Pressable(
      semanticLabel: 'Go',
      onTap: () {},
      child: const Text('Go'),
    )));
    final node = t.getSemantics(find.bySemanticsLabel(RegExp('^Go')));
    expect(node.hasFlag(SemanticsFlag.isEnabled), isTrue);
    h.dispose();
  });

  testWidgets('SetRow(selected:) is a radio option that says which is chosen',
      (t) async {
    final h = t.ensureSemantics();
    await t.pumpWidget(_app(Column(children: [
      SetRow(LucideIcons.activity, C.blue, 'Alpha',
          chevron: false, selected: true, onTap: () {}),
      SetRow(LucideIcons.watch, C.blue, 'Beta',
          chevron: false, selected: false, onTap: () {}),
    ])));
    final a = t.getSemantics(find.bySemanticsLabel(RegExp('^Alpha')));
    final b = t.getSemantics(find.bySemanticsLabel(RegExp('^Beta')));
    expect(a.hasFlag(SemanticsFlag.isSelected), isTrue);
    expect(b.hasFlag(SemanticsFlag.isSelected), isFalse);
    expect(a.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup), isTrue);
    expect(b.hasFlag(SemanticsFlag.isInMutuallyExclusiveGroup), isTrue);
    h.dispose();
  });

  testWidgets('a WeekStrip day with no data is disabled; days sit 8 pt apart',
      (t) async {
    final h = t.ensureSemantics();
    t.view.physicalSize = const Size(390 * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(_app(WeekStrip(
      day: '2026-11-03',
      // 2026-11-01 is missing on purpose.
      days: const ['2026-11-03', '2026-11-02', '2026-10-31'],
      onDay: (_) {},
      now: DateTime(2026, 11, 3, 15),
    )));
    final gap = find.byKey(const ValueKey('week-2026-11-01'));
    expect(gap, findsOneWidget);
    final node = t.getSemantics(gap);
    expect(node.hasFlag(SemanticsFlag.hasEnabledState), isTrue);
    expect(node.hasFlag(SemanticsFlag.isEnabled), isFalse);
    // A day that has data stays a working control.
    final ok = t.getSemantics(find.byKey(const ValueKey('week-2026-11-02')));
    expect(ok.hasFlag(SemanticsFlag.isEnabled), isTrue);
    // Neighbouring targets: at least the touch gap between them.
    final r1 = t.getRect(find.byKey(const ValueKey('week-2026-11-02')));
    final r2 = t.getRect(find.byKey(const ValueKey('week-2026-11-03')));
    expect(r2.left - r1.right, greaterThanOrEqualTo(S.touchGap));
    expect(r1.width, greaterThanOrEqualTo(S.tap));
    h.dispose();
  });
}
