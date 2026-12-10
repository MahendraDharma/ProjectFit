// CoarseSportClassifier — synthetic known-answer tests, plus the detector
// handing it real per-bout features.
import 'package:test/test.dart';
import 'package:projectfit_analytics/src/onehz/workout/auto_detect.dart';
import 'package:projectfit_analytics/src/onehz/workout/sport.dart';
import 'package:projectfit_analytics/src/onehz/workout/sport_classifier.dart';

WorkoutBout _bout({double min = 30, double? hrr, double? hrCv}) => WorkoutBout(
      startSec: 0,
      endSec: (min * 60).round(),
      avgBpm: 140,
      peakBpm: 160,
      durationS: min * 60,
      meanHrrFraction: hrr,
      hrCv: hrCv,
    );

SportClassification _c(WorkoutBout b, MotionFeatures? f) =>
    CoarseSportClassifier.classify(b, f);

void main() {
  group('CoarseSportClassifier', () {
    test('running: high cadence, high %HRR, steady HR', () {
      final r = _c(_bout(hrr: 0.72, hrCv: 0.04),
          const MotionFeatures(meanIntensity: 0.35, intensityCv: 0.7, stepsPerMin: 162));
      expect(r.label, sportRunning);
      expect(r.confidence, greaterThan(0));
    });

    test('walking: walking cadence, moderate %HRR', () {
      final r = _c(_bout(hrr: 0.48, hrCv: 0.05),
          const MotionFeatures(meanIntensity: 0.2, intensityCv: 0.7, stepsPerMin: 112));
      expect(r.label, sportWalking);
    });

    test('cycling: no steps, steady HR, still wrist, steady motion', () {
      final r = _c(_bout(hrr: 0.62, hrCv: 0.04),
          const MotionFeatures(meanIntensity: 0.06, intensityCv: 0.6, stepsPerMin: 2));
      expect(r.label, sportCycling);
    });

    test('weight training: no steps, saw-tooth HR, bursty motion', () {
      final r = _c(_bout(hrr: 0.5, hrCv: 0.16),
          const MotionFeatures(meanIntensity: 0.22, intensityCv: 2.2, stepsPerMin: 6));
      expect(r.label, sportStrength);
    });

    test('no pedometer: running and walking cannot be told apart → generic', () {
      final r = _c(_bout(hrr: 0.6, hrCv: 0.06),
          const MotionFeatures(meanIntensity: 0.3, intensityCv: 1.0));
      expect(r.label, defaultSportLabel);
      expect(r.confidence, 0);
      expect(r.scores, isNotEmpty, reason: 'scores kept for later validation');
    });

    test('too short, or no motion features → generic, no scores', () {
      expect(_c(_bout(min: 8, hrr: 0.7, hrCv: 0.04),
              const MotionFeatures(meanIntensity: 0.35, stepsPerMin: 160)).label,
          defaultSportLabel);
      expect(_c(_bout(hrr: 0.7), null).label, defaultSportLabel);
    });

    test('brisk walk at 130 spm and moderate %HRR is still walking', () {
      final r = _c(_bout(hrr: 0.55, hrCv: 0.09),
          const MotionFeatures(meanIntensity: 0.2, intensityCv: 1.2, stepsPerMin: 130));
      expect(r.label, sportWalking);
    });

    test('jog/walk boundary cadence → generic rather than a guess', () {
      final r = _c(_bout(hrr: 0.6, hrCv: 0.09),
          const MotionFeatures(meanIntensity: 0.2, intensityCv: 1.2, stepsPerMin: 133));
      expect(r.label, defaultSportLabel);
    });
  });

  group('detector → classifier features', () {
    // RHR 55 / HRmax 190: gate 116 bpm. 30 min at 160 bpm (%HRR 0.78).
    final ts = <int>[], bpm = <int>[];
    for (var t = 0; t < 600; t++) { ts.add(t); bpm.add(70); }
    for (var t = 600; t < 2400; t++) { ts.add(t); bpm.add(160); }
    for (var t = 2400; t < 3600; t++) { ts.add(t); bpm.add(70); }
    final motion = [for (var t = 0; t < 3600; t++) MotionPoint(t, t >= 600 && t < 2400 ? 0.4 : 0.0)];

    test('steps per second become steps/min and type the bout as running', () {
      // 165 spm ≈ 2.75 steps/s: alternate 3,3,3,2 → 2.75 average.
      final steps = [
        for (var t = 0; t < 3600; t++)
          StepPoint(t, t >= 600 && t < 2400 ? (t % 4 == 0 ? 2.0 : 3.0) : 0.0),
      ];
      WorkoutBout? seenBout;
      MotionFeatures? seen;
      final out = AutoWorkoutDetector.detect(
        hrTs: ts, hrBpm: bpm, restingBpm: 55, maxBpm: 190,
        motion: motion, steps: steps,
        classify: (b, f) {
          seenBout = b;
          seen = f;
          return coarseSportClassifier(b, f);
        },
      );
      expect(out, hasLength(1));
      expect(out.single.sport, sportRunning);
      expect(seen!.stepsPerMin, closeTo(165, 1));
      expect(seenBout!.meanHrrFraction, closeTo(105 / 135, 0.01));
      expect(seenBout!.hrCv, closeTo(0, 1e-9));
    });

    test('a pedometer that covered too little of the bout is not used', () {
      final steps = [for (var t = 600; t < 900; t++) StepPoint(t, 3.0)];
      MotionFeatures? seen;
      AutoWorkoutDetector.detect(
        hrTs: ts, hrBpm: bpm, restingBpm: 55, maxBpm: 190,
        motion: motion, steps: steps,
        classify: (b, f) { seen = f; return defaultSportLabel; },
      );
      expect(seen!.stepsPerMin, isNull);
    });
  });
}
