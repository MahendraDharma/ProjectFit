// The Garmin watch through Connect IQ — beside Garmin Connect, not instead of
// it.
//
// Garmin Connect owns the watch's Bluetooth link and cannot be turned off, so
// the direct link (`ble/garmin_link.dart`) has to fight it for the watch. This
// is the path Garmin made for companion apps: the ProjectFit Bridge app on the
// watch (`garmin-bridge/`) reads what the watch already measured (heart-rate
// history, stress, Body Battery, SpO2, daily activity totals, its own 7-day
// resting HR and VO2 max) and transmits it; Garmin's Connect IQ Mobile SDK
// (`ios/ConnectIQBridge/`) carries it here, alongside Garmin Connect.
//
// ONE SYNC: ask the watch app for everything newer than what is stored
// ({"cmd": "pull", "since": s, "from": {series: s, ...}}), store each message
// as it lands, finish on the app's "end" message or a timeout. An end that
// says "more" (the watch's background run stopped at its message cap) is
// asked again, a bounded number of rounds. Wire format: garmin-bridge
// `source/Sender.mc`, and docs/GARMIN_BRIDGE.md.
//
// WHERE IT LANDS, the same places the direct link puts the same quantities:
//   * heart rate -> `decoded_onehz` under device [kCiqDeviceId], family and
//     source `garmin` (one value a minute at most), which is what
//     `compute/inputs/garmin_inputs.dart` reads when this watch is the active
//     wearable and its flag is on (rule R6; nothing derives from it before);
//   * everything else -> `observation` under [kCiqDeviceId], attributed to
//     Garmin, the stress / Body Battery / SpO2 / steps rows under the direct
//     link's own keys, so the Stress and Body Battery screens read either.
// The watch is registered as a `device` row ([kCiqDeviceId], adapter
// `garmin`) so it can be chosen as the day's wearable like the direct one.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ble/adapters/_registry.dart' show TimeAnchor, kGarmin;
import '../ble/adapters/adapter.dart' show NeutralSample;
import '../ble/adapters/garmin.dart' show kGarminAttribution;
import '../data/db.dart';
import '../data/observation.dart';

/// `observation.device_id` of everything this path stores.
const String kCiqDeviceId = 'garmin_ciq';

/// `sync_cursor` flag: the person forgot the watch's device row, so a sync
/// does not register it again until they pick a watch in Garmin Connect
/// again ([ConnectIqLink.selectDevices]).
const String kCiqForgottenCursor = 'connectiq_forgotten';

/// `SharedPreferences` key of the last [CiqSyncReport].
const String kCiqReportPref = 'connectiq_last_sync';

/// The watch app's heart-rate history key. Not an observation: it lands in
/// `decoded_onehz` ([ciqHrSamples]).
const String kCiqHrKey = 'hr';

/// The watch app's bundle key: one message carrying several small series
/// (`{"k": "bundle", "m": {key: [t, v, ...], ...}}`), so the daily totals
/// and point readings cost one message, not one each.
const String kCiqBundleKey = 'bundle';

/// The time series the watch app resumes per key: each is asked for from
/// its own newest stored sample ("from" in the pull).
const List<String> kCiqSeriesKeys = [kCiqHrKey, 'stress', 'body_battery', 'spo2'];

/// A watch heart rate outside this range is dropped: the direct link's
/// bounds (`adapters/garmin.dart`).
const int kCiqHrMin = 25, kCiqHrMax = 230;

/// A watch timestamp (epoch seconds) is kept only inside
/// [kCiqEarliestTs, now + [kCiqFutureSlack]]: before 2020-01-01 it is an unset
/// or garbage clock (0, a few thousand seconds after boot, Garmin's 1989
/// epoch read as Unix), and more than an hour ahead it is a clock running
/// fast. Either would bank a sample on a day it never happened.
const int kCiqEarliestTs = 1577836800; // 2020-01-01T00:00:00Z
const Duration kCiqFutureSlack = Duration(hours: 1);

/// Whether [t] (epoch seconds) is a plausible watch sample time at [nowSec].
bool ciqTsPlausible(num t, {int? nowSec}) {
  final now = nowSec ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  return t >= kCiqEarliestTs && t <= now + kCiqFutureSlack.inSeconds;
}

/// The most asks one [ConnectIqLink.sync] makes when the watch keeps
/// saying it has more.
const int kCiqMaxRounds = 4;

typedef CiqKind = ({String name, String unit, bool ours, num min, num max});

