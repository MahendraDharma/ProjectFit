// Home's hierarchy: the verdict first, the detail folded.
//
// The owner's call (2026-12-08): the rings — "how am I today" — come straight
// after the header and the day switcher, and the vitals, the day's heart rate
// and other devices' readings sit behind one "Today in detail" row, closed by
// default. These pin the order, the fold, and that the whole screen survives
// the largest text size. Synthetic fixtures only.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/models/metric.dart';
import 'package:projectfit/ui2/screens/screens.dart';
import 'package:projectfit/ui2/ui2.dart';

const _day = HomeData(
  dayId: '2026-08-16',
  readiness: Metric(value: 72, confidence: .8, tier: MetricTier.high),
  strain: Metric(value: 14.2, confidence: .6, tier: MetricTier.estimate),
  sleepMin: Metric(
      value: 465, unit: 'min', confidence: .8, tier: MetricTier.estimate),
  sleepNeedMin: Metric(
      value: 462, unit: 'min', confidence: .7, tier: MetricTier.estimate),
);

const _vitals = HomeVitals(
  hrv: 61,
  rhr: 55,
  resp: 15.1,
  stress: 20,
  hrAvg: 72,
  hrMin: 48,
  hrMax: 151,
  hr: [
    (t: 0, v: 58.0), (t: 3600, v: 54.0), (t: 7200, v: 52.0),
    (t: 28800, v: 90.0), (t: 36000, v: 110.0), (t: 61200, v: 140.0),
    (t: 72000, v: 80.0),
  ],
  zoneMin: [80, 25, 10, 5, 0],
  zoneLower: [95, 114, 133, 152, 171],
  sleepMin: 465,
  needMin: 462,
);

Future<void> _pump(WidgetTester t,
    {double scale = 1, Brightness b = Brightness.light}) async {
  t.view.physicalSize = Size(390 * 3, 6000 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: MaterialApp(
      theme: buildTheme(b),
      home: const Scaffold(
          body: HomeScreen(data: _day, vitals: _vitals, hour: 9)),
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the rings come before the detail, and the detail is folded',
      (t) async {
    await _pump(t);
    final fold = find.byKey(const ValueKey('home-today-in-detail'));
    expect(find.byType(RingTrio), findsOneWidget);
    expect(fold, findsOneWidget);
    expect(t.getTopLeft(find.byType(RingTrio)).dy,
        lessThan(t.getTopLeft(fold).dy));
    // Closed: its cards are not built.
    expect(find.byType(VitalChips), findsNothing);
    expect(find.byType(DayHeartCard), findsNothing);
    // My day still follows, open.
    expect(find.text('My day'), findsOneWidget);
  });

  testWidgets('tapping the row opens it, and says so', (t) async {
    final h = t.ensureSemantics();
    await _pump(t);
    await t.tap(find.text('Today in detail'));
    await t.pumpAndSettle();
    expect(find.byType(VitalChips), findsOneWidget);
    expect(find.byType(DayHeartCard), findsOneWidget);
    expect(
        t.getSemantics(find.text('Today in detail')),
        isSemantics(isExpanded: true));
    await t.tap(find.text('Today in detail'));
    await t.pumpAndSettle();
    expect(find.byType(VitalChips), findsNothing);
    h.dispose();
  });

  for (final b in Brightness.values) {
    testWidgets('nothing on Home overflows at 3.1x text (${b.name})',
        (t) async {
      await _pump(t, scale: 3.1, b: b);
      expect(t.takeException(), isNull);
      await t.tap(find.text('Today in detail'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }
}
