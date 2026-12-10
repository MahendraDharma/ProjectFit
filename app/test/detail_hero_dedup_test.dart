// With the sky on top (a live screen: a repository above it), Recovery must
// not say the sky's headline a second time: it drew its old score ring under
// the sky's ring, from the same `getToday` read with the same provisional /
// held-over rule. A screen handed its data keeps the plain layout, with the
// ring in it, because there is no sky there.
//
// Sleep's "Total sleep" card is NOT the same case: the sky's figure follows
// the owner's primary source (WHOOP / Garmin / average) while that card is
// the band's own night, so the two can differ and both stay.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:projectfit/data/day_label.dart';
import 'package:projectfit/data/db.dart';
import 'package:projectfit/data/local_repository.dart';
import 'package:projectfit/models/metric.dart';
import 'package:projectfit/state/app_state.dart';
import 'package:projectfit/theme/theme_controller.dart';
import 'package:projectfit/ui2/screens/screens.dart';
import 'package:projectfit/ui2/ui2.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final String _today = todayLabel();

class _Repo extends LocalRepository {
  @override
  Future<Map<String, dynamic>> getToday() async => {
        'daily': {
          'readiness': {'value': 73, 'confidence': .8, 'tier': 'HIGH'},
        },
        'status': {'today_day': _today},
      };
  @override
  Future<Map<String, dynamic>> getInsights() async => const {};
  @override
  Future<Map<String, dynamic>> getProfile() async => const {'name': 'Alex'};
  @override
  Future<List<String>> availableDays() async => [_today];
  @override
  Future<Map<String, dynamic>> getChart(String metric,
          {int? from, int? to, Set<String> signals = const {}}) async =>
      const {};
  @override
  Future<Map<String, dynamic>> getDaySleepV2(String date) async => {
        'has_sleep': true,
        'duration_min': 487,
        'in_bed_min': 530,
        'efficiency': .92,
      };
  @override
  Future<List<Map<String, Object?>>> getDeviceNights(String date) async => const [];
  @override
  Future<Map<String, dynamic>> getDayTimeline(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayHeart(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayStrain(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDayStress(String date) async => const {};
  @override
  Future<Map<String, dynamic>> getDaySleep(String date) async => const {};
  @override
  Future<List<Map<String, dynamic>>> sleepWindows(
          {int days = 60, String? before}) async =>
      const [];
}

Future<void> _pump(WidgetTester t, Widget screen) async {
  t.view.physicalSize = const Size(390 * 3, 2400 * 3);
  t.view.devicePixelRatio = 3;
  addTearDown(t.view.reset);
  final app = AppState.forTesting();
  addTearDown(app.dispose);
  app.repo = _Repo();
  await t.runAsync(() async {
    await t.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<AppState>.value(value: app),
        ChangeNotifierProvider<ThemeController>.value(
            value: ThemeController.seed(AppThemeChoice.dark, Brightness.dark)),
      ],
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: screen),
    ));
    for (var i = 0; i < 4; i++) {
      await t.pump();
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
  });
  await t.pump(const Duration(seconds: 2));
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    await LocalDb.close();
    LocalDb.dbName = 'detail_hero_dedup_test.db';
    final dir = await databaseFactory.getDatabasesPath();
    await databaseFactory.deleteDatabase(p.join(dir, LocalDb.dbName));
  });
  tearDownAll(() async => LocalDb.close());

  testWidgets('Recovery: one score ring, the sky\'s', (t) async {
    await _pump(t, const ReadinessDetail());
    expect(find.byType(DetailTop), findsOneWidget);
    expect(find.byType(DetailHero), findsOneWidget);
    // The score is said once, by the sky.
    expect(find.text('73'), findsOneWidget);
    // The old headline ring painted the score in F.n48 inside a Surface.
    expect(
        find.byWidgetPredicate((w) =>
            w is CustomPaint && w.painter is Ring && (w.size.width == 150)),
        findsNothing);
  });

  testWidgets('a screen handed its data keeps its own headline', (t) async {
    await t.pumpWidget(MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: const ReadinessDetail(
            data: ReadinessData(readiness: Metric(value: 73)))));
    await t.pump(const Duration(seconds: 2));
    expect(find.byType(DetailTop), findsNothing);
    expect(
        find.byWidgetPredicate((w) =>
            w is CustomPaint && w.painter is Ring && (w.size.width == 150)),
        findsOneWidget);
  });
}
