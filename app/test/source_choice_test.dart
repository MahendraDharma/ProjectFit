// Garmin phase C: the primary source of displayed day values (WHOOP / Garmin
// / average), resolved on read over the band's and the Garmin lane's stored
// results (lib/data/source_choice.dart). WHOOP mode, and any day without a
// Garmin side, serve exactly what was served before; Garmin and average are
// labelled per value, including when one side is missing. Synthetic data only.

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit_analytics/onehz.dart' as ana;
import 'package:projectfit/compute/derivation_engine.dart';
import 'package:projectfit/compute/garmin_lane.dart';
import 'package:projectfit/compute/profile.dart';
import 'package:projectfit/data/csv_export.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/local_repository_impl.dart';
import 'package:projectfit/data/models.dart' show RawRecord, Sample;
import 'package:projectfit/data/source_choice.dart';
import 'package:projectfit/data/source_values.dart';
import 'package:projectfit/garmin/connectiq_link.dart';
import 'package:projectfit/l10n/app_localizations.dart';
import 'package:projectfit/models/metric.dart';
import 'package:projectfit/models/payloads.dart';
import 'package:projectfit/state/prefs.dart';
import 'package:projectfit/ui2/profile/primary_source.dart';
import 'package:projectfit/ui2/screens/garmin_style.dart';
import 'package:projectfit/ui2/source_tag.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/synthetic_day.dart';

SourcedValue _ours(num v, [String source = 'garmin']) =>
    SourcedValue(value: v, source: source, kind: SourceKind.ours);
SourcedValue _device(num v) =>
    SourcedValue(value: v, source: 'garmin', kind: SourceKind.device);

DaySources _day(Map<String, DaySourceRow> rows, {bool band = true}) =>
    DaySources(rows,
        bandDay: band,
        garminDay:
            rows.values.any((r) => r.garminOurs != null || r.garminDevice != null));

/// A getToday-shaped payload as the band serves it (WHOOP numbers).
Map<String, dynamic> _today() => {
      'daily': {
        'readiness': {'value': 60.0, 'confidence': 0.8, 'tier': 'HIGH', 'inputs_used': const []},
        'recovery': {'value': 60.0, 'confidence': 0.8, 'tier': 'HIGH', 'inputs_used': const []},
        'resting_hr': {'value': 52, 'confidence': 0.8, 'tier': 'HIGH', 'inputs_used': const [], 'unit': 'bpm'},
        'strain': {'value': 10.0, 'confidence': 0.8, 'tier': 'ESTIMATE', 'inputs_used': const []},
        'calories': {'value': '—', 'confidence': 0, 'tier': 'ESTIMATE', 'inputs_used': const [], 'unit': 'kcal', 'note': 'need_input:name=weight_kg'},
        'steps': {'value': 8000, 'confidence': 0.8, 'tier': 'ESTIMATE', 'inputs_used': const [], 'unit': 'steps'},
      },
      'sleep': {
        'duration_min': {'value': 420, 'confidence': 0.8, 'tier': 'ESTIMATE', 'inputs_used': const [], 'unit': 'min'},
      },
      'hrv': {'rmssd': 40.0, 'confidence': 0.7},
      'status': {'today_day': '2026-07-14', 'overnight_state': 'ready'},
    };

const Profile _profile =
    Profile(ageYears: 34, weightKg: 78, heightCm: 181, sex: 'm');
final SyntheticDay _truth = SyntheticDay(DateTime(2026, 7, 14));
const String _dayId = '2026-07-14';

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

