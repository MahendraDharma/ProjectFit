import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit/ble/garmin_link.dart';
import 'package:projectfit/compute/inputs/canonical.dart';
import 'package:projectfit/compute/inputs/garmin_inputs.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/observation.dart';
import 'package:projectfit/garmin/connectiq_link.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('a stress message becomes vendor rows under the direct link\'s key', () {
    final rows = ciqObservations({
      'k': 'stress',
      'd': [1792900000, 21, 1792900180, 75, 1792900360, 140],
    });
    expect(rows, hasLength(2)); // 140 is not a stress level
    expect(rows.first.vendorKey, 'stress_level');
    expect(rows.first.sourceKind, ObservationSource.vendor);
    expect(rows.first.attribution, 'Garmin');
    expect(rows.first.at, DateTime.fromMillisecondsSinceEpoch(1792900000 * 1000));
    expect(rows.last.value, 75);
  });

  test('body battery and steps land where their screens read them', () {
    final bb = ciqObservations({'k': 'body_battery', 'd': [1792900000, 43]});
    expect(bb.single.vendorKey, 'body_battery');
    expect(bb.single.unit, '%');
    final steps = ciqObservations({'k': 'steps_day', 'd': [1792800000, 8123]});
    expect(steps.single.key, 'steps');
    expect(steps.single.vendorKey, isNull);
  });

  test('junk and the end message store nothing', () {
    expect(ciqObservations(null), isEmpty);
    expect(ciqObservations({'k': 'end', 'n': 3}), isEmpty);
    expect(ciqObservations({'k': 'stress', 'd': 'x'}), isEmpty);
    expect(ciqObservations({'k': 'stress', 'd': [1, 'a', 2]}), isEmpty);
    expect(ciqObservations({'k': 'spo2', 'd': [1792900000, 50]}), isEmpty);
    expect(ciqHrSamples(null), isEmpty);
    expect(ciqHrSamples({'k': 'hr', 'd': 'x'}), isEmpty);
    expect(ciqHrSamples({'k': 'stress', 'd': [1792900000, 60]}), isEmpty);
  });

  group('timestamp sanity', () {
    // Pinned "now" so the bounds do not move with the wall clock.
    const now = 1796700000; // 2026-12-08
    final early = kCiqEarliestTs; // 2020-01-01T00:00:00Z
    final ahead = now + 3600;

    test('heart rate outside 2020-01-01 .. now+1h is dropped', () {
      final s = ciqHrSamples({
        'k': 'hr',
        'd': [
          0, 60, // unset clock
          5000, 61, // seconds since boot
          early - 1, 62, // just before the floor
          early, 63, // the floor itself
          now, 64,
          ahead, 65, // the ceiling itself
          ahead + 1, 66, // a clock running fast
        ],
      }, nowSec: now);
      expect([for (final x in s) (x.tsEpoch, x.hr)],
          [(early, 63), (now, 64), (ahead, 65)]);
    });

    test('observations outside the bounds are dropped, in bundles too', () {
      final rows = ciqObservations({
        'k': 'bundle',
        'm': {
          'stress': [631065600, 40, now - 60, 41, ahead + 60, 42],
          'body_battery': [now, 50, 10, 51],
        },
      }, nowSec: now);
      expect([for (final r in rows) r.value], unorderedEquals([41, 50]));
    });

    test('without a pinned now the wall clock is used', () {
      final real = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      expect(ciqTsPlausible(real), isTrue);
      expect(ciqTsPlausible(real + 2 * 3600), isFalse);
      expect(ciqTsPlausible(0), isFalse);
    });
  });

  group('heart rate', () {
    test('becomes the watch\'s own samples, implausible ones dropped', () {
      final s = ciqHrSamples({
        'k': 'hr',
        'd': [1792900000, 58, 1792900060, 0, 1792900120, 24, 1792900180, 231,
          1792900240, 230, 1792900300, 25, 0, 60, 1792900360, 'x'],
      });
      expect([for (final x in s) (x.tsEpoch, x.hr)],
          [(1792900000, 58), (1792900240, 230), (1792900300, 25)]);
      expect(s.every((x) => x.rrMs.isEmpty && x.skinTempC == null), isTrue);
    });

    test('is never an observation', () {
      expect(ciqObservations({'k': 'hr', 'd': [1792900000, 58]}), isEmpty);
      expect(
          ciqObservations({
            'k': 'bundle',
            'm': {'hr': [1792900000, 58]},
          }),
          isEmpty);
    });
  });

  group('the bundle', () {
    const day = 1792800000, now = 1792900000;
    final rows = ciqObservations({
      'k': 'bundle',
      'm': {
        'kcal_day': [day, 2310, day - 86400, 25000],
        'distance_day': [day, 812345],
        'floors_up_day': [day, 12],
        'floors_down_day': [day, 9],
        'intensity_moderate_day': [day, 30],
        'intensity_vigorous_day': [day, 12, day - 86400, 1500],
        'intensity_total_day': [day, 54],
        'rhr_7d': [day, 52],
        'vo2max_run': [day, 51],
        'vo2max_bike': [day, 4],
        'resp_now': [now, 14],
        'recovery_h': [now, 31],
        'mystery': [now, 1],
        'bundle': {'k': 'stress'},
      },
    });
    Observation? one(String vendorKey) {
      final m = rows.where((r) => r.vendorKey == vendorKey).toList();
      return m.length == 1 ? m.single : null;
    }

    test('stores each key under its own name and unit', () {
      expect(one('calories')!.unit, 'kcal');
      expect(one('calories')!.value, 2310);
      expect(one('distance_cm')!.value, 812345);
      expect(one('floors_climbed')!.value, 12);
      expect(one('floors_descended')!.value, 9);
      expect(one('intensity_min_moderate')!.value, 30);
      expect(one('intensity_min_vigorous')!.value, 12);
      expect(one('intensity_min_total')!.value, 54);
      expect(one('resting_hr_7d_avg')!.unit, 'bpm');
      expect(one('vo2max_running')!.value, 51);
      expect(one('respiration_rate')!.at,
          DateTime.fromMillisecondsSinceEpoch(now * 1000));
      expect(one('recovery_time_h')!.value, 31);
      expect(rows.every((r) => r.attribution == 'Garmin' && r.key == null), isTrue);
    });

    test('drops out-of-range values and unknown keys, never clamps', () {
      // 25 000 kcal, 1500 vigorous minutes and a VO2 max of 4 are dropped.
      expect(rows.where((r) => r.vendorKey == 'calories'), hasLength(1));
      expect(rows.where((r) => r.vendorKey == 'intensity_min_vigorous'), hasLength(1));
      expect(one('vo2max_cycling'), isNull);
      expect(rows, hasLength(11));
      expect(ciqObservations({'k': 'bundle', 'm': 'x'}), isEmpty);
      expect(ciqObservations({'k': 'resp_now', 'd': [now, 70]}), isEmpty);
      expect(ciqObservations({'k': 'rhr_7d', 'd': [now, 20]}), isEmpty);
    });
  });

  test('a report survives the round trip', () {
    const r = CiqSyncReport(atMs: 1, outcome: 'success', stored: 9, ended: true);
    final back = CiqSyncReport.fromJson('{"at":1,"outcome":"success","stored":9,"ended":true}')!;
    expect(back.ok, r.ok);
    expect(back.stored, 9);
    expect(CiqSyncReport.fromJson('nope'), isNull);
  });

  group('storage', () {
    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      await LocalDb.close();
      LocalDb.dbName = 'connectiq_link_test.db';
      final dir = await databaseFactory.getDatabasesPath();
      await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
    });
    tearDownAll(() async => LocalDb.close());

    const t0 = 1792900000;

    test('the watch registers once as a Garmin wearable the direct link skips',
        () async {
      const watch = CiqDevice('uuid-1', 'Forerunner 265', 'fr265', true);
      await ConnectIqLink.register(watch);
      await ConnectIqLink.register(watch);
      final rows = [
        for (final r in await LocalDb.deviceRows())
          if (r['id'] == kCiqDeviceId) r,
      ];
      expect(rows, hasLength(1));
      expect(rows.single['adapter_id'], 'garmin');
      expect(rows.single['label'], 'Forerunner 265');
      expect(rows.single['role'], 'paired');
      expect(rows.single['remote_id'], isNull);
      expect(isWearableRow(rows.single), isTrue);
      expect(await GarminLink.pairedRow(), isNull);
    });

    test('a pull with nothing stored asks every series from the start',
        () async {
      expect(await ConnectIqLink.pullArgs(), {
        'since': 0,
        'from': {'hr': 0, 'stress': 0, 'body_battery': 0, 'spo2': 0},
      });
    });

    test('heart rate lands in the 1 Hz ledger the Garmin substrate reads',
        () async {
      final n = await ConnectIqLink.instance.store({
        'k': 'hr',
        'd': [t0, 58, t0 + 60, 61, t0 + 120, 0, t0 + 180, 64],
      });
      expect(n, 3);
      final db = await LocalDb.instance;
      final rows = await db.rawQuery(
          'SELECT rec_ts, hr, device_family, source FROM decoded_onehz '
          'WHERE device_id = ? ORDER BY rec_ts',
          [kCiqDeviceId]);
      expect([for (final r in rows) (r['rec_ts'], r['hr'])],
          [(t0, 58), (t0 + 60, 61), (t0 + 180, 64)]);
      expect(rows.every((r) => r['device_family'] == 'garmin' && r['source'] == 'garmin'),
          isTrue);
      final sub = await sparseHrSubstrate('garmin', kCiqDeviceId, t0, t0 + 3600);
      expect(sub.hr, [58, 61, 64]);
      expect(sub.deviceFamily, 'garmin');
      // Heart rate is not an observation.
      expect(
          await db.rawQuery("SELECT 1 FROM observation WHERE device_id = ?", [kCiqDeviceId]),
          isEmpty);
      // Re-sent seconds replace, never duplicate.
      await ConnectIqLink.instance.store({'k': 'hr', 'd': [t0, 59]});
      final again = await db.rawQuery(
          'SELECT hr FROM decoded_onehz WHERE device_id = ? AND rec_ts = ?',
          [kCiqDeviceId, t0]);
      expect(again.single['hr'], 59);
    });

    test('each series then resumes from its own newest sample', () async {
      await ConnectIqLink.instance.store({'k': 'stress', 'd': [t0 + 900, 30]});
      await ConnectIqLink.instance.store({
        'k': 'bundle',
        'm': {
          'kcal_day': [t0 - 3600, 1800],
          'resp_now': [t0 + 5000, 15],
        },
      });
      expect(await ConnectIqLink.pullArgs(), {
        'since': t0 + 180,
        'from': {'hr': t0 + 180, 'stress': t0 + 900, 'body_battery': 0, 'spo2': 0},
      });
      final row = await LocalDb.deviceRow(kCiqDeviceId);
      expect(row, isNotNull);
    });
  });
}
