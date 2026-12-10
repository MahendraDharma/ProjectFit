// Personal Server Mode (F0) — OWNER-ONLY, OPT-IN, OFF BY DEFAULT.
//
// The phone uploads its archive buckets (`substrate_archive` day blobs and
// `raw_archive` days, see archive_upload_store.dart) to a server the owner
// runs on their own tailnet, keeps the server's acknowledgement, and — only
// after re-verifying the server's copy with a HEAD — deletes the local copy of
// buckets older than a recent window. A pruned bucket is fetched back on
// demand, its SHA-256 checked against the one recorded at upload.
//
// THE RULES THIS FILE ENFORCES (CLAUDE.md "Health data"):
//  * Nothing leaves the phone unless the owner switched the mode on AND saved
//    a server URL AND a token. Off = no network call of any kind.
//  * The URL must be the owner's own Tailscale name: https and a MagicDNS
//    `*.ts.net` host. Either the tailnet-only port (the phone on the tailnet)
//    or, since 2026-12-10 at the owner's choice, a Tailscale Funnel path
//    (`https://<machine>.<tailnet>.ts.net/pfs`), so a phone without Tailscale
//    reaches it over the internet. Every request but /v1/health carries the
//    bearer token either way; no other host can be configured.
//  * Bearer token in the platform keychain/keystore (flutter_secure_storage,
//    first-unlock like CoachConfig), never in SharedPreferences, never logged.
//  * Logs and the stored "last error" carry counts and error CODES only —
//    never a device id, a day, a URL, a token or any byte of a bucket.
//  * Off or unreachable behaves exactly like today's "bucket missing": every
//    reader already copes with that.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HandshakeException, SocketException;
import 'dart:isolate';

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../data/archive_upload_store.dart';
import '../data/db.dart';
import '../data/raw_archive_bucket.dart';
import '../data/substrate_archive.dart';
import 'reset_gate.dart';
import 'sync_policy.dart';

// ── policy constants ─────────────────────────────────────────────────────────

/// Substrate days (UTC buckets behind today) always kept ON THE PHONE even
/// once the server holds them: a recent re-derive, export or "delete this day"
/// should never need the network. 30 days ≈ 30 MB at the measured ~1 MB/day.
const int kPersonalServerLocalSubstrateDays = 30;

/// Same window for `raw_archive` days. Ultrahuman and Colmi metrics read their
/// recent frames from `raw_archive`, so their usual re-derive span stays local.
const int kPersonalServerLocalRawDays = 30;

/// A raw day is uploaded only once it is this many days old. The decoded-store
/// prune thins `undecodable_rec_v20` frames older than its retention
/// (`rawRetentionDays`, 5) — uploading before that would upload the unthinned
/// day (~45 MB measured) and then again the thinned one.
const int kPersonalServerRawSettleDays = 7;

/// A bucket fetched back for reading is not pruned again for this long, so a
/// re-derive that walks old days does not fetch the same bucket every pass.
const int kPersonalServerRefetchHoldDays = 7;

/// Per-pass budgets: one pass must fit a short background window.
const int kPersonalServerMaxUploadsPerPass = 24;
const int kPersonalServerMaxUploadBytesPerPass = 48 * 1024 * 1024;
const int kPersonalServerMaxPrunesPerPass = 60;
const int kPersonalServerMaxFetchesPerCall = 31;

/// After a network-level failure, readers stop trying for this long, so a
/// derive over old days does not wait on a dead server once per bucket.
const Duration kPersonalServerUnreachableBackoff = Duration(minutes: 10);

const Duration _kSmallTimeout = Duration(seconds: 20);
const Duration _kBlobTimeout = Duration(seconds: 90);

// ── configuration ────────────────────────────────────────────────────────────

/// Why a server URL is refused, or null when it is acceptable.
enum PersonalServerUrlProblem { empty, notHttps, notTailnet, extraParts }

PersonalServerUrlProblem? validatePersonalServerUrl(String url) {
  final t = url.trim();
  if (t.isEmpty) return PersonalServerUrlProblem.empty;
  final u = Uri.tryParse(t);
  if (u == null || u.scheme != 'https') return PersonalServerUrlProblem.notHttps;
  final host = u.host.toLowerCase();
  if (!host.endsWith('.ts.net') || host == '.ts.net') {
    return PersonalServerUrlProblem.notTailnet;
  }
  // A path is allowed: a Funnel mount such as `/pfs` is how the server is
  // reached without Tailscale on the phone.
  if (u.hasQuery || u.hasFragment || u.userInfo.isNotEmpty) {
    return PersonalServerUrlProblem.extraParts;
  }
  return null;
}

/// The address every API path is appended to: scheme, host, port and any
/// mount path, without a trailing slash.
String personalServerBase(String url) {
  final u = Uri.parse(url.trim());
  var path = u.path;
  while (path.endsWith('/')) {
    path = path.substring(0, path.length - 1);
  }
  return '${u.origin}$path';
}

@immutable
class PersonalServerConfig {
  const PersonalServerConfig({
    required this.enabled,
    required this.baseUrl,
    required this.token,
  });

  static const PersonalServerConfig off =
      PersonalServerConfig(enabled: false, baseUrl: '', token: null);

  final bool enabled;
  final String baseUrl;
  final String? token;

  bool get hasToken => token != null && token!.isNotEmpty;

  /// Everything needed to talk to the server is present and acceptable.
  bool get usable =>
      enabled && hasToken && validatePersonalServerUrl(baseUrl) == null;

  String get base => personalServerBase(baseUrl);
}

/// When the last pass ran and how it ended (`error` is a CODE, see
/// [PersonalServerSync]).
@immutable
class PersonalServerRunInfo {
  const PersonalServerRunInfo({this.lastRunMs, this.lastOkMs, this.lastError});
  final int? lastRunMs;
  final int? lastOkMs;
  final String? lastError;
}

abstract class PersonalServerSettings {
  Future<PersonalServerConfig> load();

  /// [token]: null = leave as is, '' = delete. Changing the URL's origin
  /// without a new token deletes the stored one: a token typed for one server
  /// is never sent to another.
  Future<void> save({bool? enabled, String? baseUrl, String? token});

