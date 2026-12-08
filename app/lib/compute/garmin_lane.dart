// THE GARMIN LANE: the Connect IQ watch's own day, derived beside the band's.
//
// The primary lane ([DerivationEngine]'s `day_result` / `metric_series`) gives
// a day to ONE source: the band whenever it saw the day, the active wearable
// only on a day the band left empty. This lane derives the watch's day from
// the watch's own heart rate on EVERY day it has some, band day or not, and
// stores it apart (`lane_day_result` / `lane_metric_series`), so both results
// exist side by side for comparison. It never writes the primary lane's
// tables, so no band number, band baseline or anything read off them moves.
//
// GATE: the watch is registered (`device` row [kGarminLane], written by
// `ConnectIqLink.register`, gone after the user forgets it) and the day has
// its heart rate in `decoded_onehz`. NOT the active-wearable choice or its
// developer flag (rule R6 governs what feeds the primary lane; this lane
// feeds nothing but itself).
//
// WHAT IT COMPUTES: the same pure day pipeline (`deriveDayBundle`) over the
// watch's one-a-minute HR, with
//   * the night: our HR-led window ([sparseHrNight], the detector the band
//     falls back to), accepted as the band's fallback is
//     ([fallbackNightAcceptable]: 3 h or more, not starting 10:00-19:00), and
//     staged as nothing — the precedent `kHrWindowNightSource` night: sleep
//     time = the window, every stage / wake / efficiency figure null;
//   * baselines from THIS lane's own earlier days only (method family
//     `hr_1min`), never the band's;
//   * no beats, no accelerometer, no skin temperature, no steps: every number
//     that needs one is absent (HRV, stages, skin temp, readiness's HRV part).
// Not run here (the primary lane's second half): naps, workouts and HRR,
// wake-day features, step-based energy, sessions. Their keys stay absent.

import '../data/db.dart';
import '../garmin/connectiq_link.dart' show kCiqDeviceId;
import 'inputs/canonical.dart' show sparseHrNight;
import 'inputs/garmin_inputs.dart';
import 'substrate.dart';
import 'vendor_sleep.dart';

import 'package:projectfit_analytics/onehz.dart' as ana;

/// The lane's name: the Connect IQ watch's device id.
const String kGarminLane = kCiqDeviceId;

/// Bumped when this lane's own output changes, so its days re-derive without
/// touching the primary lane (`kAlgoVersion` still re-derives both).
/// 1: first lane (HR-led night, first-half pipeline).
const int kGarminLaneVersion = 1;

/// Whether the lane runs at all: the watch is registered.
Future<bool> garminLaneEnabled() async =>
    await LocalDb.deviceRow(kGarminLane) != null;

/// `{local day -> last HR second}` the watch has heart rate for.
Future<Map<String, int>> garminLaneDays() =>
    sparseHrRecTsMaxByDay(kGarminFamily, kGarminLane);

/// What one lane day is derived from.
class GarminLaneDay {
  final Substrate daySub;
  final Substrate sleepSub;
  final ana.SleepSegmentation night;
  final String sleepSource;

  /// The HR-led window as `sparseHrNight` returned it, kept with the bundle
  /// as `hr_sleep_window` (also when it was not accepted as the night).
  final Map<String, Object?>? hrWindow;

  const GarminLaneDay(
      this.daySub, this.sleepSub, this.night, this.sleepSource, this.hrWindow);

  int get onsetSec => (night.window?.onsetMs ?? 0) ~/ 1000;
  int get offsetSec => (night.window?.offsetMs ?? 0) ~/ 1000;
}

/// The watch's substrate for the local day `[dayStart, dayEnd)`, and its
/// night, or null when it has no heart rate that day.
Future<GarminLaneDay?> prepareGarminLaneDay(int dayStart, int dayEnd) async {
  final daySub =
      await sparseHrSubstrate(kGarminFamily, kGarminLane, dayStart, dayEnd - 1);
  if (daySub.isEmpty) return null;
  final w = await sparseHrNight(daySub, dayStart, dayEnd);
  final on = (w?['onset_ts'] as num?)?.toInt();
  final off = (w?['offset_ts'] as num?)?.toInt();
  if (on == null ||
      off == null ||
      !fallbackNightAcceptable(on, off, tzOffsetSec: tzOffsetSecondsAt(on))) {
    return GarminLaneDay(
        daySub, Substrate.empty, ana.SleepSegmentation.absent, 'none', w);
  }
  final night = vendorOnlySegmentation(VendorNight(
    deviceId: kGarminLane,
    source: kHrWindowNightSource,
    decodedAtSec: off,
    epochs: [VendorEpoch(on, off, 'light')],
  ));
  if (!night.present) {
    return GarminLaneDay(
        daySub, Substrate.empty, ana.SleepSegmentation.absent, 'none', w);
  }
  final sleepSub =
      await sparseHrSubstrate(kGarminFamily, kGarminLane, on, off - 1);
  // The window's own label for an HR-led night (`derive_prepare.dart`).
  return GarminLaneDay(daySub, sleepSub, night, 'auto_fallback', w);
}
