// Hybrid server compute (sync/server_compute.dart). Synthetic data only.
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:projectfit/compute/substrate.dart';
import 'package:projectfit/sync/personal_server.dart';
import 'package:projectfit/sync/server_compute.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Settings implements PersonalServerSettings {
  _Settings(this.cfg);
  PersonalServerConfig cfg;
  @override
  Future<PersonalServerConfig> load() async => cfg;
  @override
  Future<void> save({bool? enabled, String? baseUrl, String? token}) async {}
  @override
  Future<PersonalServerRunInfo> lastRun() async => const PersonalServerRunInfo();
  @override
  Future<void> recordRun({required int atMs, required String? error}) async {}
}

const _on = PersonalServerConfig(
  enabled: true,
  baseUrl: 'https://box.tail0000.ts.net/pfs',
  token: 'synthetic-test-token',
);

Substrate _sub() {
  const n = 5;
  final ts = [for (var i = 0; i < n; i++) 1700000000 + i];
  return Substrate(
    tsSec: ts,
    hr: [60, 0, 62, 63, 64], // one second without HR
    rrTsMs: const [],
    rrMs: const [],
    ax: [0.0, 0.0, 0.1, 0.2, 0.0], // seconds 0,1,4 carry no gravity vector
    ay: [0.0, 0.0, 0.0, 0.0, 0.0],
    az: [0.0, 0.0, 1.0, 1.0, 0.0],
    spo2Red: List.filled(n, 0),
    spo2Ir: List.filled(n, 0),
    skinTemp: List.filled(n, 0),
    skinContact: List.filled(n, 0),
  );
}

Map<String, dynamic> _decode(List<int> b) =>
    jsonDecode(utf8.decode(gzip.decode(b))) as Map<String, dynamic>;

const _answer = '{"v":1,"compute_version":1,"bouts":[{"start_ts":100,"end_ts":2000,'
    '"avg_bpm":140,"peak_bpm":160,"duration_min":31,"sport":"running"}],"funnel":{}}';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('encode sends only real readings, delta-coded (wire v1)', () {
    final j = _decode(encodeWorkoutRequest(
      s: _sub(),
      rhr: 55,
      hrMax: 190,
      stepFactor: 0.9,
      saved: const [(10, 20)],
      pedometer: const [(ts: 1700000003, ticks: 2)],
    ));
    expect(j['v'], 1);
    expect(j['t0'], 1700000000);
    expect(j['hr'], [60, 62, 63, 64]);
    expect(j['hr_dt'], [0, 2, 1, 1]);
    expect(j['m_dt'], [2, 1]);
    expect(j['mx'], [100, 200]);
    expect(j['mz'], [1000, 1000]);
    expect(j['s_dt'], [3]);
    expect(j['s'], [2]);
    expect(j['saved'], [
      [10, 20]
    ]);
  });

  test('parse builds the same row id and shape the phone uses', () {
    final rows = parseWorkoutResponse(_answer, '2026-12-10')!;
    expect(rows.single['id'], '2026-12-10:100');
    expect(rows.single['sport'], 'running');
    expect(rows.single['dismissed'], 0);
    expect(parseWorkoutResponse('{"v":2}', 'd'), isNull);
    expect(parseWorkoutResponse('nope', 'd'), isNull);
  });

  test('server answers → its rows; path and token are right', () async {
    late http.Request seen;
    final sc = ServerCompute(
      settings: _Settings(_on),
      httpFactory: () => MockClient((r) async {
        seen = r;
        return http.Response(_answer, 200);
      }),
    );
    final rows = await sc.workoutRows(
        wireDevice: 'd_gen5', date: '2026-12-10', build: () => encodeWorkoutRequest(
            s: _sub(), rhr: 55, hrMax: 190, saved: const [], pedometer: const []));
    expect(rows, hasLength(1));
    expect(seen.url.toString(),
        'https://box.tail0000.ts.net/pfs/v1/compute/workouts/d_gen5/2026-12-10');
    expect(seen.headers['Authorization'], 'Bearer synthetic-test-token');
  });

  test('not configured → null, and nothing is encoded or sent', () async {
    var built = false, called = false;
    final sc = ServerCompute(
      settings: _Settings(PersonalServerConfig.off),
      httpFactory: () => MockClient((_) async {
        called = true;
        return http.Response(_answer, 200);
      }),
    );
    final rows = await sc.workoutRows(
        wireDevice: 'd_x', date: '2026-12-10', build: () {
      built = true;
      return encodeWorkoutRequest(
          s: _sub(), rhr: 55, hrMax: 190, saved: const [], pedometer: const []);
    });
    expect(rows, isNull);
    expect(built, isFalse);
    expect(called, isFalse);
  });

  test('switched off → null without a call', () async {
    await ServerCompute.setEnabled(false);
    var called = false;
    final sc = ServerCompute(
      settings: _Settings(_on),
      httpFactory: () => MockClient((_) async {
        called = true;
        return http.Response(_answer, 200);
      }),
    );
    expect(
        await sc.workoutRows(
            wireDevice: 'd_x', date: '2026-12-10', build: () => throw StateError('no')),
        isNull);
    expect(called, isFalse);
  });

  test('a failure falls back (null) and backs off', () async {
    var calls = 0;
    var now = DateTime(2026, 12, 10, 12);
    final sc = ServerCompute(
      settings: _Settings(_on),
      now: () => now,
      httpFactory: () => MockClient((_) async {
        calls++;
        throw http.ClientException('down');
      }),
    );
    Future<Object?> ask() => sc.workoutRows(
        wireDevice: 'd_x', date: '2026-12-10', build: () => encodeWorkoutRequest(
            s: _sub(), rhr: 55, hrMax: 190, saved: const [], pedometer: const []));
    expect(await ask(), isNull);
    expect(sc.lastError, 'unreachable');
    expect(await ask(), isNull);
    expect(calls, 1, reason: 'backing off: no second call');
    now = now.add(kServerComputeBackoff + const Duration(seconds: 1));
    await ask();
    expect(calls, 2);
  });
}
