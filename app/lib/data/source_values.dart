// ONE DAY'S NUMBERS PER SOURCE: the band's derived value, the Garmin lane's
// derived value (`compute/garmin_lane.dart`) and the Garmin watch's own value,
// side by side, each tagged with where it came from and whether it is ours
// (computed here) or the device's. A read, never a compute: nothing here is
// averaged, filled in or derived from another number. A source with no value
// for a metric is null, never 0.
//
// For the comparison, and for the owner's choice of primary source (WHOOP /
// Garmin / average, `source_choice.dart`), which reads from this and is
// where any averaging happens. Pairs whose two sides are different quantities are kept in
// separate rows ([kSourceMetrics] says why per row), so a later average
// cannot mix them by accident.

import '../compute/garmin_lane.dart' show kGarminLane;
import '../compute/inputs/garmin_inputs.dart' show isWearableFamily, methodFamily;
import 'db.dart';
import 'series_codec.dart';

/// Computed here from the source's own data, or the device's own number.
enum SourceKind { ours, device }

/// One source's value for one metric on one day.
class SourcedValue {
  final num value;

  /// `band` (the primary band, family in [family]) or `garmin` (the
  /// Connect IQ watch).
  final String source;
  final SourceKind kind;

  /// Ours: the method family it rests on (`hr_1hz`, `hr_1min`). Device:
  /// how the day's samples were read (`last`, `mean`), with [samples].
  final String? method;
  final String? family;
  final int? samples;

  const SourcedValue({
    required this.value,
    required this.source,
    required this.kind,
    this.method,
    this.family,
    this.samples,
  });

  Map<String, Object?> toJson() => {
        'value': value,
        'source': source,
        'kind': kind.name,
        'method': method,
        'family': family,
        'samples': samples,
      };
}

/// One metric's three sides for a day. Any of them may be null.
class DaySourceRow {
  final String metric;
  final SourcedValue? band;
  final SourcedValue? garminOurs;
  final SourcedValue? garminDevice;
  const DaySourceRow(this.metric, {this.band, this.garminOurs, this.garminDevice});

  bool get isEmpty => band == null && garminOurs == null && garminDevice == null;

  Map<String, Object?> toJson() => {
        'metric': metric,
        'band': band?.toJson(),
        'garmin_ours': garminOurs?.toJson(),
        'garmin_device': garminDevice?.toJson(),
      };
}

/// How a device's samples of one day are read: the last one (a daily
/// figure re-stated through the day, a level like Body Battery) or the mean
/// of the day's samples (the direct link's own daily means for stress, SpO2
/// and breathing, `adapters/garmin.dart`).
enum DeviceRead { last, mean }

/// The metrics compared: `ours` is the day bundle's scalar key (band and
/// Garmin lane alike), `device` the watch's observation name. One side only
/// where the other has nothing of the same quantity:
///  * `calories` (ours) is ACTIVE energy (Keytel, HR above rest);
///    `calories_total` is the watch's total including resting energy.
///  * `rhr` is the night's resting HR; `rhr_7d_avg` is the watch's own
///    7-day average, not one night's.
///  * `stress` pairs our 0-100 score (from beats) with the watch's own
///    0-100 stress level (mean of the day's samples): same scale and name,
///    different algorithms.
const Map<String, ({String? ours, String? device, DeviceRead read})>
    kSourceMetrics = {
  'rhr': (ours: 'rhr', device: null, read: DeviceRead.last),
  'rhr_7d_avg': (ours: null, device: 'resting_hr_7d_avg', read: DeviceRead.last),
  'readiness': (ours: 'readiness', device: null, read: DeviceRead.last),
  'rmssd': (ours: 'rmssd', device: null, read: DeviceRead.last),
  'strain': (ours: 'strain', device: null, read: DeviceRead.last),
  'trimp': (ours: 'trimp', device: null, read: DeviceRead.last),
  'max_hr_used': (ours: 'max_hr_used', device: null, read: DeviceRead.last),
  'sleeping_hr_nadir': (ours: 'sleeping_hr_nadir', device: null, read: DeviceRead.last),
  'waking_hr': (ours: 'waking_hr', device: null, read: DeviceRead.last),
  'dip_pct': (ours: 'dip_pct', device: null, read: DeviceRead.last),
  'tst_min': (ours: 'tst_min', device: null, read: DeviceRead.last),
  'calories': (ours: 'calories', device: null, read: DeviceRead.last),
  'calories_total': (ours: null, device: 'calories', read: DeviceRead.last),
  'stress': (ours: 'stress', device: 'stress_level', read: DeviceRead.mean),
  'spo2': (ours: 'spo2', device: 'spo2', read: DeviceRead.mean),
  'resp_rate': (ours: 'resp_rate', device: 'respiration_rate', read: DeviceRead.mean),
  'skin_temp_z': (ours: 'skin_temp_z', device: null, read: DeviceRead.last),
  'body_battery': (ours: null, device: 'body_battery', read: DeviceRead.last),
  'steps': (ours: null, device: 'steps', read: DeviceRead.last),
  'distance_cm': (ours: null, device: 'distance_cm', read: DeviceRead.last),
  'floors_climbed': (ours: null, device: 'floors_climbed', read: DeviceRead.last),
  'intensity_min_total': (ours: null, device: 'intensity_min_total', read: DeviceRead.last),
  'vo2max_running': (ours: null, device: 'vo2max_running', read: DeviceRead.last),
  'vo2max_cycling': (ours: null, device: 'vo2max_cycling', read: DeviceRead.last),
  'recovery_time_h': (ours: null, device: 'recovery_time_h', read: DeviceRead.last),
};