  Future<PersonalServerRunInfo> lastRun();
  Future<void> recordRun({required int atMs, required String? error});
}

/// The real store: flags in SharedPreferences, the token in the keychain /
/// keystore. Anything unreadable reads as OFF — a consent must never default
/// to on because storage was unavailable.
class DevicePersonalServerSettings implements PersonalServerSettings {
  const DevicePersonalServerSettings();

  static const String kEnabled = 'personal_server_enabled';
  static const String kUrl = 'personal_server_url';
  static const String kToken = 'personal_server_token'; // secure storage
  static const String kLastRun = 'personal_server_last_run_ms';
  static const String kLastOk = 'personal_server_last_ok_ms';
  static const String kLastError = 'personal_server_last_error';

  static const IOSOptions _apple = IOSOptions(
    accessibility: KeychainAccessibility.first_unlock,
  );
  static const MacOsOptions _macos = MacOsOptions(
    accessibility: KeychainAccessibility.first_unlock,
  );
  static const FlutterSecureStorage _secure = FlutterSecureStorage();

  @override
  Future<PersonalServerConfig> load() async {
    try {
      final sp = await SharedPreferences.getInstance();
      final enabled = sp.getBool(kEnabled) ?? false;
      final url = sp.getString(kUrl) ?? '';
      String? token;
      try {
        token = await _secure.read(
          key: kToken,
          iOptions: _apple,
          mOptions: _macos,
        );
      } catch (_) {
        token = null; // locked keychain: unusable this time, retried later
      }
      return PersonalServerConfig(enabled: enabled, baseUrl: url, token: token);
    } catch (_) {
      return PersonalServerConfig.off;
    }
  }

  @override
  Future<void> save({bool? enabled, String? baseUrl, String? token}) async {
    final sp = await SharedPreferences.getInstance();
    if (baseUrl != null) {
      final prev = sp.getString(kUrl) ?? '';
      String o(String s) =>
          validatePersonalServerUrl(s) == null ? personalServerBase(s) : s.trim();
      final originChanged = prev.isNotEmpty && o(prev) != o(baseUrl);
      await sp.setString(kUrl, baseUrl.trim());
      if (originChanged && token == null) token = '';
    }
    if (token != null) {
      if (token.trim().isEmpty) {
        await _secure.delete(key: kToken, iOptions: _apple, mOptions: _macos);
      } else {
        await _secure.write(
          key: kToken,
          value: token.trim(),
          iOptions: _apple,
          mOptions: _macos,
        );
      }
    }
    if (enabled != null) await sp.setBool(kEnabled, enabled);
  }

  @override
  Future<PersonalServerRunInfo> lastRun() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return PersonalServerRunInfo(
        lastRunMs: sp.getInt(kLastRun),
        lastOkMs: sp.getInt(kLastOk),
        lastError: sp.getString(kLastError),
      );
    } catch (_) {
      return const PersonalServerRunInfo();
    }
  }

  @override
  Future<void> recordRun({required int atMs, required String? error}) async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setInt(kLastRun, atMs);
      if (error == null) {
        await sp.setInt(kLastOk, atMs);
        await sp.remove(kLastError);
      } else {
        await sp.setString(kLastError, error);
      }
    } catch (_) {/* status only */}
  }
}

// ── wire client ──────────────────────────────────────────────────────────────

/// A network-level failure: the pass stops, the next one retries.
class PersonalServerUnreachable implements Exception {
  const PersonalServerUnreachable(this.code);
  final String code;
  @override
  String toString() => 'PersonalServerUnreachable($code)';
}

/// The server answered, but not with what was needed for this bucket.
class PersonalServerRefused implements Exception {
  const PersonalServerRefused(this.code);
  final String code;
  @override
  String toString() => 'PersonalServerRefused($code)';
}

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

/// Device ids are arbitrary strings and the primary band's is '' — which the
/// server rejects as a path segment — so every id goes on the wire prefixed.
String personalServerWireDevice(String deviceId) => 'd_$deviceId';

class PersonalServerClient {
  PersonalServerClient(this.config, this._http);

  final PersonalServerConfig config;
  final http.Client _http;

  Map<String, String> get _auth => {'Authorization': 'Bearer ${config.token}'};

  Uri archiveUri(String kind, String deviceId, int key) => Uri.parse(
    '${config.base}/v1/archive/$kind/'
    '${Uri.encodeComponent(personalServerWireDevice(deviceId))}/$key',
  );

  Future<T> _guard<T>(Future<T> Function() call) async {
    try {
      return await call();
    } on TimeoutException {
      throw const PersonalServerUnreachable('timeout');
    } on HandshakeException {
      throw const PersonalServerUnreachable('tls');
    } on SocketException {
      throw const PersonalServerUnreachable('unreachable');
    } on http.ClientException {
      throw const PersonalServerUnreachable('unreachable');
    }
  }

  void _check(http.BaseResponse r) {
    if (r.statusCode == 401) throw const PersonalServerUnreachable('http_401');
    if (r.statusCode >= 500) {
      throw PersonalServerUnreachable('http_${r.statusCode}');
    }
  }

  /// PUT, and return the server's ACK `(sha256, bytes)`. [meta] rides as
  /// `X-Meta` (base64 JSON): the server (v2) keeps it in the bucket's
  /// sidecar and hands it back in [listBuckets], so a phone that lost its
  /// database can rebuild its `archive_upload` rows ([PersonalServerSync
  /// .restoreFromServer]). A v1 server ignores the header.
  Future<(String, int)> put(
    String kind,
    String deviceId,
    int key,
    Uint8List blob,
    String sha, {
    Map<String, Object?>? meta,
  }) => _guard(() async {
    final r = await _http
        .put(
          archiveUri(kind, deviceId, key),
          headers: {
            ..._auth,
            'X-Content-SHA256': sha,
            'Content-Type': 'application/octet-stream',
            if (meta != null)
              'X-Meta': base64Encode(utf8.encode(jsonEncode(meta))),
          },
          body: blob,
        )
        .timeout(_kBlobTimeout);
    _check(r);
    if (r.statusCode != 200) throw PersonalServerRefused('http_${r.statusCode}');
    try {
      final m = jsonDecode(r.body) as Map;
      return ((m['sha256'] as String).toLowerCase(), (m['bytes'] as num).toInt());
    } catch (_) {
      throw const PersonalServerRefused('bad_ack');
    }
  });