Future<void> _open(String name) async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  await LocalDb.close();
  LocalDb.dbName = name;
  final dir = await databaseFactory.getDatabasesPath();
  await databaseFactory.deleteDatabase(p.join(dir, name));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('resolver', () {
    test('WHOOP: the band value, untouched by Garmin', () {
      final r = resolveSides('readiness',
          mode: PrimarySource.whoop, band: 60, garminOurs: _ours(70))!;
      expect(r.value, 60);
      expect(r.origin, ValueOrigin.band);
      expect(r.fallback, isFalse);
      // A WHOOP gap stays a gap in WHOOP mode.
      expect(
          resolveSides('readiness',
              mode: PrimarySource.whoop, garminOurs: _ours(70)),
          isNull);
    });

    test('Garmin: ours over the watch\'s own; band only as a labelled fallback',
        () {
      final r = resolveSides('stress',
          mode: PrimarySource.garmin,
          band: 30,
          garminOurs: _ours(40),
          garminDevice: _device(55))!;
      expect(r.value, 40);
      expect(r.origin, ValueOrigin.garminOurs);
      final d = resolveSides('stress',
          mode: PrimarySource.garmin, band: 30, garminDevice: _device(55))!;
      expect(d.value, 55);
      expect(d.origin, ValueOrigin.garminDevice);
      final f = resolveSides('rmssd', mode: PrimarySource.garmin, band: 41)!;
      expect(f.value, 41);
      expect(f.origin, ValueOrigin.band);
      expect(f.fallback, isTrue);
      expect(sourceTagText(f.toJson()), 'WHOOP (no Garmin value)');
    });

    test('Average: the mean of scores; rounded for counts and heart rates', () {
      final r = resolveSides('readiness',
          mode: PrimarySource.average, band: 61, garminOurs: _ours(70))!;
      expect(r.value, 65.5);
      expect(r.origin, ValueOrigin.average);
      expect(r.fallback, isFalse);
      expect(r.band, 61);
      expect(r.garmin, 70);
      final s = resolveSides('strain',
          mode: PrimarySource.average, band: 9.5, garminOurs: _ours(12.0))!;
      expect(s.value, 10.75);
      final h = resolveSides('rhr',
          mode: PrimarySource.average, band: 51, garminOurs: _ours(54))!;
      expect(h.value, 53); // 52.5 rounds to 53
      expect(h.value, isA<int>());
      expect(sourceTagText(r.toJson()), 'Average (WHOOP + Garmin)');
    });

    test('Average falls back to the side that has a value, and says so', () {
      final g = resolveSides('steps',
          mode: PrimarySource.average, garminDevice: _device(9000))!;
      expect(g.value, 9000);
      expect(g.origin, ValueOrigin.garminDevice);
      expect(g.fallback, isTrue);
      expect(sourceTagText(g.toJson()), 'Garmin watch (no WHOOP value)');
      final b = resolveSides('rmssd', mode: PrimarySource.average, band: 40)!;
      expect(b.origin, ValueOrigin.band);
      expect(b.fallback, isTrue);
      expect(b.toJson()['tag'], 'WHOOP (no Garmin value)');
    });

    test('a zone ceiling is never averaged', () {
      final r = resolveSides('max_hr_used',
          mode: PrimarySource.average, band: 190, garminOurs: _ours(180))!;
      expect(r.value, 190);
      expect(r.origin, ValueOrigin.band);
      expect(r.notAveraged, isTrue);
      expect(sourceTagText(r.toJson()), 'WHOOP (not averaged)');
    });
  });

  group('getToday overlay', () {
    final garminDay = _day({
      'readiness': DaySourceRow('readiness', garminOurs: _ours(70)),
      'rhr': DaySourceRow('rhr', garminOurs: _ours(56)),
      'tst_min': DaySourceRow('tst_min', garminOurs: _ours(400)),
      'calories': DaySourceRow('calories', garminOurs: _ours(512.4)),
      'steps': DaySourceRow('steps', garminDevice: _device(9001)),
    });

    test('WHOOP returns the very payload it was given', () {
      final t = _today();
      expect(
          identical(
              applySourceChoiceToToday(t,
                  mode: PrimarySource.whoop,
                  overnight: garminDay,
                  activity: garminDay),
              t),
          isTrue);
    });

    test('a day with no Garmin side is untouched in every mode', () {
      final none = _day({
        'rhr': DaySourceRow('rhr', band: _ours(52, 'band')),
      });
      for (final m in PrimarySource.values) {
        final t = _today();
        expect(
            identical(
                applySourceChoiceToToday(t,
                    mode: m, overnight: none, activity: none),
                t),
            isTrue,
            reason: m.name);
      }
    });

    test('Garmin: values swapped and labelled; WHOOP-only kept and labelled',
        () {
      final out = applySourceChoiceToToday(_today(),
          mode: PrimarySource.garmin, overnight: garminDay, activity: garminDay);
      final d = out['daily'] as Map;
      expect(d['readiness']['value'], 70);
      expect(d['recovery']['value'], 70);
      expect(d['readiness']['source']['origin'], 'garminOurs');
      expect(d['resting_hr']['value'], 56);
      expect((out['sleep'] as Map)['duration_min']['value'], 400);
      // A WHOOP gap Garmin fills: the absence note goes with it.
      expect(d['calories']['value'], 512);
      expect(d['calories']['confidence'], 0.8);
      expect((d['calories'] as Map).containsKey('note'), isFalse);
      expect(d['steps']['value'], 9001);
      expect(d['steps']['source']['origin'], 'garminDevice');
      // Strain and HRV: Garmin has none, so WHOOP's, saying so.
      expect(d['strain']['value'], 10.0);
      expect(d['strain']['source']['fallback'], isTrue);
      expect(d['strain']['source']['tag'], 'WHOOP (no Garmin value)');
      expect((out['hrv'] as Map)['rmssd'], 40.0);
      expect((out['hrv'] as Map)['source']['fallback'], isTrue);
      expect(out['source_choice'], {'mode': 'garmin'});
      // The metric model carries it to the screens.
      expect(Metric.parse(d['readiness']).source?['origin'], 'garminOurs');
      // And the coach's headline carries the source with the number.
      final head = todayHeadlineOf(out);
      expect(head['recovery'], 70);
      expect((head['sources'] as Map)['recovery']['tag'], 'Garmin');
    });

    test('Average: scores included; a one-sided figure is not called an average',
        () {
      final out = applySourceChoiceToToday(_today(),
          mode: PrimarySource.average,
          overnight: garminDay,
          activity: garminDay);
      final d = out['daily'] as Map;
      expect(d['readiness']['value'], 65.0);
      expect(d['readiness']['source']['origin'], 'average');
      expect(d['resting_hr']['value'], 54);
      expect((out['sleep'] as Map)['duration_min']['value'], 410);
      expect(d['steps']['value'], 8501); // (8000 + 9001) / 2 rounded
      expect(d['calories']['value'], 512);
      expect(d['calories']['source']['fallback'], isTrue);
      expect(d['calories']['source']['tag'], 'Garmin (no WHOOP value)');
      expect(d['strain']['source']['tag'], 'WHOOP (no Garmin value)');
    });

    test('the WHOOP headline stays free of source tags', () {
      expect(todayHeadlineOf(_today()).containsKey('sources'), isFalse);
    });
  });

  group('day getters and trends', () {
    final day = _day({
      'strain': DaySourceRow('strain',
          band: _ours(8, 'band'), garminOurs: _ours(12)),
      'tst_min': DaySourceRow('tst_min',
          band: _ours(420, 'band'), garminOurs: _ours(401)),
    });

    test('a bare-scalar payload: re-valued, sources beside, absences cleared',
        () {
      final m = <String, dynamic>{
        'strain': null,
        'calories': 300,
        'note': 'need_input:name=hr_samples',
        'absent': {
          'strain': {'value': '—', 'confidence': 0},
        },
      };
      final out = applySourceChoiceToScalars(m,
          mode: PrimarySource.garmin,
          day: day,
          keys: const {'strain': 'strain', 'calories': 'calories'},
          rounded: const {'calories', 'sleep_min'},
          extras: const {'sleep_min': 'tst_min'},
          headlineKey: 'strain');
      expect(out['strain'], 12);
      expect(out['note'], isNull);
      expect((out['absent'] as Map).containsKey('strain'), isFalse);
      expect(out['calories'], 300);
      expect((out['sources'] as Map)['calories']['fallback'], isTrue);
      expect((out['sources'] as Map)['sleep_min']['value'], 401);
      expect(
          identical(
              applySourceChoiceToScalars(m,
                  mode: PrimarySource.whoop, day: day, keys: const {}),
              m),
          isTrue);
    });

    test('a trend: points tagged, Garmin-only days added', () {
      int epoch(String d) => DateTime.parse('$d 12:00:00').millisecondsSinceEpoch ~/ 1000;
      final points = [
        {'t': epoch('2026-07-01'), 'v': 50},
        {'t': epoch('2026-07-02'), 'v': 52},
      ];
      final avg = mergeChartPoints(points,
          mode: PrimarySource.average,
          metric: 'rhr',
          garmin: {'2026-07-02': 56, '2026-07-03': 58},
          epochOf: epoch)!;
      expect([for (final p in avg.points) p['v']], [50, 54, 58]);
      expect([for (final p in avg.points) p['src']],
          ['band', 'average', 'garminOurs']);
      expect(avg.points.first['fallback'], isTrue);
      expect(avg.counts['average'], 1);
      expect(avg.counts['fallback'], 2);
      expect(
          mergeChartPoints(points,
              mode: PrimarySource.whoop,
              metric: 'rhr',
              garmin: {'2026-07-02': 56},
              epochOf: epoch),
          isNull);
      // The input points were not mutated.
      expect(points[1]['v'], 52);
    });

    test('the by-source export row says what is shown and from where', () {
      final row = sourceCsvColumns(
          {'date': '2026-07-14', 'metric': 'rhr', 'whoop': 51.0, 'garmin': 55.0});
      expect(row['average'], 53);
      expect(row['mode'], isNotNull);
      final oneSided = sourceCsvColumns(
          {'date': '2026-07-14', 'metric': 'rmssd', 'whoop': 40.0, 'garmin': null});
      expect(oneSided['average'], isNull);
    });
  });

  group('the setting', () {
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.ensureLoaded();
    });

    test('defaults to WHOOP and persists a change', () async {
      expect(PrimarySourceSetting.current, PrimarySource.whoop);
      PrimarySourceSetting.set(PrimarySource.average);
      expect(PrimarySourceSetting.current, PrimarySource.average);
      expect(PrimarySourceSetting.changes.value, PrimarySource.average);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getString(Prefs.primarySource), 'average');
      PrimarySourceSetting.set(PrimarySource.whoop);
      expect(sp.getString(Prefs.primarySource), 'whoop');
      expect(parsePrimarySource('nonsense'), PrimarySource.whoop);
      expect(parsePrimarySource(null), PrimarySource.whoop);
    });

    Widget host(Widget child) => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );

    testWidgets('the option is hidden without a Garmin source', (t) async {
      await t.pumpWidget(host(const PrimarySourceCard(garminPresent: false)));
      expect(find.byKey(const ValueKey('primary-source-card')), findsNothing);
    });

    testWidgets('with a Garmin source: three choices, a tap persists',
        (t) async {
      await t.pumpWidget(host(const PrimarySourceCard(garminPresent: true)));
      expect(find.byKey(const ValueKey('primary-source-card')), findsOneWidget);
      for (final s in PrimarySource.values) {
        expect(find.byKey(ValueKey('primary-source-${s.name}')), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('primary-source-garmin')));
      await t.pump();
      expect(PrimarySourceSetting.current, PrimarySource.garmin);
      PrimarySourceSetting.set(PrimarySource.whoop);
    });

    testWidgets('the tag says where a value came from, and nothing without one',
        (t) async {
      await t.pumpWidget(host(const SourceTag(null)));
      expect(find.byKey(const ValueKey('source-tag')), findsNothing);
      final fb = resolveSides('readiness',
              mode: PrimarySource.average, garminOurs: _ours(70))!
          .toJson();
      await t.pumpWidget(host(SourceTag(fb)));
      expect(find.text('Garmin · no WHOOP value'), findsOneWidget);
      final avg = resolveSides('readiness',
              mode: PrimarySource.average, band: 60, garminOurs: _ours(70))!
          .toJson();
      await t.pumpWidget(host(SourceTag(avg)));
      expect(find.text('Avg WHOOP + Garmin'), findsOneWidget);
    });
  });

  group('through the repository, on a WHOOP day the watch also saw', () {
    final repo = LocalRepositoryImpl(getProfileMap: () => const {});
    late Map<String, dynamic> whoopOverview, whoopStrain, whoopChart;
    late num laneRhr;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Prefs.ensureLoaded();
      await _open('source_choice_test.db');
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
      for (final (raws, samples) in _bandBatches()) {
        await LocalDb.commitSyncBatch(raws, samples, deviceFamily: 'gen4');
      }
      await DerivationEngine().runDays(_profile, {_dayId}, force: true);
      // WHOOP alone, before the watch exists.
      whoopOverview = await repo.getDayOverview(_dayId);
      whoopStrain = await repo.getDayStrain(_dayId);
      whoopChart = await repo.getChart('resting_hr');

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
        'k': 'steps_day',
        'd': [SyntheticDay.sec(DateTime(2026, 7, 14)), 9000],
      });
      await DerivationEngine().runDays(_profile, {_dayId}, force: true);
      laneRhr = ((await LocalDb.laneDayResult(kGarminLane, _dayId))!['payload']
          as Map)['scalars']['rhr'] as num;
    });
    tearDownAll(() async {
      PrimarySourceSetting.set(PrimarySource.whoop);
      await LocalDb.close();
    });

    test('WHOOP mode serves what it served before the watch', () async {
      PrimarySourceSetting.set(PrimarySource.whoop);
      expect(await repo.getDayOverview(_dayId), whoopOverview);
      expect(await repo.getDayStrain(_dayId), whoopStrain);
      expect(await repo.getChart('resting_hr'), whoopChart);
      expect(whoopOverview.containsKey('sources'), isFalse);
    });

    test('Garmin mode: the lane\'s resting HR, the watch\'s steps, labelled',
        () async {
      PrimarySourceSetting.set(PrimarySource.garmin);
      final o = await repo.getDayOverview(_dayId);
      expect(o['resting_hr'], laneRhr.round());
      expect(o['sources']['resting_hr']['origin'], 'garminOurs');
      final s = await repo.getDayStrain(_dayId);
      expect(s['steps'], 9000);
      expect(s['sources']['steps']['origin'], 'garminDevice');
      final chart = await repo.getChart('resting_hr');
      final pt = (chart['points'] as List).cast<Map>().last;
      expect(pt['v'], laneRhr);
      expect(pt['src'], 'garminOurs');
      expect(chart['source_choice']['mode'], 'garmin');
    });

    test('Average mode: the mean of the two resting HRs', () async {
      PrimarySourceSetting.set(PrimarySource.average);
      final o = await repo.getDayOverview(_dayId);
      final band = whoopOverview['resting_hr'] as num;
      expect(o['resting_hr'], ((band + laneRhr) / 2).round());
      expect(o['sources']['resting_hr']['origin'], 'average');
    });

    test('switching back needs no re-derive', () async {
      PrimarySourceSetting.set(PrimarySource.garmin);
      await repo.getDayOverview(_dayId);
      PrimarySourceSetting.set(PrimarySource.whoop);
      expect(await repo.getDayOverview(_dayId), whoopOverview);
      expect(await repo.getChart('resting_hr'), whoopChart);
    });

    test('the by-source export runs against the real schema', () async {
      final rows =
          await (await LocalDb.instance).rawQuery(kDailySourcesCsvSet.sql);
      expect(rows.where((r) => r['metric'] == 'rhr'), isNotEmpty);
      for (final c in ['date', 'metric', 'whoop', 'garmin']) {
        expect(rows.first.containsKey(c), isTrue, reason: c);
      }
    });
  });

  // The Garmin-style scores computed on read (ui2/screens/garmin_style.dart)
  // are not stored rows, so the choice is applied where they are shown: the
  // watch's own Body Battery and stress level as the Garmin side, and the
  // Sleep Score (which the watch does not send) labelled as having none.
  group('on-read scores', () {
    test('WHOOP mode resolves nothing, so nothing is labelled', () {
      expect(
          resolveOnReadScore('body_battery',
              mode: PrimarySource.whoop, ours: 60, watch: 40),
          isNull);
      expect(noCounterpartSource(81, PrimarySource.whoop), isNull);
    });

    test('Garmin takes the watch, Average the mean, each with a fallback', () {
      final g = resolveOnReadScore('body_battery',
          mode: PrimarySource.garmin, ours: 60, watch: 40)!;
      expect(g.value, 40);
      expect(g.origin, ValueOrigin.garminDevice);
      expect(sourceTagText(g.toJson()), 'Garmin watch');
      final a = resolveOnReadScore('all_day_stress',
          mode: PrimarySource.average, ours: 30.5, watch: 41)!;
      expect(a.value, closeTo(35.75, 1e-9));
      expect(a.origin, ValueOrigin.average);
      final noWatch = resolveOnReadScore('body_battery',
          mode: PrimarySource.garmin, ours: 60)!;
      expect(noWatch.value, 60);
      expect(noWatch.fallback, isTrue);
      expect(sourceTagText(noWatch.toJson()), 'WHOOP (no Garmin value)');
      final watchOnly = resolveOnReadScore('all_day_stress',
          mode: PrimarySource.average, watch: 22)!;
      expect(watchOnly.origin, ValueOrigin.garminDevice);
      expect(watchOnly.fallback, isTrue);
      expect(
          resolveOnReadScore('body_battery', mode: PrimarySource.average),
          isNull);
    });

    test('the Sleep Score has no Garmin counterpart and says so', () {
      final s = noCounterpartSource(81, PrimarySource.garmin)!;
      expect(s['origin'], 'band');
      expect(s['no_counterpart'], isTrue);
      expect(s['tag'], 'WHOOP (no Garmin equivalent)');
      expect(sourceTagLabel(s, null), 'WHOOP · no Garmin equivalent');
    });

    Widget host(Widget child) => MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(body: SingleChildScrollView(child: child)),
        );
    final t0 = DateTime(2026, 7, 14).millisecondsSinceEpoch ~/ 1000;
    final slots = [
      for (var i = 0; i < 84; i++)
        ana.BatterySlot(t0 - 7 * 3600 + i * 300, ana.BatteryState.asleep,
            stress: 20),
      for (var i = 0; i < 24; i++)
        ana.BatterySlot(t0 + 9 * 3600 + i * 300, ana.BatteryState.active,
            hrr: 0.7),
    ];
    const night = {
      'duration_min': 412,
      'need_min': 465,
      'deep_min': 70,
      'rem_min': 90,
      'awake_min': 20,
    };

    testWidgets('Body Battery: the watch number leads, tagged, and the chart '
        'says it is ours', (t) async {
      final battery = ana.bodyBattery(slots, showFromSec: t0);
      expect(battery.value, isNotNull);
      final choice = resolveOnReadScore('body_battery',
          mode: PrimarySource.garmin,
          ours: battery.value!.current,
          watch: 37)!;
      await t.pumpWidget(host(
          BodyBatteryCard(battery, dayStartSec: t0, choice: choice)));
      expect(find.text('37'), findsOneWidget);
      expect(find.text('Garmin watch'), findsOneWidget);
      expect(find.byKey(const ValueKey('source-chart-band')), findsOneWidget);
      // WHOOP mode: no choice, the card exactly as before.
      await t.pumpWidget(host(BodyBatteryCard(battery, dayStartSec: t0)));
      expect(find.byKey(const ValueKey('source-tag')), findsNothing);
      expect(find.byKey(const ValueKey('source-chart-band')), findsNothing);
      expect(find.text('${battery.value!.current.round()}'), findsWidgets);
    });

    testWidgets('stress with nothing of ours still shows the watch, labelled',
        (t) async {
      final none = ana.allDayStress(const [], List<double?>.filled(3, 60));
      expect(none.value, isNull);
      final choice = resolveOnReadScore('all_day_stress',
          mode: PrimarySource.average, watch: 28)!;
      await t.pumpWidget(host(AllDayStressCard(none, choice: choice)));
      expect(find.text('28'), findsOneWidget);
      expect(find.text('Garmin watch · no WHOOP value'), findsOneWidget);
    });

    testWidgets('the Sleep Score is tagged outside WHOOP mode only', (t) async {
      final score = sleepScoreOfNight(night);
      expect(score.present, isTrue);
      await t.pumpWidget(
          host(SleepScoreCard(score, mode: PrimarySource.whoop)));
      expect(find.byKey(const ValueKey('source-tag')), findsNothing);
      await t.pumpWidget(
          host(SleepScoreCard(score, mode: PrimarySource.average)));
      expect(find.text('WHOOP · no Garmin equivalent'), findsOneWidget);
    });
  });
}
