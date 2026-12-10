// AutoWorkoutDetector — moderate (gait-proven) pass, warm-up back-dating,
// motion-confirmed long sessions and the detection funnel. Synthetic data.
//
// RHR 55 / HRmax 190: primary gate max(95, 116) = 116 bpm; moderate floor
// max(80, round(55 + 0.30·135) = 96) = 96 bpm; warm-up floor 95.5 bpm.
import 'package:test/test.dart';
import 'package:projectfit_analytics/src/onehz/workout/auto_detect.dart';
import 'package:projectfit_analytics/src/onehz/workout/sport_classifier.dart';

class _Day {
  final ts = <int>[];
  final bpm = <int>[];
  final motion = <MotionPoint>[];
  final steps = <StepPoint>[];
  int now = 0;

  /// [min] minutes at [hr] bpm, [m] g/s wrist motion, [spm] steps/min.
  void seg(double min, int hr, {double m = 0.0, double spm = 0}) {
    final end = now + (min * 60).round();
    for (; now < end; now++) {
      ts.add(now);
      bpm.add(hr);
      motion.add(MotionPoint(now, m));
      steps.add(StepPoint(now, spm / 60));
    }
  }

  List<DetectedWorkout> detect({bool withSteps = true, DetectionFunnel? f}) =>
      AutoWorkoutDetector.detect(
        hrTs: ts,
        hrBpm: bpm,
        restingBpm: 55,
        maxBpm: 190,
        motion: motion,
        steps: withSteps ? steps : null,
        classify: coarseSportClassifier,
        funnel: f,
      );
}

void main() {
  group('moderate pass (gait-proven)', () {
    test('a 40-min brisk walk at 105 bpm is suggested and typed walking', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(40, 105, m: 0.25, spm: 112)
        ..seg(30, 65);
      final f = DetectionFunnel();
      final w = d.detect(f: f);
      expect(w, hasLength(1));
      expect(w.single.sport, sportWalking);
      expect(w.single.durationMin, inInclusiveRange(39, 41));
      expect(f.keptModerate, 1);
    });

    test('the same HR sitting still (no cadence, no motion) is NOT suggested', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(40, 105)
        ..seg(30, 65);
      final f = DetectionFunnel();
      expect(d.detect(f: f), isEmpty);
      expect(f.droppedLowMotion, greaterThan(0));
    });

    test('moving but with no walking cadence (e.g. cooking) is NOT suggested', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(40, 105, m: 0.25, spm: 20)
        ..seg(30, 65);
      final f = DetectionFunnel();
      expect(d.detect(f: f), isEmpty);
      expect(f.droppedNoGait, 1);
    });

    test('without a pedometer the moderate pass does not run', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(40, 105, m: 0.25, spm: 112)
        ..seg(30, 65);
      expect(d.detect(withSteps: false), isEmpty);
    });

    test('a walk shorter than 20 min stays below the moderate bar', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(15, 105, m: 0.25, spm: 112)
        ..seg(30, 65);
      expect(d.detect(), isEmpty);
    });

    test('a primary bout is not suggested twice by the moderate pass', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(30, 150, m: 0.4, spm: 165)
        ..seg(30, 65);
      final w = d.detect();
      expect(w, hasLength(1));
      expect(w.single.sport, sportRunning);
    });
  });

  group('warm-up back-dating', () {
    test('a moving climb above the warm-up floor moves the start back', () {
      final d = _Day()..seg(30, 65);
      final warmStart = d.now;
      d
        ..seg(6, 105, m: 0.3, spm: 120)
        ..seg(30, 150, m: 0.4, spm: 165)
        ..seg(30, 65);
      final w = d.detect();
      expect(w, hasLength(1));
      expect(w.single.startSec, warmStart);
    });

    test('a raised HR while sitting still before the session is not warm-up', () {
      final d = _Day()..seg(30, 65)..seg(6, 105);
      final effortStart = d.now;
      d
        ..seg(30, 150, m: 0.4, spm: 165)
        ..seg(30, 65);
      expect(d.detect().single.startSec, effortStart);
    });

    test('back-dating is capped at maxWarmupS', () {
      final d = _Day()..seg(30, 65)..seg(25, 105, m: 0.3, spm: 50);
      final effortStart = d.now;
      d
        ..seg(30, 150, m: 0.4, spm: 165)
        ..seg(30, 65);
      final w = d.detect();
      expect(w.first.startSec, effortStart - AutoWorkoutDetector.maxWarmupS);
    });
  });

  group('long sessions', () {
    test('a 3-h ride with the wrist moving is kept', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(180, 135, m: 0.2, spm: 0)
        ..seg(30, 65);
      final w = d.detect();
      expect(w, hasLength(1));
      expect(w.single.durationMin, inInclusiveRange(179, 181));
    });

    test('a 3-h seated elevation is still dropped', () {
      final d = _Day()
        ..seg(30, 65)
        ..seg(180, 135)
        ..seg(30, 65);
      final f = DetectionFunnel();
      expect(d.detect(f: f), isEmpty);
      expect(f.droppedTooLong + f.droppedLowMotion, greaterThan(0));
    });
  });

  test('funnel counts what was offered and what was kept', () {
    final d = _Day()
      ..seg(30, 65)
      ..seg(30, 150, m: 0.4, spm: 165)
      ..seg(30, 65);
    final f = DetectionFunnel();
    d.detect(f: f);
    expect(f.kept, 1);
    expect(f.windows, greaterThanOrEqualTo(1));
    expect(f.toJson().keys, contains('kept_moderate'));
  });
}