  /// The stored copy's SHA-256, or null when the server has none.
  Future<String?> head(String kind, String deviceId, int key) =>
      _guard(() async {
        final r = await _http
            .head(archiveUri(kind, deviceId, key), headers: _auth)
            .timeout(_kSmallTimeout);
        _check(r);
        if (r.statusCode == 404) return null;
        if (r.statusCode != 200) {
          throw PersonalServerRefused('http_${r.statusCode}');
        }
        return r.headers['x-content-sha256']?.toLowerCase();
      });

  /// The stored blob, verified against [expectSha] (header AND body hash), or
  /// null when the server has none. A mismatch throws — never returned.
  Future<Uint8List?> getVerified(
    String kind,
    String deviceId,
    int key,
    String expectSha,
  ) => _guard(() async {
    final r = await _http
        .get(archiveUri(kind, deviceId, key), headers: _auth)
        .timeout(_kBlobTimeout);
    _check(r);
    if (r.statusCode == 404) return null;
    if (r.statusCode != 200) throw PersonalServerRefused('http_${r.statusCode}');
    final body = r.bodyBytes;
    if (r.headers['x-content-sha256']?.toLowerCase() != expectSha ||
        sha256Hex(body) != expectSha) {
      throw const PersonalServerRefused('fetch_mismatch');
    }
    return body;
  });

  Future<void> delete(String kind, String deviceId, int key) =>
      _guard(() async {
        final r = await _http
            .delete(archiveUri(kind, deviceId, key), headers: _auth)
            .timeout(_kSmallTimeout);
        _check(r);
        if (r.statusCode != 200) {
          throw PersonalServerRefused('http_${r.statusCode}');
        }
      });

  /// The device ids holding buckets of [kind] on the server, back in local
  /// form (the `d_` wire prefix removed). Ids without the prefix were never
  /// written by the app (a smoke test, a probe) and are left out.
  Future<List<String>> listDevices(String kind) => _guard(() async {
    final r = await _http
        .get(Uri.parse('${config.base}/v1/archive/$kind/'), headers: _auth)
        .timeout(_kSmallTimeout);
    _check(r);
    // A v1 server has no listing.
    if (r.statusCode == 404) throw const PersonalServerRefused('no_listing');
    if (r.statusCode != 200) throw PersonalServerRefused('http_${r.statusCode}');
    try {
      final list = (jsonDecode(r.body) as Map)['devices'] as List;
      return [
        for (final d in list)
          if (d is String && d.startsWith('d_')) d.substring(2),
      ];
    } catch (_) {
      throw const PersonalServerRefused('bad_listing');
    }
  });

  /// Every bucket of [kind] the server holds for [deviceId]: key, SHA-256,
  /// size, when it was stored and the metadata sent with it.
  Future<List<PersonalServerBucket>> listBuckets(String kind, String deviceId) =>
      _guard(() async {
        final r = await _http
            .get(
              Uri.parse(
                '${config.base}/v1/archive/$kind/'
                '${Uri.encodeComponent(personalServerWireDevice(deviceId))}/',
              ),
              headers: _auth,
            )
            .timeout(_kBlobTimeout);
        _check(r);
        if (r.statusCode == 404) throw const PersonalServerRefused('no_listing');
        if (r.statusCode != 200) {
          throw PersonalServerRefused('http_${r.statusCode}');
        }
        try {
          final items = (jsonDecode(r.body) as Map)['items'] as List;
          return [
            for (final i in items) ?PersonalServerBucket.tryParse(i),
          ];
        } catch (_) {
          throw const PersonalServerRefused('bad_listing');
        }
      });

  /// Null when the server is up AND accepts the token.
  Future<String?> probe() async {
    try {
      final h = await _guard(
        () => _http
            .get(Uri.parse('${config.base}/v1/health'))
            .timeout(_kSmallTimeout),
      );
      if (h.statusCode != 200) return 'http_${h.statusCode}';
      // A key no bucket ever uses: 404 = authenticated, 401 = bad token.
      await head(ArchiveUploadStore.kindRaw, '_probe', 0);
      return null;
    } on PersonalServerUnreachable catch (e) {
      return e.code;
    } on PersonalServerRefused catch (e) {
      return e.code;
    }
  }
}

/// One entry of a server listing ([PersonalServerClient.listBuckets]).
@immutable
class PersonalServerBucket {
  const PersonalServerBucket({
    required this.key,
    required this.sha256,
    required this.bytes,
    this.storedAt,
    this.meta,
  });
  final int key;
  final String sha256;
  final int bytes;

  /// The server's clock when it stored the bucket (epoch ms), if it says.
  final int? storedAt;

  /// What the app sent as `X-Meta` with the PUT, or null (a v1 upload).
  final Map<String, Object?>? meta;

  /// Null for anything that is not a well-formed numeric-key entry.
  static PersonalServerBucket? tryParse(Object? j) {
    if (j is! Map) return null;
    final key = int.tryParse('${j['key']}');
    final sha = j['sha256'];
    final bytes = j['bytes'];
    if (key == null ||
        sha is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(sha) ||
        bytes is! int ||
        bytes < 0) {
      return null;
    }
    final meta = j['meta'];
    final at = j['stored_at'];
    return PersonalServerBucket(
      key: key,
      sha256: sha,
      bytes: bytes,
      storedAt: at is int ? at : null,
      meta: meta is Map ? Map<String, Object?>.from(meta) : null,
    );
  }
}

/// What [PersonalServerSync.restoreFromServer] found and did.
class PersonalServerRestoreResult {
  int listed = 0;
  int restored = 0;
  int known = 0;
  int skipped = 0;
  String? error;

