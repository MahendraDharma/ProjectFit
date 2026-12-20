// The strap's heart-rate broadcast switch: the frame, and that only the
// strap's own confirmation counts as "changed". Ported from OpenStrap/edge.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/ble/ble_engine.dart';
import 'package:projectfit/ble/ble_state.dart';
import 'package:projectfit/data/models.dart';
import 'package:projectfit/ui2/profile/devices.dart';
import 'package:projectfit/ui2/profile/profile.dart';
import 'package:projectfit/ui2/ui2.dart';
import 'package:projectfit_protocol/projectfit_protocol.dart';

void main() {
  late List<Uint8List> writes;

  BleEngine link(BandProfile band, {int? status, bool written = true}) {
    writes = [];
    late final BleEngine e;
    e = BleEngine(onRecord: (_, _) async {}, onState: (_) {});
    e.debugInstallFakeLink(
      band: band,
      listening: true,
      onWrite: (f) async {
        writes.add(f);
        if (status != null) {
          final req = parseFrame(f, profile: band)!.inner;
          final reply = parseFrame(
              buildFrame([
                PacketType.commandResponse, req[1], req[2], req[1], status, //
              ], profile: band),
              profile: band)!;
          scheduleMicrotask(() => e.debugProcessImmediateFrame(reply));
        }
        return written;
      },
    );
    return e;
  }

  for (final band in [BandProfile.gen4, BandProfile.gen5]) {
    test('on and off reach the strap as one bare byte ($band)', () async {
      final e = link(band, status: CommandAwaiter.statusSuccess);
      for (final on in [true, false]) {
        expect(await e.setHrBroadcast(on), isTrue);
        expect(e.state.hrBroadcast, on);
        final inner = parseFrame(writes.last, profile: band)!.inner;
        expect(inner[2], Cmd.setGenericHrProfile);
        expect(inner[3], on ? 1 : 0);
      }
    });
  }

  test('a refusal, silence or a failed write changes nothing', () async {
    for (final e in [
      link(BandProfile.gen4, status: CommandAwaiter.statusFailure),
      link(BandProfile.gen4),
      link(BandProfile.gen4, written: false),
      BleEngine(onRecord: (_, _) async {}, onState: (_) {}),
    ]) {
      expect(
          await e.setHrBroadcast(true,
              timeout: const Duration(milliseconds: 20)),
          isFalse);
      expect(e.state.hrBroadcast, isNull);
    }
  });

  test('forgetting the band forgets its broadcast state', () {
    final s = DeviceState()..hrBroadcast = true;
    s.reset();
    expect(s.hrBroadcast, isNull);
  });

  testWidgets('the band page shows the switch, and only a linked one taps',
      (t) async {
    t.view.physicalSize = const Size(390 * 3, 2400 * 3);
    t.view.devicePixelRatio = 3;
    addTearDown(t.view.reset);
    var taps = 0;
    Future<void> show({bool? on, VoidCallback? tap, bool busy = false}) =>
        t.pumpWidget(MaterialApp(
          theme: buildTheme(Brightness.light),
          home: DeviceDetailView(
            const HealthSource(
              name: 'Band',
              kind: 'WHOOP',
              tier: SourceTier.wristOptical,
              icon: Icons.watch,
              family: 'gen4',
              isBand: true,
            ),
            hrBroadcast: on,
            hrBroadcastBusy: busy,
            onHrBroadcast: tap,
          ),
        ));
    final row = find.widgetWithText(SetRow, 'Heart rate broadcast');
    await show(on: false, tap: () => taps++);
    expect(t.widget<SetRow>(row).value, 'Off');
    await t.tap(row);
    expect(taps, 1);
    await show(on: true, tap: () => taps++);
    expect(t.widget<SetRow>(row).value, 'On');
    await show(on: true, busy: true);
    expect(t.widget<SetRow>(row).value, '…');
    await show(on: true);
    expect(find.text('Connect to the band to change it'), findsWidgets);
    await show();
    expect(row, findsNothing);
  });
}
