// THE PRIMARY SOURCE OF DISPLAYED DAY VALUES (Garmin phase C, owner decision
// December 2026): WHOOP, Garmin, or the average of the two, for every day
// value a screen shows, scores included ("Semua termasuk skor").
//
// A READ-SIDE RESOLUTION, NEVER A COMPUTE. Nothing here is stored: the band's
// `day_result` / `metric_series`, the Garmin lane's `lane_day_result` /
// `lane_metric_series` and the watch's own observations stay exactly as their
// writers left them, `kAlgoVersion` and `kGarminLaneVersion` do not move, and
// switching the choice back and forth re-derives nothing. The repository
// (`local_repository_impl.dart`) runs the payload it was about to serve
// through the functions below, and only when the choice is not WHOOP and the
// day has a Garmin side at all; otherwise the payload is returned untouched,
// the same object, byte for byte.
//
// THE RULES (also in docs/ARCHITECTURE.md §4.3):
//  * The Garmin side of a metric is OUR value derived from the watch's heart
//    rate (`garmin_ours`, the Garmin lane) when there is one, else the watch's
//    OWN number (`garmin_device`). Ours wins because it is computed the same
//    way as the band's figure; the watch's number is a different algorithm.
//  * WHOOP: the band's value, as before. Garmin never fills a WHOOP gap here.
//  * Garmin: the Garmin side; where Garmin has nothing, the band's value,
//    labelled "no Garmin value" (never passed off as Garmin's).
//  * Average: where both sides have a value, their arithmetic mean
//    ([kCombineRules]: rounded for counts, heart rates and minutes; plain for
//    scores, percentages, HRV, strain). Where one side is missing, that side's
//    value alone, labelled as a fallback, never as an average.
//  * Never averaged (Average shows the band's value, labelled "not
//    averaged"): `max_hr_used`, the ceiling the zones were cut at. A mean of
//    two ceilings is a third one neither device's zones were built on. Sleep
//    stage minutes, hypnograms, sleep/wake timestamps and HR zone bars are not
//    routed through here at all: they stay the band's night in every mode
//    (the Garmin lane stages nothing, and a mean timestamp is not a moment
//    anybody was asleep).
//
// Every value this touches carries a `source` map ([ResolvedValue.toJson])
// that the screens draw as a tag (`ui2/source_tag.dart`), exports write as
// text ([sourceTagText]), and the coach receives with the number.

import 'package:flutter/foundation.dart';

import '../state/prefs.dart';
import 'source_values.dart';

/// Where displayed day values come from.
enum PrimarySource { whoop, garmin, average }

PrimarySource parsePrimarySource(String? s) => switch (s) {
      'garmin' => PrimarySource.garmin,
      'average' => PrimarySource.average,
      _ => PrimarySource.whoop,
    };

/// The persisted choice. WHOOP until the owner picks otherwise.
class PrimarySourceSetting {
  PrimarySourceSetting._();

  static const String prefsKey = Prefs.primarySource;

  /// Ticks when the choice changes, so a screen that is not on the derive
  /// revision path can re-read.
  static final ValueNotifier<PrimarySource> changes =
      ValueNotifier<PrimarySource>(PrimarySource.whoop);

  /// The saved choice (WHOOP when nothing is saved or storage is not loaded).
  static PrimarySource get current =>
      parsePrimarySource(Prefs.getString(prefsKey, PrimarySource.whoop.name));

  static void set(PrimarySource s) {
    Prefs.setString(prefsKey, s.name);
    changes.value = s;
  }
}

/// Where one displayed value came from.
enum ValueOrigin { band, garminOurs, garminDevice, average }

/// How Average combines a metric whose two sides both have a value.
enum CombineRule {
  /// Arithmetic mean, unrounded (scores, percentages, HRV, strain).
  mean,

  /// Arithmetic mean rounded to a whole number (counts, bpm, minutes, kcal).
  meanRounded,

  /// Not averaged: the band's value (see the header).
  band,
}