  @override
  String toString() =>
      'listed=$listed restored=$restored known=$known skipped=$skipped '
      'error=${error ?? '-'}';
}

// ── the pass ─────────────────────────────────────────────────────────────────

class PersonalServerPassResult {
  int uploaded = 0;
  int unchanged = 0;
  int pruned = 0;
  int fetched = 0;
  int deletedOnServer = 0;
  String? error;

  /// False when the mode is off/unconfigured and nothing was attempted.
  bool ran = false;

  @override
  String toString() =>
      'ran=$ran uploaded=$uploaded unchanged=$unchanged pruned=$pruned '
      'fetched=$fetched deleted=$deletedOnServer error=${error ?? '-'}';
}

@immutable
class PersonalServerStatus {
  const PersonalServerStatus({
    required this.config,
    required this.uploaded,
    required this.pruned,
    required this.pendingDelete,
    required this.run,
  });
  final PersonalServerConfig config;
  final int uploaded;
  final int pruned;
  final int pendingDelete;
  final PersonalServerRunInfo run;
}

class PersonalServerSync {
  PersonalServerSync({
    Future<Database> Function()? db,
    PersonalServerSettings? settings,
    http.Client Function()? httpClient,
    DateTime Function()? now,
  }) : _db = db ?? (() => LocalDb.instance),
       settings = settings ?? const DevicePersonalServerSettings(),
       _httpClient = httpClient ?? http.Client.new,
       _now = now ?? DateTime.now;

  /// The app-wide instance (background sync, resume hook, settings screen,
  /// archive readers).
  static PersonalServerSync instance = PersonalServerSync();

  final Future<Database> Function() _db;
  final PersonalServerSettings settings;
  final http.Client Function() _httpClient;
  final DateTime Function() _now;

  Future<PersonalServerPassResult>? _running;
  DateTime? _unreachableUntil;

  int get _nowMs => _now().millisecondsSinceEpoch;
  int get _today => _nowMs ~/ 86400000;

  void _log(String m) => debugPrint('[pserver] $m');

  /// [runPass] when the last one is older than the policy interval.
  Future<PersonalServerPassResult?> runPassIfDue() async {
    final cfg = await settings.load();
    if (!cfg.usable) return null;
    final last = await settings.lastRun();
    if (!personalServerPassDue(lastRunMs: last.lastRunMs, nowMs: _nowMs)) {
      return null;
    }
    return runPass();
  }

  /// Upload what the server lacks, cut user-deleted seconds out of server
  /// copies, then prune what is verified there. Single-flight; never throws.
  Future<PersonalServerPassResult> runPass() =>
      _running ??= _pass().whenComplete(() => _running = null);

  Future<PersonalServerPassResult> _pass() async {
    final r = PersonalServerPassResult();
    if (ResetGate.active) return r;
    final cfg = await settings.load();
    if (!cfg.usable) return r; // OFF: no network call of any kind
    final db = await _db();
    if (!await ArchiveUploadStore.exists(db)) return r;
    r.ran = true;
    final client = _httpClient();
    final c = PersonalServerClient(cfg, client);
    final substrateOn = (await SubstrateArchive.readPolicy(db)).enabled;
    try {
      final budget = _Budget();
      if (substrateOn) await _pendingDeletes(db, c, r);
      if (substrateOn) await _uploadSubstrate(db, c, r, budget);
      await _uploadRaw(db, c, r, budget);
      await _prune(db, c, r, substrateOn);
    } on PersonalServerUnreachable catch (e) {
      r.error = e.code;
      _unreachableUntil = _now().add(kPersonalServerUnreachableBackoff);
    } catch (e) {
      r.error = 'internal_${e.runtimeType}';
    } finally {
      client.close();
      await settings.recordRun(atMs: _nowMs, error: r.error);
      _log('pass: $r');
    }
    return r;
  }

  // ---- state rows ----

  Future<void> _upsert(
    DatabaseExecutor ex,
    String kind,
    String deviceId,
    int key,
    Map<String, Object?> values,
  ) async {
    const where = 'kind = ? AND device_id = ? AND bucket_key = ?';
    final n = await ex.update(
      ArchiveUploadStore.table,
      values,
      where: where,
      whereArgs: [kind, deviceId, key],
    );
    if (n == 0) {
      await ex.insert(ArchiveUploadStore.table, {
        'kind': kind,
        'device_id': deviceId,
        'bucket_key': key,
        ...values,
      });
    }
  }

  Future<void> _setFields(
    DatabaseExecutor ex,
    Map<String, Object?> row,
    Map<String, Object?> values,
  ) => ex.update(
    ArchiveUploadStore.table,
    values,
    where: 'kind = ? AND device_id = ? AND bucket_key = ?',
    whereArgs: [row['kind'], row['device_id'], row['bucket_key']],
  );

  void _refused(PersonalServerPassResult r, PersonalServerRefused e) {
    r.error ??= e.code;
  }

  // ---- substrate ----

  static Future<(Map<String, Object?>, Uint8List)?> _readSubstrate(
    DatabaseExecutor txn,
    String deviceId,
    int day,
  ) async {
    final m = await txn.query(
      SubstrateArchive.table,
      columns: SubstrateArchive.metaColumns,
      where: 'device_id = ? AND utc_day = ?',
      whereArgs: [deviceId, day],
    );
    if (m.isEmpty) return null;
    final blob = await SubstrateArchive.readBlob(txn, deviceId, day);
    if (blob == null) return null;
    return (Map<String, Object?>.from(m.first), blob);
  }

  static String _substrateVersion(Map<String, Object?> meta) =>
      '${meta['updated_at']}|${meta['fingerprint']}';

  static Map<String, Object?>? _meta(Map<String, Object?> row) {
    final j = row['meta_json'] as String?;
    if (j == null) return null;
    try {
      return Map<String, Object?>.from(jsonDecode(j) as Map);
    } catch (_) {
      return null;
    }
  }

