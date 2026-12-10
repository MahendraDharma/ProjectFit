// Personal Server Mode (lib/sync/personal_server.dart) over the REAL LocalDb
// (sqflite_common_ffi) and a FAKE HTTP server (package:http/testing.dart):
// no real network, and only synthetic rows — never real health data.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit/data/archive_upload_store.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/raw_archive_bucket.dart';
import 'package:projectfit/data/substrate_archive.dart';
import 'package:projectfit/sync/personal_server.dart';
import 'package:projectfit/sync/sync_policy.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const String _dbName = 'projectfit_personal_server_test.db';

// "Today" for every pass: day _today, UTC-midnight aligned.
const int _today = 1900000000 ~/ 86400; // a day number in 2030
const int _oldDay = _today - 60; // past every local window
const int _recentDay = _today - 10; // inside the 30-day window
const String _ring = 'ring-T';

String _sha(List<int> b) => sha256.convert(b).toString();

class _FakeServer {
  final Map<String, Uint8List> store = {};
  final List<String> calls = [];

  /// What each PUT carried as `X-Meta`, decoded (server v2 sidecar).
  final Map<String, Map<String, Object?>> metas = {};

  /// A v1 server: no listing endpoints.
  bool v1 = false;

  /// Overrides that make the server misbehave on purpose.
  String? ackSha;
  int? ackBytes;
  String? headSha;
  bool corruptGet = false;

  int get networkCalls => calls.length;

  http.Client client() => MockClient((req) async {
    calls.add('${req.method} ${req.url.path}');
    expect(req.url.host, 'box.tail0000.ts.net');
    if (req.url.path == '/v1/health') {
      return http.Response('{"ok": true, "version": 1}', 200);
    }
    expect(req.headers['Authorization'], 'Bearer synthetic-test-token');
    final key = req.url.path;
    switch (req.method) {
      case 'PUT':
        final body = req.bodyBytes;
        expect(req.headers['X-Content-SHA256'], _sha(body));
        store[key] = Uint8List.fromList(body);
        final m = req.headers['X-Meta'];
        if (m == null) {
          metas.remove(key);
        } else {
          metas[key] = Map<String, Object?>.from(
            jsonDecode(utf8.decode(base64Decode(m))) as Map,
          );
        }
        return http.Response(
          jsonEncode({
            'sha256': ackSha ?? _sha(body),
            'bytes': ackBytes ?? body.length,
          }),
          200,
        );
      case 'HEAD':
        final b = store[key];
        if (b == null) return http.Response('', 404);
        return http.Response(
          '',
          200,
          headers: {'x-content-sha256': headSha ?? _sha(b)},
        );
      case 'GET' when key.endsWith('/'):
        if (v1) return http.Response('{"error":"not_found"}', 404);
        final parts = key.split('/'); // ['', v1, archive, kind, (device,) '']
        if (parts.length == 5) {
          final devs = {
            for (final k in store.keys)
              if (k.split('/')[3] == parts[3])
                Uri.decodeComponent(k.split('/')[4]),
          }.toList()..sort();
          return http.Response(jsonEncode({'devices': devs}), 200);
        }
        final prefix = key;
        return http.Response(
          jsonEncode({
            'items': [
              for (final e in store.entries)
                if (e.key.startsWith(prefix))
                  {
                    'key': e.key.substring(prefix.length),
                    'sha256': _sha(e.value),
                    'bytes': e.value.length,
                    'stored_at': 1700000000000,
                    if (metas[e.key] != null) 'meta': metas[e.key],
                  },
            ],
          }),
          200,
        );
      case 'GET':
        final b = store[key];
        if (b == null) return http.Response('{"error":"not_found"}', 404);
        final out = Uint8List.fromList(b);
        if (corruptGet) out[out.length ~/ 2] ^= 0xff;
        return http.Response.bytes(
          out,
          200,
          headers: {'x-content-sha256': _sha(b)},
        );
      case 'DELETE':
        final had = store.remove(key) != null;
        return http.Response(jsonEncode({'deleted': had}), 200);
    }
    return http.Response('', 405);
  });
}

class _FakeSettings implements PersonalServerSettings {
  _FakeSettings(this.cfg);
  PersonalServerConfig cfg;
  PersonalServerRunInfo info = const PersonalServerRunInfo();

