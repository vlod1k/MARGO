import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:margo/app/app.dart';
import 'package:margo/app/app_fonts.dart';
import 'package:margo/app/theme.dart';
import 'package:margo/data/demo_catalog.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:margo/sync/controller.dart';
import 'package:timezone/data/latest.dart' as tz;

class MotivationSession extends SessionController {
  @override
  Future<AppData> build() async => AppData(snapshot: createDemoSnapshot());
  @override
  Future<void> refresh() async {}
  @override
  Future<void> act(String id, String field, dynamic value) async {
    final data = state.requireValue;
    state = AsyncData(
      AppData(
        snapshot: MargoRepository.overlay(data.snapshot, {
          'article_id': id,
          'field': field,
          'value': value,
          'base_version':
              (data.interaction(id)['field_versions'] as Map? ?? {})[field] ??
              0,
        }),
      ),
    );
  }

  @override
  Future<void> motivate(String action, {String? targetId, int? value}) async {
    final data = state.requireValue;
    final motivation = data.motivation!;
    final version = action == 'goal'
        ? motivation['versions']['goal']
        : action == 'start_expedition'
        ? motivation['versions']['expedition']
        : (motivation['reviews'] as List).firstWhere(
            (q) => q['id'] == targetId,
          )['version'];
    state = AsyncData(
      AppData(
        snapshot: MargoRepository.overlay(data.snapshot, {
          'kind': 'motivation',
          'action': action,
          'target_id': targetId,
          'value': value,
          'base_version': version,
          'occurred_at': DateTime.now().toUtc().toIso8601String(),
          'timezone': 'Europe/Moscow',
        }),
      ),
    );
  }
}

class FixedTheme extends ThemeController {
  @override
  ThemeMode build() => ThemeMode.light;
  @override
  Future<void> load() async {}
}

class OutOfOrderSession extends MotivationSession {
  @override
  Future<AppData> build() async {
    final snapshot = createDemoSnapshot();
    final route = snapshot['motivation']['active_expedition'] as Json;
    route['total'] = 3;
    route['steps'] = [
      {
        'article_id': 'antikythera',
        'title': 'Антикитерский механизм',
        'read': false,
        'available': true,
      },
      {
        'article_id': 'turing',
        'title': 'Машина Тьюринга',
        'read': false,
        'available': true,
      },
      {
        'article_id': 'transistor',
        'title': 'Транзистор',
        'read': false,
        'available': true,
      },
    ];
    snapshot['today']['article'] = {
      ...snapshot['articles'][0] as Json,
      'id': 'turing',
      'title': 'Машина Тьюринга',
    };
    return AppData(
      snapshot: MargoRepository.overlay(snapshot, {
        'article_id': 'turing',
        'field': 'read',
        'value': true,
        'base_version': 0,
      }),
    );
  }
}

class UnavailableSession extends MotivationSession {
  @override
  Future<AppData> build() async {
    final snapshot = createDemoSnapshot();
    snapshot['today'] = null;
    snapshot['motivation']['active_expedition']['available'] = false;
    return AppData(snapshot: snapshot, online: true);
  }
}

class NoExpeditionSession extends MotivationSession {
  @override
  Future<AppData> build() async {
    final snapshot = createDemoSnapshot();
    snapshot['motivation']['active_expedition'] = null;
    snapshot['motivation']['expeditions'][0]['enrolled'] = false;
    return AppData(snapshot: snapshot);
  }
}

Future<void> pumpDemo(
  WidgetTester tester, {
  double width = 390,
  SessionController Function()? session,
}) async {
  tester.view.physicalSize = Size(width, 1000);
  tester.view.devicePixelRatio = 1;
  appRouter.go('/');
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionProvider.overrideWith(session ?? MotivationSession.new),
        themeProvider.overrideWith(FixedTheme.new),
        appFontProvider.overrideWith((ref) async => null),
      ],
      child: const MargoApp(),
    ),
  );
  await tester.pumpAndSettle();
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  setUpAll(tz.initializeTimeZones);
  testWidgets('a cached issue needs an explicit read mark', (tester) async {
    await pumpDemo(tester, width: 320);
    await tester.ensureVisible(find.text('Читать выпуск'));
    await tester.tap(find.text('Читать выпуск'));
    await tester.pumpAndSettle();
    expect(find.textContaining('двадцатью зубьями'), findsOneWidget);
    await tester.tap(find.byTooltip('Закрыть статью'));
    await tester.pumpAndSettle();
    expect(find.text('Читать выпуск'), findsOneWidget);
    await tester.tap(find.text('Читать выпуск'));
    await tester.pumpAndSettle();
    final done = find.text('Отметить прочитанным');
    await tester.ensureVisible(done);
    await tester.pumpAndSettle();
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(find.text('Перечитать выпуск'), findsOneWidget);
  });
  testWidgets(
    'a blocked route explains the content problem and offers switching',
    (tester) async {
      await pumpDemo(tester, session: UnavailableSession.new);
      expect(
        find.text('Материал экспедиции временно недоступен'),
        findsOneWidget,
      );
      expect(find.text('Загрузите первую статью'), findsNothing);
      expect(find.text('Сменить экспедицию'), findsOneWidget);
    },
  );
  testWidgets('an expedition can be chosen from the ordinary daily issue', (
    tester,
  ) async {
    await pumpDemo(tester, session: NoExpeditionSession.new);
    await tester.ensureVisible(find.text('Выбрать экспедицию'));
    await tester.tap(find.text('Выбрать экспедицию'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Четыре открытия MARGO'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Продолжить путь'));
    await tester.pumpAndSettle();
    expect(find.text('Сменить экспедицию'), findsOneWidget);
    expect(find.text('Антикитерский механизм'), findsWidgets);
  });
  testWidgets(
    'preview matches the first unread route stop when today was assigned out of order',
    (tester) async {
      await pumpDemo(tester, session: OutOfOrderSession.new);
      expect(find.text('Антикитерский механизм'), findsNWidgets(2));
    },
  );

  testWidgets('weekly rhythm can be changed without losing the expedition', (
    tester,
  ) async {
    await pumpDemo(tester);
    await tester.tap(find.byKey(const Key('weekly-rhythm')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('goal-5')));
    await tester.tap(find.text('Сохранить ритм'));
    await tester.pumpAndSettle();
    expect(find.text('0 из 5 дней'), findsOneWidget);
    expect(find.text('Четыре открытия MARGO'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reading reveals optional recall and wrong answer does not roll progress back',
    (tester) async {
      await pumpDemo(tester);
      await tester.ensureVisible(find.text('Я прочитал(а) статью'));
      await tester.tap(find.text('Я прочитал(а) статью'));
      await tester.pumpAndSettle();
      expect(
        find.text('Открытие сохранено. На сегодня достаточно.'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Вспомнить'));
      await tester.tap(find.text('Вспомнить'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Извержения вулканов'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Проверить'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Бронзовые шестерёнки механизма помогали предсказывать движение небесных тел.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('weekly-rhythm')));
      expect(find.text('1 из 3 дней'), findsOneWidget);
      expect(find.textContaining('откроется завтра'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('narrow screen supports large text and deferring recall', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpDemo(tester, width: 320);
    await tester.ensureVisible(find.text('Я прочитал(а) статью'));
    await tester.tap(find.text('Я прочитал(а) статью'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('На сегодня хватит'));
    await tester.tap(find.text('На сегодня хватит'));
    await tester.pumpAndSettle();
    expect(find.text('Вспомнить'), findsNothing);
    expect(find.text('Продолжить экспедицию'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
