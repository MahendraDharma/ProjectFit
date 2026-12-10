// sport_classifier.dart — COARSE sport typing for a detected bout.
//
// Plugs into the [SportClassifier] seam (sport.dart). It types a bout as one
// of four broad classes whose labels are the app catalogue's own type keys —
// `running`, `walking`, `cycling`, `weight_training` — or leaves it at
// [defaultSportLabel] ("detected") when the evidence does not clearly pick one.
// A wrong specific label is worse than an honest generic one: WHOOP says the
// same of its own classifier ("can default to a generic Activity rather than
// risk an incorrect label", whoop.com/thelocker/how-whoop-detects-and-labels-
// your-workouts-activities, May 2026).
//
// THE SIGNALS, all already on the 1 Hz substrate:
//  * steps per minute from the band's OWN pedometer (gen5). The strap counts
//    steps on its high-rate accelerometer, so this is a real cadence — the one
//    feature that separates on-foot from off-foot work. Running cadence sits
//    well above walking cadence (recreational runners ~150-180 spm; walking
//    ~90-125 spm; ~100 spm marks moderate-intensity walking: Tudor-Locke
//    et al. 2018, Br J Sports Med 52:776).
//  * mean %HRR over the effort seconds (running pushes it higher than walking).
//  * HR coefficient of variation: a saw-tooth (work sets, then rest) versus a
//    steady effort. WHOOP describes the same shapes: "weightlifting shows
//    intermittent movement with variable heart rate"; "cycling shows sustained
//    cardiovascular effort with limited upper body motion".
//  * the 1 Hz gravity-delta intensity: its mean (how much the wrist moves) and
//    its coefficient of variation (steady vs bursty). AMPLITUDE statistics
//    only — no spectrum or autocorrelation, which 1 Hz cannot support for gait.
//
// The scores are transparent ramps, not a trained model: there is no labelled
// set yet. [SportClassification.scores] carries every class's score so a
// later pass can measure top-1/top-k against the user's own logged workouts
// and retune without re-deriving anything. Pure, dart:math only.

import 'sport.dart';

/// Catalogue type keys this classifier can emit (see the app's
/// `ui2/activity/catalogue.dart`, `activityByName`).
const String sportRunning = 'running';
const String sportWalking = 'walking';
const String sportCycling = 'cycling';
const String sportStrength = 'weight_training';

/// The result: the label, how sure, and every candidate's raw score (0..1).
class SportClassification {
  final String label;

  /// 0..1. 0 for [defaultSportLabel]. Never higher than the inputs support:
  /// a bout with no pedometer is capped (see [CoarseSportClassifier]).
  final double confidence;
  final Map<String, double> scores;
  const SportClassification(this.label, this.confidence, this.scores);
}

class CoarseSportClassifier {
  CoarseSportClassifier._();

  /// The winner must score at least this...
  static const double minScore = 0.55;

  /// ...and beat the runner-up by at least this, or the bout stays generic.
  static const double minMargin = 0.12;

  /// Below this many effort minutes a cadence/variance estimate is noise.
  static const double minDurationS = 10 * 60;

  /// Without a pedometer, on-foot vs off-foot is not observable; scores that
  /// would need it are multiplied by this (so a confident specific label
  /// needs strong HR/motion evidence alone), and confidence is capped here.
  static const double noCadencePenalty = 0.75;

  static SportClassification classify(WorkoutBout b, MotionFeatures? f) {
    if (b.durationS < minDurationS || f == null) {
      return const SportClassification(defaultSportLabel, 0, {});
    }
    final spm = f.stepsPerMin;
    final hrr = b.meanHrrFraction;
    final hrCv = b.hrCv;
    final mCv = f.intensityCv;
    final mean = f.meanIntensity;

    // Gait evidence: on-foot (cadence present) vs off-foot (cadence ~0).
    // Neutral 0.5 when there is no pedometer: absence of the signal is not
    // evidence either way.
    final double runGait, walkGait, noGait;
    if (spm == null) {
      runGait = walkGait = noGait = 0.5;
    } else {
      runGait = _up(spm, 120, 145);
      walkGait = _band(spm, 70, 90, 125, 140);
      noGait = _down(spm, 15, 40);
    }
    final hrrHigh = hrr == null ? 0.5 : _up(hrr, 0.45, 0.65);
    final hrrModerate = hrr == null ? 0.5 : _down(hrr, 0.55, 0.75);
    final steadyHr = hrCv == null ? 0.5 : _down(hrCv, 0.05, 0.10);
    final burstyHr = hrCv == null ? 0.5 : _up(hrCv, 0.07, 0.14);
    final steadyMotion = mCv == null ? 0.5 : _down(mCv, 0.8, 1.6);
    final burstyMotion = mCv == null ? 0.5 : _up(mCv, 1.0, 2.0);
    final stillWrist = _down(mean, 0.10, 0.25);
    final movingWrist = _up(mean, 0.12, 0.30);

    final penalty = spm == null ? noCadencePenalty : 1.0;
    final scores = <String, double>{
      sportRunning:
          penalty * (0.55 * runGait + 0.25 * hrrHigh + 0.10 * steadyHr + 0.10 * movingWrist),
      sportWalking:
          penalty * (0.60 * walkGait + 0.25 * hrrModerate + 0.15 * steadyMotion),
      sportCycling: penalty *
          (0.35 * noGait + 0.25 * steadyHr + 0.20 * steadyMotion + 0.20 * stillWrist),
      sportStrength: penalty *
          (0.30 * noGait + 0.40 * burstyHr + 0.20 * burstyMotion + 0.10 * (1 - stillWrist)),
    };

    final ranked = scores.entries.toList()
      ..sort((a, c) => c.value.compareTo(a.value));
    final top = ranked[0], second = ranked[1];
    final margin = top.value - second.value;
    if (top.value < minScore || margin < minMargin) {
      return SportClassification(defaultSportLabel, 0, scores);
    }
    // Confidence: how far above the bar, and how decisively it won.
    var conf = (0.5 * _up(top.value, minScore, 0.9) + 0.5 * _up(margin, minMargin, 0.4))
        .clamp(0.0, 1.0);
    if (spm == null) conf = conf * noCadencePenalty;
    return SportClassification(top.key, conf, scores);
  }
}

/// [SportClassifier]-shaped adapter for [AutoWorkoutDetector.detect].
String coarseSportClassifier(WorkoutBout bout, MotionFeatures? feats) =>
    CoarseSportClassifier.classify(bout, feats).label;

// 0 at/below lo, 1 at/above hi, linear between.
double _up(double x, double lo, double hi) =>
    x <= lo ? 0 : (x >= hi ? 1 : (x - lo) / (hi - lo));

// 1 at/below lo, 0 at/above hi.
double _down(double x, double lo, double hi) => 1 - _up(x, lo, hi);

// Trapezoid: 0 below a, ramps to 1 over [a,b], 1 over [b,c], to 0 over [c,d].
double _band(double x, double a, double b, double c, double d) =>
    x <= a || x >= d ? 0 : (x < b ? (x - a) / (b - a) : (x <= c ? 1 : (d - x) / (d - c)));