  @override
  Future<PersonalServerConfig> load() async => cfg;

  @override
  Future<void> save({bool? enabled, String? baseUrl, String? token}) async {
    cfg = PersonalServerConfig(
      enabled: enabled ?? cfg.enabled,
      baseUrl: baseUrl ?? cfg.baseUrl,
      token: token == null ? cfg.token : (token.isEmpty ? null : token),
    );
  }

  @override
  Future<PersonalServerRunInfo> lastRun() async => info;

  @override
  Future<void> recordRun({required int atMs, required String? error}) async {
    info = PersonalServerRunInfo(lastRunMs: atMs, lastError: error);
  }
}

const _on = PersonalServerConfig(
  enabled: true,
  baseUrl: 'https://box.tail0000.ts.net:8771',
  token: 'synthetic-test-token',
);

PersonalServerSync _sync(_FakeServer s, {PersonalServerConfig cfg = _on}) =>
    PersonalServerSync(
      settings: _FakeSettings(cfg),
      httpClient: s.client,
      now: () =>
          DateTime.fromMillisecondsSinceEpoch(_today * 86400000 + 3600000),
    );

Future<Database> _db() => LocalDb.instance;

/// Synthetic 1 Hz rows (one every 10 min) for one UTC day, then archived
/// through the real prune so `substrate_archive` holds a real bucket.
Future<void> _seedSubstrateDay(int day) async {
  final db = await _db();
  final batch = db.batch();
  for (var ts = day * 86400; ts < (day + 1) * 86400; ts += 600) {
    batch.insert('decoded_onehz', {
      'device_id': '',
      'ts_ms': ts * 1000,
      'rec_ts': ts,
      'counter': ts % 100000,
      'hr': 60 + ts % 7,
      'ax': 0.0,
      'ay': -0.5,
      'az': 0.98,
      'device_family': 'gen4',
    });
  }
  await batch.commit(noResult: true);
  await LocalDb.pruneDecodedBeforeRecTs(
    (day + 1) * 86400,
    archive: const SubstrateArchivePolicy(-1),
  );
}

/// Rows at the other 5-minute marks of [day]: a late arrival for a bucket.
Future<void> _seedLateRows(int day) async {
  final db = await _db();
  for (var ts = day * 86400 + 300; ts < (day + 1) * 86400; ts += 600) {
    await db.insert('decoded_onehz', {
      'device_id': '',
      'ts_ms': ts * 1000,
      'rec_ts': ts,
      'counter': ts % 100000,
      'hr': 70,
      'ax': 0.0,
      'ay': -0.5,
      'az': 0.98,
      'device_family': 'gen4',
    });
  }
  await LocalDb.pruneDecodedBeforeRecTs(
    (day + 1) * 86400,
    archive: const SubstrateArchivePolicy(-1),
  );
}

Future<Uint8List?> _localBlob(int day) async =>
    SubstrateArchive.readBlob(await _db(), '', day);

Future<Map<String, Object?>?> _state(String kind, String dev, int key) async {
  final rows = await (await _db()).query(
    ArchiveUploadStore.table,
    where: 'kind = ? AND device_id = ? AND bucket_key = ?',
    whereArgs: [kind, dev, key],
  );
  return rows.isEmpty ? null : rows.first;
}

Future<void> _seedRawDay(int day, {int n = 5}) async {
  final db = await _db();
  for (var i = 0; i < n; i++) {
    await db.insert('raw_archive', {
      'device_id': _ring,
      'hex': 'a1b2c3${i.toRadixString(16).padLeft(4, '0')}',
      'counter': i,
      'packet_type': 47,
      'rec_ts': null,
      'captured_at': day * 86400000 + i * 1000,
      'reason': 'synthetic_test',
    });
  }
}

