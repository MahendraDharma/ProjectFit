// The tab bar speaks the user's language to a screen reader (the pill shows
// the selected tab's name only, and only when it fits).

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:projectfit/l10n/app_localizations.dart';
import 'package:projectfit/ui2/ui2.dart';

Future<void> _pump(WidgetTester tester, Locale locale) =>
    tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: AppShell(builder: (c, d) => const SizedBox.shrink()),
    ));

void main() {
  testWidgets('a German user gets a German tab bar', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const Locale('de'));
    await tester.pumpAndSettle();
    for (final de in ['Heute', 'Schlaf', 'Aktivität', 'Gesundheit']) {
      expect(find.bySemanticsLabel(RegExp('^${RegExp.escape(de)}')),
          findsWidgets);
    }
    expect(find.bySemanticsLabel(RegExp('Today|Activity')), findsNothing);
    semantics.dispose();
  });

  testWidgets('no two tabs share a label in any locale', (tester) async {
    for (final locale in AppLocalizations.supportedLocales) {
      await _pump(tester, locale);
      await tester.pumpAndSettle();
      final c = tester.element(find.byType(AppShell));
      final labels = ShellDomain.values.map((d) => d.title(c)).toList();
      expect(labels.toSet().length, ShellDomain.values.length,
          reason: '$locale: $labels');
    }
  });

  Future<void> pumpAt(WidgetTester t, double width, double scale,
      {Locale locale = const Locale('en')}) async {
    t.view.physicalSize = Size(width * 3, 800 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      locale: locale,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (c, child) => MediaQuery(
        data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
        child: child!,
      ),
      home: AppShell(builder: (c, d) => const SizedBox.shrink(), onQuickAdd: () {}),
    ));
    await t.pumpAndSettle();
  }

  testWidgets('the selected tab shows its name; the others do not', (t) async {
    await pumpAt(t, 390, 1);
    expect(find.text('Today'), findsOneWidget);
    for (final other in ['Sleep', 'Activity', 'Health']) {
      expect(find.text(other), findsNothing);
    }
    await t.tap(find.bySemanticsLabel(RegExp('^Sleep')).first);
    await t.pumpAndSettle();
    expect(find.text('Sleep'), findsOneWidget);
    expect(find.text('Today'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('beyond 2x text the tab falls back to its icon', (t) async {
    await pumpAt(t, 390, 2.5);
    expect(find.text('Today'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('a name that does not fit is not drawn, never cut', (t) async {
    for (final locale in AppLocalizations.supportedLocales) {
      for (final width in [320.0, 390.0]) {
        for (final scale in [1.0, 2.0]) {
          await pumpAt(t, width, scale, locale: locale);
          expect(t.takeException(), isNull,
              reason: '$locale $width $scale');
          final names = find.descendant(
              of: find.byType(AppShell), matching: find.byType(Text));
          for (final e in names.evaluate()) {
            final r = t.getRect(find.byWidget(e.widget));
            expect(r.right, lessThanOrEqualTo(width + .5),
                reason: '$locale $width $scale');
          }
        }
      }
    }
  });
}