/// The watch app's message keys -> how they are stored, and the plausible
/// range of each (a value outside it is dropped, never clamped). Names the
/// direct link also writes are kept identical (`stress_level`,
/// `body_battery`, `steps`); `calories` is a [kDeviceValueSlot] name, the
/// device's own daily figure. The rest are display-only vendor values.
///
/// Daily keys (`*_day`) are stamped at the watch's start of that day, so a
/// later sync re-states the day rather than adding to it; `rhr_7d` and the
/// VO2 max values at the start of the day they were read; `resp_now` and
/// `recovery_h` at the moment they were read.
///
/// Ranges: SpO2 70-100 as before; the activity ceilings (150 000 steps,
/// 20 000 kcal, 300 km, 1000 floors, 24 h of minutes) are only "not a
/// broken counter" bounds. `rhr_7d` 25-150 bpm, VO2 max 10-100 ml/kg/min,
/// breathing 4-60 br/min and recovery 0-168 h are wide physiological
/// bounds, not population norms.
const Map<String, CiqKind> kCiqKinds = {
  'stress': (name: 'stress_level', unit: '', ours: false, min: 0, max: 100),
  'body_battery': (name: 'body_battery', unit: '%', ours: false, min: 0, max: 100),
  'spo2': (name: 'spo2', unit: '%', ours: false, min: 70, max: 100),
  'steps_day': (name: 'steps', unit: 'steps', ours: true, min: 0, max: 150000),
  'kcal_day': (name: 'calories', unit: 'kcal', ours: false, min: 0, max: 20000),
  'distance_day': (name: 'distance_cm', unit: 'cm', ours: false, min: 0, max: 30000000),
  'floors_up_day': (name: 'floors_climbed', unit: 'floors', ours: false, min: 0, max: 1000),
  'floors_down_day':
      (name: 'floors_descended', unit: 'floors', ours: false, min: 0, max: 1000),
  'intensity_moderate_day':
      (name: 'intensity_min_moderate', unit: 'min', ours: false, min: 0, max: 1440),
  'intensity_vigorous_day':
      (name: 'intensity_min_vigorous', unit: 'min', ours: false, min: 0, max: 1440),
  'intensity_total_day':
      (name: 'intensity_min_total', unit: 'min', ours: false, min: 0, max: 2880),
  'rhr_7d': (name: 'resting_hr_7d_avg', unit: 'bpm', ours: false, min: 25, max: 150),
  'vo2max_run': (name: 'vo2max_running', unit: 'ml/kg/min', ours: false, min: 10, max: 100),
  'vo2max_bike': (name: 'vo2max_cycling', unit: 'ml/kg/min', ours: false, min: 10, max: 100),
  'resp_now': (name: 'respiration_rate', unit: 'br/min', ours: false, min: 4, max: 60),
  'recovery_h': (name: 'recovery_time_h', unit: 'h', ours: false, min: 0, max: 168),
};

@immutable
class CiqDevice {
  final String uuid, name, model;
  final bool connected;
  const CiqDevice(this.uuid, this.name, this.model, this.connected);

  static CiqDevice? from(Object? m) {
    if (m is! Map) return null;
    return CiqDevice(
      '${m['uuid'] ?? ''}',
      '${m['name'] ?? ''}',
      '${m['model'] ?? ''}',
      m['connected'] == true,
    );
  }

  String get label => name.isNotEmpty ? name : (model.isNotEmpty ? model : 'Garmin');
}

/// What the last sync did, for the device card.
@immutable
class CiqSyncReport {
  final int atMs;

  /// The watch app's answer to the ask: 'success', 'device_not_available',
  /// 'app_not_found', ... ; 'timeout' when the ask went out but no end came.
  final String outcome;
  final int stored;
  final bool ended;
  const CiqSyncReport(
      {required this.atMs, required this.outcome, required this.stored, required this.ended});

  bool get ok => outcome == 'success' && ended;

  Map<String, Object?> toJson() => {'at': atMs, 'outcome': outcome, 'stored': stored, 'ended': ended};