Future<int> _rawCount(int day) async {
  final (lo, hi) = RawArchiveBucket.dayRangeMs(day);
  final r = await (await _db()).rawQuery(
    'SELECT COUNT(*) AS n FROM raw_archive WHERE device_id = ? '
    'AND captured_at >= ? AND captured_at < ?',
    [_ring, lo, hi],
  );
  return (r.first['n'] as num).toInt();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    await LocalDb.close();
    LocalDb.dbName = _dbName;
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), _dbName),
    );
  });

  tearDownAll(() async {
    await LocalDb.close();
    await databaseFactory.deleteDatabase(
      p.join(await databaseFactory.getDatabasesPath(), _dbName),
    );
  });

  group('mode off', () {
    test('runPass and fetch-back make no network call at all', () async {
      await _seedSubstrateDay(_oldDay);
      await _seedRawDay(_oldDay);
      final server = _FakeServer();
      for (final cfg in [
        PersonalServerConfig.off,
        const PersonalServerConfig(
          enabled: false,
          baseUrl: 'https://box.tail0000.ts.net:8771',
          token: 'synthetic-test-token',
        ),
        // On, but no token / a refused URL: still nothing is sent.
        const PersonalServerConfig(
          enabled: true,
          baseUrl: 'https://box.tail0000.ts.net:8771',
          token: null,
        ),
        const PersonalServerConfig(
          enabled: true,
          baseUrl: 'https://example.com/pfs', // not the owner's .ts.net name
          token: 'synthetic-test-token',
        ),
      ]) {
        final s = _sync(server, cfg: cfg);
        final r = await s.runPass();
        expect(r.ran, isFalse);
        // Pretend a bucket was pruned: fetch-back still must not call out.
        await (await _db()).insert(ArchiveUploadStore.table, {
          'kind': 'substrate',
          'device_id': '',
          'bucket_key': _oldDay - 1,
          'sha256': 'x' * 64,
          'bytes': 1,
          'acked_at': 1,
          'pruned_at': 1,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        expect(
          await s.ensureLocal(
            kind: 'substrate',
            fromKey: _oldDay - 5,
            toKey: _oldDay + 5,
          ),
          0,
        );
      }
      expect(server.networkCalls, 0);
      expect(await _localBlob(_oldDay), isNotNull);
      expect(await _rawCount(_oldDay), 5);
    });
  });

  group('upload', () {
    test('an ACK whose sha256 or bytes do not match is not recorded', () async {
      await _seedSubstrateDay(_oldDay);
      final server = _FakeServer()..ackSha = 'f' * 64;
      final r = await _sync(server).runPass();
      expect(r.ran, isTrue);
      expect(r.uploaded, 0);
      expect(r.error, 'ack_mismatch');
      expect(await _state('substrate', '', _oldDay), isNull);
      expect(await _localBlob(_oldDay), isNotNull, reason: 'never pruned');

      server
        ..ackSha = null
        ..ackBytes = 1;
      final r2 = await _sync(server).runPass();
      expect(r2.uploaded, 0);
      expect(await _state('substrate', '', _oldDay), isNull);

      // A correct ACK is recorded, with the exact stored blob's hash.
      server.ackBytes = null;
      final r3 = await _sync(server).runPass();
      expect(r3.uploaded, 1);
      final st = await _state('substrate', '', _oldDay);
      expect(st, isNotNull);
      final blob = await _localBlob(_oldDay);
      // Uploaded and verified, but the HEAD below pruned it: compare against
      // what the server stored.
      final stored = server.store.values.single;
      expect(st!['sha256'], _sha(stored));
      expect(st['bytes'], stored.length);
      expect(blob, isNull, reason: 'old day: pruned after HEAD verify');
    });
  });

  group('prune', () {
    test('only after the server copy re-verifies by HEAD', () async {
      await _seedSubstrateDay(_oldDay);
      final before = await _localBlob(_oldDay);
      final server = _FakeServer()..headSha = '0' * 64;
      final r = await _sync(server).runPass();
      expect(r.uploaded, 1);
      expect(r.pruned, 0);
      expect(r.error, 'head_mismatch');
      expect(await _localBlob(_oldDay), before, reason: 'kept: HEAD disagreed');
      expect((await _state('substrate', '', _oldDay))!['pruned_at'], isNull);

      server.headSha = null;
      final r2 = await _sync(server).runPass();
      expect(r2.uploaded, 0, reason: 'already acknowledged');
      expect(r2.pruned, 1);
      expect(await _localBlob(_oldDay), isNull);
      expect(
        (await _state('substrate', '', _oldDay))!['pruned_at'],
        isNotNull,
      );
      expect(
        server.calls.where((c) => c.startsWith('HEAD')).length,
        2,
        reason: 'every prune is preceded by a HEAD',
      );
    });

    test('the recent window stays on the phone', () async {
      await _seedSubstrateDay(_recentDay);
      await _seedRawDay(_recentDay);
      final server = _FakeServer();
      final r = await _sync(server).runPass();
      // Substrate: uploaded (a backup) but kept; raw: uploaded once settled.
      expect(r.uploaded, 2);
      expect(r.pruned, 0);
      expect(await _localBlob(_recentDay), isNotNull);
      expect(await _rawCount(_recentDay), 5);
      expect(kPersonalServerLocalSubstrateDays, greaterThan(_today - _recentDay));
    });

    test('a raw day younger than the settle time is not uploaded', () async {
      await _seedRawDay(_today - 2);
      final server = _FakeServer();
      final r = await _sync(server).runPass();
      expect(r.uploaded, 0);
      expect(server.calls.where((c) => c.startsWith('PUT')), isEmpty);
    });
  });

  group('fetch-back', () {
    test('verifies sha256, rejects a mismatch, restores a match', () async {
      await _seedSubstrateDay(_oldDay);
      final original = await _localBlob(_oldDay);
      final meta = (await (await _db()).query(
        SubstrateArchive.table,
        columns: SubstrateArchive.metaColumns,
      )).single;
      final server = _FakeServer();
      await _sync(server).runPass();
      expect(await _localBlob(_oldDay), isNull);

      server.corruptGet = true;
      final s = _sync(server);
      expect(
        await s.ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        0,
      );
      expect(await _localBlob(_oldDay), isNull, reason: 'corrupt: rejected');
      expect(
        (await _state('substrate', '', _oldDay))!['pruned_at'],
        isNotNull,
      );

      server.corruptGet = false;
      expect(
        await s.ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        1,
      );
      expect(await _localBlob(_oldDay), original);
      final back = (await (await _db()).query(
        SubstrateArchive.table,
        columns: SubstrateArchive.metaColumns,
      )).single;
      expect(back, meta, reason: 'lossless, metadata included');
      final st = (await _state('substrate', '', _oldDay))!;
      expect(st['pruned_at'], isNull);
      expect(st['fetched_at'], isNotNull);

      // Held locally for a while: the next pass neither re-uploads nor
      // prunes it again straight away.
      final r = await _sync(server).runPass();
      expect(r.uploaded, 0);
      expect(r.pruned, 0);
    });

    test('server unreachable: behaves as missing, no throw', () async {
      await _seedSubstrateDay(_oldDay);
      final server = _FakeServer();
      await _sync(server).runPass();
      final dead = PersonalServerSync(
        settings: _FakeSettings(_on),
        httpClient: () => MockClient((_) async {
          throw http.ClientException('connection refused');
        }),
      );
      expect(
        await dead.ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        0,
      );
      expect(await _localBlob(_oldDay), isNull);
    });

    test('raw days round-trip: upload, prune, fetch back the same rows',
        () async {
      await _seedRawDay(_oldDay, n: 7);
      final db = await _db();
      final before = await RawArchiveBucket.readRows(db, _ring, _oldDay);
      final server = _FakeServer();
      final r = await _sync(server).runPass();
      expect(r.uploaded, 1);
      expect(r.pruned, 1);
      expect(await _rawCount(_oldDay), 0);

      server.corruptGet = true;
      expect(
        await _sync(server).ensureRawLocalForCaptured(
          _ring,
          _oldDay * 86400000,
          _oldDay * 86400000 + 1,
        ),
        0,
      );
      expect(await _rawCount(_oldDay), 0);

      server.corruptGet = false;
      expect(
        await _sync(server).ensureRawLocalForCaptured(
          _ring,
          _oldDay * 86400000,
          _oldDay * 86400000 + 1,
        ),
        1,
      );
      expect(await RawArchiveBucket.readRows(db, _ring, _oldDay), before);
    });
  });

  group('late rows', () {
    test('a pruned bucket that gets local rows again is merged with the '
        'server copy before it is re-uploaded', () async {
      await _seedSubstrateDay(_oldDay);
      final server = _FakeServer();
      await _sync(server).runPass();
      expect(await _localBlob(_oldDay), isNull);
      await _seedLateRows(_oldDay);
      final partial = (await (await _db()).query(
        SubstrateArchive.table,
        columns: ['onehz_rows'],
      )).single['onehz_rows'];
      expect(partial, 144, reason: 'only the late half is local');
      final r = await _sync(server).runPass();
      expect(r.fetched, 1);
      expect(r.uploaded, 1);
      final st = (await _state('substrate', '', _oldDay))!;
      expect(st['pruned_at'], isNotNull, reason: 'merged, re-sent, re-pruned');
      // The server now holds the UNION, not the late half alone.
      final sync = _sync(server);
      expect(
        await sync.ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        1,
      );
      final merged = (await (await _db()).query(
        SubstrateArchive.table,
        columns: ['onehz_rows'],
      )).single['onehz_rows'];
      expect(merged, 288);
    });
  });

  group('user delete', () {
    test('deleting a pruned day removes it from the server too', () async {
      await _seedSubstrateDay(_oldDay);
      final server = _FakeServer();
      await _sync(server).runPass();
      expect(server.store, hasLength(1));
      // Local days around the UTC bucket, so it lies wholly inside them in
      // any test timezone.
      String label(int d) {
        final t = DateTime.fromMillisecondsSinceEpoch(d * 86400000);
        return '${t.year}-${t.month.toString().padLeft(2, '0')}-'
            '${t.day.toString().padLeft(2, '0')}';
      }

      await LocalDb.deleteDays({
        for (var d = _oldDay - 1; d <= _oldDay + 1; d++) label(d),
      });
      final st = await _state('substrate', '', _oldDay);
      expect(st!['pending_delete'], isNotNull);
      // Never fetched back for reading while the delete is pending.
      expect(
        await _sync(server).ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        0,
      );
      final r = await _sync(server).runPass();
      expect(r.deletedOnServer, 1);
      expect(server.store, isEmpty);
      expect(await _state('substrate', '', _oldDay), isNull);
      expect(await _localBlob(_oldDay), isNull);
    });
  });

  group('config', () {
    test('a tailnet port or a Funnel path on the owner\'s .ts.net name is accepted', () {
      for (final u in [
        'https://box.tail0000.ts.net:8771',
        'https://box.tail0000.ts.net:8771/',
        'https://box.tail0000.ts.net/pfs',
        'https://box.tail0000.ts.net/pfs/',
        'https://box.tail0000.ts.net:10000/pfs',
      ]) {
        expect(validatePersonalServerUrl(u), isNull, reason: u);
      }
      expect(validatePersonalServerUrl(''), PersonalServerUrlProblem.empty);
      expect(validatePersonalServerUrl('http://box.tail0000.ts.net/pfs'),
          PersonalServerUrlProblem.notHttps);
      expect(validatePersonalServerUrl('https://example.com/pfs'),
          PersonalServerUrlProblem.notTailnet);
      for (final u in [
        'https://box.tail0000.ts.net/pfs?x=1',
        'https://box.tail0000.ts.net/pfs#x',
        'https://me@box.tail0000.ts.net/pfs',
      ]) {
        expect(validatePersonalServerUrl(u), PersonalServerUrlProblem.extraParts,
            reason: u);
      }
    });

    test('API paths go under the Funnel mount, without a double slash', () {
      expect(personalServerBase('https://box.tail0000.ts.net/pfs/'),
          'https://box.tail0000.ts.net/pfs');
      expect(personalServerBase(' https://box.tail0000.ts.net:8771/ '),
          'https://box.tail0000.ts.net:8771');
    });

    test('the pass interval gate', () {
      expect(personalServerPassDue(lastRunMs: null, nowMs: 5), isTrue);
      expect(personalServerPassDue(lastRunMs: 0, nowMs: 1000), isFalse);
      expect(
        personalServerPassDue(
          lastRunMs: 0,
          nowMs: kPersonalServerPassIntervalSeconds * 1000,
        ),
        isTrue,
      );
      expect(personalServerPassDue(lastRunMs: 10, nowMs: 5), isTrue);
    });

    test('the primary device id (empty) goes on the wire prefixed', () {
      final c = PersonalServerClient(_on, http.Client());
      expect(c.archiveUri('raw', '', 5).path, '/v1/archive/raw/d_/5');
      expect(
        c.archiveUri('raw', 'a/b c', 5).toString(),
        'https://box.tail0000.ts.net:8771/v1/archive/raw/d_a%2Fb%20c/5',
      );
    });
  });


  // A phone that lost its database: the server's listing and the metadata
  // stored with each PUT rebuild `archive_upload`, so fetch-back works again.
  group('restore from server', () {
    test('every upload carries its metadata', () async {
      await _seedSubstrateDay(_oldDay);
      await _seedRawDay(_oldDay);
      final cols = (await (await _db()).query(
        SubstrateArchive.table,
        columns: SubstrateArchive.metaColumns,
      )).single;
      final server = _FakeServer();
      await _sync(server).runPass();
      final sub = server.metas['/v1/archive/substrate/d_/$_oldDay']!;
      expect(sub['v'], 1);
      expect(sub['substrate'], cols,
          reason: 'every column but the blob: tz offset, created_at, ...');
      expect((sub['substrate'] as Map)['tz_offset_min'], isNotNull);
      final raw = server.metas['/v1/archive/raw/d_$_ring/$_oldDay']!;
      expect(raw['kind'], 'raw');
      expect(raw['src_version'], isA<String>());
      expect(raw['day_sig'], isA<String>());
      expect(raw['tz_offset_min'], isA<int>());
    });

    test('a lost database gets its pruned buckets back, losslessly',
        () async {
      await _seedSubstrateDay(_oldDay);
      await _seedRawDay(_oldDay, n: 6);
      final db0 = await _db();
      final blob = await _localBlob(_oldDay);
      final cols = (await db0.query(
        SubstrateArchive.table,
        columns: SubstrateArchive.metaColumns,
      )).single;
      final rawRows = await RawArchiveBucket.readRows(db0, _ring, _oldDay);
      final server = _FakeServer();
      final pass = await _sync(server).runPass();
      expect(pass.pruned, 2);
      // Not the app's: no `d_` prefix (a smoke test). And a substrate bucket
      // an older app uploaded with no metadata.
      server.store['/v1/archive/raw/smoke-test/1'] = Uint8List.fromList([1]);
      server.store['/v1/archive/substrate/d_/${_oldDay - 1}'] =
          Uint8List.fromList([1, 2, 3]);

      // The phone loses its database.
      await LocalDb.close();
      await databaseFactory.deleteDatabase(
        p.join(await databaseFactory.getDatabasesPath(), _dbName),
      );
      expect(await _localBlob(_oldDay), isNull);
      expect(
        await _sync(server).ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        0,
        reason: 'nothing known: nothing to fetch',
      );

      final r = await _sync(server).restoreFromServer();
      expect(r.error, isNull);
      expect(r.listed, 3);
      expect(r.restored, 2);
      expect(r.skipped, 1, reason: 'substrate with no metadata');
      for (final (kind, dev) in [('substrate', ''), ('raw', _ring)]) {
        final st = (await _state(kind, dev, _oldDay))!;
        expect(st['pruned_at'], isNotNull, reason: kind);
        expect(st['acked_at'], 1700000000000);
      }
      expect(await _state('raw', 'smoke-test', 1), isNull);

      expect(
        await _sync(server).ensureLocal(
          kind: 'substrate',
          fromKey: _oldDay,
          toKey: _oldDay,
        ),
        1,
      );
      expect(await _localBlob(_oldDay), blob);
      expect(
        (await (await _db()).query(
          SubstrateArchive.table,
          columns: SubstrateArchive.metaColumns,
        )).single,
        cols,
      );
      expect(
        await _sync(server).ensureRawLocalForCaptured(
          _ring,
          _oldDay * 86400000,
          _oldDay * 86400000 + 1,
        ),
        1,
      );
      expect(await RawArchiveBucket.readRows(await _db(), _ring, _oldDay),
          rawRows);

      // Again: everything is known now, nothing is duplicated.
      final again = await _sync(server).restoreFromServer();
      expect(again.restored, 0);
      expect(again.known, 2);
    });

    test('a v1 server without listings says so; off makes no call', () async {
      final server = _FakeServer()..v1 = true;
      expect((await _sync(server).restoreFromServer()).error, 'no_listing');
      final quiet = _FakeServer();
      final off = _sync(
        quiet,
        cfg: const PersonalServerConfig(
          enabled: false,
          baseUrl: 'https://box.tail0000.ts.net:8771',
          token: 'synthetic-test-token',
        ),
      );
      expect((await off.restoreFromServer()).error, 'not_configured');
      expect(quiet.networkCalls, 0);
    });

    test('a listed substrate bucket must describe itself to come back', () {
      const sha =
          '0000000000000000000000000000000000000000000000000000000000000000';
      PersonalServerBucket b(Map<String, Object?>? meta) =>
          PersonalServerBucket(key: 20000, sha256: sha, bytes: 9, meta: meta);
      Map<String, Object?> cols(Object? dev, Object? day) => {
            'substrate': {
              'device_id': dev,
              'utc_day': day,
              'codec': 1,
              'fingerprint': 7,
              'updated_at': 5,
            },
          };
      Map<String, Object?>? row(String kind, Map<String, Object?>? m) =>
          PersonalServerSync.restoredRow(kind, '', b(m), nowMs: 42);
      expect(row('substrate', null), isNull);
      expect(row('substrate', cols('other', 20000)), isNull);
      expect(row('substrate', cols('', 19999)), isNull);
      final ok = row('substrate', cols('', 20000))!;
      expect(ok['pruned_at'], 42);
      expect(ok['src_version'], '5|7');
      expect(jsonDecode(ok['meta_json'] as String)['fingerprint'], 7);
      // Raw needs no metadata: the blob rebuilds its rows.
      expect(row('raw', null)!['src_version'], isNull);
      expect(PersonalServerBucket.tryParse({'key': 'x', 'sha256': sha}),
          isNull);
      expect(
          PersonalServerBucket.tryParse(
              {'key': '12', 'sha256': sha, 'bytes': 3})!.key,
          12);
    });
  });

  group('migration', () {
    test('v60 → v61 adds archive_upload through the real ladder', () async {
      const name = 'projectfit_personal_server_migration_test.db';
      final path = p.join(await databaseFactory.getDatabasesPath(), name);
      await LocalDb.close();
      await databaseFactory.deleteDatabase(path);
      final seed = await databaseFactory.openDatabase(
        path,
        options: OpenDatabaseOptions(
          version: 60,
          onCreate: (db, _) async {
            await db.execute(
              'CREATE TABLE compute_freshness (key TEXT PRIMARY KEY, '
              'payload_json TEXT, updated_at INTEGER)',
            );
            await db.insert('compute_freshness', {
              'key': 'keep-me',
              'payload_json': '{}',
              'updated_at': 1,
            });
          },
        ),
      );
      await seed.close();
      LocalDb.lastRebuild = null;
      LocalDb.dbName = name;
      try {
        final db = await LocalDb.instance;
        expect(LocalDb.lastRebuild, isNull,
            reason: 'the ladder ran; no quarantine-and-rebuild');
        // The ladder runs on past v61 to the current version.
        expect(LocalDb.schemaVersion, greaterThanOrEqualTo(61));
        expect(
          (await db.rawQuery('PRAGMA user_version')).first.values.first,
          LocalDb.schemaVersion,
        );
        final cols = {
          for (final c in await db.rawQuery(
            'PRAGMA table_info(${ArchiveUploadStore.table})',
          ))
            c['name'] as String,
        };
        expect(cols, {
          'kind', 'device_id', 'bucket_key', 'sha256', 'bytes', 'acked_at',
          'pruned_at', 'fetched_at', 'src_version', 'day_sig', 'meta_json',
          'pending_delete',
        });
        expect(
          await db.query('compute_freshness', where: "key = 'keep-me'"),
          hasLength(1),
          reason: 'nothing existing is touched',
        );
      } finally {
        await LocalDb.close();
        await databaseFactory.deleteDatabase(path);
        LocalDb.dbName = _dbName;
      }
    });
  });
}
