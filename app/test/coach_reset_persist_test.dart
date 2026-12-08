// A coach reply still in flight when "Delete everything" runs must not save
// the deleted conversation back (port of OpenStrap/edge fc42b1cd).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:projectfit/coach/coach_config.dart';
import 'package:projectfit/coach/coach_engine.dart';
import 'package:projectfit/data/local_repository.dart';
import 'package:projectfit/sync/reset_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeRepo extends LocalRepository {}

class _DocumentsProvider extends PathProviderPlatform {
  _DocumentsProvider(this.root);
  final String root;
  @override
  Future<String?> getApplicationDocumentsPath() async => root;
  @override
  Future<String?> getApplicationSupportPath() async => root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

Future<List<String>> _files(Directory dir) async => [
      await for (final e in dir.list(recursive: true))
        if (e is File) e.uri.pathSegments.last,
    ];

void main() {
  late Directory dir;
  late PathProviderPlatform original;

  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    dir = await Directory.systemTemp.createTemp('coach-reset-');
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _DocumentsProvider(dir.path);
  });
  tearDown(() async {
    PathProviderPlatform.instance = original;
    ResetGate.resetForTest();
    await dir.delete(recursive: true);
  });

  CoachEngine engine() {
    final config = CoachConfig();
    addTearDown(config.dispose);
    final e = CoachEngine(config: config, api: _FakeRepo(), storageKey: 'local');
    addTearDown(e.dispose);
    e.transcript.add(CoachItem.user('how did I sleep'));
    return e;
  }

  test('without a reset the session is saved (control)', () async {
    await engine().persist();
    expect(await _files(dir), isNotEmpty);
  });

  test('a chat still answering when the data is deleted is not saved back',
      () async {
    final e = engine();
    // The reset runs while the reply is still out.
    ResetGate.enter();
    ResetGate.leave();
    await e.persist();
    expect(await _files(dir), isEmpty);
  });

  test('nor while the reset is still running', () async {
    final e = engine();
    ResetGate.enter();
    await e.persist();
    expect(await _files(dir), isEmpty);
  });
}
