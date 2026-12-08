// Metric detail's range chips: drawn as Bevel-style abbreviations, spoken as
// full words (owner decision, 2026-12-08). Synthetic data only.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ui2/screens/screens.dart';
import 'package:projectfit/ui2/ui2.dart';

int _noon(int daysAgo) {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day - daysAgo, 12)
          .millisecondsSinceEpoch ~/
      1000;
}

void main() {
  testWidgets('D W M 6M Y on screen, full words to a screen reader',
      (t) async {
    t.view.physicalSize = const Size(390 * 3, 1600 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    final h = t.ensureSemantics();
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
        body: MetricDetail('resting_hr',
            data: MetricData(
              daysAvailable: 400,
              series: [for (var i = 200; i >= 0; i--) (t: _noon(i), v: 54.0)],
            )),
      ),
    ));
    await t.pumpAndSettle();
    for (final s in const ['D', 'W', 'M', '6M', 'Y']) {
      expect(find.text(s), findsOneWidget, reason: 'chip $s');
    }
    for (final w in const ['7 days', '30 days', '6 months', 'Year']) {
      expect(find.bySemanticsLabel(w), findsOneWidget, reason: 'spoken $w');
    }
    // The current chip says it is the current one.
    expect(t.getSemantics(find.bySemanticsLabel('7 days')),
        isSemantics(isSelected: false));
    await t.tap(find.text('W'));
    await t.pumpAndSettle();
    expect(t.getSemantics(find.bySemanticsLabel('7 days')),
        isSemantics(isSelected: true));
    h.dispose();
  });

  Future<void> pumpDetail(WidgetTester t, {required bool reduced}) async {
    t.view.physicalSize = const Size(390 * 3, 1600 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Builder(
        builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(disableAnimations: reduced),
          child: Scaffold(
            body: MetricDetail('resting_hr',
                data: MetricData(
                  daysAvailable: 400,
                  series: [
                    for (var i = 200; i >= 0; i--) (t: _noon(i), v: 54.0)
                  ],
                )),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('a new range crossfades: both charts for a moment', (t) async {
    await pumpDetail(t, reduced: false);
    await t.tap(find.text('W')); // Today has no chart; a week has one.
    await t.pumpAndSettle();
    await t.tap(find.text('M'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 60));
    expect(find.byType(ChartFrame), findsNWidgets(2));
    await t.pumpAndSettle();
    expect(find.byType(ChartFrame), findsOneWidget);
  });

  testWidgets('under reduced motion the new range is there in one frame',
      (t) async {
    await pumpDetail(t, reduced: true);
    await t.tap(find.text('W'));
    await t.pumpAndSettle();
    await t.tap(find.text('M'));
    await t.pump();
    await t.pump();
    expect(find.byType(ChartFrame), findsOneWidget);
    expect(find.byKey(const ValueKey('metric-range-2')), findsOneWidget);
  });
}
