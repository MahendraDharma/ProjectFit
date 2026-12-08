// The Garmin lane (lib/compute/garmin_lane.dart): the Connect IQ watch's own
// day derived beside a WHOOP band's, on the SAME day, without moving a single
// stored byte of the band's output; its numbers abstain where a one-a-minute
// HR cannot carry them; the comparison read serves both, tagged.

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit/ble/garmin_link.dart';
import 'package:projectfit/compute/derivation_engine.dart';
import 'package:projectfit/compute/garmin_lane.dart';
import 'package:projectfit/compute/inputs/canonical.dart';
import 'package:projectfit/compute/profile.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/models.dart' show RawRecord, Sample;
import 'package:projectfit/data/source_values.dart';
import 'package:projectfit/garmin/connectiq_link.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/synthetic_day.dart';

const Profile _profile =
    Profile(ageYears: 34, weightKg: 78, heightCm: 181, sex: 'm');
final SyntheticDay _truth = SyntheticDay(DateTime(2026, 7, 14));
const String _day = '2026-07-14';

/// The band's 1 Hz samples over the synthetic day, an hour per batch.
Iterable<(List<RawRecord>, List<Sample>)> _bandBatches() sync* {
  final from = SyntheticDay.sec(_truth.start);
  final to = SyntheticDay.sec(_truth.end);
  for (var b = from; b < to; b += 3600) {
    final raws = <RawRecord>[];
    final samples = <Sample>[];
    for (var t = b; t < to && t < b + 3600; t++) {
      final counter = t - from + 1;
      raws.add(RawRecord(
        counter: counter,
        packetType: 0x2F,
        hex: 'synthetic${counter.toRadixString(16)}',
        capturedAt: t * 1000,
        recTs: t,
      ));
      final (ax, ay, az) = _truth.accel[t]!;
      samples.add(Sample(
        tsEpoch: t,
        counter: counter,
        hr: _truth.hr[t]!,
        rrIntervalsMs: _truth.rr[t]!,
        ax: ax,
        ay: ay,
        az: az,
        skinTempRaw: _truth.stage.containsKey(t) ? 30400 + t % 13 : 30150 + t % 7,
      ));
    }
    yield (raws, samples);
  }
}

/// 14 prior days of band baselines, so the band's readiness scores.
Future<void> _seedBandHistory() async {
  for (var i = 14; i >= 1; i--) {
    final d = DateTime(2026, 7, 14 - i);
    final date = '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}';
    final w = (i % 5) - 2;
    final rmssd = 34.0 + 1.5 * w;
    await LocalDb.putMetricSeriesValue(date, 'rmssd', rmssd);
    await LocalDb.putMetricSeriesValue(date, 'ln_rmssd', math.log(rmssd));
    await LocalDb.putMetricSeriesValue(date, 'rhr', 51.0 - 0.6 * w);
    await LocalDb.putMetricSeriesValue(date, 'resp_rate', 13.6 + 0.1 * w);
    await LocalDb.putMetricSeriesValue(date, 'skin_temp_adc', 30395.0 + 2 * w);
    await LocalDb.putMetricSeriesValue(date, 'hr_ceiling_bpm', 190.0 + w);
    await LocalDb.putMetricSeriesValue(date, 'dyn_p90', 0.11 + 0.01 * w);
  }
}

/// Everything the primary lane stores, wall-clock stamps dropped.
Future<Map<String, Object?>> _primarySnapshot() async {
  final db = await LocalDb.instance;
  Future<List<Map<String, Object?>>> rows(String table, String order) async => [
        for (final r in await db.query(table, orderBy: order))
          {
            for (final e in r.entries)
              if (!e.key.endsWith('_at')) e.key: e.value,
          },
      ];
  return {
    'day_result': await rows('day_result', 'day_id, algo_version'),
    'metric_series': await rows('metric_series', 'date, key'),
    'metric_series_version': await rows('metric_series_version', 'date'),
    'wake_day_features': await rows('wake_day_features', 'day_id'),
    'sleep_nap': await rows('sleep_nap', 'start_ts'),
    'baselines': await rows('baselines', 'key'),
  };
}

Future<void> _open(String name) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await LocalDb.close();
  LocalDb.dbName = name;
  final dir = await databaseFactory.getDatabasesPath();
  await databaseFactory.deleteDatabase(p.join(dir, name));
}

