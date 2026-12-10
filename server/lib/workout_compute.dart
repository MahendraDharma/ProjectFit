// workout_compute.dart — the server half of "compute on the owner's server".
//
// Decodes one day's workout-detection input (wire format v1, see WIRE.md),
// runs EXACTLY the analytics the app runs (`AutoWorkoutDetector` with the
// `coarseSportClassifier`, packages/analytics), and returns the bouts in the
// row shape the app persists to `workout_suggestions`. Pure: no I/O, no clock.

import 'dart:convert';
import 'dart:io' show gzip;

import 'package:projectfit_analytics/onehz.dart' as ana;

/// Bump when the server's output for the same input can change.
const int kWorkoutComputeVersion = 1;

class WireError implements Exception {
  final String code;
  const WireError(this.code);
  @override
  String toString() => 'WireError($code)';
}

/// One decoded request.
class WorkoutInput {
  final int rhr;
  final int hrMax;
  final double stepFactor;
  final List<(int, int)> saved;
  final List<int> hrTs, hrBpm;
  final List<int> mTs;
  final List<double> mx, my, mz;
  final List<int> sTs;
  final List<int> sTicks;
  WorkoutInput({
    required this.rhr,
    required this.hrMax,
    required this.stepFactor,
    required this.saved,
    required this.hrTs,
    required this.hrBpm,
    required this.mTs,
    required this.mx,
    required this.my,
    required this.mz,
    required this.sTs,
    required this.sTicks,
  });
}

/// Upper bound on samples per stream: two days of seconds is already more
/// than one day can hold.
const int _maxSamples = 2 * 86400 + 7200;

List<int> _ints(Object? v, String code) {
  if (v is! List) throw WireError(code);
  if (v.length > _maxSamples) throw WireError('$code:too_long');
  return [
    for (final x in v)
      if (x is int) x else throw WireError(code),
  ];
}

/// Delta-decoded timestamps: `t0 + cumulative sum`.
List<int> _ts(int t0, Object? dts, String code) {
  final d = _ints(dts, code);
  final out = List<int>.filled(d.length, 0);
  var t = t0;
  for (var i = 0; i < d.length; i++) {
    if (d[i] < 0) throw WireError('$code:not_sorted');
    t += d[i];
    out[i] = t;
  }
  return out;
}

/// Parse a gzip-compressed v1 body. Throws [WireError] on anything malformed.
WorkoutInput decodeWorkoutInput(List<int> gz) {
  final Object? j;
  try {
    j = jsonDecode(utf8.decode(gzip.decode(gz)));
  } catch (_) {
    throw const WireError('bad_body');
  }
  if (j is! Map) throw const WireError('bad_body');
  if (j['v'] != 1) throw const WireError('bad_version');
  final rhr = j['rhr'], hrMax = j['hr_max'], t0 = j['t0'];
  if (rhr is! int || hrMax is! int || t0 is! int) {
    throw const WireError('bad_fields');
  }
  if (rhr < 25 || rhr > 130 || hrMax <= rhr || hrMax > 250) {
    throw const WireError('bad_range');
  }
  final sf = j['step_factor'];
  final stepFactor = sf == null ? 1.0 : (sf is num ? sf.toDouble() : -1.0);
  if (stepFactor <= 0 || stepFactor > 5) throw const WireError('bad_step_factor');
  final savedRaw = j['saved'] ?? const [];
  if (savedRaw is! List) throw const WireError('bad_saved');
  final saved = <(int, int)>[];
  for (final s in savedRaw) {
    if (s is! List || s.length != 2 || s[0] is! int || s[1] is! int) {
      throw const WireError('bad_saved');
    }
    saved.add((s[0] as int, s[1] as int));
  }
  final hrTs = _ts(t0, j['hr_dt'], 'bad_hr');
  final hrBpm = _ints(j['hr'], 'bad_hr');
  final mTs = _ts(t0, j['m_dt'] ?? const [], 'bad_motion');
  List<double> milli(Object? v) =>
      [for (final x in _ints(v ?? const [], 'bad_motion')) x / 1000.0];
  final mx = milli(j['mx']), my = milli(j['my']), mz = milli(j['mz']);
  final sTs = _ts(t0, j['s_dt'] ?? const [], 'bad_steps');
  final sTicks = _ints(j['s'] ?? const [], 'bad_steps');
  if (hrTs.length != hrBpm.length ||
      mTs.length != mx.length ||
      mTs.length != my.length ||
      mTs.length != mz.length ||
      sTs.length != sTicks.length) {
    throw const WireError('length_mismatch');
  }
  return WorkoutInput(
    rhr: rhr, hrMax: hrMax, stepFactor: stepFactor, saved: saved,
    hrTs: hrTs, hrBpm: hrBpm, mTs: mTs, mx: mx, my: my, mz: mz,
    sTs: sTs, sTicks: sTicks,
  );
}

/// Run the detector. The result map is what the server stores and returns.
Map<String, Object?> computeWorkouts(WorkoutInput inp) {
  final funnel = ana.DetectionFunnel();
  final motion = ana.AutoWorkoutDetector.motionPoints(inp.mTs, inp.mx, inp.my, inp.mz);
  final steps = [
    for (var i = 0; i < inp.sTs.length; i++)
      ana.StepPoint(inp.sTs[i], inp.sTicks[i] * inp.stepFactor),
  ];
  final bouts = inp.hrTs.length < 60
      ? const <ana.DetectedWorkout>[]
      : (ana.autoDetectWorkouts(
            hrTs: inp.hrTs,
            hrBpm: inp.hrBpm,
            restingBpm: inp.rhr,
            maxBpm: inp.hrMax,
            motion: motion,
            steps: steps,
            savedSpans: [
              for (final s in inp.saved) ana.SavedWorkoutSpan(s.$1, s.$2),
            ],
            classify: ana.coarseSportClassifier,
            funnel: funnel,
          ).value ??
          const <ana.DetectedWorkout>[]);
  return {
    'v': 1,
    'compute_version': kWorkoutComputeVersion,
    'bouts': [
      for (final b in bouts)
        {
          'start_ts': b.startSec,
          'end_ts': b.endSec,
          'avg_bpm': b.avgBpm,
          'peak_bpm': b.peakBpm,
          'duration_min': b.durationMin,
          'sport': b.sport,
        },
    ],
    'funnel': funnel.toJson(),
  };
}