  Future<void> _pendingDeletes(
    Database db,
    PersonalServerClient c,
    PersonalServerPassResult r,
  ) async {
    final rows = await db.query(
      ArchiveUploadStore.table,
      where: 'kind = ? AND pending_delete IS NOT NULL',
      whereArgs: [ArchiveUploadStore.kindSubstrate],
      orderBy: 'bucket_key',
      limit: kPersonalServerMaxUploadsPerPass,
    );
    for (final row in rows) {
      final deviceId = row['device_id'] as String;
      final day = row['bucket_key'] as int;
      final windows = ArchiveUploadStore.parseWindows(
        row['pending_delete'] as String?,
      );
      try {
        Uint8List? blob;
        final meta = _meta(row);
        if (row['pruned_at'] != null) {
          blob = await c.getVerified(
            ArchiveUploadStore.kindSubstrate,
            deviceId,
            day,
            row['sha256'] as String,
          );
          if (blob == null) {
            // The server holds nothing to cut: nothing left to track.
            await db.delete(
              ArchiveUploadStore.table,
              where: 'kind = ? AND device_id = ? AND bucket_key = ?',
              whereArgs: [ArchiveUploadStore.kindSubstrate, deviceId, day],
            );
            continue;
          }
          r.fetched++;
        }
        final localLeft = await db.transaction((txn) async {
          if (blob != null) {
            if (meta == null ||
                !await SubstrateArchive.restoreBucket(txn, meta, blob)) {
              throw const PersonalServerRefused('restore_failed');
            }
          }
          await SubstrateArchive.deleteRanges(txn, windows);
          final left = (await txn.query(
            SubstrateArchive.table,
            columns: ['utc_day'],
            where: 'device_id = ? AND utc_day = ?',
            whereArgs: [deviceId, day],
          )).isNotEmpty;
          // Remaining seconds: the upload step re-PUTs the cut bucket (its
          // updated_at moved). Nothing left: pending stays set until the
          // server's DELETE lands, so a failed DELETE is retried.
          await _setFields(txn, row, {
            'pruned_at': null,
            'fetched_at': null,
            if (left) 'pending_delete': null,
          });
          return left;
        });
        if (!localLeft) {
          await c.delete(ArchiveUploadStore.kindSubstrate, deviceId, day);
          await db.delete(
            ArchiveUploadStore.table,
            where: 'kind = ? AND device_id = ? AND bucket_key = ?',
            whereArgs: [ArchiveUploadStore.kindSubstrate, deviceId, day],
          );
          r.deletedOnServer++;
        }
      } on PersonalServerRefused catch (e) {
        _refused(r, e);
      }
    }
  }

  Future<void> _uploadSubstrate(
    Database db,
    PersonalServerClient c,
    PersonalServerPassResult r,
    _Budget budget,
  ) async {
    final rows = await db.rawQuery(
      'SELECT s.device_id AS device_id, s.utc_day AS utc_day, '
      'u.sha256 AS sha256, u.pruned_at AS pruned_at, '
      'u.meta_json AS meta_json, u.bucket_key AS bucket_key '
      'FROM ${SubstrateArchive.table} s '
      'LEFT JOIN ${ArchiveUploadStore.table} u '
      "ON u.kind = 'substrate' AND u.device_id = s.device_id "
      'AND u.bucket_key = s.utc_day '
      'WHERE u.pending_delete IS NULL AND (u.bucket_key IS NULL '
      'OR u.pruned_at IS NOT NULL '
      "OR u.src_version IS NOT (s.updated_at || '|' || s.fingerprint)) "
      'ORDER BY s.utc_day, s.device_id LIMIT ?',
      [kPersonalServerMaxUploadsPerPass],
    );
    for (final row in rows) {
      if (budget.exhausted) return;
      final deviceId = row['device_id'] as String;
      final day = (row['utc_day'] as num).toInt();
      final hasState = row['bucket_key'] != null;
      try {
        if (row['pruned_at'] != null) {
          // The bucket has a local row again (a late merge, a restore) while
          // the full copy is on the server: merge the server copy in FIRST —
          // uploading the local part alone would overwrite the server's day.
          final blob = await c.getVerified(
            ArchiveUploadStore.kindSubstrate,
            deviceId,
            day,
            row['sha256'] as String,
          );
          await db.transaction((txn) async {
            if (blob != null) {
              final meta = _meta(row);
              if (meta == null ||
                  !await SubstrateArchive.restoreBucket(txn, meta, blob)) {
                throw const PersonalServerRefused('restore_failed');
              }
            }
            await txn.update(
              ArchiveUploadStore.table,
              {'pruned_at': null},
              where: 'kind = ? AND device_id = ? AND bucket_key = ?',
              whereArgs: [ArchiveUploadStore.kindSubstrate, deviceId, day],
            );
          });
          if (blob != null) r.fetched++;
        }
        final snap = await db.transaction(
          (txn) => _readSubstrate(txn, deviceId, day),
        );
        if (snap == null) continue;
        final (meta, blob) = snap;
        final sha = sha256Hex(blob);
        final version = _substrateVersion(meta);
        if (hasState && row['sha256'] == sha && row['pruned_at'] == null) {
          await _upsert(db, ArchiveUploadStore.kindSubstrate, deviceId, day, {
            'src_version': version,
            'meta_json': jsonEncode(meta),
          });
          r.unchanged++;
          continue;
        }
        budget.spend(blob.length);
        final (ackSha, ackBytes) = await c.put(
          ArchiveUploadStore.kindSubstrate,
          deviceId,
          day,
          blob,
          sha,
          meta: substrateWireMeta(meta, nowMs: _nowMs),
        );
        if (ackSha != sha || ackBytes != blob.length) {
          throw const PersonalServerRefused('ack_mismatch');
        }
        await _upsert(db, ArchiveUploadStore.kindSubstrate, deviceId, day, {
          'sha256': sha,
          'bytes': blob.length,
          'acked_at': _nowMs,
          'pruned_at': null,
          'src_version': version,
          'meta_json': jsonEncode(meta),
        });
        r.uploaded++;
      } on PersonalServerRefused catch (e) {
        _refused(r, e);
      }
    }
  }

  // ---- raw ----

