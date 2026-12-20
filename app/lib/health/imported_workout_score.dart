// Put the band's heart rate behind a workout another app recorded.
//
// The tap path (#325) asks for each import. A run recorded in Strava with the
// band on the wrist is the same run every time, so those are scored without a
// tap, once the band's heart rate for the whole window is in.

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/db.dart';
import '../data/local_repository.dart';
import 'health_workout_import.dart';

const String _kScoredImportsPref = 'health_workout_scored_imports';

/// Sessions of ours that replaced an import. Their workout is already in the
/// health store, written by the app that recorded it, so the exporter must not
/// add ours beside it.
Future<Set<String>> scoredImportSessionIds() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return {...(prefs.getStringList(_kScoredImportsPref) ?? const [])};
  } catch (_) {
    return {}; // no storage: export as before rather than drop a workout
  }
}

Future<void> _rememberScoredImport(String sessionId) async {
  final prefs = await SharedPreferences.getInstance();
  final ids = prefs.getStringList(_kScoredImportsPref) ?? const <String>[];
  if (ids.contains(sessionId)) return;
  await prefs.setStringList(_kScoredImportsPref, [...ids, sessionId]);
}

/// Settle a scoring save against the import it was opened from (#325).
///
/// Only a SCORED session supersedes the import. The heart-rate check runs
/// before the form opens, so a retimed window (or samples pruned meanwhile)
/// can still save unscored; that copy carries less than the import, so it is
/// removed and the import kept. False when that happened.
Future<bool> replaceImportWithScored(
    LocalRepository repo, String uuid, Map<String, dynamic> saved) async {
  final id = saved['workout_id'] as String;
  if (saved['unscored'] == true) {
    await repo.deleteWorkout(id);
    return false;
  }
  // Before anything else: an export pass may run at any point from here.
  await _rememberScoredImport(id);
  // Superseded first: a tombstone left by a failed supersede would have the
  // next import pass delete an import that is still the only copy. The other
  // order's failure only re-imports it beside the scored session.
  await LocalDb.supersedeImportedWorkout(uuid, id);
  // The original already sits in the health store; exporting ours too would
  // put the same workout there twice.
  await rememberDeletedUuid(uuid);
  return true;
}

/// How far back a Strava workout is still picked up on its own. Older ones
/// keep the tap: rewriting last month's training load unasked is not.
const Duration kAutoScoreWindow = Duration(days: 7);

/// How long to wait for a route. Strava files it just after the workout, and
/// once the import is replaced a route that arrives later has nowhere to go.
const Duration kAutoScoreRouteWait = Duration(hours: 6);

/// The least share of the window's seconds that must carry heart rate.
const double kAutoScoreCoverage = 0.8;

/// Whether the band's heart rate covers [startSec]..[endSec] well enough to
/// score it now. The band hands its memory over in pieces, so a window can
/// look covered at one end while the rest is still on the strap.
/// [hrSecs] must be sorted.
bool heartRateCovers(List<int> hrSecs, int startSec, int endSec) {
  final span = endSec - startSec;
  if (span <= 0 || hrSecs.isEmpty) return false;
  if (hrSecs.first > startSec + 120 || hrSecs.last < endSec - 120) return false;
  return hrSecs.toSet().length >= span * kAutoScoreCoverage;
}

bool isStravaSource(Object? source) =>
    source is String && source.toLowerCase().contains('strava');

bool _running = false;

/// Score every recent Strava import the band's heart rate covers. Returns how
/// many were. Safe to call often: with nothing to do it is one small read.
/// Never throws; whatever it cannot settle keeps its tap.
Future<int> autoScoreStravaImports(LocalRepository repo,
    {DateTime? now}) async {
  if (_running) return 0;
  _running = true;
  var n = 0;
  try {
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
    final due = [
      for (final r in await LocalDb.importedWorkouts())
        if (isStravaSource(r['source']) &&
            (r['start_ts'] as int) >= at - kAutoScoreWindow.inSeconds &&
            (r['end_ts'] as int) <= at)
          r,
    ];
    if (due.isEmpty) return 0;
    for (final r in due) {
      final uuid = r['uuid'] as String;
      final start = r['start_ts'] as int, end = r['end_ts'] as int;
      try {
        if (at - end < kAutoScoreRouteWait.inSeconds &&
            !await LocalDb.hasRoutePoints(uuid)) {
          continue;
        }
        final hr = [
          for (final s in await LocalDb.hrSamplesInRange(start, end))
            (s['rec_ts'] as num).toInt(),
        ]..sort();
        if (!heartRateCovers(hr, start, end)) continue;
        // Any overlap, same start included: logging over a session already
        // there would overwrite it.
        final spans = await repo.savedSessionSpans();
        if (spans.any((s) => s.startSec < end && s.endSec > start)) continue;
        // The user may have deleted it while this pass was reading.
        if ((await deletedUuids()).contains(uuid)) continue;
        final saved = await repo.logManualWorkout(
            startTs: start,
            endTs: end,
            type: (r['kind'] as String?)?.trim().toLowerCase() ?? 'workout');
        if (await replaceImportWithScored(repo, uuid, saved)) n++;
      } catch (e) {
        debugPrint('[strava] score $uuid: $e');
      }
    }
  } catch (e) {
    debugPrint('[strava] $e');
  } finally {
    _running = false;
  }
  return n;
}
