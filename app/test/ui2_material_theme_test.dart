// Material widgets run on the tokens, not on a seeded M3 scheme.
//
// `buildTheme` used `ColorScheme.fromSeed(C.green)` and no component themes,
// so every TextButton, Switch, AlertDialog, SnackBar, spinner and TextField
// took M3 tonal greens and shapes that the contrast sweep never saw. The
// scheme is now spelled out from P, and this test pins what each widget
// actually resolves to in both themes, with text measured at the AA floor.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ui2/theme.dart';

const _aa = 4.5;

void main() {
  for (final b in Brightness.values) {
    final p = P(b == Brightness.dark);
    final t = buildTheme(b);
    final name = b.name;

    group('$name theme', () {
      test('the scheme is the tokens', () {
        final s = t.colorScheme;
        expect(s.primary, p.fill(C.green));
        expect(s.onPrimary, p.inkOnFill);
        expect(s.surface, p.card);
        expect(s.onSurface, p.ink);
        expect(s.onSurfaceVariant, p.ink2);
        expect(s.outline, p.field);
        expect(s.outlineVariant, p.line);
        expect(s.error, p.fill(C.red));
        expect(s.surfaceContainerHigh, p.card2);
        expect(P.contrast(s.onPrimary, s.primary), greaterThanOrEqualTo(_aa));
        expect(P.contrast(s.onSurface, s.surface), greaterThanOrEqualTo(_aa));
        expect(P.contrast(s.onSurfaceVariant, s.surface),
            greaterThanOrEqualTo(_aa));
        expect(P.contrast(s.onError, s.error), greaterThanOrEqualTo(_aa));
      });

      test('a control boundary clears 3:1 on every surface', () {
        for (final under in [p.card, p.bg, p.card2]) {
          expect(P.contrast(p.field, under), greaterThanOrEqualTo(3.0),
              reason: 'field on ${under.toARGB32().toRadixString(16)}');
        }
      });

      testWidgets('TextButton: solved green ink, 44 pt', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: t,
          home: Scaffold(
            body: Center(
                child: TextButton(onPressed: () {}, child: const Text('Back'))),
          ),
        ));
        final style = DefaultTextStyle.of(tester.element(find.text('Back')));
        // The label resolves through the theme's foreground.
        final fg = tester
            .widget<RichText>(find.descendant(
                of: find.byType(TextButton), matching: find.byType(RichText)))
            .text
            .style
            ?.color;
        expect(fg ?? style.style.color, p.on(C.green));
        expect(P.contrast(p.on(C.green), p.card), greaterThanOrEqualTo(_aa));
        expect(P.contrast(p.on(C.green), p.bg), greaterThanOrEqualTo(_aa));
        final size = tester.getSize(find.byType(TextButton));
        expect(size.height, greaterThanOrEqualTo(S.tap));
        expect(size.width, greaterThanOrEqualTo(S.tap));
      });

      testWidgets('Switch: filled green when on, field outline when off',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: t,
          home: const Scaffold(
            body: Column(children: [
              Switch(value: true, onChanged: _noop),
              Switch(value: false, onChanged: _noop),
            ]),
          ),
        ));
        final st = t.switchTheme;
        expect(st.trackColor!.resolve({WidgetState.selected}), p.fill(C.green));
        expect(st.thumbColor!.resolve({WidgetState.selected}), p.inkOnFill);
        expect(st.trackOutlineColor!.resolve({}), p.field);
        expect(tester.takeException(), isNull);
      });

      testWidgets('AlertDialog: card surface, token type', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: t,
          home: const Scaffold(
            body: AlertDialog(
              title: Text('Delete?'),
              content: Text('This cannot be undone.'),
            ),
          ),
        ));
        final m = tester.widget<Material>(find.descendant(
            of: find.byType(AlertDialog), matching: find.byType(Material)).first);
        expect(m.color, p.card);
        final title = t.dialogTheme.titleTextStyle!;
        final body = t.dialogTheme.contentTextStyle!;
        expect(title.color, p.ink);
        expect(body.color, p.ink2);
        expect(P.contrast(body.color!, p.card), greaterThanOrEqualTo(_aa));
      });

      testWidgets('SnackBar: dark pill tone, legible ink, floating',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: t,
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => ScaffoldMessenger.of(c)
                    .showSnackBar(const SnackBar(content: Text('Saved'))),
                child: const Text('go'),
              ),
            ),
          ),
        ));
        await tester.tap(find.text('go'));
        await tester.pump();
        final sb = t.snackBarTheme;
        expect(sb.backgroundColor, p.navBg);
        expect(sb.behavior, SnackBarBehavior.floating);
        expect(P.contrast(sb.contentTextStyle!.color!, sb.backgroundColor!),
            greaterThanOrEqualTo(_aa));
        expect(P.contrast(sb.actionTextColor!, sb.backgroundColor!),
            greaterThanOrEqualTo(_aa));
        expect(find.text('Saved'), findsOneWidget);
      });

      test('spinners take the muted ink, not a seeded green', () {
        expect(t.progressIndicatorTheme.color, p.ink3);
        expect(P.contrast(p.ink3, p.card), greaterThanOrEqualTo(3.0));
      });

      testWidgets('TextField: field underline, ink focus, ≥ 44 pt',
          (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: t,
          home: const Scaffold(
            body: Center(
                child: SizedBox(
                    width: 300,
                    child: TextField(
                        decoration: InputDecoration(labelText: 'URL')))),
          ),
        ));
        final d = t.inputDecorationTheme;
        expect((d.enabledBorder as UnderlineInputBorder).borderSide.color,
            p.field);
        expect((d.focusedBorder as UnderlineInputBorder).borderSide.color,
            p.ink);
        expect(tester.getSize(find.byType(TextField)).height,
            greaterThanOrEqualTo(S.tap));
      });
    });
  }
}

void _noop(bool _) {}
