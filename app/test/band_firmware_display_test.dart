// The band's detail page names the firmware its HELLO reported on this link,
// and says "Unavailable" rather than nothing when there is none (adapted from
// OpenStrap/edge 4310a473).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:projectfit/data/models.dart';
import 'package:projectfit/ui2/profile/devices.dart';
import 'package:projectfit/ui2/ui2.dart';

HealthSource _band({String? firmware}) => HealthSource(
      name: 'Band',
      kind: 'wrist optical',
      tier: SourceTier.wristOptical,
      icon: LucideIcons.watch,
      connected: firmware != null,
      batteryPct: 78,
      bandFirmware: firmware,
      isBand: true,
    );

Future<void> _pump(WidgetTester t, HealthSource s) async {
  t.view.physicalSize = const Size(1170, 4000);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: buildTheme(Brightness.light),
    home: DeviceDetailView(s),
  ));
  await t.pump();
}

void main() {
  testWidgets('a reported firmware is shown on the band page', (t) async {
    await _pump(t, _band(firmware: '50.38.1.0'));
    expect(find.text('Band firmware'), findsOneWidget);
    expect(find.text('50.38.1.0'), findsOneWidget);
  });

  testWidgets('none reported reads Unavailable, not blank', (t) async {
    await _pump(t, _band());
    expect(find.text('Band firmware'), findsOneWidget);
    expect(find.text('Unavailable'), findsOneWidget);
  });

  test('a forget clears the firmware with the rest of the band', () {
    final d = DeviceState()..firmware = '50.38.1.0';
    d.reset();
    expect(d.firmware, isNull);
  });
}
