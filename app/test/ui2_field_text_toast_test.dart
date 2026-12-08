// FieldText and Toast: the label above, a field a thumb can hit, the problem
// under the field, a show/hide eye on a hidden one; errors that stay up and
// never carry an exception's text. Synthetic values only.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ui2/ui2.dart';

Widget _host(Widget child) => MaterialApp(
      theme: buildTheme(Brightness.light),
      home: Scaffold(
          body: Padding(padding: const EdgeInsets.all(S.x4), child: child)),
    );

void main() {
  testWidgets('the field is at least 44 pt tall and says its problem under it',
      (t) async {
    final ctl = TextEditingController(text: 'http://example.com');
    addTearDown(ctl.dispose);
    await t.pumpWidget(_host(FieldText(
      controller: ctl,
      label: 'Server address',
      errorText: 'The address must start with https://',
    )));
    expect(t.getSize(find.byType(TextField)).height,
        greaterThanOrEqualTo(S.tap));
    expect(find.text('The address must start with https://'), findsOneWidget);
    final field = t.getRect(find.byType(TextField));
    final error = t.getRect(find.text('The address must start with https://'));
    expect(error.top, greaterThanOrEqualTo(field.top),
        reason: 'the problem is written at the field, not elsewhere');
    expect(t.getRect(find.text('Server address')).bottom,
        lessThanOrEqualTo(field.top + 1),
        reason: 'the label sits above the field');
  });

  testWidgets('the eye flips a hidden field to shown and back', (t) async {
    final ctl = TextEditingController(text: 'synthetic-token');
    addTearDown(ctl.dispose);
    await t.pumpWidget(_host(FieldText(
      controller: ctl,
      label: 'Access token',
      obscure: true,
    )));
    bool hidden() =>
        t.widget<EditableText>(find.byType(EditableText)).obscureText;
    expect(hidden(), isTrue);
    await t.tap(find.byTooltip('Show'));
    await t.pump();
    expect(hidden(), isFalse);
    await t.tap(find.byTooltip('Hide'));
    await t.pump();
    expect(hidden(), isTrue);
  });

  testWidgets('a plain field has no eye', (t) async {
    final ctl = TextEditingController();
    addTearDown(ctl.dispose);
    await t.pumpWidget(_host(FieldText(controller: ctl, label: 'Name')));
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('an error toast stays and can be closed; an ok toast does not',
      (t) async {
    late BuildContext ctx;
    await t.pumpWidget(_host(Builder(builder: (c) {
      ctx = c;
      return const SizedBox();
    })));
    final m = ScaffoldMessenger.of(ctx);

    Toast.error(m, 'Could not rename the band. Keep it close and try again.');
    await t.pumpAndSettle();
    final bar = t.widget<SnackBar>(find.byType(SnackBar));
    expect(bar.persist, isTrue);
    expect(bar.showCloseIcon, isTrue);
    expect(find.textContaining('Exception'), findsNothing);
    m.hideCurrentSnackBar();
    await t.pumpAndSettle();

    Toast.ok(m, 'Synced.');
    await t.pumpAndSettle();
    expect(t.widget<SnackBar>(find.byType(SnackBar)).persist, isFalse);
  });
}
