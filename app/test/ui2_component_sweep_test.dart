// Layout sweeps for the grammar: every gallery component, at every text
// scale a phone can reach, must not overflow and must keep 44 pt tap targets.
//
// iOS reaches 3.1x with Larger Accessibility Sizes and Android about 2.6x
// effective; accessibility text sizes are where cards overflow.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/l10n/app_localizations.dart';
// The cases are the GALLERY's cases. One list, so a component added to the
// gallery is swept here too.
import 'package:projectfit/ui2/profile/gallery.dart';
import 'package:projectfit/ui2/ui2.dart';

/// The component, not the page: the boundary the sweeps measure.
final _shot = GlobalKey();

Widget _frame(Widget child, Brightness b, double scale, {Locale? locale}) =>
    MediaQuery(
      data: MediaQueryData(textScaler: TextScaler.linear(scale)),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(b),
        locale: locale,
        localizationsDelegates:
            locale == null ? null : AppLocalizations.localizationsDelegates,
        supportedLocales: locale == null
            ? const [Locale('en', 'US')]
            : AppLocalizations.supportedLocales,
        home: Builder(
          builder: (c) => Scaffold(
            backgroundColor: P.of(c).bg,
            // Top-aligned, not centred: a component that grows past the
            // viewport at 2x text should be tall, not clipped in the middle.
            // A scroll view, because that is what every real screen is: it
            // hands the component an unbounded height, so a card shrink-wraps
            // its content here exactly as it does in the app.
            body: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.all(S.x4),
                child: RepaintBoundary(key: _shot, child: child),
              ),
            ),
          ),
        ),
      ),
    );

/// Load the bundled type so text measures as it does on a phone, not as the
/// test harness's block glyphs.
///
/// The SHIPPING face is measured: DM Sans under the two names theme.dart asks
/// for (`DMSans` for text, `DMSansDisplay` for the big steps), and Manrope
/// only under its own name, where it is the fallback for scripts DM Sans does
/// not cover (Cyrillic, Devanagari). The sweep used to register Manrope as
/// DM Sans, so the face users see was never the face measured.
Future<void> _loadType() async {
  List<File> ttf(String dir, String prefix) => Directory(dir)
      .listSync()
      .whereType<File>()
      .where((f) =>
          f.path.endsWith('.ttf') &&
          f.uri.pathSegments.last.startsWith('$prefix-'))
      .toList();
  final families = {
    'DMSans': ttf('assets/fonts/DMSans', 'DMSans'),
    'DMSansDisplay': ttf('assets/fonts/DMSans', 'DMSansDisplay'),
    'Manrope': ttf('assets/fonts/Manrope', 'Manrope'),
  };
  for (final e in families.entries) {
    expect(e.value, isNotEmpty, reason: 'no ${e.key} files found');
    final loader = FontLoader(e.key);
    for (final f in e.value) {
      loader.addFont(f
          .readAsBytes()
          .then((b) => ByteData.sublistView(Uint8List.fromList(b))));
    }
    await loader.load();
  }
}

/// Every case at [scale] in [b] (and [locale], if given); the overflow
/// messages it raised, keyed by case.
Future<List<String>> _sweep(WidgetTester tester, Map<String, Widget> all,
    Brightness b, double scale, {Locale? locale}) async {
  tester.view.physicalSize = const Size(390 * 3, 4000 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final broke = <String>[];
  for (final e in all.entries) {
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (d) => errors.add(d.exceptionAsString());
    await tester.pumpWidget(_frame(e.value, b, scale, locale: locale));
    await tester.pump();
    FlutterError.onError = previous;
    for (final err in errors) {
      if (err.contains('overflowed')) broke.add('${e.key}: $err');
    }
  }
  return broke;
}

void main() {
  // Swept for overflow and tap size below: everything, painters included.
  final all = galleryCases();

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await _loadType();
  });

  testWidgets('the shell has four destinations and cannot grow a fifth',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppShell(
        builder: (c, d) => Center(child: Text(d.label)),
      ),
    ));
    expect(ShellDomain.values, hasLength(4));
    // Only the selected tab shows its name: each tab is named to the screen
    // reader.
    for (final d in ShellDomain.values) {
      expect(find.bySemanticsLabel(d.label), findsWidgets,
          reason: '${d.label} tab missing');
    }
  });

  testWidgets('every tap target in the shell clears 44 pt', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(Brightness.light),
      home: AppShell(builder: (c, d) => const SizedBox.shrink()),
    ));
    for (final e in tester.widgetList<Pressable>(find.byType(Pressable))) {
      if (e.onTap == null) continue;
      final size = tester.getSize(find.byWidget(e));
      expect(size.height, greaterThanOrEqualTo(S.tap),
          reason: '${e.semanticLabel} is ${size.height} pt tall');
      expect(size.width, greaterThanOrEqualTo(S.tap),
          reason: '${e.semanticLabel} is ${size.width} pt wide');
    }
  });

  // ── every text scale ──────────────────────────────────────────────────
  //
  // Both sweeps also cover 1.0x, because F-06 was a component clipped at 1.0x.
  group('every text scale', () {
    // Light at every scale; dark too, because the dark card carries a 1 px
    // stroke the light one does not, and the dark look is half the users.
    for (final b in Brightness.values) {
      for (final scale in const [1.0, 1.4, 2.0, 3.0, 3.1]) {
        testWidgets('nothing overflows at ${scale}x (${b.name})',
            (tester) async {
          final broke = await _sweep(tester, all, b, scale);
          expect(broke, isEmpty,
              reason: 'a card that overflows at an accessibility text size '
                  'is a measurement pushed off the screen:\n'
                  '${broke.join('\n')}');
        });
      }
    }

    // German runs about 30% longer than English: the language most likely to
    // find a label that only fit because it was short.
    for (final scale in const [1.0, 2.0]) {
      testWidgets('nothing overflows in German at ${scale}x', (tester) async {
        final broke = await _sweep(tester, all, Brightness.light, scale,
            locale: const Locale('de'));
        expect(broke, isEmpty,
            reason: 'overflow with German strings:\n${broke.join('\n')}');
      });
    }

    testWidgets('every tap target in every case clears 44 pt', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 4000 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final small = <String>[];
      for (final e in all.entries) {
        await tester.pumpWidget(_frame(e.value, Brightness.light, 1.0));
        await tester.pump();
        for (final w in tester.widgetList<Pressable>(find.byType(Pressable))) {
          if (w.onTap == null) continue;
          final s = tester.getSize(find.byWidget(w));
          if (s.height < S.tap || s.width < S.tap) {
            small.add('${e.key} · ${w.semanticLabel ?? 'unlabelled'} '
                'is ${s.width} × ${s.height}');
          }
        }
      }
      expect(small, isEmpty,
          reason: 'the 44 pt guarantee only held for the five shell tabs, '
              'which is how seven sub-44 controls shipped:\n${small.join('\n')}');
    });
  });
}