Map<String, dynamic>? _scalarsOf(Object? payload) {
  final s = payload is Map ? payload['scalars'] : null;
  return s is Map ? s.cast<String, dynamic>() : null;
}

/// One day's rows plus two day-level facts the source choice
/// (`source_choice.dart`) needs: whether the band derived the day at all
/// ([bandDay]: a value the band shows for a metric that has no band side in
/// [kSourceMetrics], such as steps, is still the band's), and whether the
/// Garmin side has anything that day ([garminDay]).
class DaySources {
  final Map<String, DaySourceRow> rows;
  final bool bandDay;
  final bool garminDay;
  const DaySources(this.rows, {required this.bandDay, required this.garminDay});

  static const empty = DaySources({}, bandDay: false, garminDay: false);
}

/// [dayId]'s numbers per source, one row per [kSourceMetrics] entry that has
/// at least one side.
///
/// `band` is the served `day_result` only when a band derived it: a day the
/// primary lane gave to a wearable (the band left it empty) has no band
/// side. `garmin_ours` is the Garmin lane's row; `garmin_device` the watch's
/// own observations under its Connect IQ device id that day.
Future<Map<String, DaySourceRow>> daySourceValues(String dayId) async =>
    (await daySourceRead(dayId)).rows;

/// [daySourceValues] with the day-level facts of [DaySources].
Future<DaySources> daySourceRead(String dayId) async {
  // The band.
  Map<String, dynamic>? band;
  String? bandFamily;
  final row = await LocalDb.dayResult(dayId);
  if (row != null && row['skipped'] != 1) {
    final payload = SeriesCodec.decodePayloadJson(row['payload_json']);
    final fam = payload?['device_family'] as String?;
    if (payload != null && !isWearableFamily(fam)) {
      band = _scalarsOf(payload);
      bandFamily = fam;
    }
  }
  // The Garmin lane.
  final lane = await LocalDb.laneDayResult(kGarminLane, dayId);
  final garmin = _scalarsOf(lane?['payload']);
  final garminMethod = lane?['method_family'] as String?;
  // The watch's own numbers.
  final byName = <String, List<(int, num)>>{};
  for (final o in await LocalDb.observationsForDay(dayId)) {
    if (o['device_id'] != kGarminLane) continue;
    final name = (o['vendor_key'] ?? o['key']) as String?;
    final v = o['value'], t = o['ts_ms'];
    if (name == null || v is! num || t is! num) continue;
    (byName[name] ??= []).add((t.toInt(), v));
  }

  SourcedValue? ours(Map<String, dynamic>? scalars, String? key, String source,
      String? method, String? family) {
    final v = key == null ? null : scalars?[key];
    if (v is! num || !v.isFinite) return null;
    return SourcedValue(
        value: v,
        source: source,
        kind: SourceKind.ours,
        method: method,
        family: family);
  }

  SourcedValue? device(String? name, DeviceRead read) {
    final xs = name == null ? null : byName[name];
    if (xs == null || xs.isEmpty) return null;
    final num v;
    if (read == DeviceRead.mean) {
      v = xs.fold<num>(0, (a, x) => a + x.$2) / xs.length;
    } else {
      v = xs.reduce((a, b) => b.$1 >= a.$1 ? b : a).$2;
    }
    return SourcedValue(
        value: v,
        source: 'garmin',
        kind: SourceKind.device,
        method: read.name,
        family: 'garmin',
        samples: xs.length);
  }

  final out = <String, DaySourceRow>{};
  for (final MapEntry(key: metric, value: m) in kSourceMetrics.entries) {
    final r = DaySourceRow(
      metric,
      band: ours(band, m.ours, 'band', methodFamily(bandFamily), bandFamily),
      garminOurs: ours(garmin, m.ours, 'garmin', garminMethod, 'garmin'),
      garminDevice: device(m.device, m.read),
    );
    if (!r.isEmpty) out[metric] = r;
  }
  return DaySources(out,
      bandDay: band != null,
      garminDay: out.values
          .any((r) => r.garminOurs != null || r.garminDevice != null));
}
