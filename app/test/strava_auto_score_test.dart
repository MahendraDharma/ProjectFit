// A run recorded in Strava gets the band's heart rate without a tap, but only
// once the band has handed over the whole window, and never over a session
// that is already there.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit/compute/manual_session.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/local_repository.dart';
import 'package:projectfit/health/health_export.dart';
import 'package:projectfit/health/health_workout_import.dart';
import 'package:projectfit/health/imported_workout_score.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _Repo implements LocalRepository {
  List<SessionSpan> spans = [];
  final logged = <(int, int, String)>[];

  @override
  Future<List<SessionSpan>> savedSessionSpans() async => spans;

  @override
  Future<Map<String, dynamic>> logManualWorkout(
      {required int startTs, required int endTs, required String type}) async {
    logged.add((startTs, endTs, type));
    return {'workout_id': 'manual:$startTs', 'unscored': false};
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 20, 9);
  final end = now.millisecondsSinceEpoch ~/ 1000 - 600;
  final start = end - 1800;
  late Directory dir;
  late _Repo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    LocalDb.dbName = 'projectfit_strava_auto_score_test.db';
    dir = Directory(await databaseFactory.getDatabasesPath());
    await LocalDb.close();
    await databaseFactory.deleteDatabase(p.join(dir.path, LocalDb.dbName));
    repo = _Repo();
  });
  tearDown(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(p.join(dir.path, LocalDb.dbName));
  });

  Future<void> import(
      {String source = 'Strava', int? s, int? e, bool route = true}) async {
    await LocalDb.putImportedWorkouts([
      {
        'uuid': 'run-1',
        'start_ts': s ?? start,
        'end_ts': e ?? end,
        'kind': 'RUNNING',
        'source': source,
      },
    ]);
    if (route) {
      await (await LocalDb.instance).insert('workout_route', {
        'session_id': 'run-1',
        'seq': 0,
        'ts_ms': start * 1000,
        'lat': -7.7,
        'lng': 110.4,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    }
  }

  Future<void> heartRate(int from, int to) async {
    final db = await LocalDb.instance;
    final b = db.batch();
    for (var t = from; t <= to; t++) {
      b.insert('decoded_onehz', {
        'ts_ms': t * 1000,
        'rec_ts': t,
        'counter': t,
        'hr': 150,
      });
    }
    await b.commit(noResult: true);
  }

  test('a covered Strava run is scored, keeps its route, and stays gone',
      () async {
    await import();
    await heartRate(start, end);
    expect(await autoScoreStravaImports(repo, now: now), 1);
    expect(repo.logged, [(start, end, 'running')]);
    expect(await LocalDb.importedWorkouts(), isEmpty);
    expect(await LocalDb.hasRoutePoints('manual:$start'), isTrue);
    expect(await deletedUuids(), {'run-1'});
    expect(await scoredImportSessionIds(), {'manual:$start'});
    expect(await autoScoreStravaImports(repo, now: now), 0);
  });

  test('it waits while the band still holds part of the run', () async {
    await import();
    await heartRate(start, start + 900);
    expect(await autoScoreStravaImports(repo, now: now), 0);
    expect((await LocalDb.importedWorkouts()).length, 1);
    await heartRate(start + 901, end);
    expect(await autoScoreStravaImports(repo, now: now), 1);
  });

  test('it waits for the route, then stops waiting', () async {
    await import(route: false);
    await heartRate(start, end);
    expect(await autoScoreStravaImports(repo, now: now), 0);
    expect(
        await autoScoreStravaImports(repo,
            now: now.add(const Duration(hours: 7))),
        1);
  });

  test('a session already there, another app and an old run are left alone',
      () async {
    await heartRate(start, end);
    await import();
    repo.spans = [SessionSpan('live-1', start + 60, end + 60)];
    expect(await autoScoreStravaImports(repo, now: now), 0);
    repo.spans = [];
    await import(source: 'Hevy');
    expect(await autoScoreStravaImports(repo, now: now), 0);
    await import();
    expect(
        await autoScoreStravaImports(repo,
            now: now.add(const Duration(days: 8))),
        0);
    expect(repo.logged, isEmpty);
  });

  test('the scored run is not written to the health store a second time',
      () async {
    const channel = MethodChannel('flutter_health');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var writes = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'writeWorkoutData') writes++;
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    Map<String, Object?> session(String id) => {
          'id': id,
          'status': 'done',
          'type': 'running',
          'start_ts': start,
          'end_ts': end,
        };
    await import();
    await heartRate(start, end);
    await autoScoreStravaImports(repo, now: now);
    await HealthExporter().exportWorkout(session('manual:$start'));
    expect(writes, 0);
    await HealthExporter().exportWorkout(session('live-1'));
    expect(writes, 1);
  });

  test('coverage needs both ends and most of the middle', () {
    final all = [for (var t = 0; t <= 1000; t++) t];
    expect(heartRateCovers(all, 0, 1000), isTrue);
    expect(heartRateCovers(all.sublist(200), 0, 1000), isFalse);
    expect(heartRateCovers(all.sublist(0, 800), 0, 1000), isFalse);
    expect(heartRateCovers([...all.take(300), ...all.skip(700)], 0, 1000),
        isFalse);
    expect(heartRateCovers([], 0, 1000), isFalse);
  });
}
