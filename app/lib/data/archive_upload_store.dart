// Per-bucket state for Personal Server Mode (owner-only, opt-in; see
// lib/sync/personal_server.dart and docs/ARCHITECTURE.md §7).
//
// ONE ROW PER BUCKET THE SERVER HAS ACKNOWLEDGED. A bucket is
//   * `substrate` — one `substrate_archive` row, key = its `utc_day`;
//   * `raw`       — every `raw_archive` row of one device whose `captured_at`
//                   falls on one UTC day, key = `captured_at ~/ 86400000`
//                   (receipt time: the only time every archived frame has, and
//                   one that never moves, so an old raw day never grows).
//
// No row = never acknowledged. `pruned_at` set = the local copy was deleted
// after the server's copy was re-verified, so the bucket now lives only on the
// server and is fetched back on demand.
//
// DB-only: no network, no settings. LocalDb owns the DDL call (schema v61) and
// the user-delete hook ([markUserDelete]) runs inside its delete transaction.

import 'dart:convert';

import 'package:sqflite/sqflite.dart';

abstract final class ArchiveUploadStore {
  static const String table = 'archive_upload';

  static const String kindSubstrate = 'substrate';
  static const String kindRaw = 'raw';

  /// Columns:
  ///  * `sha256` / `bytes` — what the server ACKed (read back from its disk).
  ///  * `acked_at` / `pruned_at` / `fetched_at` — epoch ms.
  ///  * `src_version` — the local bucket's identity at ACK time, so a pass can
  ///    tell "changed since upload" without re-hashing: substrate
  ///    `updated_at|fingerprint`, raw `rows|hex_chars|max_captured_at`.
  ///  * `day_sig` — raw only: the whole UTC day's `rows|max_captured_at`
  ///    across devices, read off the captured_at index without touching rows.
  ///  * `meta_json` — substrate only: every `substrate_archive` column but the
  ///    blob, so a fetched-back blob is re-inserted losslessly.
  ///  * `pending_delete` — substrate only: JSON `[[start, end], ...]` windows
  ///    the user deleted ("delete this day") that the server copy may still
  ///    hold. Never fetched back for reading while set.
  static Future<void> create(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS $table (
        kind           TEXT    NOT NULL,
        device_id      TEXT    NOT NULL,
        bucket_key     INTEGER NOT NULL,
        sha256         TEXT    NOT NULL,
        bytes          INTEGER NOT NULL,
        acked_at       INTEGER,
        pruned_at      INTEGER,
        fetched_at     INTEGER,
        src_version    TEXT,
        day_sig        TEXT,
        meta_json      TEXT,
        pending_delete TEXT,
        PRIMARY KEY (kind, device_id, bucket_key)
      )
    ''');
  }

  /// Whether [db] has the table (a DB mid-ladder, or a day-export copy, may
  /// not). Every reader outside the pass checks this and treats "no table" as
  /// "nothing pruned".
  static Future<bool> exists(DatabaseExecutor db) async => (await db.rawQuery(
    "SELECT 1 FROM sqlite_master WHERE type='table' AND name=?",
    [table],
  )).isNotEmpty;

  /// "Delete this day" ran over [windows] (half-open `rec_ts` seconds): every
  /// substrate bucket the server may hold for them is marked, so the next pass
  /// removes those seconds from the server copy too (fetch, cut, re-upload, or
  /// DELETE when nothing is left). Runs on the caller's transaction; no-op
  /// when Personal Server Mode was never used (no table, no rows).
  static Future<int> markUserDelete(
    DatabaseExecutor txn,
    List<(int, int)> windows,
  ) async {
    if (windows.isEmpty || !await exists(txn)) return 0;
    var marked = 0;
    for (final (start, end) in windows) {
      final rows = await txn.query(
        table,
        columns: ['device_id', 'bucket_key', 'pending_delete'],
        where: 'kind = ? AND bucket_key >= ? AND bucket_key <= ?',
        whereArgs: [kindSubstrate, start ~/ 86400, (end - 1) ~/ 86400],
      );
      for (final r in rows) {
        final prev = parseWindows(r['pending_delete'] as String?);
        await txn.update(
          table,
          {
            'pending_delete': jsonEncode([
              for (final w in [...prev, (start, end)]) [w.$1, w.$2],
            ]),
          },
          where: 'kind = ? AND device_id = ? AND bucket_key = ?',
          whereArgs: [kindSubstrate, r['device_id'], r['bucket_key']],
        );
        marked++;
      }
    }
    return marked;
  }

  /// `[[start, end], ...]` → windows; anything malformed is dropped (the
  /// caller then still re-applies whatever parsed — never widens).
  static List<(int, int)> parseWindows(String? json) {
    if (json == null || json.isEmpty) return const [];
    try {
      return [
        for (final w in jsonDecode(json) as List)
          if (w is List && w.length == 2 && w[0] is int && w[1] is int)
            (w[0] as int, w[1] as int),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// `{uploaded, pruned, pending_delete}` counts for the settings screen.
  static Future<Map<String, int>> counts(DatabaseExecutor db) async {
    if (!await exists(db)) {
      return {'uploaded': 0, 'pruned': 0, 'pending_delete': 0};
    }
    final r = (await db.rawQuery(
      'SELECT '
      'COALESCE(SUM(acked_at IS NOT NULL), 0) AS uploaded, '
      'COALESCE(SUM(pruned_at IS NOT NULL), 0) AS pruned, '
      'COALESCE(SUM(pending_delete IS NOT NULL), 0) AS pending '
      'FROM $table',
    )).first;
    int n(Object? v) => (v as num?)?.toInt() ?? 0;
    return {
      'uploaded': n(r['uploaded']),
      'pruned': n(r['pruned']),
      'pending_delete': n(r['pending']),
    };
  }
}
