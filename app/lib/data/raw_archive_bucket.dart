// One `raw_archive` day as a single blob, for Personal Server Mode.
//
// `raw_archive` has no stored blob of its own (it is one row per undecodable
// or banked frame), so a bucket — one device's frames received on one UTC day
// (`captured_at ~/ 86400000`) — is serialised here: gzip of UTF-8 JSON lines,
// a header line then one `[hex, counter, packet_type, rec_ts, captured_at,
// reason]` array per row, rows sorted by `hex` (the primary key's tail), so
// the same rows always produce the same text. The SHA-256 the server checks is
// taken over exactly the bytes uploaded.
//
// Lossless for every column the table has: [decode] → INSERT OR IGNORE puts
// back the same rows (the table is keyed `(device_id, hex)`).

import 'dart:convert';
import 'dart:io' show GZipCodec;
import 'dart:typed_data';

import 'package:sqflite/sqflite.dart';

abstract final class RawArchiveBucket {
  static const String format = 'pf-raw-archive';
  static const int version = 1;
  static const int _msPerDay = 86400000;
  static const int _page = 2000;

  static (int, int) dayRangeMs(int day) => (day * _msPerDay, (day + 1) * _msPerDay);

  /// One device's rows for [day], sorted by hex, paged on the primary key so
  /// no single query materialises a whole heavy day.
  static Future<List<Map<String, Object?>>> readRows(
    DatabaseExecutor ex,
    String deviceId,
    int day,
  ) async {
    final (lo, hi) = dayRangeMs(day);
    final out = <Map<String, Object?>>[];
    var after = '';
    while (true) {
      final page = await ex.rawQuery(
        'SELECT hex, counter, packet_type, rec_ts, captured_at, reason '
        'FROM raw_archive WHERE device_id = ? AND hex > ? '
        'AND captured_at >= ? AND captured_at < ? '
        'ORDER BY hex LIMIT ?',
        [deviceId, after, lo, hi, _page],
      );
      out.addAll(page);
      if (page.length < _page) break;
      after = page.last['hex'] as String;
    }
    return out;
  }

  /// `rows|hex_chars|max_captured_at` of one device's day, or null when it has
  /// no rows here. Cheap enough for a prune re-check; changes whenever a row
  /// is added (restore) or removed (thinning).
  static Future<String?> deviceVersion(
    DatabaseExecutor ex,
    String deviceId,
    int day,
  ) async {
    final (lo, hi) = dayRangeMs(day);
    final r = (await ex.rawQuery(
      'SELECT COUNT(*) AS n, COALESCE(SUM(LENGTH(hex)), 0) AS c, '
      'MAX(captured_at) AS mx FROM raw_archive '
      'WHERE device_id = ? AND captured_at >= ? AND captured_at < ?',
      [deviceId, lo, hi],
    )).first;
    final n = (r['n'] as num?)?.toInt() ?? 0;
    if (n == 0) return null;
    return '$n|${r['c']}|${r['mx']}';
  }

  /// Every UTC day before [beforeDay] that has raw rows, with its
  /// `rows|max_captured_at` signature across all devices. Grouped on the
  /// captured_at index alone (no row reads), so it stays cheap on a table
  /// that is hundreds of MB.
  static Future<List<(int day, String sig)>> daySignatures(
    DatabaseExecutor ex,
    int beforeDay,
  ) async {
    final rows = await ex.rawQuery(
      'SELECT captured_at / $_msPerDay AS d, COUNT(*) AS n, '
      'MAX(captured_at) AS mx FROM raw_archive '
      'WHERE captured_at < ? GROUP BY d ORDER BY d',
      [beforeDay * _msPerDay],
    );
    return [
      for (final r in rows)
        ((r['d'] as num).toInt(), '${r['n']}|${r['mx']}'),
    ];
  }

  /// Devices with rows on [day].
  static Future<List<String>> devicesOn(DatabaseExecutor ex, int day) async {
    final (lo, hi) = dayRangeMs(day);
    return [
      for (final r in await ex.rawQuery(
        'SELECT DISTINCT device_id FROM raw_archive '
        'WHERE captured_at >= ? AND captured_at < ? ORDER BY device_id',
        [lo, hi],
      ))
        r['device_id'] as String,
    ];
  }

  /// Pure: rows → blob. Sorts a copy by hex, so callers need not.
  static Uint8List encode(
    String deviceId,
    int day,
    List<Map<String, Object?>> rows,
  ) {
    final sorted = [...rows]
      ..sort((a, b) => (a['hex'] as String).compareTo(b['hex'] as String));
    final sb = StringBuffer()
      ..writeln(jsonEncode({
        'format': format,
        'v': version,
        'device_id': deviceId,
        'utc_day': day,
        'rows': sorted.length,
      }));
    for (final r in sorted) {
      sb.writeln(jsonEncode([
        r['hex'],
        r['counter'],
        r['packet_type'],
        r['rec_ts'],
        r['captured_at'],
        r['reason'],
      ]));
    }
    return Uint8List.fromList(
      GZipCodec(level: 6).encode(utf8.encode(sb.toString())),
    );
  }

  /// Pure: blob → rows (with `device_id`), or null when it is not a v1 bucket
  /// for exactly ([deviceId], [day]) or does not parse.
  static List<Map<String, Object?>>? decode(
    Uint8List blob,
    String deviceId,
    int day,
  ) {
    try {
      final lines = const LineSplitter().convert(
        utf8.decode(GZipCodec().decode(blob)),
      );
      if (lines.isEmpty) return null;
      final head = jsonDecode(lines.first) as Map;
      if (head['format'] != format ||
          head['v'] != version ||
          head['device_id'] != deviceId ||
          head['utc_day'] != day) {
        return null;
      }
      final out = <Map<String, Object?>>[];
      for (final line in lines.skip(1)) {
        if (line.isEmpty) continue;
        final a = jsonDecode(line) as List;
        out.add({
          'device_id': deviceId,
          'hex': a[0] as String,
          'counter': a[1] as int?,
          'packet_type': a[2] as int,
          'rec_ts': a[3] as int?,
          'captured_at': a[4] as int,
          'reason': a[5] as String,
        });
      }
      if (out.length != head['rows']) return null;
      return out;
    } catch (_) {
      return null;
    }
  }

  /// Put [rows] back (INSERT OR IGNORE: a row still present locally wins).
  static Future<int> insertRows(
    DatabaseExecutor ex,
    List<Map<String, Object?>> rows,
  ) async {
    var n = 0;
    for (final r in rows) {
      final id = await ex.insert(
        'raw_archive',
        r,
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      if (id > 0) n++;
    }
    return n;
  }

  static Future<int> deleteDay(
    DatabaseExecutor ex,
    String deviceId,
    int day,
  ) {
    final (lo, hi) = dayRangeMs(day);
    return ex.delete(
      'raw_archive',
      where: 'device_id = ? AND captured_at >= ? AND captured_at < ?',
      whereArgs: [deviceId, lo, hi],
    );
  }
}