/// Per metric ([kSourceMetrics] keys). A metric not listed is averaged with
/// [CombineRule.mean]: every row of [kSourceMetrics] is a number on the same
/// scale on both sides, which is why that table keeps different quantities in
/// different rows.
const Map<String, CombineRule> kCombineRules = {
  'readiness': CombineRule.mean,
  'strain': CombineRule.mean,
  'stress': CombineRule.mean,
  'rmssd': CombineRule.mean,
  'trimp': CombineRule.mean,
  'dip_pct': CombineRule.mean,
  'spo2': CombineRule.mean,
  'resp_rate': CombineRule.mean,
  'skin_temp_z': CombineRule.mean,
  'rhr': CombineRule.meanRounded,
  'sleeping_hr_nadir': CombineRule.meanRounded,
  'waking_hr': CombineRule.meanRounded,
  'tst_min': CombineRule.meanRounded,
  'calories': CombineRule.meanRounded,
  'calories_total': CombineRule.meanRounded,
  'steps': CombineRule.meanRounded,
  'max_hr_used': CombineRule.band,
  // The Garmin-style scores computed on read ([resolveOnReadScore]).
  'body_battery': CombineRule.mean,
  'all_day_stress': CombineRule.mean,
};

/// One resolved value and everything its label needs.
class ResolvedValue {
  final num value;
  final ValueOrigin origin;
  final PrimarySource mode;

  /// The side the mode asked for (Garmin, or one of the two for Average) had
  /// nothing, so this is the other side's value.
  final bool fallback;

  /// Average mode on a metric that is never averaged ([CombineRule.band]).
  final bool notAveraged;

  /// What each side had (null when it had nothing), and what kind the Garmin
  /// side was.
  final num? band;
  final num? garmin;
  final SourceKind? garminKind;

  const ResolvedValue(
    this.value,
    this.origin,
    this.mode, {
    this.fallback = false,
    this.notAveraged = false,
    this.band,
    this.garmin,
    this.garminKind,
  });

  /// The map every touched value carries as `source`; `tag` is the
  /// plain-text label ([sourceTagText]) for readers with no localization
  /// (the coach, exports).
  Map<String, Object?> toJson() {
    final m = <String, Object?>{
      'value': value,
      'mode': mode.name,
      'origin': origin.name,
      'fallback': fallback,
      if (notAveraged) 'not_averaged': true,
      'band': band,
      'garmin': garmin,
      'garmin_kind': garminKind?.name,
    };
    m['tag'] = sourceTagText(m);
    return m;
  }
}

/// Resolve one metric. [band] is the band's value as the screen would show
/// it (the headline pin included); the Garmin side is [garminOurs], else
/// [garminDevice]. Null when the mode has nothing to show: WHOOP with no band
/// value, or no side at all.
ResolvedValue? resolveSides(
  String metric, {
  required PrimarySource mode,
  num? band,
  SourcedValue? garminOurs,
  SourcedValue? garminDevice,
}) {
  final b = band != null && band.isFinite ? band : null;
  final g = garminOurs ?? garminDevice;
  final gOrigin =
      garminOurs != null ? ValueOrigin.garminOurs : ValueOrigin.garminDevice;
  final gv = g?.value;
  final gKind = g?.kind;
  ResolvedValue bandOnly({bool fallback = false, bool notAveraged = false}) =>
      ResolvedValue(b!, ValueOrigin.band, mode,
          fallback: fallback,
          notAveraged: notAveraged,
          band: b,
          garmin: gv,
          garminKind: gKind);
  ResolvedValue garminOnly({bool fallback = false}) => ResolvedValue(
      gv!, gOrigin, mode,
      fallback: fallback, band: b, garmin: gv, garminKind: gKind);

  switch (mode) {
    case PrimarySource.whoop:
      return b == null ? null : bandOnly();
    case PrimarySource.garmin:
      if (gv != null) return garminOnly();
      return b == null ? null : bandOnly(fallback: true);
    case PrimarySource.average:
      if (b != null && gv != null) {
        final rule = kCombineRules[metric] ?? CombineRule.mean;
        if (rule == CombineRule.band) return bandOnly(notAveraged: true);
        final mean = (b + gv) / 2;
        return ResolvedValue(
            rule == CombineRule.meanRounded ? mean.round() : mean,
            ValueOrigin.average,
            mode,
            band: b,
            garmin: gv,
            garminKind: gKind);
      }
      if (b != null) return bandOnly(fallback: true);
      if (gv != null) return garminOnly(fallback: true);
      return null;
  }
}

