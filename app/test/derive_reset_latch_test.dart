// DerivationEngine.acquireForReset: the reset waits for a running pass, takes
// the latch so no pass starts underneath the wipe, and gives up (false) on a
// pass that does not finish in time. Port of OpenStrap/edge bee27897.
import 'package:flutter_test/flutter_test.dart';
import 'package:projectfit/compute/derivation_engine.dart';
import 'package:projectfit/sync/reset_gate.dart';

void main() {
  tearDown(() {
    DerivationEngine.debugRunning = false;
    ResetGate.resetForTest();
  });

  test('idle: taken at once, and held until released', () async {
    expect(await DerivationEngine.acquireForReset(), isTrue);
    expect(DerivationEngine(background: false).running, isTrue);
    DerivationEngine.releaseForReset();
    expect(DerivationEngine(background: false).running, isFalse);
  });

  test('waits for a pass in flight, then takes it', () async {
    DerivationEngine.debugRunning = true;
    Future<void>.delayed(const Duration(milliseconds: 300),
        () => DerivationEngine.debugRunning = false);
    expect(await DerivationEngine.acquireForReset(), isTrue);
    expect(DerivationEngine(background: false).running, isTrue);
  });

  test('a pass that does not finish in time: false, latch untouched', () async {
    DerivationEngine.debugRunning = true;
    expect(
        await DerivationEngine.acquireForReset(
            bound: const Duration(milliseconds: 600)),
        isFalse);
    expect(DerivationEngine(background: false).running, isTrue,
        reason: 'still the pass\'s latch; the reset must not release it');
  });

  test('ResetGate.generation moves on every reset and changedSince sees it',
      () {
    final gen = ResetGate.generation;
    expect(ResetGate.changedSince(gen), isFalse);
    ResetGate.enter();
    expect(ResetGate.changedSince(gen), isTrue, reason: 'while it runs');
    ResetGate.leave();
    expect(ResetGate.changedSince(gen), isTrue, reason: 'after it ran');
    expect(ResetGate.changedSince(ResetGate.generation), isFalse);
  });
}
