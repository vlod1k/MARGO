// Render the primary screens at desktop and mobile sizes for visual review.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/data/latest.dart' as tz;

import 'package:margo/app/app.dart';
import 'package:margo/app/app_fonts.dart';
import 'package:margo/app/theme.dart';
import 'package:margo/data/demo_catalog.dart';
import 'package:margo/data/models.dart';
import 'package:margo/data/repository.dart';
import 'package:margo/sync/controller.dart';

const outDir = String.fromEnvironment(
  'MARGO_SCREENSHOT_DIR',
  defaultValue: 'build/design-preview',
);

class ScreenshotSession extends SessionController {
  ScreenshotSession({this.afterRead = false});
  final bool afterRead;
  @override
  Future<AppData> build() async {
    final snapshot = createDemoSnapshot();
    snapshot.remove('demo');
    snapshot['profile']['id'] = 'screenshot-example';
    snapshot['profile']['email'] = 'reader@example.com';
    snapshot['profile']['name'] = 'Исследователь';
    snapshot['profile']['onboarded'] = true;
    snapshot['today']['mode'] = 'personal';
    snapshot['today']['explanation'] =
        'Связана с вашими интересами к истории, технологиям и космосу.';
    for (final article in snapshot['articles'] as List) {
      final map = article as Map;
      map['attribution']['notice'] = 'Авторское краткое описание MARGO. Полный текст и авторы — в Википедии.';
      map['saved'] = true;
    }
    snapshot['today']['article'] = snapshot['articles'][0];
    final interactions = snapshot['interactions'];
    if (interactions is List) {
      for (final entry in interactions) {
        if (entry is Map) entry['saved'] = true;
      }
    }
    return AppData(
      snapshot: afterRead
          ? MargoRepository.overlay(snapshot, {
              'article_id': 'antikythera',
              'field': 'read',
              'value': true,
              'base_version': 0,
            })
          : snapshot,
      online: true,
    );
  }

  @override
  Future<void> refresh() async {}
}

class ScreenshotTheme extends ThemeController {
  ScreenshotTheme(this.mode);
  final ThemeMode mode;
  @override
  ThemeMode build() => mode;
  @override
  Future<void> load() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    tz.initializeTimeZones();
    for (final family in {
      'Manrope': ['Manrope.ttf'],
      'Cormorant': ['CormorantGaramond.ttf', 'CormorantGaramond-Italic.ttf'],
    }.entries) {
      final loader = FontLoader(family.key);
      for (final file in family.value) {
        loader.addFont(rootBundle.load('assets/fonts/$file'));
      }
      await loader.load();
    }
    final icons = FontLoader('MaterialIcons')
      ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
    await Directory(outDir).create(recursive: true);
  });

  for (final spec in [
    (
      name: 'desk',
      size: const Size(1440, 1100),
      platform: TargetPlatform.windows,
    ),
    (
      name: 'tablet',
      size: const Size(820, 1180),
      platform: TargetPlatform.android,
    ),
    (name: 'mob', size: const Size(390, 932), platform: TargetPlatform.android),
    (
      name: 'narrow',
      size: const Size(320, 900),
      platform: TargetPlatform.android,
    ),
  ]) {
    for (final scene in [
      (route: '/', slug: 'today', mode: ThemeMode.light),
      (route: '/', slug: 'today-dark', mode: ThemeMode.dark),
      (route: '/', slug: 'today-read', mode: ThemeMode.light),
      (route: '/', slug: 'question', mode: ThemeMode.light),
      (route: '/library', slug: 'library', mode: ThemeMode.light),
      (route: '/statistics', slug: 'statistics', mode: ThemeMode.light),
      (route: '/profile', slug: 'profile', mode: ThemeMode.light),
    ]) {
      testWidgets('capture ${spec.name} ${scene.slug}', (tester) async {
        debugDefaultTargetPlatformOverride = spec.platform;
        tester.view.physicalSize = spec.size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        appRouter.go('/');
        final boundaryKey = GlobalKey();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sessionProvider.overrideWith(
                () => ScreenshotSession(
                  afterRead:
                      scene.slug == 'today-read' || scene.slug == 'question',
                ),
              ),
              themeProvider.overrideWith(() => ScreenshotTheme(scene.mode)),
              appFontProvider.overrideWith((ref) async => null),
            ],
            child: RepaintBoundary(key: boundaryKey, child: const MargoApp()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => precacheImage(
            const AssetImage('assets/articles/antikythera-fragments.jpg'),
            boundaryKey.currentContext!,
          ),
        );
        await tester.pumpAndSettle();
        appRouter.go(scene.route);
        await tester.pumpAndSettle();
        if (scene.slug == 'question' || scene.slug == 'today-read') {
          await tester.ensureVisible(find.text('Вспомнить'));
          if (scene.slug == 'question') {
            await tester.tap(find.text('Вспомнить'));
          }
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = await boundary.toImage(
            pixelRatio: spec.name == 'mob' ? 2 : 1.5,
          );
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$outDir/${spec.name}-${scene.slug}.png')
              .writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
          image.dispose();
        });
        debugDefaultTargetPlatformOverride = null;
      }, timeout: const Timeout(Duration(seconds: 30)));
    }
  }
}