  Future<void> _uploadRaw(
    Database db,
    PersonalServerClient c,
    PersonalServerPassResult r,
    _Budget budget,
  ) async {
    final sigs = await RawArchiveBucket.daySignatures(
      db,
      _today - kPersonalServerRawSettleDays + 1,
    );
    if (sigs.isEmpty) return;
    final states = <int, Map<String, Map<String, Object?>>>{};
    for (final s in await db.query(
      ArchiveUploadStore.table,
      where: 'kind = ? AND bucket_key >= ? AND bucket_key <= ?',
      whereArgs: [ArchiveUploadStore.kindRaw, sigs.first.$1, sigs.last.$1],
    )) {
      (states[s['bucket_key'] as int] ??= {})[s['device_id'] as String] = s;
    }
    for (final (day, sig) in sigs) {
      if (budget.exhausted) return;
      final byDev = states[day] ?? const {};
      bool settled(Map<String, Object?>? s) =>
          s != null && s['day_sig'] == sig && s['pruned_at'] == null;
      if (byDev.isNotEmpty && byDev.values.every(settled)) {
        // Every device we know is settled; a NEW device on this day would
        // have changed the signature too, so this is complete.
        continue;
      }
      for (final deviceId in await RawArchiveBucket.devicesOn(db, day)) {
        if (budget.exhausted) return;
        final st = byDev[deviceId];
        if (settled(st)) continue;
        try {
          await _uploadRawBucket(db, c, r, budget, deviceId, day, sig, st);
        } on PersonalServerRefused catch (e) {
          _refused(r, e);
        }
      }
    }
  }

  Future<void> _uploadRawBucket(
    Database db,
    PersonalServerClient c,
    PersonalServerPassResult r,
    _Budget budget,
    String deviceId,
    int day,
    String sig,
    Map<String, Object?>? st,
  ) async {
    if (st != null && st['pruned_at'] != null) {
      // Frames for a pruned day are back (a restore): merge the server's
      // frames in before re-uploading, so the server day is never shrunk.
      final blob = await c.getVerified(
        ArchiveUploadStore.kindRaw,
        deviceId,
        day,
        st['sha256'] as String,
      );
      final rows = blob == null
          ? const <Map<String, Object?>>[]
          : RawArchiveBucket.decode(blob, deviceId, day);
      if (rows == null) throw const PersonalServerRefused('fetch_mismatch');
      final prunedRow = st;
      await db.transaction((txn) async {
        await RawArchiveBucket.insertRows(txn, rows);
        await _setFields(txn, prunedRow, {'pruned_at': null});
      });
      if (blob != null) r.fetched++;
      st = {...prunedRow, 'pruned_at': null};
    }
    final (version, rows) = await db.transaction(
      (txn) async => (
        await RawArchiveBucket.deviceVersion(txn, deviceId, day),
        await RawArchiveBucket.readRows(txn, deviceId, day),
      ),
    );
    if (version == null) return;
    if (st != null && st['src_version'] == version) {
      await _setFields(db, st, {'day_sig': sig});
      r.unchanged++;
      return;
    }
    final (blob, sha) = await _encodeRawOffIsolate(deviceId, day, rows);
    if (st != null && st['sha256'] == sha) {
      await _setFields(db, st, {'day_sig': sig, 'src_version': version});
      r.unchanged++;
      return;
    }
    budget.spend(blob.length);
    final (ackSha, ackBytes) = await c.put(
      ArchiveUploadStore.kindRaw,
      deviceId,
      day,
      blob,
      sha,
      meta: rawWireMeta(
        srcVersion: version,
        daySig: sig,
        nowMs: _nowMs,
        tzOffsetMin: _now().timeZoneOffset.inMinutes,
      ),
    );
    if (ackSha != sha || ackBytes != blob.length) {
      throw const PersonalServerRefused('ack_mismatch');
    }
    await _upsert(db, ArchiveUploadStore.kindRaw, deviceId, day, {
      'sha256': sha,
      'bytes': blob.length,
      'acked_at': _nowMs,
      'pruned_at': null,
      'src_version': version,
      'day_sig': sig,
    });
    r.uploaded++;
  }

  /// Built in a static scope that holds only what it sends: a closure made
  /// inside an instance method could drag `this` (an HTTP client factory, a
  /// pending Future) into the isolate message.
  static Future<(Uint8List, String)> _encodeRawOffIsolate(
    String deviceId,
    int day,
    List<Map<String, Object?>> rows,
  ) => Isolate.run(() {
    final b = RawArchiveBucket.encode(deviceId, day, rows);
    return (b, sha256Hex(b));
  });

  // ---- prune ----