  static CiqSyncReport? fromJson(String? raw) {
    if (raw == null) return null;
    try {
      final m = jsonDecode(raw) as Map<String, Object?>;
      return CiqSyncReport(
        atMs: m['at'] as int,
        outcome: m['outcome'] as String,
        stored: m['stored'] as int,
        ended: m['ended'] as bool,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<CiqSyncReport?> load() async =>
      fromJson((await SharedPreferences.getInstance()).getString(kCiqReportPref));
}

/// One watch-app message -> observations. Pure. Values outside a kind's
/// plausible range are dropped, never clamped. A bundle is read key by key;
/// heart rate is not an observation and comes back empty here
/// ([ciqHrSamples]).
@visibleForTesting
List<Observation> ciqObservations(Object? data, {int? nowSec}) {
  if (data is! Map) return const [];
  if (data['k'] == kCiqBundleKey) {
    final m = data['m'];
    if (m is! Map) return const [];
    return [
      for (final MapEntry(:key, :value) in m.entries)
        if (key != kCiqBundleKey)
          ...ciqObservations({'k': key, 'd': value}, nowSec: nowSec),
    ];
  }
  final kind = kCiqKinds[data['k']];
  final d = data['d'];
  if (kind == null || d is! List) return const [];
  final out = <Observation>[];
  for (var i = 0; i + 1 < d.length; i += 2) {
    final t = d[i], v = d[i + 1];
    if (t is! num || v is! num) continue;
    if (!ciqTsPlausible(t, nowSec: nowSec)) continue;
    if (v < kind.min || v > kind.max) continue;
    out.add(Observation(
      at: DateTime.fromMillisecondsSinceEpoch(t.toInt() * 1000),
      sourceKind: ObservationSource.vendor,
      key: kind.ours ? kind.name : null,
      vendorKey: kind.ours ? null : kind.name,
      value: v,
      unit: kind.unit,
      attribution: kGarminAttribution,
    ));
  }
  return out;
}

/// A heart-rate message -> the watch's own samples, banked as the direct
/// link banks its monitoring HR: one row per second it was measured, HR
/// only. Pure. Outside [kCiqHrMin]..[kCiqHrMax] (0 included, the off-wrist
/// sentinel) is dropped, never clamped.
@visibleForTesting
List<NeutralSample> ciqHrSamples(Object? data, {int? nowSec}) {
  if (data is! Map || data['k'] != kCiqHrKey) return const [];
  final d = data['d'];
  if (d is! List) return const [];
  final out = <NeutralSample>[];
  for (var i = 0; i + 1 < d.length; i += 2) {
    final t = d[i], v = d[i + 1];
    if (t is! num || v is! num) continue;
    if (!ciqTsPlausible(t, nowSec: nowSec)) continue;
    if (v < kCiqHrMin || v > kCiqHrMax) continue;
    out.add(NeutralSample(
        anchor: TimeAnchor.measured, tsEpoch: t.toInt(), hr: v.round()));
  }
  return out;
}

class ConnectIqLink {
  ConnectIqLink._();
  static final ConnectIqLink instance = ConnectIqLink._();

  static const MethodChannel _ch = MethodChannel('projectfit/connectiq');

  /// Ticks when the chosen watches or their connection change.
  final ValueNotifier<int> devicesRevision = ValueNotifier<int>(0);

  /// 0..1 while a sync runs, null otherwise.
  final ValueNotifier<double?> progress = ValueNotifier<double?>(null);

  bool _attached = false;

  /// Completes with the end message's "more".
  Completer<bool>? _end;
  int _stored = 0;

  bool get _supported => !kIsWeb && Platform.isIOS;

  /// Start listening to the native side. Idempotent; call once at launch.
  void attach() {
    if (_attached || !_supported) return;
    _attached = true;
    _ch.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'devicesChanged':
          devicesRevision.value++;
        case 'message':
          final args = call.arguments;
          if (args is Map) await _onMessage(args['data']);
      }
      return null;
    });
  }

  Future<void> _onMessage(Object? data) async {
    if (data is Map && data['k'] == 'end') {
      final e = _end;
      if (e != null && !e.isCompleted) e.complete(data['more'] == true);
      return;
    }
    if (await store(data) == 0) return;
    // A message arrived: creep toward the end without claiming it.
    final p = progress.value;
    if (p != null) progress.value = p + (0.9 - p) * 0.25;
  }

  /// Store one watch-app message; the rows written. Heart rate goes through
  /// the one durable 1 Hz write path (`commitSyncBatch`), the rest into
  /// `observation`. Never throws.
  @visibleForTesting
  Future<int> store(Object? data) async {
    var n = 0;
    try {
      final hr = ciqHrSamples(data);
      if (hr.isNotEmpty) {
        await LocalDb.commitSyncBatch(const [], const [],
            neutrals: hr, deviceFamily: kGarmin.id, deviceId: kCiqDeviceId);
        n += hr.length;
      }
      final rows = ciqObservations(data);
      if (rows.isNotEmpty) {
        n += await LocalDb.putObservations(rows, deviceId: kCiqDeviceId);
      }
      if (n > 0) await LocalDb.markDeviceSynced(kCiqDeviceId);
    } catch (e) {
      debugPrint('[connectiq] store: $e');
    }
    _stored += n;
    return n;
  }

  /// The watch as a `device` row: [kCiqDeviceId] under the Garmin adapter,
  /// so it can be chosen as the day's wearable (and ranked) like the direct
  /// link's watch, and so the Garmin lane runs. Idempotent (`upsertDevice`
  /// inserts once, then re-states). No remote id: this link never connects
  /// to the watch itself, and `GarminLink.pairedRow` skips this row. Not
  /// after the person forgot it ([kCiqForgottenCursor]).
  @visibleForTesting
  static Future<void> register(CiqDevice d) async {
    if (await LocalDb.getCursor(kCiqForgottenCursor) == '1') return;
    await LocalDb.upsertDevice(
      id: kCiqDeviceId,
      adapterId: kGarmin.id,
      label: d.label,
      tier: 'wristOptical',
    );
  }