/// [resolveSides] for one [DaySources] row, with [band] standing in for the
/// row's band side when given (the displayed value).
ResolvedValue? resolveRow(DaySources day, String metric, PrimarySource mode,
    {num? band, bool useRowBand = true}) {
  final row = day.rows[metric];
  return resolveSides(metric,
      mode: mode,
      band: band ?? (useRowBand ? row?.band?.value : null),
      garminOurs: row?.garminOurs,
      garminDevice: row?.garminDevice);
}

/// The plain-text tag for a `source` map: what exports and the coach write
/// beside a number. Screens use the localized `sourceTagLabel` instead.
String sourceTagText(Map<String, Object?>? source) {
  if (source == null) return '';
  final origin = source['origin'];
  final fallback = source['fallback'] == true;
  if (source['not_averaged'] == true) return 'WHOOP (not averaged)';
  if (source['no_counterpart'] == true) return 'WHOOP (no Garmin equivalent)';
  switch (origin) {
    case 'average':
      return 'Average (WHOOP + Garmin)';
    case 'band':
      return fallback ? 'WHOOP (no Garmin value)' : 'WHOOP';
    case 'garminOurs':
      return fallback ? 'Garmin (no WHOOP value)' : 'Garmin';
    case 'garminDevice':
      return fallback ? 'Garmin watch (no WHOOP value)' : 'Garmin watch';
  }
  return '';
}

// ── the Garmin-style scores computed on read ────────────────────────────────
//
// `ui2/screens/garmin_style.dart` computes all-day stress, Body Battery and a
// Sleep Score on read from the band's stored data. They are not rows of
// [kSourceMetrics] (nothing stores them), so the choice is applied where they
// are shown, with the same rules and labels:
//  * Body Battery: ours (from the band) against the watch's own Body Battery
//    (`body_battery` observation: the day's last level, `source_values.dart`).
//  * All-day stress: our day average against the watch's own stress level
//    (`stress_level` observation: the mean of the day's samples). Same 0-100
//    scale and name, different algorithms, exactly like the `stress` row.
//  * Sleep Score: the watch sends none (Connect IQ gives third-party apps no
//    sleep score or stages, docs/GARMIN_BRIDGE.md), so in Garmin and Average
//    mode it stays WHOOP's and says so ([noCounterpartSource]).
// The curves, minutes and components on those cards stay ours; only the
// headline number is resolved, and a card whose headline is not WHOOP's says
// that the chart below it is.

/// [resolveSides] for an on-read score: [ours] is ProjectFit's value from the
/// band, [watch] the watch's own number for the same day. Null in WHOOP mode
/// (nothing is labelled there, as everywhere else) and when neither side has
/// a value.
ResolvedValue? resolveOnReadScore(
  String metric, {
  required PrimarySource mode,
  num? ours,
  num? watch,
}) {
  if (mode == PrimarySource.whoop) return null;
  return resolveSides(metric,
      mode: mode,
      band: ours,
      garminDevice: watch == null || !watch.isFinite
          ? null
          : SourcedValue(
              value: watch, source: 'garmin', kind: SourceKind.device));
}

/// The `source` map for a value that has no Garmin counterpart at all (the
/// Sleep Score): WHOOP's, labelled as such in Garmin and Average mode. Null
/// in WHOOP mode.
Map<String, Object?>? noCounterpartSource(num value, PrimarySource mode) {
  if (mode == PrimarySource.whoop) return null;
  final m = <String, Object?>{
    'value': value,
    'mode': mode.name,
    'origin': ValueOrigin.band.name,
    'fallback': false,
    'no_counterpart': true,
  };
  m['tag'] = sourceTagText(m);
  return m;
}

// ── payload overlays ─────────────────────────────────────────────────────────