  Future<void> _prune(
    Database db,
    PersonalServerClient c,
    PersonalServerPassResult r,
    bool substrateOn,
  ) async {
    final rows = await db.query(
      ArchiveUploadStore.table,
      where:
          'acked_at IS NOT NULL AND pruned_at IS NULL '
          'AND pending_delete IS NULL '
          'AND (fetched_at IS NULL OR fetched_at < ?) '
          'AND ((kind = ? AND bucket_key < ?) OR (kind = ? AND bucket_key < ?))',
      whereArgs: [
        _nowMs - kPersonalServerRefetchHoldDays * 86400000,
        // Policy Off: the archive is purged and not wanted — never prune or
        // mark substrate buckets then (-1 << 62 matches nothing).
        ArchiveUploadStore.kindSubstrate,
        substrateOn ? _today - kPersonalServerLocalSubstrateDays : -(1 << 62),
        ArchiveUploadStore.kindRaw,
        _today - kPersonalServerLocalRawDays,
      ],
      orderBy: 'bucket_key',
      limit: kPersonalServerMaxPrunesPerPass,
    );
    for (final row in rows) {
      final kind = row['kind'] as String;
      final deviceId = row['device_id'] as String;
      final day = row['bucket_key'] as int;
      final sha = row['sha256'] as String;
      try {
        if (kind == ArchiveUploadStore.kindSubstrate) {
          final snap = await db.transaction(
            (txn) => _readSubstrate(txn, deviceId, day),
          );
          // Changed since the ACK: the upload step's job, not ours.
          if (snap != null && sha256Hex(snap.$2) != sha) continue;
          final remote = await c.head(kind, deviceId, day);
          if (remote != sha) throw const PersonalServerRefused('head_mismatch');
          final done = await db.transaction((txn) async {
            final cur = await _readSubstrate(txn, deviceId, day);
            if ((cur == null) != (snap == null)) return false;
            if (cur != null &&
                _substrateVersion(cur.$1) != _substrateVersion(snap!.$1)) {
              return false;
            }
            if (cur != null) {
              await txn.delete(
                SubstrateArchive.table,
                where: 'device_id = ? AND utc_day = ?',
                whereArgs: [deviceId, day],
              );
            }
            await _setFields(txn, row, {'pruned_at': _nowMs});
            return true;
          });
          if (done) r.pruned++;
        } else {
          final version = await RawArchiveBucket.deviceVersion(
            db,
            deviceId,
            day,
          );
          if (version != null && version != row['src_version']) continue;
          final remote = await c.head(kind, deviceId, day);
          if (remote != sha) throw const PersonalServerRefused('head_mismatch');
          final done = await db.transaction((txn) async {
            final cur = await RawArchiveBucket.deviceVersion(txn, deviceId, day);
            if (cur != version) return false;
            if (cur != null) {
              await RawArchiveBucket.deleteDay(txn, deviceId, day);
            }
            await _setFields(txn, row, {'pruned_at': _nowMs});
            return true;
          });
          if (done) r.pruned++;
        }
      } on PersonalServerRefused catch (e) {
        _refused(r, e);
      }
    }
  }

  // ---- metadata and restore ----

  /// What a substrate PUT carries as metadata: the bucket's own columns
  /// (`substrate_archive` minus the blob: device, day, codec, fingerprint,
  /// recorded tz offset, created_at, ...), everything [SubstrateArchive
  /// .restoreBucket] needs to re-insert the blob losslessly.
  @visibleForTesting
  static Map<String, Object?> substrateWireMeta(
    Map<String, Object?> columns, {
    required int nowMs,
  }) => {
    'v': 1,
    'kind': ArchiveUploadStore.kindSubstrate,
    'substrate': {for (final c in SubstrateArchive.metaColumns) c: columns[c]},
    'uploaded_at': nowMs,
  };

  /// What a raw PUT carries: the bucket's identity at upload and the phone's
  /// UTC offset then (a raw day is keyed by UTC receipt day; the offset says
  /// which local day that was). The blob itself rebuilds the rows.
  @visibleForTesting
  static Map<String, Object?> rawWireMeta({
    required String srcVersion,
    required String daySig,
    required int nowMs,
    required int tzOffsetMin,
  }) => {
    'v': 1,
    'kind': ArchiveUploadStore.kindRaw,
    'src_version': srcVersion,
    'day_sig': daySig,
    'uploaded_at': nowMs,
    'tz_offset_min': tzOffsetMin,
  };

  /// The `archive_upload` row a listed server bucket becomes after the
  /// phone lost its database, or null when it cannot be one: a substrate
  /// bucket without the metadata above (uploaded by an older app) cannot be
  /// re-inserted losslessly, so it is skipped rather than guessed at.
  /// Every row is marked pruned: the bucket lives on the server, and the
  /// usual fetch-back ([ensureLocal]) or the pass's merge-before-upload
  /// brings it back when needed.
  @visibleForTesting
  static Map<String, Object?>? restoredRow(
    String kind,
    String deviceId,
    PersonalServerBucket b, {
    required int nowMs,
  }) {
    final base = <String, Object?>{
      'kind': kind,
      'device_id': deviceId,
      'bucket_key': b.key,
      'sha256': b.sha256,
      'bytes': b.bytes,
      'acked_at': b.storedAt ?? nowMs,
      'pruned_at': nowMs,
    };
    if (kind == ArchiveUploadStore.kindRaw) {
      final v = b.meta?['src_version'];
      return {...base, 'src_version': v is String ? v : null};
    }
    if (kind != ArchiveUploadStore.kindSubstrate) return null;
    final m = b.meta?['substrate'];
    if (m is! Map) return null;
    final cols = Map<String, Object?>.from(m);
    if (cols['device_id'] != deviceId ||
        cols['utc_day'] != b.key ||
        cols['codec'] is! int ||
        cols['fingerprint'] is! int) {
      return null;
    }
    return {
      ...base,
      'src_version': _substrateVersion(cols),
      'meta_json': jsonEncode(cols),
    };
  }

  /// Rebuild `archive_upload` from the server's listings, for a phone that
  /// lost its database (or restored a backup taken before pruning): every
  /// bucket the server holds and this phone has no row for comes back as a
  /// pruned row, so fetch-back works again. Rows the phone already has are
  /// left alone. Needs the mode configured; downloads no bucket itself.
  /// Never throws.
  Future<PersonalServerRestoreResult> restoreFromServer() async {
    final r = PersonalServerRestoreResult();
    if (ResetGate.active) {
      r.error = 'busy';
      return r;
    }
    final cfg = await settings.load();
    if (!cfg.usable) {
      r.error = 'not_configured';
      return r;
    }
    final db = await _db();
    if (!await ArchiveUploadStore.exists(db)) {
      r.error = 'no_table';
      return r;
    }
    final client = _httpClient();
    final c = PersonalServerClient(cfg, client);
    try {
      for (final kind in const [
        ArchiveUploadStore.kindSubstrate,
        ArchiveUploadStore.kindRaw,
      ]) {
        for (final dev in await c.listDevices(kind)) {
          for (final b in await c.listBuckets(kind, dev)) {
            r.listed++;
            final row = restoredRow(kind, dev, b, nowMs: _nowMs);
            if (row == null) {
              r.skipped++;
              continue;
            }
            final added = await db.transaction((txn) async {
              final have = await txn.query(
                ArchiveUploadStore.table,
                columns: ['bucket_key'],
                where: 'kind = ? AND device_id = ? AND bucket_key = ?',
                whereArgs: [kind, dev, b.key],
              );
              if (have.isNotEmpty) return false;
              await txn.insert(ArchiveUploadStore.table, row);
              return true;
            });
            added ? r.restored++ : r.known++;
          }
        }
      }
    } on PersonalServerUnreachable catch (e) {
      r.error = e.code;
    } on PersonalServerRefused catch (e) {
      r.error = e.code;
    } catch (e) {
      r.error = 'internal_${e.runtimeType}';
    } finally {
      client.close();
      _log('restore: $r');
    }
    return r;
  }

