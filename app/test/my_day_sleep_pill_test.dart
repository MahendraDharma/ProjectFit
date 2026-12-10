// The night's length on Home's "Today's activities" card is read whole.
//
// The pill was `Flexible` beside an `Expanded` name, so the two split the
// free space half and half and "8h 20m" was cut to "8h …" on a 390 pt phone
// while the word "Sleep" sat in half the row. On a row too narrow for the
// whole figure the pill takes its own line instead of being cut.

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ui2/screens/screens.dart';
import 'package:projectfit/ui2/ui2.dart';

Future<void> _pump(WidgetTester t, double width) async {
  t.view.physicalSize = Size(width * 3, 900 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.dark),
    home: Scaffold(
      body: ListView(padding: const EdgeInsets.all(S.x4), children: const [
        MyDayCard(HomeVitals(sleepMin: 500, onsetTs: 1792800000, wakeTs: 1792830000)),
      ]),
    ),
  ));
  await t.pump();
}

bool _cut(WidgetTester t, String text) =>
    t.renderObject<RenderParagraph>(find.text(text)).didExceedMaxLines;

void main() {
  for (final w in [390.0, 375.0, 320.0]) {
    testWidgets('the night\'s length is whole at $w pt', (t) async {
      await _pump(t, w);
      expect(find.text('8h 20m'), findsOneWidget);
      expect(_cut(t, '8h 20m'), isFalse);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('on a 390 pt phone the pill, the name and the times share one row', (t) async {
    await _pump(t, 390);
    final pill = t.getCenter(find.text('8h 20m'));
    final name = t.getCenter(find.text('Sleep'));
    expect((pill.dy - name.dy).abs(), lessThan(4));
  });
}