/// A metric envelope (`{value, confidence, tier, ...}`) carrying [r]: the
/// value replaced, a `source` added. An envelope that was absent gains the
/// value with the confidence a present bare metric has (0.8) and loses its
/// absence note, which explained an absence that is no longer shown.
Map<String, dynamic> withResolved(Object? env, ResolvedValue r,
    {num Function(num)? shape}) {
  final m = env is Map
      ? Map<String, dynamic>.from(env)
      : <String, dynamic>{'tier': 'ESTIMATE', 'inputs_used': const []};
  final had = m['value'] is num;
  m['value'] = shape == null ? r.value : shape(r.value);
  if (!had) {
    m['confidence'] = 0.8;
    m.remove('note');
  }
  m['source'] = r.toJson();
  return m;
}

num _round(num v) => v.round();
num _oneDp(num v) => double.parse(v.toStringAsFixed(1));

/// `getToday()`'s payload with the choice applied. [overnight] is the day the
/// overnight block was read from (readiness, resting HR, sleep time, HRV,
/// breathing, stress), [activity] today's own day (strain, energy, steps);
/// pass [DaySources.empty] for a side the payload is not showing. Returns
/// [today] itself when [mode] is WHOOP or neither day has a Garmin side.
Map<String, dynamic> applySourceChoiceToToday(
  Map<String, dynamic> today, {
  required PrimarySource mode,
  required DaySources overnight,
  required DaySources activity,
}) {
  if (mode == PrimarySource.whoop) return today;
  if (!overnight.garminDay && !activity.garminDay) return today;
  final out = Map<String, dynamic>.from(today);
  final daily = today['daily'] is Map
      ? Map<String, dynamic>.from(today['daily'] as Map)
      : <String, dynamic>{};
  var touched = false;

  num? shown(Object? env) {
    final v = env is Map ? env['value'] : env;
    return v is num && v.isFinite ? v : null;
  }

  ResolvedValue? res(DaySources day, String metric, Object? env) =>
      resolveRow(day, metric, mode,
          band: day.bandDay ? shown(env) : null, useRowBand: false);

  void daySlot(DaySources day, String key, String metric,
      {num Function(num)? shape}) {
    final r = res(day, metric, daily[key]);
    if (r == null) return;
    daily[key] = withResolved(daily[key], r, shape: shape);
    touched = true;
  }

  if (overnight.garminDay) {
    final r = res(overnight, 'readiness', daily['readiness']);
    if (r != null) {
      daily['readiness'] = withResolved(daily['readiness'], r);
      daily['recovery'] = withResolved(daily['recovery'], r);
      touched = true;
    }
    daySlot(overnight, 'resting_hr', 'rhr', shape: _round);
    final sleep = today['sleep'];
    if (sleep is Map) {
      final s = Map<String, dynamic>.from(sleep);
      final r = res(overnight, 'tst_min', s['duration_min']);
      // An empty sleep block is a night with no sleep time at all: Garmin's
      // window alone does not get to invent its need/efficiency siblings.
      if (r != null && s.isNotEmpty) {
        s['duration_min'] = withResolved(s['duration_min'], r, shape: _round);
        out['sleep'] = s;
        touched = true;
      }
    }
    // Blocks with more than a value in them are only re-valued when they
    // exist: a Garmin number does not conjure up the rest of the block.
    final hrv = today['hrv'];
    if (hrv is Map) {
      final r = res(overnight, 'rmssd', hrv['rmssd']);
      if (r != null) {
        out['hrv'] = {...hrv, 'rmssd': r.value, 'source': r.toJson()};
        touched = true;
      }
    }
    final resp = today['resp'];
    if (resp is Map) {
      final r = res(overnight, 'resp_rate', resp['value']);
      if (r != null) {
        out['resp'] = withResolved(resp, r, shape: _oneDp);
        touched = true;
      }
    }
    final stress = today['stress'];
    if (stress is Map && stress['score'] is num) {
      final r = res(overnight, 'stress', stress['score']);
      if (r != null) {
        out['stress'] = {...stress, 'score': r.value, 'source': r.toJson()};
        touched = true;
      }
    }
  }
  if (activity.garminDay) {
    daySlot(activity, 'strain', 'strain');
    daySlot(activity, 'calories', 'calories', shape: _round);
    daySlot(activity, 'calories_total', 'calories_total', shape: _round);
    daySlot(activity, 'steps', 'steps', shape: _round);
  }
  if (!touched) return today;
  out['daily'] = daily;
  out['source_choice'] = {'mode': mode.name};
  return out;
}