  // ---- fetch-back ----

  /// Make the pruned buckets of [kind] with keys in `[fromKey, toKey]` (UTC
  /// day numbers; [deviceId] null = every device) local again, so a reader
  /// that queries the archive tables sees them. Returns how many came back.
  ///
  /// Mode off, nothing pruned in range, server unreachable, or a copy that
  /// fails its SHA-256 check: returns without them — exactly today's
  /// "bucket missing". A bucket with a pending user delete is never fetched
  /// for reading. Never throws.
  Future<int> ensureLocal({
    required String kind,
    String? deviceId,
    required int fromKey,
    required int toKey,
  }) async {
    var restored = 0;
    try {
      final db = await _db();
      if (!await ArchiveUploadStore.exists(db)) return 0;
      final rows = await db.query(
        ArchiveUploadStore.table,
        where:
            'kind = ? AND pruned_at IS NOT NULL AND pending_delete IS NULL '
            'AND bucket_key >= ? AND bucket_key <= ?'
            '${deviceId == null ? '' : ' AND device_id = ?'}',
        whereArgs: [kind, fromKey, toKey, ?deviceId],
        orderBy: 'bucket_key',
        limit: kPersonalServerMaxFetchesPerCall,
      );
      if (rows.isEmpty) return 0; // nothing pruned: no settings, no network
      final until = _unreachableUntil;
      if (until != null && _now().isBefore(until)) return 0;
      if (ResetGate.active) return 0;
      final cfg = await settings.load();
      if (!cfg.usable) return 0;
      final client = _httpClient();
      final c = PersonalServerClient(cfg, client);
      try {
        for (final row in rows) {
          final dev = row['device_id'] as String;
          final day = row['bucket_key'] as int;
          try {
            final blob = await c.getVerified(
              kind,
              dev,
              day,
              row['sha256'] as String,
            );
            if (blob == null) continue;
            final ok = await db.transaction((txn) async {
              if (kind == ArchiveUploadStore.kindSubstrate) {
                final meta = _meta(row);
                if (meta == null ||
                    !await SubstrateArchive.restoreBucket(txn, meta, blob)) {
                  return false;
                }
              } else {
                final raw = RawArchiveBucket.decode(blob, dev, day);
                if (raw == null) return false;
                await RawArchiveBucket.insertRows(txn, raw);
              }
              await _setFields(txn, row, {
                'pruned_at': null,
                'fetched_at': _nowMs,
              });
              return true;
            });
            if (ok) restored++;
          } on PersonalServerRefused catch (e) {
            _log('fetch-back refused: ${e.code}');
          }
        }
      } finally {
        client.close();
      }
    } on PersonalServerUnreachable catch (e) {
      _unreachableUntil = _now().add(kPersonalServerUnreachableBackoff);
      _log('fetch-back unreachable: ${e.code}');
    } catch (e) {
      _log('fetch-back skipped: ${e.runtimeType}');
    }
    return restored;
  }

  /// [ensureLocal] for the raw days a `captured_at` window (epoch ms) touches.
  Future<int> ensureRawLocalForCaptured(
    String deviceId,
    int fromMs,
    int toMs,
  ) => ensureLocal(
    kind: ArchiveUploadStore.kindRaw,
    deviceId: deviceId,
    fromKey: fromMs ~/ 86400000,
    toKey: toMs ~/ 86400000,
  );

  /// The newest pruned raw day of [deviceId], made local; for readers that
  /// want "the latest frame of a kind" and found none locally.
  Future<int> ensureNewestRawLocal(String deviceId) async {
    try {
      final db = await _db();
      if (!await ArchiveUploadStore.exists(db)) return 0;
      final r = await db.rawQuery(
        'SELECT MAX(bucket_key) AS k FROM ${ArchiveUploadStore.table} '
        'WHERE kind = ? AND device_id = ? AND pruned_at IS NOT NULL',
        [ArchiveUploadStore.kindRaw, deviceId],
      );
      final k = (r.first['k'] as num?)?.toInt();
      if (k == null) return 0;
      return ensureLocal(
        kind: ArchiveUploadStore.kindRaw,
        deviceId: deviceId,
        fromKey: k,
        toKey: k,
      );
    } catch (_) {
      return 0;
    }
  }

  // ---- settings screen ----

  Future<PersonalServerStatus> status() async {
    final cfg = await settings.load();
    var counts = const {'uploaded': 0, 'pruned': 0, 'pending_delete': 0};
    try {
      counts = await ArchiveUploadStore.counts(await _db());
    } catch (_) {}
    return PersonalServerStatus(
      config: cfg,
      uploaded: counts['uploaded']!,
      pruned: counts['pruned']!,
      pendingDelete: counts['pending_delete']!,
      run: await settings.lastRun(),
    );
  }

  /// Null when [cfg]'s server is reachable and accepts its token; otherwise
  /// an error code. Works with the mode still off (it is how the owner checks
  /// before switching it on). Sends no bucket.
  Future<String?> testConnection(PersonalServerConfig cfg) async {
    if (validatePersonalServerUrl(cfg.baseUrl) != null) return 'bad_url';
    if (!cfg.hasToken) return 'no_token';
    final client = _httpClient();
    try {
      return await PersonalServerClient(cfg, client).probe();
    } finally {
      client.close();
    }
  }
}

class _Budget {
  int uploads = 0;
  int bytes = 0;
  bool get exhausted =>
      uploads >= kPersonalServerMaxUploadsPerPass ||
      bytes >= kPersonalServerMaxUploadBytesPerPass;
  void spend(int n) {
    uploads++;
    bytes += n;
  }
}
