// http_app.dart — the compute service's HTTP surface.
//
// Mounted by `tailscale serve`/Funnel under `<personal server base>/v1/compute`
// (the mount prefix is stripped, so paths here start at `/`). Rules, the same
// as the archive server's (docs/ARCHITECTURE.md §7.1):
//  * listens on 127.0.0.1 only; reached through Tailscale (TLS);
//  * every route but GET /health needs `Authorization: Bearer <token>`, checked
//    against SHA-256 hashes in the archive server's own tokens file;
//  * writes are atomic (temp → flush → rename);
//  * logs carry a route, a status and a duration — never a device id, a day,
//    a token or any byte of a body.
//
// Routes:
//   GET  /health                          → {"ok": true, "service": "compute", ...}
//   POST /workouts/<device>/<day>         body = gzip JSON v1 (WIRE.md)
//                                         → the computed result (also stored)
//   GET  /workouts/<device>/<day>         → the last stored result / 404

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart' show sha256;

import 'workout_compute.dart';

/// Largest accepted body (gzip). A full day at 1 Hz delta-encodes to well
/// under 1 MB compressed.
const int kMaxBodyBytes = 8 * 1024 * 1024;

final RegExp _device = RegExp(r'^d_[A-Za-z0-9_.:-]{0,80}$');
final RegExp _day = RegExp(r'^\d{4}-\d{2}-\d{2}$');

class ComputeApp {
  ComputeApp({required this.dataDir, required this.tokenHashes, this.log});

  /// Root for stored inputs and results (created with mode 0700 by the caller).
  final Directory dataDir;

  /// Lower-case hex SHA-256 of every accepted bearer token.
  final Set<String> tokenHashes;
  final void Function(String line)? log;

  /// Reads `name:hexdigest` lines; blank lines and `#` comments are skipped.
  static Set<String> loadTokenHashes(File f) => {
        for (final line in f.readAsLinesSync())
          if (line.trim().isNotEmpty && !line.trim().startsWith('#'))
            line.split(':').last.trim().toLowerCase(),
      };

  bool _authorized(HttpRequest r) {
    final h = r.headers.value(HttpHeaders.authorizationHeader);
    if (h == null || !h.startsWith('Bearer ')) return false;
    final got = sha256.convert(utf8.encode(h.substring(7).trim())).toString();
    var ok = false;
    for (final want in tokenHashes) {
      ok |= _constEq(got, want);
    }
    return ok;
  }

  static bool _constEq(String a, String b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return d == 0;
  }

  Future<void> handle(HttpRequest r) async {
    final sw = Stopwatch()..start();
    var route = 'unknown';
    try {
      final seg = r.uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (r.method == 'GET' && seg.length == 1 && seg[0] == 'health') {
        route = 'health';
        return _json(r, 200, {
          'ok': true,
          'service': 'compute',
          'compute_version': kWorkoutComputeVersion,
        });
      }
      if (seg.length == 3 && seg[0] == 'workouts') {
        route = 'workouts_${r.method.toLowerCase()}';
        if (!_authorized(r)) return _json(r, 401, {'error': 'unauthorized'});
        final device = seg[1], day = seg[2];
        if (!_device.hasMatch(device) || !_day.hasMatch(day)) {
          return _json(r, 400, {'error': 'bad_path'});
        }
        final dir = Directory('${dataDir.path}/workouts/$device');
        final result = File('${dir.path}/$day.json');
        if (r.method == 'GET') {
          if (!result.existsSync()) return _json(r, 404, {'error': 'not_found'});
          return _raw(r, 200, result.readAsBytesSync());
        }
        if (r.method == 'POST') {
          final body = await _readBody(r);
          if (body == null) return _json(r, 413, {'error': 'too_large'});
          final Map<String, Object?> out;
          try {
            out = computeWorkouts(decodeWorkoutInput(body));
          } on WireError catch (e) {
            return _json(r, 400, {'error': e.code});
          }
          final bytes = utf8.encode(jsonEncode(out));
          dir.createSync(recursive: true);
          _atomicWrite(File('${dir.path}/$day.in.json.gz'), body);
          _atomicWrite(result, bytes);
          return _raw(r, 200, bytes);
        }
        return _json(r, 405, {'error': 'method'});
      }
      return _json(r, 404, {'error': 'not_found'});
    } catch (_) {
      route = '$route!';
      try {
        await _json(r, 500, {'error': 'internal'});
      } catch (_) {}
    } finally {
      log?.call('$route ${r.response.statusCode} ${sw.elapsedMilliseconds}ms');
    }
  }

  static Future<List<int>?> _readBody(HttpRequest r) async {
    final b = BytesBuilder(copy: false);
    await for (final chunk in r) {
      b.add(chunk);
      if (b.length > kMaxBodyBytes) return null;
    }
    return b.takeBytes();
  }

  static void _atomicWrite(File f, List<int> bytes) {
    final tmp = File('${f.path}.tmp');
    final raf = tmp.openSync(mode: FileMode.write);
    try {
      raf.writeFromSync(bytes);
      raf.flushSync();
    } finally {
      raf.closeSync();
    }
    tmp.renameSync(f.path);
  }

  static Future<void> _json(HttpRequest r, int status, Object body) =>
      _raw(r, status, utf8.encode(jsonEncode(body)));

  static Future<void> _raw(HttpRequest r, int status, List<int> bytes) async {
    r.response.statusCode = status;
    r.response.headers.contentType = ContentType.json;
    r.response.headers.set('Cache-Control', 'no-store');
    r.response.add(bytes);
    await r.response.close();
  }
}
