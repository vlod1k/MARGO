import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:margo/data/local_database.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'motivation_test.dart' show motivationSnapshot;

class MotivationTransport implements HttpClientAdapter {
  bool loseResponse = true;
  bool legacy = false;
  int goalApplications = 0;
  int todayRequests = 0;
  final state = motivationSnapshot();
  final acknowledgements = <String, Json>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancelled,
  ) async {
    if (options.path == '/api/auth/login' ||
        options.path == '/api/auth/me' ||
        options.path == '/api/auth/logout') {
      return ResponseBody.fromString(
        jsonEncode(
          options.path == '/api/auth/login'
              ? {'access_token': 'new-token'}
              : options.path == '/api/auth/me'
              ? state['profile']
              : {},
        ),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.path.endsWith('/today')) {
      todayRequests++;
      return ResponseBody.fromString(
        '{"detail":"not assigned"}',
        409,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final request = options.data as Json;
    final ordinary = (request['operations'] as List).cast<Json>();
    final motivation = (request['motivation_operations'] as List? ?? [])
        .cast<Json>();
    for (final operation in ordinary) {
      if (operation['kind'] != null) {
        throw StateError('Unexpected operation kind on the article API');
      }
      acknowledgements[operation['operation_id'] as String] = {
        'operation_id': operation['operation_id'],
        'status': 'applied',
      };
    }
    if (!legacy) {
      for (final operation in motivation) {
        if (operation['kind'] != null || operation['action'] != 'goal') {
          throw StateError('Incorrect motivation wire format');
        }
        final id = operation['operation_id'] as String;
        if (!acknowledgements.containsKey(id)) {
          goalApplications++;
          state['motivation']['weekly_goal'] = operation['value'];
          state['motivation']['versions']['goal'] = 1;
          acknowledgements[id] = {'operation_id': id, 'status': 'applied'};
        }
      }
    }
    if (loseResponse && motivation.isNotEmpty) {
      loseResponse = false;
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.receiveTimeout,
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        ...state,
        if (legacy) 'motivation': null,
        'results': [
          for (final operation in [...ordinary, if (!legacy) ...motivation])
            acknowledgements[operation['operation_id']],
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Future<LocalDatabase> memoryDatabase() async {
  final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
  await db.execute(
    'CREATE TABLE cache (key TEXT PRIMARY KEY, value TEXT NOT NULL)',
  );
  await db.execute(
    'CREATE TABLE operations (seq INTEGER PRIMARY KEY AUTOINCREMENT, operation_id TEXT UNIQUE NOT NULL, payload TEXT NOT NULL)',
  );
  return LocalDatabase(db);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  setUpAll(() {
    sqfliteFfiInit();
    tz.initializeTimeZones();
  });

  test('mixed outbox survives lost ACK and applies a goal once after repository restart', () async {
    final local = await memoryDatabase();
    addTearDown(local.db.close);
    await local.write('snapshot', motivationSnapshot());
    final server = MotivationTransport();
    final repository = MargoRepository(local)..token = 'token';
    repository.dio.httpClientAdapter = server;
    await repository.act('a', 'saved', true);
    final changed = await repository.motivate('goal', value: 5);
    expect(changed.motivation!['weekly_goal'], 5);
    expect(await local.pending(), hasLength(2));
    final ids = (await local.pending())
        .map((op) => op['operation_id'])
        .toList();
    await repository.synchronize();
    expect(await local.pending(), hasLength(2));
    expect((await local.pending()).map((op) => op['operation_id']), ids);
    final restarted = MargoRepository(local)..token = 'token';
    restarted.dio.httpClientAdapter = server;
    final synchronized = await restarted.synchronize();
    expect(synchronized.motivation!['weekly_goal'], 5);
    expect(synchronized.motivation!['versions']['goal'], 1);
    expect(server.goalApplications, 1);
    expect(await local.pending(), isEmpty);
  });

  test('legacy server cannot discard an unacknowledged goal', () async {
    final local = await memoryDatabase();
    addTearDown(local.db.close);
    await local.write('snapshot', motivationSnapshot());
    final repository = MargoRepository(local)..token = 'token';
    repository.dio.httpClientAdapter = MotivationTransport()
      ..legacy = true
      ..loseResponse = false;
    await repository.motivate('goal', value: 4);
    final synchronized = await repository.synchronize();
    expect(synchronized.motivation!['supported'], false);
    expect(synchronized.message, contains('Обновите сервер'));
    expect(await local.pending(), hasLength(1));
    expect((await repository.cached()).motivation!['weekly_goal'], 4);
  });

  test('signing in restores archived motivation operations without blocking authentication', () async {
    final local = await memoryDatabase();
    addTearDown(local.db.close);
    await local.write('snapshot', motivationSnapshot());
    final repository = MargoRepository(local)..token = 'token';
    await repository.motivate('goal', value: 5);
    await local.clearAccount(preserveForEndpoint: repository.endpoint);
    repository.dio.httpClientAdapter = MotivationTransport()
      ..loseResponse = false;
    final restored = await repository.authenticate(
      'reader@example.com',
      'password',
    );
    expect(restored.signedIn, true);
    expect(restored.motivation!['weekly_goal'], 5);
    expect(await local.pending(), isEmpty);
  });

  test('legacy server syncs ordinary actions behind over 100 motivation operations and allows safe logout', () async {
    final local = await memoryDatabase();
    addTearDown(local.db.close);
    await local.write('snapshot', motivationSnapshot());
    final repository = MargoRepository(local)..token = 'token';
    for (var index = 0; index < 105; index++) {
      await repository.motivate('goal', value: index.isEven ? 5 : 4);
    }
    await repository.act('a', 'saved', true);
    final server = MotivationTransport()
      ..legacy = true
      ..loseResponse = false;
    repository.dio.httpClientAdapter = server;
    final synchronized = await repository.synchronize();
    expect(synchronized.pending, 105);
    expect(
      (await local.pending()).every(
        (operation) => operation['kind'] == 'motivation',
      ),
      true,
    );
    expect(server.todayRequests, 1);
    await repository.logout();
    expect(repository.token, isNull);
    expect(await local.pending(), isEmpty);
    await local.restoreAccount(
      repository.endpoint,
      motivationSnapshot(),
      MargoRepository.overlay,
    );
    expect(await local.pending(), hasLength(105));
  });

  test(
    'motivation outbox belongs to the account and returns only to its owner',
    () async {
      final local = await memoryDatabase();
      addTearDown(local.db.close);
      await local.write('snapshot', motivationSnapshot());
      final repository = MargoRepository(local)..token = 'token';
      await repository.motivate('goal', value: 5);
      await local.clearAccount(preserveForEndpoint: repository.endpoint);
      expect(await local.pending(), isEmpty);
      final other = motivationSnapshot();
      other['profile']['id'] = 'another-reader';
      await local.restoreAccount(
        repository.endpoint,
        other,
        MargoRepository.overlay,
      );
      expect(await local.pending(), isEmpty);
      await local.clearAccount(preserveForEndpoint: repository.endpoint);
      await local.restoreAccount(
        repository.endpoint,
        motivationSnapshot(),
        MargoRepository.overlay,
      );
      expect(await local.pending(), hasLength(1));
      expect((await repository.cached()).motivation!['weekly_goal'], 5);
    },
  );
}