void main() {
  group('a WHOOP day with the watch on the same wrist-day', () {
    late Map<String, Object?> before;
    setUpAll(() async {
      await _open('garmin_lane_test.db');
      await _seedBandHistory();
      for (final (raws, samples) in _bandBatches()) {
        await LocalDb.commitSyncBatch(raws, samples, deviceFamily: 'gen4');
      }
      await DerivationEngine().runDays(_profile, {_day}, force: true);
      // A second pass with no watch: what a re-derive of the band alone
      // stores, the reference the watch's pass is compared to.
      await DerivationEngine().runDays(_profile, {_day}, force: true);
      before = await _primarySnapshot();

      // The watch: registered, its HR one value a minute over the same day.
      await ConnectIqLink.register(
          const CiqDevice('uuid-1', 'Forerunner 265', 'fr265', true));
      final from = SyntheticDay.sec(_truth.start);
      final to = SyntheticDay.sec(_truth.end);
      final hr = <int>[
        for (var t = from; t < to; t += 60) ...[t, _truth.hr[t]!],
      ];
      for (var i = 0; i < hr.length; i += 240) {
        await ConnectIqLink.instance
            .store({'k': 'hr', 'd': hr.sublist(i, math.min(i + 240, hr.length))});
      }
      await ConnectIqLink.instance.store({
        'k': 'stress',
        'd': [from + 3600 * 20, 30, from + 3600 * 21, 50],
      });
      await ConnectIqLink.instance.store({
        'k': 'bundle',
        'm': {
          'kcal_day': [SyntheticDay.sec(DateTime(2026, 7, 14)), 2400],
        },
      });
      await DerivationEngine().runDays(_profile, {_day}, force: true);
    });
    tearDownAll(LocalDb.close);

    test('the band\'s stored output is byte-identical with the lane running',
        () async {
      expect(before['day_result'] as List, isNotEmpty);
      expect(before['metric_series'] as List, isNotEmpty);
      expect(await _primarySnapshot(), before);
    });

    test('the watch is not made the day\'s wearable by being registered',
        () async {
      expect(await activeWearableId(), isNull);
      expect(await activeWearable(), isNull);
    });

    test('the lane derives the watch\'s day on the band\'s day', () async {
      final row = await LocalDb.laneDayResult(kGarminLane, _day);
      expect(row, isNotNull);
      expect(row!['method_family'], 'hr_1min');
      expect(row['lane_version'], kGarminLaneVersion);
      expect(row['algo_version'], kAlgoVersion);
      final payload = row['payload'] as Map;
      expect(payload['device_family'], 'garmin');
      expect(payload['sleep_source'], 'auto_fallback');
      expect(payload['hr_sleep_window'], isNotNull);
      final s = (payload['scalars'] as Map).cast<String, Object?>();
      // Off the HR-led night: a resting HR in the synthetic night's range.
      expect(s['rhr'], isA<num>());
      expect(s['rhr'] as num, inInclusiveRange(40, 70));
      expect(s['tst_min'], isA<num>());
      // No beats, no stages, no skin temperature: absent, never filled.
      for (final k in const [
        'rmssd',
        'ln_rmssd',
        'sdnn',
        'rem_min',
        'deep_min',
        'light_min',
        'efficiency',
        'skin_temp_z',
        'spo2',
      ]) {
        expect(s[k], isNull, reason: k);
      }
      // The lane's own history holds what it stored, and only that.
      final rhr = await LocalDb.laneMetricSeries(kGarminLane, 'rhr');
      expect([for (final r in rhr) r['date']], [_day]);
      expect(await LocalDb.laneMetricSeries(kGarminLane, 'rmssd'), isEmpty);
    });

    test('the comparison read serves each side, tagged', () async {
      final v = await daySourceValues(_day);
      final rhr = v['rhr']!;
      expect(rhr.band?.source, 'band');
      expect(rhr.band?.kind, SourceKind.ours);
      expect(rhr.band?.family, 'gen4');
      expect(rhr.garminOurs?.source, 'garmin');
      expect(rhr.garminOurs?.kind, SourceKind.ours);
      expect(rhr.garminOurs?.method, 'hr_1min');
      expect(rhr.garminDevice, isNull);
      // HRV: the band's only.
      expect(v['rmssd']!.band, isNotNull);
      expect(v['rmssd']!.garminOurs, isNull);
      // The watch's own: stress as the mean of its samples, total energy.
      final stress = v['stress']!.garminDevice!;
      expect(stress.kind, SourceKind.device);
      expect(stress.value, 40);
      expect(stress.samples, 2);
      expect(v['calories_total']!.garminDevice!.value, 2400);
      expect(v['calories_total']!.band, isNull);
      expect(v.containsKey('body_battery'), isFalse);
      expect(rhr.toJson()['band'], isA<Map>());
    });

    test('a settled lane day is not derived again; a forced one is', () async {
      final first = await LocalDb.laneDayResult(kGarminLane, _day);
      // The watch's data ends at 22:00 on the day: not settled yet.
      expect(first!['finalized'], 0);
      await (await LocalDb.instance).update('lane_day_result', {'finalized': 1},
          where: 'lane = ? AND day_id = ?', whereArgs: [kGarminLane, _day]);
      await (await LocalDb.instance).update(
          'lane_day_result', {'computed_at': 1},
          where: 'lane = ? AND day_id = ?', whereArgs: [kGarminLane, _day]);
      await DerivationEngine().run(_profile);
      expect((await LocalDb.laneDayResult(kGarminLane, _day))!['computed_at'], 1);
      await DerivationEngine().runDays(_profile, {_day}, force: true);
      expect(
          (await LocalDb.laneDayResult(kGarminLane, _day))!['computed_at'], isNot(1));
      // Two whole derivation passes over a synthetic day of 1 Hz data: about
      // 24 s on its own (the same at cdedd07 and after phase C), so the
      // default 30 s budget ran out once the full suite loaded the machine.
      // Same allowance as the other derivation-heavy tests.
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('forgetting the watch stops the lane and sticks until re-picked',
        () async {
      expect(await garminLaneEnabled(), isTrue);
      expect(await GarminLink.forget(kCiqDeviceId), isTrue);
      expect(await garminLaneEnabled(), isFalse);
      const watch = CiqDevice('uuid-1', 'Forerunner 265', 'fr265', true);
      await ConnectIqLink.register(watch);
      expect(await LocalDb.deviceRow(kCiqDeviceId), isNull);
      // What picking a watch in Garmin Connect again does.
      await LocalDb.setCursor(kCiqForgottenCursor, '0');
      await ConnectIqLink.register(watch);
      expect(await LocalDb.deviceRow(kCiqDeviceId), isNotNull);
    });
  });

  group('schema v60', () {
    setUpAll(() => _open('garmin_lane_migration_test.db'));
    tearDownAll(LocalDb.close);

    Future<Set<String>> laneTables() async => {
          for (final r in await (await LocalDb.instance).rawQuery(
              "SELECT name FROM sqlite_master WHERE type = 'table' "
              "AND name LIKE 'lane_%'"))
            r['name'] as String,
        };

    test('a v59 database gains the lane tables, and reopening is a no-op',
        () async {
      expect(await laneTables(), {'lane_day_result', 'lane_metric_series'});
      // Back to what a v59 install has: no lane tables, user_version 59.
      final db = await LocalDb.instance;
      await db.execute('DROP TABLE lane_day_result');
      await db.execute('DROP TABLE lane_metric_series');
      await db.execute('PRAGMA user_version = 59');
      await LocalDb.close();
      expect(await laneTables(), {'lane_day_result', 'lane_metric_series'});
      expect(
          (await (await LocalDb.instance).rawQuery('PRAGMA user_version'))
              .first
              .values
              .first,
          LocalDb.schemaVersion);
      await LocalDb.putLaneDayResult(
        lane: 'x',
        dayId: '2026-07-14',
        algoVersion: 1,
        laneVersion: 1,
        methodFamily: 'hr_1min',
        payload: const {'a': 1},
        scalars: const {'rhr': 50, 'rmssd': null, 'label': 'not a number'},
        finalized: false,
      );
      // Re-running every creator (the open repair pass) keeps the rows.
      await LocalDb.close();
      expect(await laneTables(), {'lane_day_result', 'lane_metric_series'});
      expect((await LocalDb.laneDayResult('x', '2026-07-14'))!['payload'],
          {'a': 1});
      expect([
        for (final r in await LocalDb.laneMetricSeries('x', 'rhr')) r['value']
      ], [50.0]);
      expect(await LocalDb.laneMetricSeries('x', 'rmssd'), isEmpty);
      // Re-storing the day replaces its scalars, never adds to them.
      await LocalDb.putLaneDayResult(
        lane: 'x',
        dayId: '2026-07-14',
        algoVersion: 1,
        laneVersion: 2,
        methodFamily: 'hr_1min',
        payload: const {'a': 2},
        scalars: const {'strain': 7},
        finalized: true,
      );
      expect(await LocalDb.laneMetricSeries('x', 'rhr'), isEmpty);
      expect(await LocalDb.laneFinalizedDayIds('x', 1, 2), {'2026-07-14'});
      expect(await LocalDb.laneFinalizedDayIds('x', 1, 1), isEmpty);
    });
  });
}