  Future<List<CiqDevice>> devices() async {
    if (!_supported) return const [];
    try {
      final raw = await _ch.invokeMethod<List<Object?>>('devices');
      return [for (final m in raw ?? const []) ?CiqDevice.from(m)];
    } on MissingPluginException {
      return const [];
    } catch (e) {
      debugPrint('[connectiq] devices: $e');
      return const [];
    }
  }

  Future<bool> configured() async => (await devices()).isNotEmpty;

  /// Opens Garmin Connect to pick the watch(es) to share; it comes back
  /// through the app's URL scheme and [devicesRevision] ticks.
  Future<void> selectDevices() async {
    if (!_supported) return;
    try {
      // Picking again undoes a forget: the next sync registers the watch.
      await LocalDb.setCursor(kCiqForgottenCursor, '0');
      await _ch.invokeMethod<void>('selectDevices');
    } catch (e) {
      debugPrint('[connectiq] select: $e');
    }
  }

  /// Whether ProjectFit Bridge is on the first chosen watch: (installed,
  /// version), or null when the watch did not answer.
  Future<(bool, int)?> appStatus() async {
    if (!_supported) return null;
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('appStatus');
      if (m == null) return null;
      return (m['installed'] == true, (m['version'] as num?)?.toInt() ?? 0);
    } catch (e) {
      debugPrint('[connectiq] app status: $e');
      return null;
    }
  }

  /// Ask the watch to open ProjectFit Bridge (it shows a prompt there).
  Future<String> openApp() async {
    if (!_supported) return 'unsupported';
    try {
      return await _ch.invokeMethod<String>('openApp') ?? 'failed';
    } catch (e) {
      return 'failed';
    }
  }

  bool _busy = false;

  /// Pull everything newer than what is stored. True when the watch app
  /// answered and finished. Serialised: a second call while one runs is a
  /// no-op that returns false. When the watch ends with "more", it is asked
  /// again, up to [rounds] asks in all, each given [wait].
  Future<bool> sync({
    Duration wait = const Duration(seconds: 45),
    int rounds = kCiqMaxRounds,
  }) async {
    if (_busy || !_supported) return false;
    _busy = true;
    attach();
    progress.value = 0;
    _stored = 0;
    var outcome = 'failed';
    var ended = false;
    try {
      final chosen = await devices();
      if (chosen.isEmpty) {
        outcome = 'no_device';
        return false;
      }
      try {
        await register(chosen.first);
      } catch (e) {
        debugPrint('[connectiq] register: $e');
      }
      for (var round = 1;; round++) {
        final end = _end = Completer<bool>();
        final asked =
            await _ch.invokeMethod<String>('pull', await pullArgs()) ?? 'failed';
        // A later round that fails keeps what the earlier ones stored.
        if (asked != 'success') {
          if (!ended) outcome = asked;
          return ended;
        }
        outcome = asked;
        if (round == 1) progress.value = 0.1;
        final bool more;
        try {
          more = await end.future.timeout(wait);
        } on TimeoutException {
          return ended;
        }
        ended = true;
        if (!more || round >= rounds) return true;
      }
    } catch (e) {
      debugPrint('[connectiq] sync: $e');
      return ended;
    } finally {
      _end = null;
      try {
        await (await SharedPreferences.getInstance()).setString(
            kCiqReportPref,
            jsonEncode(CiqSyncReport(
              atMs: DateTime.now().millisecondsSinceEpoch,
              outcome: outcome,
              stored: _stored,
              ended: ended,
            ).toJson()));
      } catch (_) {}
      progress.value = null;
      _busy = false;
    }
  }

  /// The pull's arguments, in seconds. `from`: per series in
  /// [kCiqSeriesKeys], its newest stored sample (heart rate from
  /// `decoded_onehz`, the rest from `observation`), 0 = never stored, so a
  /// run cut short in one series resumes each where it stopped. `since`:
  /// the OLDEST of those that are stored, for a watch app that predates
  /// "from". Rows already stored come back as the same rows.
  @visibleForTesting
  static Future<Map<String, Object>> pullArgs() async {
    final vendor = await LocalDb.newestVendorTsByKey(kCiqDeviceId);
    final hrSec = await LocalDb.newestDeviceHrSec(kCiqDeviceId);
    final from = <String, int>{
      for (final k in kCiqSeriesKeys)
        k: k == kCiqHrKey
            ? (hrSec ?? 0)
            : (vendor[kCiqKinds[k]!.name] ?? 0) ~/ 1000,
    };
    final stored = [for (final v in from.values) if (v > 0) v];
    return {
      'since': stored.isEmpty ? 0 : stored.reduce((a, b) => a < b ? a : b),
      'from': from,
    };
  }
}
