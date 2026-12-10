// Synthetic data only.
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:projectfit_server/http_app.dart';
import 'package:projectfit_server/workout_compute.dart';
import 'package:test/test.dart';

/// Encoder twin of the app's (app/lib/sync/server_compute.dart).
List<int> encode({
  required List<int> hrTs,
  required List<int> hr,
  List<int> mTs = const [],
  List<double> mx = const [],
  List<double> my = const [],
  List<double> mz = const [],
  List<int> sTs = const [],
  List<int> s = const [],
  int rhr = 55,
  int hrMax = 190,
  Object? extra,
}) {
  final t0 = hrTs.isEmpty ? 0 : hrTs.first;
  List<int> dt(List<int> ts) {
    var p = t0;
    return [for (final t in ts) t - p + 0 * (p = t)];
  }

  return gzip.encode(utf8.encode(jsonEncode({
    'v': 1,
    'rhr': rhr,
    'hr_max': hrMax,
    'step_factor': 1.0,
    'saved': [],
    't0': t0,
    'hr_dt': dt(hrTs),
    'hr': hr,
    'm_dt': dt(mTs),
    'mx': [for (final v in mx) (v * 1000).round()],
    'my': [for (final v in my) (v * 1000).round()],
    'mz': [for (final v in mz) (v * 1000).round()],
    's_dt': dt(sTs),
    's': s,
    if (extra is Map) ...extra,
  })));
}

/// 30 min rest, 30 min run (150 bpm, swinging wrist, ~165 spm), 30 min rest.
List<int> runDay({int t0 = 1700000000}) {
  final ts = <int>[], hr = <int>[], m = <double>[], s = <int>[];
  for (var i = 0; i < 5400; i++) {
    final run = i >= 1800 && i < 3600;
    ts.add(t0 + i);
    hr.add(run ? 150 : 65);
    // Alternate the gravity vector so the 1 Hz delta reads ~0.4 g/s.
    m.add(run ? (i.isEven ? 0.2 : -0.2) : 0.0);
    s.add(run ? (i % 4 == 0 ? 2 : 3) : 0);
  }
  return encode(
    hrTs: ts, hr: hr,
    mTs: ts, mx: m, my: [for (final _ in m) 0.0], mz: [for (final _ in m) 1.0],
    sTs: ts, s: s,
  );
}

void main() {
  group('wire + compute', () {
    test('a run day yields one running bout', () {
      final out = computeWorkouts(decodeWorkoutInput(runDay()));
      final bouts = out['bouts'] as List;
      expect(bouts, hasLength(1));
      expect((bouts.single as Map)['sport'], 'running');
      expect((out['funnel'] as Map)['kept'], 1);
    });

    test('malformed bodies are refused with a code', () {
      expect(() => decodeWorkoutInput([1, 2, 3]),
          throwsA(isA<WireError>().having((e) => e.code, 'code', 'bad_body')));
      expect(() => decodeWorkoutInput(encode(hrTs: [1, 2], hr: [60])),
          throwsA(isA<WireError>().having((e) => e.code, 'code', 'length_mismatch')));
      expect(() => decodeWorkoutInput(encode(hrTs: [1], hr: [60], rhr: 200)),
          throwsA(isA<WireError>().having((e) => e.code, 'code', 'bad_range')));
      expect(() => decodeWorkoutInput(encode(hrTs: [5, 3], hr: [60, 60])),
          throwsA(isA<WireError>()));
    });
  });

  group('http', () {
    late HttpServer server;
    late Directory tmp;
    late Uri base;
    const token = 'synthetic-test-token';

    setUp(() async {
      tmp = Directory.systemTemp.createTempSync('pfc_test');
      final app = ComputeApp(
        dataDir: tmp,
        tokenHashes: {sha256.convert(utf8.encode(token)).toString()},
      );
      server = await HttpServer.bind('127.0.0.1', 0);
      server.listen(app.handle);
      base = Uri.parse('http://127.0.0.1:${server.port}');
    });

    tearDown(() async {
      await server.close(force: true);
      tmp.deleteSync(recursive: true);
    });

    Future<(int, Object?)> call(String method, String path,
        {List<int>? body, String? auth = token}) async {
      final c = HttpClient();
      try {
        final rq = await c.openUrl(method, base.resolve(path));
        if (auth != null) rq.headers.set('Authorization', 'Bearer $auth');
        if (body != null) rq.add(body);
        final rs = await rq.close();
        final text = await utf8.decodeStream(rs);
        return (rs.statusCode, text.isEmpty ? null : jsonDecode(text));
      } finally {
        c.close();
      }
    }

    test('health needs no token', () async {
      final (st, j) = await call('GET', '/health', auth: null);
      expect(st, 200);
      expect((j as Map)['ok'], true);
    });

    test('POST computes and stores; GET returns the stored result', () async {
      final (st, j) = await call('POST', '/workouts/d_abc/2026-12-10', body: runDay());
      expect(st, 200);
      expect(((j as Map)['bouts'] as List), hasLength(1));
      final (st2, j2) = await call('GET', '/workouts/d_abc/2026-12-10');
      expect(st2, 200);
      expect(j2, j);
      expect(File('${tmp.path}/workouts/d_abc/2026-12-10.in.json.gz').existsSync(), isTrue);
    });

    test('wrong token → 401, bad path → 400, unknown day → 404', () async {
      expect((await call('GET', '/workouts/d_abc/2026-12-10', auth: 'nope')).$1, 401);
      expect((await call('GET', '/workouts/x/2026-12-10')).$1, 400);
      expect((await call('GET', '/workouts/d_abc/2026-1-1')).$1, 400);
      expect((await call('GET', '/workouts/d_abc/2026-12-09')).$1, 404);
      expect((await call('POST', '/workouts/d_abc/2026-12-10', body: [0])).$1, 400);
    });
  });
}
