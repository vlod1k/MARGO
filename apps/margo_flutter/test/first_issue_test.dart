import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:margo/app/app.dart';
import 'package:margo/data/demo_catalog.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'motivation_screens_test.dart' show MotivationSession, pumpDemo;
import 'motivation_sync_test.dart' show memoryDatabase;
import 'motivation_test.dart' show motivationSnapshot;

const capabilities = ['initial_route_choice', 'expedition_visits'];

class FirstIssueSession extends MotivationSession {
  FirstIssueSession({this.pending = false});
  final bool pending;
  int visits = 0;
  String? action;
  String? target;

  @override
  Future<AppData> build() async {
    final snapshot = createDemoSnapshot()..remove('demo');
    final state = snapshot['motivation'] as Json;
    state['capabilities'] = capabilities;
    state['initial_choice_pending'] = pending;
    if (pending) {
      state['active_expedition'] = null;
      snapshot['today'] = null;
    }
    return AppData(snapshot: snapshot);
  }

  @override
  Future<void> visitExpedition(AppData displayed) async => visits++;

  @override
  Future<void> motivate(String action, {String? targetId, int? value}) async {
    this.action = action;
    target = targetId;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    tz.initializeTimeZones();
  });

  testWidgets(
    'first issue allows either an explicit route or personal reading',
    (tester) async {
      final session = FirstIssueSession(pending: true);
      await pumpDemo(tester, width: 320, session: () => session);
      expect(find.textContaining('предсказывать затмения?'), findsOneWidget);
      await tester.tap(find.text('Начать'));
      await tester.pumpAndSettle();
      expect(session.action, 'start_expedition');
      expect(session.target, 'demo-discoveries');
      await tester.tap(find.text('Пока без экспедиции'));
      await tester.pumpAndSettle();
      expect(session.action, 'choose_personal');
      expect(session.target, isNull);
      expect(session.visits, 0);
    },
  );

  testWidgets('only a visible Today entry or resume records a visit', (
    tester,
  ) async {
    final session = FirstIssueSession();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpDemo(tester, session: () => session);
    expect(session.visits, 1);
    tester.view.physicalSize = const Size(820, 900);
    await tester.pumpAndSettle();
    expect(session.visits, 1);
    Future<void> resume() async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
    }

    await resume();
    expect(session.visits, 2);
    appRouter.go('/library');
    await tester.pumpAndSettle();
    await resume();
    expect(session.visits, 2);
    appRouter.go('/');
    await tester.pumpAndSettle();
    expect(session.visits, 3);
  });

  test('pending choice survives offline, downgrade and later replay', () async {
    final local = await memoryDatabase();
    addTearDown(local.db.close);
    final repository = MargoRepository(local)..token = 'token';
    final snapshot = MargoRepository.clone(motivationSnapshot());
    final state = snapshot['motivation'] as Json;
    state['active_expedition'] = null;
    state['capabilities'] = capabilities;
    state['versions']['expedition'] = 7;
    state['initial_choice_pending'] = true;
    await local.write('snapshot', snapshot);
    final sent = <Json>[];
    final preferences = <Json>[];
    repository.dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (request, handler) {
          void respond(Json data) => handler.resolve(
            Response(
              requestOptions: request,
              data: MargoRepository.clone(data),
              statusCode: 200,
            ),
          );
          if (request.path.endsWith('/preferences')) {
            preferences.add(request.data);
            snapshot['profile']['onboarded'] = true;
            return respond(snapshot['profile']);
          }
          if (request.path.endsWith('/today')) {
            expect(request.queryParameters['choose_route_before_first'], true);
            if (state['initial_choice_pending'] == true) {
              return handler.reject(
                DioException(
                  requestOptions: request,
                  response: Response(
                    requestOptions: request,
                    statusCode: 409,
                    data: {
                      'detail': {'code': 'initial_choice_required'},
                    },
                  ),
                ),
              );
            }
            return respond({
              'article': {'id': 'a'},
              'date': '2026-12-11',
            });
          }
          final ops = <Json>[
            ...request.data['operations'],
            ...?request.data['motivation_operations'],
          ];
          sent.addAll(ops);
          respond({
            ...snapshot,
            'results': [
              for (final op in ops)
                {'status': 'applied', 'operation_id': op['operation_id']},
            ],
          });
        },
      ),
    );
    final initial = await repository.preferences({});
    expect(preferences.single['choose_route_before_first'], true);
    expect(initial.motivation!['initial_choice_pending'], true);
    expect(initial.today, isNull);
    final chosen = await repository.motivate('choose_personal');
    expect(chosen.motivation!['choice_queued'], true);
    expect(chosen.today, isNull);
    state.remove('capabilities');
    state.remove('initial_choice_pending');
    await repository.act('a', 'saved', true);
    final downgraded = await repository.synchronize();
    expect(sent.single['field'], 'saved');
    expect(downgraded.today!['article']['id'], 'a');
    expect(downgraded.pending, 1);
    state['capabilities'] = capabilities;
    final replayed = await repository.preferences({});
    expect(preferences.last.containsKey('choose_route_before_first'), false);
    expect(sent.last['action'], 'choose_personal');
    expect(sent.last['base_version'], 7);
    expect(sent.last['target_id'], isNull);
    expect(replayed.pending, 0);
  });

  test(
    'offline visits preserve zone, time and route without changing versions',
    () async {
      final local = await memoryDatabase();
      addTearDown(local.db.close);
      final repository = MargoRepository(local)..token = 'token';
      final snapshot = motivationSnapshot();
      snapshot['motivation']['capabilities'] = capabilities;
      await local.write('snapshot', snapshot);
      final start = DateTime.now().toUtc();
      await repository.visitExpedition(await repository.cached());
      await repository.visitExpedition(await repository.cached());
      final op = (await local.pending()).single;
      expect(op['action'], 'visit_expedition');
      expect(op['target_id'], 'journey');
      expect(op['timezone'], 'Europe/Moscow');
      expect(op['base_version'], 0);
      expect(DateTime.parse(op['occurred_at']).isBefore(start), false);
      expect(
        (await repository.cached()).motivation!['versions']['expedition'],
        0,
      );
    },
  );
}
