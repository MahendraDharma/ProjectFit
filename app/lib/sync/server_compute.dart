// server_compute.dart — HYBRID "compute on the owner's server" (phase 1:
// workout detection). OWNER-ONLY, part of Personal Server Mode.
//
// When Personal Server Mode is on (URL + token saved) and this toggle is on
// (default on), each derived day's workout-detection input is sent to the
// owner's compute service (`<base>/v1/compute`, server/ in this repository),
// which runs the SAME packages/analytics code and answers with the bouts. The
// app persists the server's bouts and only displays them. If the server is
// off, unreachable, refuses, or times out, the bouts computed on the phone
// are used, exactly as before: the phone never shows less than it would have
// without a server (owner decision 2026-12-10: hybrid).
//
// Same rules as personal_server.dart (CLAUDE.md "Health data"): nothing
// leaves the phone unless the owner configured the mode; only the configured
// `*.ts.net` base; TLS; bearer token on every request; logs and errors carry
// codes only — never a day, a device id, a URL, a token or a sample.
//
// Wire format: server/WIRE.md (v1).

import 'dart:async';
import 'dart:convert';
import 'dart:io' show gzip;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../compute/substrate.dart';
import 'personal_server.dart';

const String kServerComputePref = 'server_compute_enabled';

/// A day's request must answer within this, or the phone's own result is used.
const Duration kServerComputeTimeout = Duration(seconds: 20);

/// After a network failure, stop asking for this long.
const Duration kServerComputeBackoff = Duration(minutes: 10);

/// Encode one day's workout-detection input (wire v1). PURE.
///
/// [s] is the day's substrate; only seconds with a real reading are sent:
/// HR > 0, a plausible gravity vector, a pedometer second the counter
/// covered ([pedometer], from `counterStepsPerSecond`).
Uint8List encodeWorkoutRequest({
  required Substrate s,
  required int rhr,
  required int hrMax,
  double? stepFactor,
  required List<(int, int)> saved,
  required List<({int ts, int ticks})> pedometer,
}) {
  final t0 = s.length == 0 ? 0 : s.tsSec.first;
  final hrDt = <int>[], hr = <int>[];
  final mDt = <int>[], mx = <int>[], my = <int>[], mz = <int>[];
  var pH = t0, pM = t0;
  for (var i = 0; i < s.length; i++) {
    final t = s.tsSec[i];
    if (s.hr[i] > 0) {
      hrDt.add(t - pH);
      hr.add(s.hr[i]);
      pH = t;
    }
    if (s.accelPresentAt(i)) {
      mDt.add(t - pM);
      mx.add((s.ax[i] * 1000).round());
      my.add((s.ay[i] * 1000).round());
      mz.add((s.az[i] * 1000).round());
      pM = t;
    }
  }
  final sDt = <int>[], st = <int>[];
  var pS = t0;
  for (final p in pedometer) {
    sDt.add(p.ts - pS);
    st.add(p.ticks);
    pS = p.ts;
  }
  return Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode({
    'v': 1,
    'rhr': rhr,
    'hr_max': hrMax,
    'step_factor': stepFactor,
    'saved': [for (final r in saved) [r.$1, r.$2]],
    't0': t0,
    'hr_dt': hrDt,
    'hr': hr,
    'm_dt': mDt,
    'mx': mx,
    'my': my,
    'mz': mz,
    's_dt': sDt,
    's': st,
  }))));
}

/// The server's bouts as `workout_suggestions` rows (the same shape and id the
/// phone's own pass builds), or null when the body is not a v1 answer. PURE.
List<Map<String, dynamic>>? parseWorkoutResponse(String body, String date) {
  try {
    final j = jsonDecode(body);
    if (j is! Map || j['v'] != 1 || j['bouts'] is! List) return null;
    final rows = <Map<String, dynamic>>[];
    for (final b in j['bouts'] as List) {
      if (b is! Map) return null;
      final s = b['start_ts'], e = b['end_ts'];
      if (s is! int || e is! int || e <= s) return null;
      rows.add({
        'id': '$date:$s',
        'date': date,
        'start_ts': s,
        'end_ts': e,
        'avg_bpm': b['avg_bpm'],
        'peak_bpm': b['peak_bpm'],
        'duration_min': b['duration_min'],
        'sport': b['sport'],
        'dismissed': 0,
      });
    }
    return rows;
  } catch (_) {
    return null;
  }
}

class ServerCompute {
  ServerCompute({
    PersonalServerSettings? settings,
    http.Client Function()? httpFactory,
    DateTime Function()? now,
  })  : _settings = settings ?? DevicePersonalServerSettings(),
        _httpFactory = httpFactory ?? http.Client.new,
        _now = now ?? DateTime.now;

  /// Null = server compute disabled in this process (tests, and anything that
  /// runs before the app wires it in `app.dart`).
  static ServerCompute? instance;

  final PersonalServerSettings _settings;
  final http.Client Function() _httpFactory;
  final DateTime Function() _now;
  DateTime? _backoffUntil;

  /// The last failure CODE (never data), for the settings screen.
  String? lastError;

  static Future<bool> isEnabled() async {
    try {
      return (await SharedPreferences.getInstance()).getBool(kServerComputePref) ?? true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> setEnabled(bool on) async =>
      (await SharedPreferences.getInstance()).setBool(kServerComputePref, on);

  /// The server's rows for [date], or null → use the phone's own result.
  /// [build] is only called once the server is known to be configured, so a
  /// phone without the mode does no encoding work at all.
  Future<List<Map<String, dynamic>>?> workoutRows({
    required String wireDevice,
    required String date,
    required Uint8List Function() build,
  }) async {
    try {
      if (_backoffUntil != null && _now().isBefore(_backoffUntil!)) return null;
      if (!await isEnabled()) return null;
      final cfg = await _settings.load();
      if (!cfg.usable) return null;
      final body = build();
      final c = _httpFactory();
      try {
        final r = await c
            .post(
              Uri.parse('${cfg.base}/v1/compute/workouts/'
                  '${Uri.encodeComponent(wireDevice)}/$date'),
              headers: {
                'Authorization': 'Bearer ${cfg.token}',
                'Content-Type': 'application/octet-stream',
              },
              body: body,
            )
            .timeout(kServerComputeTimeout);
        if (r.statusCode != 200) {
          lastError = 'http_${r.statusCode}';
          if (r.statusCode >= 500 || r.statusCode == 404) _backOff();
          return null;
        }
        final rows = parseWorkoutResponse(r.body, date);
        lastError = rows == null ? 'bad_response' : null;
        return rows;
      } finally {
        c.close();
      }
    } catch (e) {
      // Timeout, TLS, socket — the phone's own result stands.
      lastError = e is TimeoutException ? 'timeout' : 'unreachable';
      _backOff();
      if (kDebugMode) debugPrint('[server-compute] fallback: $lastError');
      return null;
    }
  }

  void _backOff() => _backoffUntil = _now().add(kServerComputeBackoff);
}
