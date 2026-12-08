import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:margo/app/theme.dart';
import 'package:margo/app/widgets.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:margo/sync/controller.dart';
import 'package:margo/features/daily_article/article_screen.dart';
import 'package:margo/features/library/library_screen.dart';
import 'package:margo/features/statistics/statistics_screen.dart';
import 'package:margo/features/settings/profile_screen.dart';

final fixture = <String, dynamic>{
  'profile': {
    'id': 'test',
    'name': 'Исследователь',
    'email': 'test@example.com',
    'timezone': 'Europe/Moscow',
    'language': 'ru',
    'interests': ['history', 'technology'],
    'weights': {'history': .8, 'technology': .8},
    'reminder': '09:00',
    'notifications': false,
    'version': 0,
  },
  'today': {
    'date': '2000-01-01',
    'mode': 'personal',
    'explanation': 'Связана с вашим интересом к истории',
    'article': article,
  },
  'articles': [article],
  'interactions': [],
  'history': [
    {'date': '2026-11-04', 'article': article},
  ],
};
const article = <String, dynamic>{
  'id': 'antikythera',
  'title': 'Антикитерский механизм',
  'summary': 'Бронзовые шестерёнки предсказывали движение небесных тел.',
  'url': 'https://ru.wikipedia.org/wiki/Антикитерский_механизм',
  'topics': {'history': 1.0, 'technology': .9},
  'minutes': 12,
  'attribution': {'notice': 'Авторское описание MARGO'},
};

class FakeSession extends SessionController {
  @override
  Future<AppData> build() async =>
      AppData(snapshot: MargoRepository.clone(fixture));
  @override
  Future<void> act(String id, String field, dynamic value) async {
    state = AsyncData(
      AppData(
        snapshot: MargoRepository.overlay(state.asData!.value.snapshot, {
          'article_id': id,
          'field': field,
          'value': value,
          'base_version': 0,
        }),
        pending: 1,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final launches = <MethodCall>[];
  var browserAvailable = true;
  setUpAll(tz.initializeTimeZones);
  setUp(() {
    launches.clear();
    browserAvailable = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          (call) async {
            launches.add(call);
            return browserAvailable;
          },
        );
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/url_launcher'),
          null,
        );
  });
  for (final width in [360.0, 390.0, 1280.0]) {
    for (final screen in <Widget>[
      const TodayScreen(),
      const LibraryScreen(),
      const StatisticsScreen(),
      const ProfileScreen(),
    ]) {
      if (width == 360 && screen is! TodayScreen) continue;
      testWidgets(
        '${screen.runtimeType} renders at $width with enlarged text',
        (tester) async {
          tester.view.physicalSize = Size(width, 900);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [sessionProvider.overrideWith(FakeSession.new)],
              child: MaterialApp(
                theme: margoTheme(Brightness.light),
                locale: const Locale('ru'),
                localizationsDelegates: GlobalMaterialLocalizations.delegates,
                supportedLocales: const [Locale('ru')],
                home: Consumer(
                  builder: (context, ref, _) {
                    final data = ref.watch(sessionProvider);
                    return data.when(
                      loading: () => const SizedBox(),
                      error: (e, _) => Text('$e'),
                      data: (_) => Scaffold(
                        body: MediaQuery(
                          data: MediaQuery.of(context).copyWith(
                            textScaler: TextScaler.linear(
                              width == 390 ? 1.4 : 1,
                            ),
                          ),
                          child: SingleChildScrollView(
                            child: Padding(
                              padding: const EdgeInsets.all(21),
                              child: screen,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          if (screen is LibraryScreen && width == 390) {
            final bookmark = find.byTooltip('Сохранить');
            final savedTab = find.widgetWithText(ChoiceChip, 'Сохранённые');
            await tester.tap(bookmark);
            await tester.pumpAndSettle();
            await tester.tap(savedTab);
            await tester.pumpAndSettle();
            await tester.tap(find.text('Антикитерский механизм'));
            await tester.pumpAndSettle();
            await tester.ensureVisible(find.text('Сохранено'));
            await tester.tap(find.text('Сохранено'));
            await tester.pumpAndSettle();
            await tester.tap(find.byTooltip('Закрыть статью'));
            await tester.pumpAndSettle();
            expect(
              find.text('Здесь появятся сохранённые статьи.'),
              findsOneWidget,
            );
            expect(
              tester.widget<ChoiceChip>(savedTab).focusNode?.hasFocus,
              true,
            );
          }
          if (screen is ProfileScreen) {
            final changePassword = find.text('Сменить пароль');
            expect(changePassword, findsOneWidget);
            expect(find.text('Завершить остальные сессии'), findsOneWidget);
            await tester.ensureVisible(changePassword);
            await tester.tap(changePassword);
            await tester.pumpAndSettle();
            expect(find.text('Текущий пароль'), findsOneWidget);
            expect(find.text('Новый пароль'), findsOneWidget);
            expect(tester.takeException(), isNull);
            await tester.tap(find.text('Отмена'));
            await tester.pumpAndSettle();
          }
          if (screen is TodayScreen) {
            final readAction = tester.getRect(find.text('Читать в Википедии'));
            final illustration = tester.getRect(find.byType(MechanismPhoto));
            if (width == 360) {
              final saveLabel = tester.renderObject<RenderParagraph>(
                find.text('Сохранить'),
              );
              expect(
                saveLabel.getBoxesForSelection(
                  const TextSelection(baseOffset: 0, extentOffset: 9),
                ),
                hasLength(1),
                reason:
                    'The save label must stay on one line on a small phone.',
              );
            }
            if (width < 500) {
              expect(readAction.top, greaterThan(illustration.bottom));
            } else {
              expect(readAction.right, lessThan(illustration.left));
            }
            expect(
              find.textContaining('Последняя загруженная статья'),
              findsOneWidget,
            );
            await tester.ensureVisible(find.text('Читать в Википедии'));
            await tester.tap(find.text('Читать в Википедии'));
            await tester.pumpAndSettle();
            expect(find.byType(Dialog), findsNothing);
            expect(launches, hasLength(1));
            expect(launches.single.method, 'launch');
            final arguments = launches.single.arguments as Map;
            expect(
              arguments['url'],
              Uri.parse(article['url'] as String).toString(),
            );
            expect(arguments['useWebView'], false);
            expect(arguments['useSafariVC'], false);
            browserAvailable = false;
            await tester.tap(find.text('Читать в Википедии'));
            await tester.pumpAndSettle();
            expect(find.text('Не удалось открыть браузер.'), findsOneWidget);
            await tester.ensureVisible(find.text('Сохранить'));
            await tester.tap(find.text('Сохранить'));
            await tester.pumpAndSettle();
            expect(find.text('Сохранено'), findsOneWidget);
            await tester.ensureVisible(find.text('Я прочитал(а) статью'));
            await tester.tap(find.text('Я прочитал(а) статью'));
            await tester.pumpAndSettle();
            expect(find.text('Снять отметку «Прочитано»'), findsOneWidget);
            await tester.ensureVisible(find.text('Снять отметку «Прочитано»'));
            await tester.tap(find.text('Снять отметку «Прочитано»'));
            await tester.pumpAndSettle();
            expect(find.text('Я прочитал(а) статью'), findsOneWidget);
            final container = ProviderScope.containerOf(
              tester.element(find.byType(TodayScreen)),
            );
            expect(
              container
                  .read(sessionProvider)
                  .asData!
                  .value
                  .interaction('antikythera')['read_at'],
              isNull,
            );
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  }
}