/// A day getter's bare-scalar payload with the choice applied: each
/// `displayKey: metric` of [keys] re-valued (rounded when in [rounded]) and
/// its `source` map put under `sources[displayKey]`; each `outKey: metric` of
/// [extras] resolved into `sources[outKey]` only (a figure the payload does
/// not carry, its band side read off the row). A re-valued figure that was
/// absent loses its `absent` entry (and the headline `note` when it is
/// [headlineKey]). Returns [m] itself when nothing applies.
Map<String, dynamic> applySourceChoiceToScalars(
  Map<String, dynamic> m, {
  required PrimarySource mode,
  required DaySources day,
  required Map<String, String> keys,
  Set<String> rounded = const {},
  Map<String, String> extras = const {},
  String? headlineKey,
}) {
  if (mode == PrimarySource.whoop || !day.garminDay || m.isEmpty) return m;
  final out = Map<String, dynamic>.from(m);
  final sources = <String, Object?>{};
  for (final MapEntry(key: k, value: metric) in keys.entries) {
    final shown = m[k];
    final r = resolveRow(day, metric, mode,
        band: day.bandDay && shown is num ? shown : null, useRowBand: false);
    if (r == null) continue;
    out[k] = rounded.contains(k) ? r.value.round() : r.value;
    sources[k] = r.toJson();
    if (shown == null) {
      final absent = out['absent'];
      if (absent is Map && absent.containsKey(k)) {
        out['absent'] = Map<String, dynamic>.from(absent)..remove(k);
      }
      if (k == headlineKey) out['note'] = null;
    }
  }
  for (final MapEntry(key: k, value: metric) in extras.entries) {
    final r = resolveRow(day, metric, mode, useRowBand: day.bandDay);
    if (r == null) continue;
    sources[k] = (r.toJson()
      ..['value'] = rounded.contains(k) ? r.value.round() : r.value);
  }
  if (sources.isEmpty) return m;
  out['sources'] = sources;
  out['source_choice'] = {'mode': mode.name};
  return out;
}

/// A trend's points (`[{t, v}]`, one per day at [epochOf] of the date) with
/// the choice applied over [garmin] (`date -> the Garmin lane's value`, ours
/// only: the watch's own numbers are not a stored daily series). Each point a
/// Garmin value touched carries `src` (a [ValueOrigin] name) and `fallback`
/// where the mode's side was missing; days only Garmin has are added in
/// Garmin and Average modes. Returns null when nothing changes.
({List<Map<String, dynamic>> points, Map<String, int> counts})?
    mergeChartPoints(
  List<Object?> points, {
  required PrimarySource mode,
  required String metric,
  required Map<String, num> garmin,
  required int Function(String date) epochOf,
}) {
  if (mode == PrimarySource.whoop || garmin.isEmpty) return null;
  final byT = <int, Map<String, dynamic>>{};
  final order = <int>[];
  for (final p in points) {
    if (p is! Map || p['t'] is! num) continue;
    final t = (p['t'] as num).toInt();
    byT[t] = Map<String, dynamic>.from(p);
    order.add(t);
  }
  final counts = <String, int>{
    for (final o in ValueOrigin.values) o.name: 0,
    'fallback': 0,
  };
  final garminT = {
    for (final e in garmin.entries) epochOf(e.key): e.value,
  };
  for (final t in {...order, ...garminT.keys}) {
    final p = byT[t];
    final bandV = p?['v'] is num ? p!['v'] as num : null;
    final g = garminT[t];
    final r = resolveSides(metric,
        mode: mode,
        band: bandV,
        garminOurs: g == null
            ? null
            : SourcedValue(
                value: g, source: 'garmin', kind: SourceKind.ours));
    if (r == null) continue;
    final q = p ?? <String, dynamic>{'t': t};
    q['v'] = r.value;
    q['src'] = r.origin.name;
    if (r.fallback) q['fallback'] = true;
    byT[t] = q;
    counts[r.origin.name] = counts[r.origin.name]! + 1;
    if (r.fallback) counts['fallback'] = counts['fallback']! + 1;
  }
  final ts = byT.keys.toList()..sort();
  return (points: [for (final t in ts) byT[t]!], counts: counts);
}
